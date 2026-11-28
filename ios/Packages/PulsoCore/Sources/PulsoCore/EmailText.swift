import Foundation

/// Turns email bodies into a single line of plain text that the parsers can match.
public enum EmailText {
    /// Input limit in Unicode scalars (not characters: one character can hold any number of scalars).
    static let maxInputLength = 256 * 1024
    /// Normalized text beyond this many scalars is ignored.
    static let maxTextLength = 64 * 1024

    public static func plainText(fromHTML html: String) -> String {
        // Entities are decoded after tags are removed, so "&lt;b&gt;" never becomes a tag.
        normalize(decodeEntities(removingTags(html)))
    }

    /// Drops table pipes, Markdown links (keeping their label) and invisible or bidi control characters,
    /// and collapses every kind of whitespace.
    public static func normalize(_ text: String) -> String {
        let withoutLinks = bounded(text, maxInputLength).replacing(pattern: "\\[([^\\[\\]]*)\\]\\([^()]*\\)", with: "$1")
        var out = String.UnicodeScalarView()
        var count = 0
        var pendingSpace = false
        for scalar in withoutLinks.unicodeScalars where scalar.properties.generalCategory != .format {
            if scalar == "|" || scalar.properties.isWhitespace || scalar.properties.generalCategory == .control {
                pendingSpace = true
                continue
            }
            if pendingSpace, count > 0 { out.append(" "); count += 1 }
            pendingSpace = false
            out.append(scalar)
            count += 1
            if count >= maxTextLength { break }
        }
        return String(out)
    }

    private static func bounded(_ text: String, _ limit: Int) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.prefix(limit)))
    }

    /// Single pass over untrusted input: every scalar is visited a constant number of times.
    /// An unterminated tag, comment or raw element consumes the rest of the input.
    private static func removingTags(_ html: String) -> String {
        let s = Array(html.unicodeScalars.prefix(maxInputLength))
        var out = String.UnicodeScalarView()
        var i = 0

        func lower(_ index: Int) -> Unicode.Scalar {
            let scalar = s[index]
            return ("A"..."Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32)! : scalar
        }
        func matches(_ text: [Unicode.Scalar], at index: Int) -> Bool {
            guard index + text.count <= s.count else { return false }
            for offset in text.indices where lower(index + offset) != text[offset] { return false }
            return true
        }
        func end(after text: [Unicode.Scalar], from start: Int) -> Int {
            var index = start
            while index < s.count {
                if matches(text, at: index) { return index + text.count }
                index += 1
            }
            return s.count
        }

        while i < s.count {
            guard s[i] == "<", i + 1 < s.count,
                  s[i + 1].properties.isAlphabetic || s[i + 1] == "/" || s[i + 1] == "!" || s[i + 1] == "?" else {
                out.append(s[i])
                i += 1
                continue
            }
            out.append(" ")
            if matches(["<", "!", "-", "-"], at: i) {
                i = end(after: ["-", "-", ">"], from: i + 4)
                continue
            }
            var name: [Unicode.Scalar] = []
            var cursor = i + 1
            while cursor < s.count, name.count < 8, s[cursor].properties.isAlphabetic { name.append(lower(cursor)); cursor += 1 }
            i = end(after: [">"], from: cursor)
            if ["head", "style", "script", "title"].contains(String(String.UnicodeScalarView(name))) {
                i = end(after: [">"], from: end(after: ["<", "/"] + name, from: i))
            }
        }
        return String(out)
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

    func matchCount(_ pattern: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return 0 }
        return regex.numberOfMatches(in: self, range: NSRange(startIndex..., in: self))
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
