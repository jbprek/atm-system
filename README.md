# AtmServices

A simulation of ATMs that share bank accounts, built to show safe concurrent withdrawals, idempotent REST calls and
recovery after failures. See the [design](docs/ATM_Banking_High_Level_Design.md).

| Module | What | Port |
|---|---|---|
| `bank-service` | accounts, cards, idempotent debits and credits | 8080 |
| `atm-service` | ATMs, card sessions, transactions and their settlement with the bank | 8081 |
| `atm-simulator` | command-line client that plays and checks the scenarios | |

## Run

Needs Java 25, Maven and Docker.

```bash
mvn package                                   # builds and tests everything
docker compose up --build --wait              # PostgreSQL and the two services
java -jar atm-simulator/target/atm-simulator-1.0-SNAPSHOT.jar
docker compose down                           # add -v to drop the data
```

Swagger UI: <http://localhost:8080/swagger-ui.html> and <http://localhost:8081/swagger-ui.html>.

To run a service from the IDE, start the database with `docker compose up postgres` and use the `dev` profile.

### Database

One PostgreSQL with one database, `banking`, on port 5432. Each service has its own role and schema, `bank` and `atm`, and
cannot read the other's. `docker/postgres/init.sql` creates them when the volume is empty; Flyway creates the tables.

### Demo data (`dev` profile only)

| Card | PIN | Account |
|---|---|---|
| `CARD-1001` | 1111 | 100 |
| `CARD-1002` | 2222 | 100 |
| `CARD-2001` | 3333 | 200 |

`ATM-1` and `ATM-2` are active, `ATM-3` is in maintenance. The administrator is `admin` / `dev-admin-password`.

## See the recovery

```bash
docker compose stop bank-service              # needs a session opened before this
# submit a withdrawal: 202, and it stays PENDING
docker compose start bank-service             # it completes within the retry backoff, with one debit
```

## Configuration

The role of each service needs a schema it owns, named `bank` or `atm`. Outside the `dev` profile every setting below is required, and a service does not start without it. Each can also be
a file in `/run/secrets`, named after the property in `application.yml`.

| Service | Variables |
|---|---|
| Bank | `BANK_DB_URL`, `BANK_DB_USER`, `BANK_DB_PASSWORD`, `BANK_SERVICE_USER`, `BANK_SERVICE_PASSWORD` |
| ATM | `ATM_DB_URL`, `ATM_DB_USER`, `ATM_DB_PASSWORD`, `BANK_URL`, `BANK_SERVICE_USER`, `BANK_SERVICE_PASSWORD`, `ATM_SESSION_SIGNING_KEY` (at least 32 characters), `ATM_ADMIN_USER`, `ATM_ADMIN_PASSWORD` |
