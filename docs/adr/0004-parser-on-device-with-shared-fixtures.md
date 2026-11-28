# ADR-0004: Parser on device, mirrored in the backend via shared fixtures

Status: accepted

**Decision.** The parser runs on the iPhone (SMS text never leaves the device). `parser-spec/fixtures/*.json`
holds `{ input: {text, sender?, date?}, expected: {...} | null }`; every fixture is marked `"synthetic": true` until
replaced by an anonymized real sample. Both `PulsoCore` (Swift) and the backend parser (Java) run the same fixtures in
CI and must produce identical JSON. One `BankProfile` per bank (sender patterns, keyword → type, amount/merchant/last4
regexes, weight per matched field → confidence). Non-transactions (OTP, ads, codes) return `null`.
**Consequences.** Two implementations to keep in sync; the shared fixtures make drift a failing test, not a bug.
