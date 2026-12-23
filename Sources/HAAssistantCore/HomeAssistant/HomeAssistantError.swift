import Foundation

public enum HomeAssistantError: Error, Equatable, Sendable {
    case notConfigured
    case invalidAddress(String)
    case invalidAction(String)
    case invalidEntity(String)

    case unauthorized
    case forbidden
    case notFound
    /// Status 400, with Home Assistant's explanation if it gave one.
    case rejected(String?)
    /// Status 500: the action started and failed.
    case actionFailed(String?)
    case unexpectedStatus(Int)
    case redirected(to: String)
    case invalidResponse
    case entityNotFound(String)
    case entityUnavailable(String)

    /// An action was sent, and nobody knows how it ended.
    case noAnswer
    case timedOut
    case connectionLost
    case hostNotFound
    case cannotConnect
    case offline
    case untrustedCertificate
    case secureConnectionFailed
    /// A debug build tried to reach something other than the mock server.
    case blockedInDevelopment(String)
    case other(String)
}

extension HomeAssistantError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            "Add your Home Assistant access token in Settings."
        case .invalidAddress(""):
            "Add your Home Assistant address in Settings."
        case .invalidAddress(let text):
            "“\(text)” is not a complete address. It starts with http:// or https://, "
                + "for example http://homeassistant.local:8123"
        case .invalidAction(let text):
            "“\(text)” is not an action. Example: light.toggle"
        case .invalidEntity(let text):
            "“\(text)” is not an entity. Example: light.desk"
        case .unauthorized:
            "Home Assistant did not accept the access token. Create a new one and paste it in Settings."
        case .forbidden:
            "Home Assistant refuses this Mac. After several failed sign-ins it may have banned its address."
        case .notFound:
            "There is no Home Assistant API at this address."
        case .rejected(let detail):
            Self.sentence("Home Assistant rejected the action. Check its name and data.", detail)
        case .actionFailed(let detail):
            Self.sentence("The action failed in Home Assistant.", detail)
        case .unexpectedStatus(let status):
            "Home Assistant answered with status \(status). It may still be starting."
        case .redirected(let destination):
            "The server redirects to \(destination). Use that address in Settings."
        case .invalidResponse:
            "The server answered, but not like Home Assistant."
        case .entityNotFound(let entity):
            "Home Assistant has no entity “\(entity)”."
        case .entityUnavailable(let entity):
            "“\(entity)” is not available right now."
        case .noAnswer:
            "Home Assistant did not answer. The action may have run all the same."
        case .timedOut:
            "No answer in time."
        case .connectionLost:
            "The connection dropped."
        case .hostNotFound:
            "The server name cannot be found. Check the address and your network."
        case .cannotConnect:
            "Nothing answers at this address. Check that Home Assistant is running and that this Mac can reach it."
        case .offline:
            "No network access. Check your connection, and allow HA assistant under System Settings > "
                + "Privacy & Security > Local Network."
        case .untrustedCertificate:
            "macOS does not trust the server's certificate. Add it to Keychain Access and trust it."
        case .secureConnectionFailed:
            "No secure connection. If the server does not offer https, use an http address."
        case .blockedInDevelopment(let origin):
            "This development build does not contact \(origin). It only talks to the mock server."
        case .other(let detail):
            detail
        }
    }

    private static func sentence(_ text: String, _ detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return text }
        return "\(text) \(detail)"
    }
}

extension HomeAssistantError {
    /// The message for places where others may read along, such as a notification on a locked screen.
    ///
    /// Leaves out addresses. They can contain a password or a session, and it is easy to paste the access token
    /// into the wrong field.
    public var discreetDescription: String {
        switch self {
        case .invalidAddress: "The server address is missing or not complete. Correct it in Settings."
        case .redirected: "The server redirects to another address. The menu says which one."
        default: localizedDescription
        }
    }

    init(_ error: URLError) {
        switch error.code {
        case .timedOut: self = .timedOut
        case .networkConnectionLost: self = .connectionLost
        case .cannotFindHost, .dnsLookupFailed: self = .hostNotFound
        case .cannotConnectToHost: self = .cannotConnect
        case .notConnectedToInternet: self = .offline
        case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate,
            .serverCertificateNotYetValid:
            self = .untrustedCertificate
        case .secureConnectionFailed: self = .secureConnectionFailed
        default: self = .other(error.localizedDescription)
        }
    }
}
