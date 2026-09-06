# Running the service tests

The project requires unit and integration tests in each application repository. Each service has its own pytest suite and pinned test dependency in `requirements-dev.txt`. No AWS or GitLab setup is needed to run these tests locally.

## Local setup

Requirements: Python 3.12, Docker, and Docker Compose with `--wait` support. Start from the Code-Keeper root with its three application submodules checked out.

Create a separate virtual environment for each repository:

```bash
for service in api-gateway-app inventory-app billing-app; do
  python3 -m venv "$service/.venv"
  "$service/.venv/bin/python" -m pip install -r "$service/requirements-dev.txt" || break
done
```

Run unit tests without external services:

```bash
for service in api-gateway-app inventory-app billing-app; do
  (cd "$service" && .venv/bin/python -m pytest -q) || break
done
```

Start the integration dependencies:

```bash
docker compose --env-file /dev/null -f compose.test.yaml up -d --build --wait --wait-timeout 120
```

The Compose file starts PostgreSQL on localhost:15432, RabbitMQ's AMQP port on localhost:15673, and the real inventory application on localhost:18080. PostgreSQL and RabbitMQ use temporary storage. The inventory image is built from the current checkout. Startup waits for health checks.

Run both test groups with reports:

```bash
for service in api-gateway-app inventory-app billing-app; do
  (cd "$service" && .venv/bin/python -m pytest -q -m "unit or integration" --junitxml=junit.xml) || break
done
```

Use `-m integration` to run only integration tests. Plain `pytest` runs only unit tests. Do not collect all three repositories in one pytest process: their application packages are all named `app`.

Clean up:

```bash
docker compose --env-file /dev/null -f compose.test.yaml down -v
```

## Scope

| Service | Unit tests | Integration tests |
| --- | --- | --- |
| Inventory | Validation, missing movies, responses, database errors | PostgreSQL CRUD, filtering, collection deletion |
| Gateway | Forwarding, upstream errors, billing validation, publish/connection errors | Real inventory HTTP requests and RabbitMQ publishing |
| Billing | Persistence/acknowledgment order, invalid messages, rollback/requeue | Real consumer rejects invalid input and saves the next valid order in PostgreSQL |

The billing integration test starts the real consumer in a subprocess, wraps its callback only to stop after two deliveries, and enforces a timeout. Message handling, database operations, and RabbitMQ acknowledgments are real.

Each database test gets a unique schema and each messaging test gets a unique queue, both removed afterward. Tests disable dotenv loading and use explicit test settings; the Compose command also bypasses the root `.env`.

## GitLab preparation

The suites can run independently in their service repositories. Their READMEs list `TEST_DATABASE_URL`, `TEST_INVENTORY_URL`, and `TEST_RABBITMQ_*` settings as applicable. A future CI job can supply PostgreSQL/RabbitMQ services and a disposable inventory instance, wait for them to be ready, then run the same commands. Configure JUnit artifacts to retain `junit.xml` even on test failure.

## Small application changes

- App factories accept test configuration. Inventory and billing support `AUTO_CREATE_TABLES=False` for isolated unit tests. Normal startup still creates tables as before.
- Gateway inventory requests have a five-second timeout so an unavailable upstream cannot wait indefinitely.
- Gateway billing requests validate that all three required fields can be converted to integers, matching the existing consumer contract. Invalid orders return HTTP 400 before connecting to RabbitMQ.
- Gateway closes open RabbitMQ connections after publishing errors as well as successful publishes.
- Billing rejects malformed values that raise `TypeError` or `OverflowError`, instead of letting those messages terminate its consumer callback.
