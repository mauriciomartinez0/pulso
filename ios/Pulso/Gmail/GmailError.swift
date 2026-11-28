import Foundation

/// Errors of the Gmail connection. They never carry response bodies, tokens or email content.
enum GmailError: Error, Equatable {
    case notConfigured
    /// The user closed the Google sign-in page or denied access.
    case cancelled
    case signInFailed
    /// The user did not tick the "read email" permission on Google's consent page.
    case missingScope
    /// The refresh token expired or was revoked: the user must sign in again.
    case sessionExpired
    case offline
    case rateLimited
    case server
    /// The Gmail API is not enabled in the user's Google Cloud project.
    case apiDisabled
    case invalidResponse
    case notFound
    /// The response is bigger than any Nequi email.
    case tooLarge
    case keychain
    /// Disconnected, but the Keychain did not delete the tokens.
    case tokenNotDeleted
    /// Disconnected here, but Google did not confirm the revocation.
    case notRevoked
    case storage

    var message: String {
        switch self {
        case .notConfigured: String(localized: "La conexión con Gmail no está configurada en esta versión.")
        case .cancelled: String(localized: "No se conectó Gmail.")
        case .signInFailed: String(localized: "No pudimos conectar con Google. Intenta de nuevo.")
        case .missingScope: String(localized: "Falta el permiso para leer correos. Conecta de nuevo y marca la casilla de Gmail.")
        case .sessionExpired: String(localized: "La conexión con Gmail venció. Conéctala de nuevo.")
        case .offline: String(localized: "Sin conexión a internet. Intenta más tarde.")
        case .rateLimited: String(localized: "Google recibió demasiadas solicitudes. Intenta en unos minutos.")
        case .server, .invalidResponse, .notFound, .tooLarge: String(localized: "Gmail no respondió bien. Intenta más tarde.")
        case .apiDisabled: String(localized: "La API de Gmail no está activada en tu proyecto de Google Cloud.")
        case .keychain: String(localized: "No pudimos usar el llavero del iPhone.")
        case .tokenNotDeleted: String(localized: "El permiso de Gmail no se pudo borrar del llavero de este iPhone. Pulso lo intentará al abrirse de nuevo. Quita también el acceso en myaccount.google.com/permissions.")
        case .notRevoked: String(localized: "Gmail se desconectó de este iPhone, pero Google no confirmó. Quita el acceso en myaccount.google.com/permissions.")
        case .storage: String(localized: "No se pudieron guardar los movimientos.")
        }
    }
}
