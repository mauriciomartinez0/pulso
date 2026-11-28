import Foundation

/// Turns email bodies into a single line of plain text that the parsers can match.
public enum EmailText {
    static let maxInputLength = 256 * 1024
    /// Text beyond this many characters is ignored.
    static let maxTextLength = 64 * 1024

    public static func plainText(fromHTML html: String) -> String {
        var text = String(html.prefix(maxInputLength))
        for pattern in [
            "<!--[\\s\\S]*?-->",
            "<(head|style|script|title)\\b[^>]*>[\\s\\S]*?</\\1\\s*>",
            "<[^>]*>",
        ] {
            text = text.replacing(pattern: pattern, with: " ")
        }
        // Entities are decoded after tags are removed, so "&lt;b&gt;" never becomes a tag.
        return normalize(decodeEntities(text))
    }

    /// Drops table pipes and Markdown links (keeping their label) and collapses every kind of whitespace.
    public static func normalize(_ text: String) -> String {
        let withoutLinks = String(text.prefix(maxInputLength)).replacing(pattern: "\\[([^\\[\\]]*)\\]\\([^()]*\\)", with: "$1")
        let invisible: Set<Unicode.Scalar> = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}", "\u{00AD}"]
        var out = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in withoutLinks.unicodeScalars where !invisible.contains(scalar) {
            if scalar == "|" || scalar.properties.isWhitespace || scalar.properties.generalCategory == .control {
                pendingSpace = true
                continue
            }
            if pendingSpace, !out.isEmpty { out.append(" ") }
            pendingSpace = false
            out.append(scalar)
        }
        return String(String(out).prefix(maxTextLength))
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "uuml": "ü", "ntilde": "ñ",
        "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú", "Uuml": "Ü", "Ntilde": "Ñ",
        "iexcl": "¡", "iquest": "¿", "ndash": "–", "mdash": "—", "zwnj": "", "zwj": "", "shy": "",
    ]

    private static func decodeEntities(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            rest = rest[amp...]
            let window = rest.dropFirst().prefix(12)
            guard let end = window.firstIndex(of: ";"), let decoded = decodeEntity(window[..<end]) else {
                out += "&"
                rest = rest.dropFirst()
                continue
            }
            out += decoded
            rest = rest[rest.index(after: end)...]
        }
        return out + rest
    }

    private static func decodeEntity(_ name: Substring) -> String? {
        guard name.first == "#" else { return namedEntities[String(name)] }
        let digits = name.dropFirst()
        let value = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }
}

extension String {
    func replacing(pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return self }
        return regex.stringByReplacingMatches(in: self, range: NSRange(startIndex..., in: self), withTemplate: template)
    }

    /// Capture groups of the first match; `nil` when the pattern does not match. Unused groups are "".
    func captures(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (1..<max(1, match.numberOfRanges)).map { index in
            Range(match.range(at: index), in: self).map { String(self[$0]) } ?? ""
        }
    }
}
