import Foundation

/// Pure helpers for the Gmail REST API. Networking lives in the app.
public enum GmailAPI {
    public enum DecodingFailure: Error, Sendable, Equatable {
        case invalidMessage
    }

    /// Larger responses must be rejected before decoding.
    public static let maxResponseBytes = 2 * 1024 * 1024

    /// The query only narrows the search; it is not a trust check.
    public static func listQuery(after: Date?) -> String {
        let base = "from:nequi.com.co smaller:500K"
        guard let after else { return base }
        return base + " after:\(Int64(after.timeIntervalSince1970.rounded(.down)))"
    }

    public static func decodeBase64URL(_ s: String) -> Data? {
        var base64 = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.last == "=" { base64.removeLast() }
        base64 += String(repeating: "=", count: (4 - base64.utf8.count % 4) % 4)
        return Data(base64Encoded: base64)
    }

    /// Decodes a `users.messages.get` response with `format=full` or `format=metadata` (empty text).
    public static func envelope(fromMessageJSON data: Data) throws -> EmailEnvelope {
        guard data.count <= maxResponseBytes, let message = try? JSONDecoder().decode(Message.self, from: data),
              let milliseconds = Int64(message.internalDate) else { throw DecodingFailure.invalidMessage }
        func header(_ name: String) -> String? {
            message.payload.headers?.first { $0.name.lowercased() == name }?.value
        }
        // Two From or Subject headers could show one thing to the trust check and another to the user.
        for name in ["from", "subject"] where (message.payload.headers ?? []).filter({ $0.name.lowercased() == name }).count > 1 {
            throw DecodingFailure.invalidMessage
        }
        let text: String
        if let plain = body(of: "text/plain", in: message.payload), !EmailText.normalize(plain).isEmpty {
            text = EmailText.normalize(plain)
        } else {
            text = body(of: "text/html", in: message.payload).map(EmailText.plainText(fromHTML:)) ?? ""
        }
        return EmailEnvelope(
            messageID: "gmail:" + message.id,
            from: header("from") ?? "",
            to: header("to"),
            subject: header("subject") ?? "",
            receivedAt: Date(timeIntervalSince1970: Double(milliseconds) / 1000),
            text: text,
            authenticationResults: header("authentication-results")
        )
    }

    private static func body(of type: String, in part: Part, depth: Int = 0) -> String? {
        guard depth < 10 else { return nil }
        if part.mimeType?.lowercased() == type, (part.filename ?? "").isEmpty,
           let encoded = part.body?.data, let data = decodeBase64URL(encoded) {
            return String(decoding: data, as: UTF8.self)
        }
        for child in part.parts ?? [] {
            if let found = body(of: type, in: child, depth: depth + 1) { return found }
        }
        return nil
    }

    private struct Message: Decodable { let id: String; let internalDate: String; let payload: Part }
    private struct Part: Decodable { let mimeType: String?; let filename: String?; let headers: [Header]?; let body: Body?; let parts: [Part]? }
    private struct Header: Decodable { let name: String; let value: String }
    private struct Body: Decodable { let data: String? }
}
