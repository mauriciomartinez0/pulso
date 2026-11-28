# ADR-0010: Capture Nequi movements in-app from Gmail, with PDF statement import as backup

Status: accepted (2026-11-28). Changes the plan: email ingestion moves from the backend (Phase 4, optional) into the app (Phase 2).

## Context
- The user does not want Shortcuts automations; capture must be "inside the app".
- iOS lets no app read SMS or other apps' notifications. Nequi Conecta APIs are for merchants and give no access to a personal account. The Nequi card is not available in Apple Wallet in Colombia.
- Nequi already emails many movements:
  Bre-B sent / received (`notificaciones@nequi.com.co`), bill payments EPM / Claro / Tigo and "¡Pago exitoso!" PSE payments (`somos@nequi.com.co`), monthly statements on request (`somos@notificaciones.nequi.com.co`, password-protected PDF).
  Card purchases and Nequi-to-Nequi transfers were not seen by email.
- Apple account is free (no push, no paid capabilities); there is no always-on server yet.

## Decision
1. **Gmail connection in the app.** OAuth 2.0 for installed apps with PKCE through `ASWebAuthenticationSession`; scope `https://www.googleapis.com/auth/gmail.readonly` only. Google "iOS" OAuth client created by the user in their own Google Cloud project (no client secret on device). Redirect: the reversed client ID scheme.
2. **Narrow reads.** The scope technically covers the whole mailbox; the app limits itself to: `users.messages.list` with `q=from:nequi.com.co smaller:500K after:<last sync>`; `users.messages.get` of those IDs with **`format=metadata`** (From, To, Subject, Authentication-Results); `format=full` **only** when the headers pass the sender check and the subject is a movement; and `users.getProfile` once, when connecting, for the account's address. Responses over 2 MB are rejected while they arrive. The sender check needs a `nequi.com.co` (or subdomain) address **and**, in the topmost `Authentication-Results` written by `mx.google.com`, `dmarc=pass` for that domain plus an aligned `dkim=pass`. It is repeated on the full message before parsing.
   An email not addressed to the connected account can be a genuine one re-sent by somebody else, so it is never confirmed automatically: it goes to "Por revisar".
3. **Parsing on device** in PulsoCore (`NequiEmailParser`), tested on Linux against `parser-spec/fixtures/nequi-email/*.json` (synthetic, structure copied from real emails, all values invented). The parser keeps only amount, direction, counterparty/merchant, time and method; it never keeps contract numbers, references, CUS, phone numbers, addresses or codes.
4. **Sync timing.** On app launch/foreground, manual pull-to-refresh, and opportunistic `BGAppRefreshTask`. Not real time (that needs Gmail push → Pub/Sub → server → APNs, i.e. a server and a paid Apple account).
5. **Tokens** (refresh + access) only in the Keychain, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, never logged, removed on "Desconectar Gmail" and on "Borrar todos los datos" (also revoke at `https://oauth2.googleapis.com/revoke`; if Google does not confirm, the app says where to remove the access). "Borrar todos los datos" erases the store first and reports a Keychain failure separately. Tokens left by a previous installation are deleted at launch.
6. **Dedupe** with `Dedupe.isLikelyDuplicate` plus the Gmail message ID stored as `externalID` (never imported twice, also if the user deletes the movement). A likely duplicate of a movement without an email is linked to it; one that already has an email is added as "Por revisar".
   The stored sync state holds the account address, the parser version, the newest received date (it never moves backwards), a resume point while a backlog of more than 500 messages is drained oldest first, and the IDs of emails that could not be read or downloaded. Another account starts over; a newer parser version reads the last 60 days again.
7. **Backup: PDF statement import** via a document picker / Share sheet; the user types the PDF password (their ID number) each time, never stored; PDFKit text extraction on device; rows matched against existing movements (dedupe) and only new ones offered for confirmation.

## Consequences
- The Google project stays in "Testing" (only the user as test user): Google expires refresh tokens after 7 days, so the user signs in again weekly (same rhythm as xtool re-signing). Publishing would require Google's restricted-scope verification.
- Card purchases may be missing from email; the monthly PDF covers them.
- New sensitive surface: OAuth tokens and email content in memory. Security review must cover token storage, the sender/DKIM check, and that no email body is persisted.

## Amendment (2026-11-28): notifications
Not every Nequi movement is emailed. iOS 27 Shortcuts can run an automation when an app posts a notification and
passes its text; no public API lets an app read other apps' notifications directly. `LogNequiNotificationIntent`
therefore receives that text. Recognized formats become movements, other texts that mention money only count in
"Por revisar", and the text is never stored. An email for the same movement is linked to it and adds the name.
