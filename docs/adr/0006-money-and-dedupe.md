# ADR-0006: Money as integer minor units; dedupe by hash with a time window

Status: accepted

**Decision.** `Money { minorUnits: Int64, currency: "COP" }`, never Float/Double. Parsing accepts "$45.900",
"$45.900,00", "COP 45900", "45,900.00" (decimal separator inferred from the last separator followed by exactly two
digits). Display with `FormatStyle.Currency(code: "COP")` in `es_CO`.
Dedupe: `dedupeHash = sha256(amount | last4 | normalizedMerchant | timeBucket)` and a check against neighbouring
buckets so a ±10 min window catches the same purchase arriving by SMS, Wallet and email.
