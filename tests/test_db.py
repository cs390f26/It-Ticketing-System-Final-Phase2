import threading
import time

import pytest

import db
from db import UnavailableError
from tickets.tickets import _next_ticket_id


def test_existing_postgres_password_is_not_replaced(monkeypatch):
    """A password already in the environment wins over the repo-root .env file."""
    monkeypatch.delenv("POSTGRES_SECRET_ID", raising=False)
    monkeypatch.setenv("POSTGRES_PASSWORD", "from-the-environment")

    def boto3_was_called(*_args, **_kwargs):
        raise AssertionError("boto3 was called")

    monkeypatch.setattr(db.boto3, "client", boto3_was_called)
    assert db.config_from_env().password == "from-the-environment"


def test_secret_id_loads_password_from_secrets_manager(monkeypatch):
    """POSTGRES_SECRET_ID selects the password field of that secret."""
    monkeypatch.setenv("POSTGRES_SECRET_ID", "it-ticket-db")
    monkeypatch.setenv("POSTGRES_PASSWORD", "from-the-environment")
    monkeypatch.setenv("AWS_REGION", "us-east-1")

    class FakeSecrets:
        def get_secret_value(self, SecretId):
            assert SecretId == "it-ticket-db"
            return {"SecretString": '{"username": "tickets", "password": "from-the-secret"}'}

    def fake_client(service, region_name=None):
        assert service == "secretsmanager"
        assert region_name == "us-east-1"
        return FakeSecrets()

    monkeypatch.setattr(db.boto3, "client", fake_client)
    assert db.config_from_env().password == "from-the-secret"


def test_failed_opening_note_does_not_leave_a_ticket(postgres_config):
    conn = db.connect(postgres_config)
    try:
        db.init_db(conn)
        with pytest.raises(UnavailableError):
            db.insert_ticket_with_note(
                conn,
                {
                    "ticket_id": "HD-1001",
                    "title": "Seed ticket",
                    "description": "Used to check rollback.",
                    "requester_name": "Ada",
                    "requester_email": "ada@college.edu",
                    "category": "Other",
                    "priority": "Low",
                    "status": "Open",
                    "created_at": "2026-09-01T10:00:00.000Z",
                    "updated_at": "2026-09-01T10:00:00.000Z",
                },
                {
                    "ticket_id": "HD-1001",
                    "author": "Nobody",
                    "body": "Ticket opened by requester.",
                    "created_at": "2026-09-01T10:00:00.000Z",
                },
            )
        assert db.list_tickets(conn, None, None) == []
    finally:
        conn.close()


def test_two_connections_get_different_ticket_ids(postgres_config):
    """A second insert waits and takes the next HD- number."""
    setup = db.connect(postgres_config)
    try:
        db.init_db(setup)
    finally:
        setup.close()

    ids = []
    errors = []
    barrier = threading.Barrier(2)

    def create_one():
        conn = db.connect(postgres_config)
        try:
            barrier.wait(timeout=5)
            db.lock_tickets(conn)
            ticket_id = _next_ticket_id(db.list_ticket_ids(conn))
            # Hold the lock so the other connection cannot read the same ids.
            time.sleep(0.3)
            created_at = "2026-09-01T10:00:00.000Z"
            db.insert_ticket_with_note(
                conn,
                {
                    "ticket_id": ticket_id,
                    "title": "Race ticket",
                    "description": "Created while another connection also inserts.",
                    "requester_name": "Ada",
                    "requester_email": "ada@college.edu",
                    "category": "Other",
                    "priority": "Low",
                    "status": "Open",
                    "created_at": created_at,
                    "updated_at": created_at,
                },
                {
                    "ticket_id": ticket_id,
                    "author": "System",
                    "body": "Ticket opened by requester.",
                    "created_at": created_at,
                },
            )
            ids.append(ticket_id)
        except Exception as exc:
            errors.append(exc)
        finally:
            conn.close()

    threads = [threading.Thread(target=create_one), threading.Thread(target=create_one)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=10)
    assert not any(thread.is_alive() for thread in threads)

    assert errors == []
    assert sorted(ids) == ["HD-1001", "HD-1002"]


def test_two_seeds_insert_sample_rows_once(postgres_config, monkeypatch):
    """A second boot waits, sees the sample rows, and does not insert them again."""
    setup = db.connect(postgres_config)
    try:
        db.init_db(setup)
    finally:
        setup.close()

    real_lock = db.lock_tickets
    state = {"paused": False}
    gate = threading.Lock()

    def lock_then_pause_first(conn):
        real_lock(conn)
        with gate:
            pause = not state["paused"]
            state["paused"] = True
        if pause:
            time.sleep(0.4)

    monkeypatch.setattr(db, "lock_tickets", lock_then_pause_first)
    sample = {
        "tickets": [
            {
                "ticket_id": "HD-1042",
                "title": "Cannot connect to campus Wi-Fi",
                "description": "Seed race check.",
                "requester_name": "Maya Chen",
                "requester_email": "maya.chen@college.edu",
                "category": "Network",
                "priority": "High",
                "status": "Open",
                "created_at": "2026-09-11T09:14:00.000Z",
                "updated_at": "2026-09-11T09:14:00.000Z",
            }
        ],
        "notes": [
            {
                "note_id": 1,
                "ticket_id": "HD-1042",
                "author": "System",
                "body": "Ticket opened by requester.",
                "created_at": "2026-09-11T09:14:00.000Z",
            }
        ],
    }
    errors = []
    barrier = threading.Barrier(2)

    def seed_one():
        conn = db.connect(postgres_config)
        try:
            barrier.wait(timeout=5)
            db.seed_if_empty(conn, sample)
        except Exception as exc:
            errors.append(exc)
        finally:
            conn.close()

    threads = [threading.Thread(target=seed_one), threading.Thread(target=seed_one)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=10)
    assert not any(thread.is_alive() for thread in threads)
    assert errors == []

    check = db.connect(postgres_config)
    try:
        tickets = db.list_tickets(check, None, None)
        assert [ticket["ticket_id"] for ticket in tickets] == ["HD-1042"]
        assert len(db.get_ticket(check, "HD-1042")["notes"]) == 1
    finally:
        check.close()


def test_reset_drops_existing_tickets(postgres_config):
    conn = db.connect(postgres_config)
    try:
        db.init_db(conn)
        db.seed_if_empty(
            conn,
            {
                "tickets": [
                    {
                        "ticket_id": "HD-1001",
                        "title": "Seed ticket",
                        "description": "Used to check reset.",
                        "requester_name": "Ada",
                        "requester_email": "ada@college.edu",
                        "category": "Other",
                        "priority": "Low",
                        "status": "Open",
                        "created_at": "2026-09-01T10:00:00.000Z",
                        "updated_at": "2026-09-01T10:00:00.000Z",
                    }
                ],
                "notes": [],
            },
        )
        db.reset_db(conn)
        assert db.list_tickets(conn, None, None) == []
    finally:
        conn.close()
