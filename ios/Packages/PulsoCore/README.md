# PulsoCore

Pure Swift domain core for Pulso. Depends only on the Swift standard library and Foundation (no UI frameworks, no
SwiftData), so it builds and tests on Linux:

```sh
swift test --package-path ios/Packages/PulsoCore
```

Swift 6 language mode; every public type is a `Sendable` value type. Nothing here logs.

## API

| Type | Purpose |
|---|---|
| `Currency` | ISO 4217 code (only `.cop`), minor-unit digits. |
| `Money` | `Int64` minor units + currency. Throwing `adding`/`subtracting`/`multiplied(by:)`/`negated()` (`MoneyError`), `Comparable`, `Sequence<Money>.sum()`. |
| `MoneyFormatter` | Deterministic es-CO `string(_:)`, `compactString(_:)` and `parseKeypadInput(_:)` (`MoneyParseError`). See ADR-0009. |
| `Month` | Year + month; `range(in:)` is `[start, end)` in a time zone (default `TimeZone.bogota`), `previous`, `next`, `daysInMonth`. |
| `CalendarDay` | Local day, used for list grouping. |
| `Transaction`, `SpendingCategory`, `Budget` | Canonical record shapes that the SwiftData layer mirrors. |
| `CategoryID` | String-backed ID; stable for defaults (`"default.mercado"`), lowercase UUID for custom ones. |
| `DefaultCategories` | The 11 es-CO defaults; `Palette` holds the (placeholder) colors in one place. |
| `Analytics` | Pure aggregates: `totals`, `spendByCategory`, `topCategories`, `delta`/`spendDelta`, `effectiveBudgets`, `budgetStatuses`, `dayGroups`. |
| `Dedupe`, `DedupeFingerprint` | Merchant normalization and `isLikelyDuplicate(_:of:)` with a ±10 min window (ADR-0006, ADR-0009). |
| `ManualEntryDraft`, `ManualEntryError` | Manual entry validation; errors carry a String Catalog key and an es-CO default message. |
| `AppGroup` | App Group identifier derivation (ADR-0005). |

## Conventions

- `Transaction.amount` is always positive; `kind` (`expense`/`income`) gives the direction.
- Analytics count every transaction passed in (`confirmed` and `needsReview`); filter first to change that.
  Sums saturate instead of trapping; validated amounts (≤ $10.000.000.000) can't get near the limit.
- A budget applies from its `startMonth` until a newer budget for the same category starts.
