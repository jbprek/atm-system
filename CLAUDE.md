# atm-system

ATM banking simulation: ATMs that share bank accounts, built to show safe concurrent withdrawals, idempotent REST calls
and recovery after failures. This repository holds what concerns the whole system: the design
(`docs/ATM_Banking_High_Level_Design.md`), the Compose file that runs it, and the system test. Each component lives in
its own repository, with its own `CLAUDE.md`, guide and pipeline:

| Repository | What | Port |
|---|---|---|
| [`atm-bank-service`](https://github.com/jbprek/atm-bank-service) | the Bank Service: accounts, cards, idempotent debits and credits | 8080 |
| [`atm-proxy-service`](https://github.com/jbprek/atm-proxy-service) | the ATM Service: ATMs, card sessions, transactions settled with the bank | 8081 |
| [`atm-web`](https://github.com/jbprek/atm-web) | the ATM's touch screen: React, served by nginx | 3000 |
| [`atm-simulator`](https://github.com/jbprek/atm-simulator) | acceptance test: plays the design's scenarios against the running system | |
| [`atm-workflows`](https://github.com/jbprek/atm-workflows) | the reusable GitHub Actions workflows they all call | |

Clone them side by side (`../atm-bank-service` …): `compose.dev.yml` and the web app's browser tests rely on it.

## Rules for the whole system

- The ATM Service calls the Bank Service over idempotent REST, driven by a persisted Spring Modulith event. No Kafka, no
  shared code or contracts: each service keeps its own DTOs, so their API changes additively, and the system test checks
  that published versions work together.
- One PostgreSQL engine per service (`bank-db` :5432, `atm-db` :5433). No service connects to the other's database.
- Money is `long` euro cents.
- A violated domain rule answers 409. A wrong card or PIN is 422 from the Bank and 401 from the ATM Service.
- A timeout is never a rejection: the ATM transaction stays PENDING until the Bank's outcome is known.
- No database transaction is open during a REST call. PINs never reach logs, events or the ATM database.

## Here

- `docker-compose.yml` runs the published images (`ghcr.io/jbprek/<repo>`), at the tags in `*_TAG` variables (default
  `main`); `versions.env` pins a set known to work together, and `compose.dev.yml` builds from sibling checkouts.
- `.github/workflows/system-test.yml` runs the system and the simulator's image after any module publishes an image
  (`repository_dispatch`), every night and on demand. A passing release updates `versions.env` by pull request.
- Update the design and `README.md` in the same change as the behaviour they describe. CI publishes them to the wiki.
