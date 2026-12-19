# ATM Banking Simulation

High-level design and executive summary — Version 1.0, 19 December 2026

## 1. Executive summary

Build two independently deployable Spring Boot services, each with its own schema and database role in a shared PostgreSQL engine. The Bank Service owns account balances and financial operations; the ATM Service owns ATM registration and the transaction workflow. Multiple simulated ATM clients can concurrently use different cards linked to the same account.

Demonstrate local ACID consistency, safe concurrent withdrawals, HTTP idempotency and recovery of a database write followed by a secondary REST call. Spring Modulith’s persistent event publication registry in the ATM Service replaces a custom outbox dispatcher. The Bank Service independently deduplicates all financial operations.

### System context

```mermaid
flowchart TD
    GUI1[ATM screen /atm/ATM-1] --> WEB
    GUI2[ATM screen /atm/ATM-2] --> WEB
    WEB["ATM web app :3000<br/>React, nginx"] -->|"/api/atms"| ATM
    SIM["ATM simulator<br/>acceptance test"] --> ATM
    ATM["ATM Service :8081<br/>Spring Boot + Spring Modulith"]
    subgraph PG["PostgreSQL :5432, database banking"]
        ADB[("Schema atm<br/>atm, atm_transaction, event_publication")]
        BDB[("Schema bank<br/>account, card, account_operation")]
    end
    ATM --> ADB
    ATM -->|"REST / Idempotency-Key"| BANK["Bank Service :8080<br/>Spring Boot"]
    BANK --> BDB
```

| **Component**         | **Responsibility**                                                                                                                  |
|-----------------------|-------------------------------------------------------------------------------------------------------------------------------------|
| ATM web app :3000     | Touch-screen GUI of an ATM, chosen by the URL. Card, PIN, withdrawal, deposit and balance. Generates a UUID once per request.       |
| ATM simulators        | Authenticate a card, enquire about balance, request a withdrawal or deposit, and poll its result. Generate a UUID once per request. |
| ATM Service :8081     | REST API; ATM status and transaction lifecycle; durable event publication; asynchronous bank integration and recovery.              |
| Schema `atm`          | atm, atm_transaction, event_publication. Only the ATM Service's database role can access it.                                        |
| Bank Service :8080    | Card authentication; account balances; atomic debit/credit; idempotent operation results.                                           |
| Schema `bank`         | account, card, account_operation. Only the Bank Service's database role can access it.                                              |

Request path: ATM web app or simulator → ATM Service → Bank Service via REST. Each service reads and writes only its own schema; there are no cross-schema joins or shared JPA entities.

### Scope and assumptions

Single simulated bank, one currency (EUR), funds stored as integer cents, no overdraft. A successful bank debit represents a simulated cash withdrawal; a successful credit represents a deposit. No cash cassettes, physical dispensing, interbank settlement, Kafka, distributed two-phase commit or compensation are required.

## 2. Domain model and ownership

| **Bank Service entity** | **Fields and constraints**                                                                                                                            |
|-------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------|
| Account                 | accountId (PK), balance (long, ≥ 0), version (optimistic locking).                                                                                    |
| Card                    | cardId (PK), accountId (FK), pinHash. Multiple cards may reference one account.                                                                       |
| AccountOperation        | operationId (UUID PK), accountId (FK), type, amount (\> 0), status, balanceAfter, rejectionReason (optional). Stores the financial result for replay. |

AccountOperation is an idempotency record, created and finalized atomically with the balance mutation. The bank does not own the ATM transaction state.

| **ATM Service entity** | **Fields and constraints**                                                                                                                                                           |
|------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Atm                    | atmId (PK), description, status: ACTIVE, MAINTENANCE, OUT_OF_SERVICE.                                                                                                                |
| AtmTransaction         | transactionId (UUID PK), atmId (FK), cardId and accountId (external references), type: WITHDRAWAL or DEPOSIT, amount (\> 0), status, createdAt, updatedAt, result/reason (optional). |
| EventPublication       | Spring Modulith-managed infrastructure record containing serialized event, listener target, publication and completion metadata. Use the framework schema for the selected version.  |

