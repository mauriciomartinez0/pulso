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
    case keychain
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
        case .server, .invalidResponse, .notFound: String(localized: "Gmail no respondió bien. Intenta más tarde.")
        case .apiDisabled: String(localized: "La API de Gmail no está activada en tu proyecto de Google Cloud.")
        case .keychain: String(localized: "No pudimos usar el llavero del iPhone.")
        case .storage: String(localized: "No se pudieron guardar los movimientos.")
        }
    }
}
