# AtmServices

@~/.claude/shared/spring-microservices.md

ATM banking simulation: `atm-bank-service` (:8080), `atm-proxy-service` (:8081), `atm-web` (:3000, the ATM's touch screen) and
`atm-simulator`, the acceptance test against the running system. The design is in
`docs/ATM_Banking_High_Level_Design.md`. Each component has a developer guide in `docs/` (`atm-bank-service.md`,
`atm-proxy-service.md`, `atm-web.md`): update it in the same change as the code it describes.

## Where this project differs from the shared rules

| Shared rule | This project | Why |
|---|---|---|
| Events over Kafka + Avro, no synchronous calls between services | The ATM Service calls the Bank over idempotent REST, driven by a persisted Spring Modulith event | The design excludes Kafka; the event registry gives the durability |
| Invariants only in aggregate methods | Debit and credit are atomic conditional SQL updates, backed by `CHECK (balance >= 0)` | Safe concurrent withdrawals without lock retries (design §4) |
| One transaction changes one aggregate | The balance and its `account_operation` record commit together | The record is the idempotency proof of the balance change |
| External OAuth2 issuer | The ATM Service signs its own short-lived session JWT; service and admin calls use HTTP Basic | No identity provider in the simulation |

There are no contracts, Avro, inbox or Kafka modules. Each service keeps its own DTOs for the REST calls.

## Conventions

- Base packages: `com.foo.banking.bank` and `com.foo.banking.atm`.
- One PostgreSQL engine per service (`bank-db` :5432, `atm-db` :5433). No service connects to the other's database.
- Money is `long` euro cents.
- jMolecules marks every domain type, repository port, event and bounded context; `ArchitectureTests` checks it.
- A violated domain rule answers 409. A wrong card or PIN is 422 from the Bank (so it is not confused with a bad
  service credential) and 401 from the ATM Service.
- A timeout is never a rejection: the ATM transaction stays PENDING until the Bank's outcome is known.
- No database transaction is open during a REST call.
- PINs never reach logs, events or the ATM database.

## Web app (`atm-web`)

- React with plain JavaScript and Vite. No router, state library or UI kit.
- `src/atmMachine.js` is the screen flow (a pure reducer), `src/api.js` the only code that calls the ATM Service.
- One UUID per customer request, reused for every retry. An unknown result is never shown as failed, and never offers a
  new transaction.
- The card number is the only text field; everything else is touch buttons.
- Token and PIN stay in memory.
- Not a Maven module: `npm test`, and `npm run test:e2e` against Compose.

## Build

Each module is moving to its own repository, so each is self-contained: its own Maven wrapper (`./mvnw` in the module
folder), `lombok.config` and parent. Nothing outside a module's folder may be needed to build it. Tests need Docker
(Testcontainers).

- The version is `${revision}` (default `0.0.0-SNAPSHOT`); CI sets it from the tag with `-Drevision=1.2.0`. Jars are
  named `target/<module>.jar`, whatever the version.
- `mvn verify` at the root builds everything locally. The root pom is an aggregator only: put versions and plugins in
  the module poms.
