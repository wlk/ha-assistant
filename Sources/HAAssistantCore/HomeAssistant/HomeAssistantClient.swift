import Foundation

/// What a server says about itself.
public struct Instance: Equatable, Sendable {
    public let name: String
    public let version: String
}

/// Names offered while editing a shortcut.
public struct Catalog: Equatable, Sendable {
    public let actions: [String]
    public let entities: [String]

    public init(actions: [String], entities: [String]) {
        self.actions = actions
        self.entities = entities
    }

    /// Entities that share the action's domain, or all of them if none does.
    public func entities(for action: String) -> [String] {
        let domain = action.prefix { $0 != "." }
        let matching = entities.filter { $0.hasPrefix("\(domain).") }
        return matching.isEmpty ? entities : matching
    }
}

/// Talks to Home Assistant over its REST API.
/// See https://developers.home-assistant.io/docs/api/rest
public struct HomeAssistantClient: Sendable {
    private static let timeoutRange: ClosedRange<Double> = 0.1...300
    /// Keeps a server from filling the screen with its messages.
    private static let longestDetail = 300

    private let address: ServerAddress
    private let token: String
    private let timeout: TimeInterval
    private let transport: any HTTPTransport

    public init(
        server: ServerConfig,
        transport: any HTTPTransport = DefaultTransport.make()
    ) throws(HomeAssistantError) {
        self.address = try ServerAddress(parsing: server.url)
        self.token = server.token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.timeout =
            Self.timeoutRange.contains(server.timeoutSeconds)
            ? server.timeoutSeconds : ServerConfig.defaultTimeoutSeconds
        self.transport = transport
        guard !token.isEmpty else { throw .notConfigured }
    }

    /// Runs an action and waits until Home Assistant has finished it.
    ///
    /// Home Assistant also reports success when an entity is missing or unavailable, and then changes
    /// nothing. An empty answer can be fine too, for a light that was already on. So if nothing changed,
    /// the entities are looked up before the action counts as done.
    ///
    /// Sent once and never repeated: after a timeout the action may have run, and a second
    /// `toggle` would undo the first.
    public func call(_ call: ServiceCall) async throws(HomeAssistantError) {
        let answer = try await post(call)
        guard let changes = try? JSONDecoder().decode([Ignored].self, from: answer) else { throw .invalidResponse }
        guard changes.isEmpty else { return }
        for entity in call.namedEntityIDs {
            if let problem = await problem(with: entity) { throw problem }
        }
    }

    private func post(_ call: ServiceCall) async throws(HomeAssistantError) -> Data {
        var request = request(path: call.path, method: "POST")
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            request.httpBody = try encoder.encode(call.body)
        } catch {
            throw .other(error.localizedDescription)
        }
        do throws(HomeAssistantError) {
            return try await send(request)
        } catch {
            throw [.timedOut, .connectionLost].contains(error) ? .noAnswer : error
        }
    }

    /// - Returns: nil unless the server says clearly that the entity cannot be used.
    private func problem(with entity: String) async -> HomeAssistantError? {
        struct Response: Decodable {
            let state: String
        }
        do throws(HomeAssistantError) {
            let response: Response = try await get("/api/states/\(entity)")
            return response.state == "unavailable" ? .entityUnavailable(entity) : nil
        } catch {
            if error == .notFound { return .entityNotFound(entity) }
            // The action was accepted. Not knowing more about the entity does not make it a failure.
            Log.app.info("Could not look up \(entity, privacy: .public).")
            return nil
        }
    }

    /// Checks address and token without changing anything.
    public func instance() async throws(HomeAssistantError) -> Instance {
        struct Response: Decodable {
            let locationName: String
            let version: String

            enum CodingKeys: String, CodingKey {
                case locationName = "location_name"
                case version
            }
        }
        let response: Response = try await get("/api/config")
        return Instance(name: response.locationName, version: response.version)
    }

    public func catalog() async throws(HomeAssistantError) -> Catalog {
        struct Entity: Decodable {
            let id: String

            enum CodingKeys: String, CodingKey {
                case id = "entity_id"
            }
        }
        let domains: [ServiceDomain] = try await get("/api/services")
        let entities: [Entity] = try await get("/api/states")
        return Catalog(
            actions: domains.flatMap(\.actions).sorted(),
            entities: entities.map(\.id).sorted()
        )
    }

    private func get<Response: Decodable>(_ path: String) async throws(HomeAssistantError) -> Response {
        let data = try await send(request(path: path, method: "GET"))
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw .invalidResponse
        }
    }

    private func request(path: String, method: String) -> URLRequest {
        var request = URLRequest(url: address.url(path: path), timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func send(_ request: URLRequest) async throws(HomeAssistantError) -> Data {
        do {
            let (data, response) = try await transport.send(request)
            if let failure = Self.failure(response, data) { throw failure }
            return data
        } catch let error as HomeAssistantError {
            throw error
        } catch let error as URLError {
            throw HomeAssistantError(error)
        } catch {
            throw .other(error.localizedDescription)
        }
    }

    private static func failure(_ response: HTTPURLResponse, _ body: Data) -> HomeAssistantError? {
        switch response.statusCode {
        case 200...299: nil
        case 301, 302, 303, 307, 308:
            .redirected(to: shortened(response.value(forHTTPHeaderField: "Location") ?? "another address"))
        case 400: .rejected(message(in: body))
        case 401: .unauthorized
        case 403: .forbidden
        case 404: .notFound
        case 500: .actionFailed(message(in: body))
        // A proxy in front of Home Assistant gave up waiting. 524 is what Cloudflare answers.
        case 504, 524: .timedOut
        case let status: .unexpectedStatus(status)
        }
    }

    private static func message(in body: Data) -> String? {
        struct Response: Decodable {
            let message: String
        }
        return (try? JSONDecoder().decode(Response.self, from: body).message).map(shortened)
    }

    private static func shortened(_ text: String) -> String {
        text.count > longestDetail ? text.prefix(longestDetail) + "…" : text
    }
}

/// Any JSON value, whatever it contains. Not looking inside also keeps deeply nested answers harmless.
private struct Ignored: Decodable {}

/// One entry of `/api/services`. Home Assistant sends the services as an object keyed by name.
/// The documentation shows a plain list, so both are read.
private struct ServiceDomain: Decodable {
    let actions: [String]

    private enum CodingKeys: String, CodingKey {
        case domain
        case services
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let domain = try container.decode(String.self, forKey: .domain)
        let names: [String]
        if let list = try? container.decode([String].self, forKey: .services) {
            names = list
        } else {
            names = Array(try container.decode([String: Ignored].self, forKey: .services).keys)
        }
        self.actions = names.map { "\(domain).\($0)" }
    }
}
