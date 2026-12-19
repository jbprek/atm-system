# AtmServices

A simulation of ATMs that share bank accounts, built to show safe concurrent withdrawals, idempotent REST calls and
recovery after failures. See the [design](docs/ATM_Banking_High_Level_Design.md).

| Module | What | Port |
|---|---|---|
| `bank-service` | accounts, cards, idempotent debits and credits | 8080 |
| `atm-service` | ATMs, card sessions, transactions and their settlement with the bank | 8081 |
| `atm-web` | the ATM's touch screen: React, served by nginx | 3000 |
| `atm-simulator` | acceptance test: plays the design's scenarios against the running system and checks the results | |

## Run

Needs Java 25, Maven and Docker.

```bash
mvn package                                   # builds and tests everything
docker compose up --build --wait              # PostgreSQL, the two services and the web app
java -jar atm-simulator/target/atm-simulator-1.0-SNAPSHOT.jar   # acceptance test
docker compose down                           # add -v to drop the data
```

Then open an ATM: <http://localhost:3000/atm/ATM-1>. The URL decides which one; <http://localhost:3000> lists them.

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

## Web app

```bash
cd atm-web
npm install
npm run dev          # port 3000, needs the ATM Service on 8081; stop the atm-web container first
npm test             # unit tests
npm run test:e2e     # in Chrome, against the running system; stops the bank for one test
```

The browser only talks to its own server, which forwards `/api/atms` to the ATM Service. Returning the card after three
wrong PINs is a rule of the screen; the services have no lockout.

## See the recovery

Sign in at an ATM, run `docker compose stop bank-service`, and withdraw. After 30 seconds the screen says that the
withdrawal is still being processed. Run `docker compose start bank-service` and choose "Check again": it completes
within the retry backoff, with one debit.

## Configuration

The role of each service needs a schema it owns, named `bank` or `atm`. Outside the `dev` profile every setting below is required, and a service does not start without it. Each can also be
a file in `/run/secrets`, named after the property in `application.yml`.

| Service | Variables |
|---|---|
| Bank | `BANK_DB_URL`, `BANK_DB_USER`, `BANK_DB_PASSWORD`, `BANK_SERVICE_USER`, `BANK_SERVICE_PASSWORD` |
| ATM | `ATM_DB_URL`, `ATM_DB_USER`, `ATM_DB_PASSWORD`, `BANK_URL`, `BANK_SERVICE_USER`, `BANK_SERVICE_PASSWORD`, `ATM_SESSION_SIGNING_KEY` (at least 32 characters), `ATM_ADMIN_USER`, `ATM_ADMIN_PASSWORD` |
