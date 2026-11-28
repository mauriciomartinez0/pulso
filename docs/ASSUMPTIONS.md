# Assumptions

Marked **[Q]** = needs your decision before Phase 1. The rest are defaults I will apply unless you object.

1. ✅ Backend: **Spring Boot + PostgreSQL** (Java 21, Maven, Flyway, Redis) — ADR-0003.
2. ✅ Apple account: **free** → auth by email one-time code (ADR-0008); 7-day re-signing with xtool.
3. ✅ iOS build: **macOS GitHub Actions + `xtool install`** — ADR-0002.
4. ✅ Priority banks: **Bancolombia, Nequi, Nu**. Davivienda, Daviplata, BBVA and Banco de Bogotá get profiles from synthetic fixtures only, lower priority. You will send anonymized real messages for the three priority banks.
5. Name "Pulso" lives in one config place (`ios/Config/Brand.xcconfig` + `backend/src/config`).
6. Bundle ID prefix `com.mauromm.pulso` (same pattern as RepCounter); App Group `group.com.mauromm.pulso`.
7. Currency COP only in v1; amounts stored as `Int64` minor units (COP has 2 decimals in ISO 4217 but banks show whole pesos; we keep cents for "$45.900,00").
8. iOS 17 minimum, Swift 6 language mode, no third-party iOS libraries.
9. Confidence threshold 0.8 for auto-confirm; below → "Por revisar".
10. Dedupe window ±10 minutes on (amount, last4, normalized merchant).
11. Raw SMS text is **off** by default; when on, encrypted with a key in the Keychain (CryptoKit AES-GCM).
12. ✅ Repo: **public** GitHub repo `pulso` (unlimited Actions minutes).
13. Email ingestion (phase "optional") is out of scope until Phase 4 is done.
14. Default categories (es-CO): Mercado, Restaurantes, Transporte, Hogar, Servicios, Salud, Entretenimiento, Compras, Educación, Transferencias, Otros.
