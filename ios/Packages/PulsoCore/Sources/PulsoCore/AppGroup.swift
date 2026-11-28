/// Derives the App Group identifier shared by the app and its extensions.
///
/// xtool re-signs with a free Apple account and rewrites identifiers:
/// `com.mauromm.pulso` becomes `XTL-<id>.com.mauromm.pulso` and the group
/// `group.com.mauromm.pulso` becomes `group.XTL-<id>.com.mauromm.pulso`.
/// Deriving the group from the running bundle ID keeps both signing paths working (ADR-0005).
public enum AppGroup {
    /// Bundle ID suffixes used by Pulso's extensions; stripped to get the app's base ID.
    public static let extensionSuffixes = [".widget", ".share", ".intents"]

    /// Returns `group.<base bundle ID>`, keeping any `XTL-<id>.` prefix and
    /// removing a known extension suffix. Returns `nil` for an empty bundle ID.
    public static func identifier(forBundleID bundleID: String) -> String? {
        var base = bundleID.trimmingWhitespace()
        guard !base.isEmpty else { return nil }
        for suffix in extensionSuffixes where base.hasSuffix(suffix) && base.count > suffix.count {
            base.removeLast(suffix.count)
            break
        }
        return "group." + base
    }
}

private extension String {
    func trimmingWhitespace() -> String {
        var scalars = Substring(self)
        while let first = scalars.first, first.isWhitespace { scalars.removeFirst() }
        while let last = scalars.last, last.isWhitespace { scalars.removeLast() }
        return String(scalars)
    }
}
