# ADR-0005: Shared store in an App Group derived at runtime

Status: accepted

**Context.** The app, the App Intents (running in the background), the widget and the share extension must share
one SwiftData store. xtool rewrites identifiers when signing with a free account (`XTL-<id>.com.mauromm.pulso`,
`group.XTL-<id>.com.mauromm.pulso`), so a hardcoded group ID would not match.
**Decision.** `AppGroup.identifier` is computed from `Bundle.main.bundleIdentifier`: strip the extension suffix,
keep any `XTL-<id>.` prefix, prepend `group.`. Store file protection: `completeUntilFirstUserAuthentication`, so
the intent can write while the phone is locked after first unlock.
**Consequences.** Works for both xtool signing and normal Xcode signing; verified in the Phase 1a spike.
