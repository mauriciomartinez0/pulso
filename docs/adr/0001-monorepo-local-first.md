# ADR-0001: Monorepo, local-first

Status: accepted

**Context.** The app must work 100% without a backend; the backend adds sync, backup and email ingestion.
**Decision.** One monorepo (`ios/`, `backend/`, `parser-spec/`, `docs/`). The iPhone is the source of truth for its
own data; the server is a replica used for sync between devices.
**Consequences.** Every feature ships offline first; the API is never on the critical path of capturing a transaction.
