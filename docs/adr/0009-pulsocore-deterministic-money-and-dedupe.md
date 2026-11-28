# ADR-0009: Deterministic money formatting in PulsoCore; dedupe by direct comparison

Status: accepted (refines ADR-0006)

**Context.** ADR-0006 says to display money with `FormatStyle.Currency(code: "COP")` in `es_CO` and to dedupe with
`sha256(amount | last4 | normalizedMerchant | timeBucket)`. PulsoCore must build and test on Linux, where Foundation's
locale data differs from iOS (grouping and spacing characters vary), and CryptoKit does not exist. Phase 1 needs
exact, testable strings for the list, widgets and keypad.

**Decision.**
1. `MoneyFormatter` in PulsoCore formats es-CO by hand (no locale data): "$45.900", "$45.900,50", "-$12.000",
   compact "$950 mil" / "$1,2 M". The app uses it everywhere money is shown, so iOS output equals the tested output.
2. Keypad parsing (`MoneyFormatter.parseKeypadInput`) accepts **es-CO notation only** ("." groups of three, "," with
   up to two decimals). Parsing amounts out of bank messages ("COP 45900", "45,900.00", separator inference) is a
   separate Phase 2 parser concern and is not done here.
3. Dedupe is a pure comparison, `Dedupe.isLikelyDuplicate(_:of:)`: same amount and kind, dates within ±10 min,
   last4 and normalized merchant not contradicting (a missing value never contradicts; a whole-word merchant prefix
   matches). The store fetches candidates by amount within `Dedupe.searchRange(around:)` and calls it. No hash is
   stored: a hash with fixed buckets cannot express "missing last4 is compatible", and a date-range query on an
   indexed amount is cheap on-device. If the backend ever needs a stored key, it can be added then.

**Consequences.** Output is identical on every platform and fully unit-tested. We give up automatic localization of
money (acceptable: es-CO only in v1). PulsoCore only answers "likely duplicate"; the policy (drop vs. `needsReview`)
lives in the capture flow.
