import Testing
@testable import PulsoCore

@Suite("AppGroup.identifier(forBundleID:)")
struct AppGroupTests {
    @Test("normal bundle IDs", arguments: [
        ("com.mauromm.pulso", "group.com.mauromm.pulso"),
        ("com.mauromm.pulso.widget", "group.com.mauromm.pulso"),
        ("com.mauromm.pulso.share", "group.com.mauromm.pulso"),
    ])
    func normal(bundleID: String, expected: String) {
        #expect(AppGroup.identifier(forBundleID: bundleID) == expected)
    }

    @Test("xtool-rewritten bundle IDs keep the XTL prefix", arguments: [
        ("XTL-ABCDE12345.com.mauromm.pulso", "group.XTL-ABCDE12345.com.mauromm.pulso"),
        ("XTL-ABCDE12345.com.mauromm.pulso.widget", "group.XTL-ABCDE12345.com.mauromm.pulso"),
        ("XTL-ABCDE12345.com.mauromm.pulso.intents", "group.XTL-ABCDE12345.com.mauromm.pulso"),
    ])
    func xtool(bundleID: String, expected: String) {
        #expect(AppGroup.identifier(forBundleID: bundleID) == expected)
    }

    @Test("only one suffix is stripped and only at the end")
    func suffixOnlyAtEnd() {
        #expect(AppGroup.identifier(forBundleID: "com.widget.app") == "group.com.widget.app")
        #expect(AppGroup.identifier(forBundleID: "com.x.widget.widget") == "group.com.x.widget")
    }

    @Test("empty or blank IDs return nil")
    func empty() {
        #expect(AppGroup.identifier(forBundleID: "") == nil)
        #expect(AppGroup.identifier(forBundleID: "   ") == nil)
    }

}
