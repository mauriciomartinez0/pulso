# ADR-0008: Authentication with an email one-time code (free Apple account)

Status: accepted

**Context.** Sign in with Apple requires the paid Apple Developer Program; the user has a free account.
Passkeys also need Associated Domains (paid). Auth is only needed for sync/backup; the app works without an account.
**Decision.** Email + 6-digit one-time code (10 min TTL, 5 attempts, rate limited) → JWT access (15 min) + rotating
refresh token (30 days, stored hashed, reuse detection). Tokens in the Keychain. Locally, emails go to Mailpit in
Docker Compose; in production, any SMTP provider via environment variables.
The auth module is behind an interface so Sign in with Apple can be added later without touching sync.
