# atm-system

[![System test](https://github.com/jbprek/atm-system/actions/workflows/system-test.yml/badge.svg)](https://github.com/jbprek/atm-system/actions/workflows/system-test.yml)

A simulation of ATMs that share bank accounts, built to show safe concurrent withdrawals, idempotent REST calls and
recovery after failures. See the [design](docs/ATM_Banking_High_Level_Design.md).

This repository runs and tests the whole system. Each component has its own repository:

| Repository | What | Port |
|---|---|---|
| [`atm-bank-service`](https://github.com/jbprek/atm-bank-service) | accounts, cards, idempotent debits and credits | 8080 |
| [`atm-proxy-service`](https://github.com/jbprek/atm-proxy-service) | ATMs, card sessions, transactions and their settlement with the bank | 8081 |
| [`atm-web`](https://github.com/jbprek/atm-web) | the ATM's touch screen: React, served by nginx | 3000 |
| [`atm-simulator`](https://github.com/jbprek/atm-simulator) | acceptance test: plays the design's scenarios against the running system and checks the results | |

## Documentation

| Document | For |
|---|---|
| [High-level design](docs/ATM_Banking_High_Level_Design.md) | what the system does and why: consistency, idempotency, recovery |
| [Bank Service guide](https://github.com/jbprek/atm-bank-service/blob/main/docs/README.md) | its code, API, flows, database, configuration and tests |
| [ATM Service guide](https://github.com/jbprek/atm-proxy-service/blob/main/docs/README.md) | the same, plus settlement, recovery jobs and the stored event |
| [Web app guide](https://github.com/jbprek/atm-web/blob/main/docs/README.md) | screen flow, source layout, API use, serving and tests |

## Run

Needs Docker. The images come from GHCR: log in once with `docker login ghcr.io` (a token with `read:packages`).

```bash
docker compose up --wait                         # two databases, two services and the web app, tag main
docker compose --env-file versions.env up --wait # the versions known to work together
docker run --rm --network atm-services_default ghcr.io/jbprek/atm-simulator:main   # acceptance test
docker compose down                              # add -v to drop the data
```

To run your own changes, clone the other repositories next to this one, package the services (`./mvnw package
-DskipTests` in each) and add the dev file:

```bash
export COMPOSE_FILE=docker-compose.yml:compose.dev.yml   # every docker compose command here then uses both
docker compose up --build --wait
java -jar ../atm-simulator/target/atm-simulator.jar
```

Then open an ATM: <http://localhost:3000/atm/ATM-1>. The URL decides which one; <http://localhost:3000> lists them.

Swagger UI: <http://localhost:8080/swagger-ui.html> and <http://localhost:8081/swagger-ui.html>.

To run a service from the IDE, start its database with `docker compose up bank-db atm-db` and use the `dev` profile.

### Databases

Each service has its own PostgreSQL engine, and Flyway creates its tables.

| Service | Container | Port | Database, user and password (`dev`) |
|---|---|---|---|
| Bank | `bank-db` | 5432 | `bank` |
| ATM | `atm-db` | 5433 | `atm` |

### Demo data (`dev` profile only)

| Card | PIN | Account |
|---|---|---|
| `CARD-1001` | 1111 | 100 |
| `CARD-1002` | 2222 | 100 |
| `CARD-2001` | 3333 | 200 |

`ATM-1` and `ATM-2` are active, `ATM-3` is in maintenance. The administrator is `admin` / `dev-admin-password`.

## Web app

The [`atm-web`](https://github.com/jbprek/atm-web) repository has the commands to develop it and run its browser tests against this
system. The browser only talks to its own server, which forwards `/api/atms` to the ATM Service. Returning the card
after three wrong PINs is a rule of the screen; the services have no lockout.

## See the recovery

Sign in at an ATM, run `docker compose stop atm-bank-service`, and withdraw. After 30 seconds the screen says that the
withdrawal is still being processed. Run `docker compose start atm-bank-service` and choose "Check again": it completes
within the retry backoff, with one debit.

## Configuration

Outside the `dev` profile every setting below is required, and a service does not start without it. Each can also be a
file in `/run/secrets`, named after the property in `application.yml`.

| Service | Variables |
|---|---|
| Bank | `BANK_DB_URL`, `BANK_DB_USER`, `BANK_DB_PASSWORD`, `BANK_SERVICE_USER`, `BANK_SERVICE_PASSWORD` |
| ATM | `ATM_DB_URL`, `ATM_DB_USER`, `ATM_DB_PASSWORD`, `BANK_URL`, `BANK_SERVICE_USER`, `BANK_SERVICE_PASSWORD`, `ATM_SESSION_SIGNING_KEY` (at least 32 characters), `ATM_ADMIN_USER`, `ATM_ADMIN_PASSWORD` |

## Pipelines

| Where | What |
|---|---|
| Each component | tests on pull requests; on `main`, an image `ghcr.io/jbprek/<repo>:main`; on a tag `v1.2.0`, image `1.2.0`, a GitHub Release (and the simulator's Maven package). Workflows from [`atm-workflows`](https://github.com/jbprek/atm-workflows) |
| Here | `system-test.yml`: the system and the simulator after any image is published, every night and on demand. A release that passes is proposed for `versions.env` |
| Wikis | each repository's guide, published from its `docs/` on every push to `main` |
