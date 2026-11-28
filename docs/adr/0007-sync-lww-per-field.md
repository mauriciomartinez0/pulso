# ADR-0007: Sync with per-field last-write-wins

Status: accepted

**Decision.** Each syncable record carries `updatedAt` per field (stored as a JSON map) plus `deletedAt` tombstones.
`/v1/sync` push sends changes since the last server cursor; pull returns changes since the client cursor. Conflicts
resolve per field by the latest timestamp (server clock assigned on receipt, client timestamps only order local edits).
**Consequences.** Simple and predictable; concurrent edits to the *same* field keep the newest one. Documented for users
in Ajustes → Sincronización.
