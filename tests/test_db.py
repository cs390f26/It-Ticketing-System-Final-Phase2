import pytest

import db
from db import UnavailableError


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