### State and invariants

- Only ACTIVE ATMs accept new financial requests. Existing accepted requests are still recovered if the ATM later becomes unavailable.

- ATM transaction states: PENDING → COMPLETED or REJECTED. A timeout is not a rejection; an unresolved request remains PENDING.

- The bank enforces a nonnegative balance and positive monetary amounts. Credits and debits use integer cents, with overflow protection.

- The same UUID identifies the ATM transaction and corresponding bank operation. Reusing an ID with different account, amount, type or ATM/card identity (at the ATM boundary) produces a conflict.

- PIN validation belongs to the bank. The ATM derives account identity from the authenticated session; PINs are not stored in events or transaction logs. Production PIN handling is outside the simulation.

## 3. Interfaces and deployment

| **ATM REST API**                               | **Purpose**                                                                                               |
|------------------------------------------------|-----------------------------------------------------------------------------------------------------------|
| `GET /atms` | List simulated ATM devices.                                                                               |
| `GET /atms/{atmId}` | View description and operational status.                                                                  |
| `PATCH /atms/{atmId}/status` | Administrative status change.                                                                             |
| `POST /atms/{atmId}/authenticate` | Authenticate card and PIN with the bank; create a session.                                                |
| `GET /atms/{atmId}/balance` | Read balance for the authenticated account.                                                               |
| `PUT /atms/{atmId}/transactions/{transactionId}` | Accept a withdrawal or deposit (type, amount in cents); return 202 and status location for a new request. |
| `GET /atms/{atmId}/transactions/{transactionId}` | Read current status and final result, restricted to the authorized caller.                                |

The client generates the UUID once and uses the same ID on retries. Repeated matching submissions return the existing transaction; changed payloads return HTTP 409.

| **Bank REST API**                 | **Purpose**                                                   |
|-----------------------------------|---------------------------------------------------------------|
| `POST /cards/authenticate` | Validate card and PIN; return authenticated account identity. |
| `GET /accounts/{accountId}/balance` | Return authoritative account balance.                         |
| `POST /accounts/{accountId}/debit` | Debit amount (cents); Idempotency-Key required.               |
| `POST /accounts/{accountId}/credit` | Credit amount (cents); Idempotency-Key required.              |
| `GET /operations/{operationId}` | Read a recorded operation result for reconciliation.          |

Bank operations return structured SUCCESS or REJECTED results (including insufficient funds); unexpected transport/server failures remain technical failures. The bank rejects mismatched duplicate IDs with 409. Later balance enquiries reflect current balance, not a replayed historical result.

### Deployment

Root project: bank-service/, atm-service/, atm-web/, atm-simulator/, docker-compose.yml. Use independent Maven builds and migrations; one PostgreSQL engine with a schema and a role per service. Use Spring MVC, Spring Data JPA, Flyway, RestClient and a compatible Spring Boot / Spring Modulith 2.x BOM. Add explicit service authentication and HTTP timeouts.

## 4. Transaction boundaries and event workflow

Example: two cards linked to account 100 share a €100 balance. An ATM requests an €80 withdrawal with a new UUID. The workflow below keeps each database transaction local and never holds an application database transaction open across the bank REST call.

| **Stage**                  | **Atomic work and outcome**                                                                                                                                                                                                              |
|----------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 1\. ATM primary write      | Validate session and ATM status. Claim transaction UUID with a unique insert. Insert PENDING transaction and publish AtmTransactionRequested (UUID, accountId, type, amount). Modulith records the event in the same commit. Return 202. |
| 2\. REST dispatch          | After commit, an asynchronous transactional event listener calls bank debit/credit using the UUID in Idempotency-Key. No application DB transaction spans the HTTP call.                                                                 |
| 3\. Bank local transaction | Claim the operation UUID using a unique insert; check duplicate request parameters. Atomically update balance; record SUCCESS/REJECTED and resulting balance; commit. Return persisted result.                                           |
| 4\. ATM result transaction | In a separate short transaction, record COMPLETED/REJECTED if still PENDING. After commit, the listener returns successfully and publication completion is recorded.                                                                     |

