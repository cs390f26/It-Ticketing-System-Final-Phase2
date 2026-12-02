# Campus IT Help Desk

Author: Ryan Demarest, Andrew Kelleman
Course: CSCI 390 Cloud Computing
Institution: Moravian University

## CI/CD Status

| Workflow | Status |
|----------|--------|
| Tests | [![Tests](https://github.com/cs390f26/it-ticket-system-monolith/actions/workflows/run_tests.yml/badge.svg)](https://github.com/cs390f26/it-ticket-system-monolith/actions/workflows/run_tests.yml) |

## Project Overview

This is the monolithic implementation of the IT ticket system. See the [specs repository](https://github.com/cs390f26/it-ticket-system-specs) for the use cases, API, database schema, sample data, and UI mockups.

The application is one Flask codebase. In production gunicorn runs on EC2 instances behind a load balancer, and PostgreSQL runs on one private RDS instance. The app loads the database password from Secrets Manager. Locally it connects to PostgreSQL at `127.0.0.1`.

Users can:

- Submit a ticket describing an IT problem
- View the ticket queue, filtered by status and priority
- Open a ticket to update its status
- Add internal notes for the IT team

## Documentation

| Doc | Contents |
|-----|----------|
| [Development setup](docs/development.md) | Virtual environment, install, run the app, run the tests |
| [Deploy](docs/deploy.md) | `deploy/create-stack.sh`, `deploy/check-api.sh`, and `deploy/delete-stack.sh` |
| [Deploy the pages](docs/deploy-s3.md) | `deploy/publish-pages.sh` uploads `ui/` to an S3 website bucket |
| [Design](docs/design.md) | Layers, data representations, and how data flows for each page |
| [Flask API plan](docs/flask-api-plan.md) | Finished build plan. Current behavior is in Design |

## Quick start

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
pip install -e .
python -m tickets.app
```

PostgreSQL 15 has to be running first, with the `POSTGRES_*` settings in [Development setup](docs/development.md). In a second terminal, run `python -m http.server 8080 --directory ui` and open [http://127.0.0.1:8080/](http://127.0.0.1:8080/). Port 5001 is the API.
