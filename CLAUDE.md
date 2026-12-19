# AtmServices

@~/.claude/shared/spring-microservices.md

ATM banking simulation: `bank-service` (:8080), `atm-service` (:8081) and the `atm-simulator` CLI. The design is in
`docs/ATM_Banking_High_Level_Design.md`.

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
- One PostgreSQL database, `banking`, with a role and a schema per service (`bank`, `atm`). The schema is set on the
  connection, so SQL and entities never name one. No service reads the other's schema.
- Money is `long` euro cents.
- A violated domain rule answers 409. A wrong card or PIN is 422 from the Bank (so it is not confused with a bad
  service credential) and 401 from the ATM Service.
- A timeout is never a rejection: the ATM transaction stays PENDING until the Bank's outcome is known.
- No database transaction is open during a REST call.
- PINs never reach logs, events or the ATM database.

## Build

`mvn verify` at the root builds everything; each module also builds alone. Tests need Docker (Testcontainers).
The root pom is an aggregator only: put versions and plugins in the module poms.