```mermaid
sequenceDiagram
    participant A as ATM Simulator
    participant S as ATM Service
    participant D as ATM DB
    participant L as Modulith Listener
    participant B as Bank Service
    participant P as Bank DB
    A->>S: PUT transaction UUID
    S->>D: Insert PENDING and event publication atomically
    D-->>S: Commit
    S-->>A: 202 Accepted
    L->>B: POST debit or credit with Idempotency-Key
    B->>P: Claim UUID, update balance, record result
    P-->>B: Commit
    B-->>L: Persisted outcome
    L->>D: Update ATM result and commit
    L->>D: Complete event publication
    A->>S: GET transaction UUID
    S-->>A: Final result or PENDING
```

### Concurrency in the Bank Service

Baseline: an atomic conditional SQL debit, executed only for a valid new operation:

```sql
UPDATE account
SET balance = balance - :amount,
    version = version + 1
WHERE account_id = :accountId
  AND balance >= :amount;
```

With concurrent €80 withdrawals and a €100 balance, one succeeds and one is rejected; final balance is €20. Alternatives for teaching: pessimistic row locking (SELECT FOR UPDATE) or JPA @Version with the entire failed transaction retried in a fresh transaction. Compare alternatives rather than combining them unnecessarily.

### Modulith listener choice

Use `@Async` with `@TransactionalEventListener(AFTER_COMMIT)` and a separate proxied transactional result service. This avoids opening a listener DB transaction during REST. Configure the registry to track the listener and use a completion strategy supported by the selected version. [Spring Modulith event reference](https://docs.spring.io/spring-modulith/reference/events.html)

## 5. Idempotency, recovery and acceptance

The event registry provides durable publication tracking, not exactly-once remote execution. Both services must deduplicate: the ATM claims transactionId before publishing; the Bank claims operationId before mutating balance. A duplicate bank request returns the originally stored outcome.

| **Failure or test scenario**           | **Expected behavior**                                                    |
|----------------------------------------|--------------------------------------------------------------------------|
| Two ATMs withdraw €80 from €100        | Exactly one debit succeeds; remaining balance €20.                       |
| Concurrent duplicates with same UUID   | One ATM transaction/event and one bank operation.                        |
| Same UUID with changed amount/type     | 409 conflict; no additional financial mutation.                          |
| ATM crashes before primary commit      | Neither transaction nor event is committed; client retry can submit it.  |
| ATM crashes after primary commit       | Durable pending publication is recovered; one bank effect.               |
| Bank unavailable or response times out | ATM remains PENDING; failed publication is resubmitted.                  |
| Bank commits; response lost            | Retry uses original UUID; bank returns original result; no second debit. |
| ATM crashes after result commit        | Replayed listener sees final state and safely completes publication.     |
| Insufficient funds                     | Bank records rejection; ATM REJECTED; publication completes.             |
| Inactive ATM / incorrect PIN           | Reject new request; no bank financial operation.                         |

### Recovery and operational requirements

Enable staleness monitoring and scheduled failed-publication resubmission (Modulith 2.0+). Use bounded backoff, timeouts, a limited number of in-flight calls and alerts for old PENDING transactions or non-retryable errors. Coordinate recovery in multi-instance deployment. Reconcile unresolved IDs using bank operation lookup; never assume a timeout means failure. Purge completed publication records according to retention policy.

### Validation and next steps

Implement the two services and a simple simulator; use Testcontainers PostgreSQL and failure injection for the acceptance cases above. Verify version-specific listener and recovery behavior in integration tests. This is a high-level proposal, not a tested implementation or a production ATM design.
