import Foundation

/// The home the mock pretends to control. Answers follow Home Assistant's own behavior, including its
/// habit of reporting success for entities that do not exist.
enum MockHome {
    static let servicesPrefix = "/api/services/"
    private static let statesPrefix = "/api/states/"

    private static let services = [
        "light": ["toggle", "turn_off", "turn_on"],
        "scene": ["turn_on"],
        "script": ["good_night", "turn_on"],
        "switch": ["toggle", "turn_off", "turn_on"],
    ]

    private static let states = [
        "light.desk": "on",
        "light.garage": "unavailable",
        "light.kitchen": "off",
        "scene.movie": "unknown",
        "script.good_night": "off",
        "switch.fan": "off",
    ]

    static func response(to request: HTTPRequest) -> MockResponse {
        switch (request.method, request.path) {
        case ("GET", "/api/config"):
            json(["location_name": "Mock Home", "version": "2026.12.0"])
        case ("GET", "/api/services"):
            json(
                services.map { domain, names in
                    [
                        "domain": domain,
                        "services": Dictionary(uniqueKeysWithValues: names.map { ($0, [String: String]()) }),
                    ]
                })
        case ("GET", "/api/states"):
            json(states.map { ["entity_id": $0.key, "state": $0.value] })
        case ("GET", let path) where path.hasPrefix(statesPrefix):
            state(of: String(path.dropFirst(statesPrefix.count)))
        case ("POST", let path) where path.hasPrefix(servicesPrefix):
            call(path.dropFirst(servicesPrefix.count).split(separator: "/").map(String.init), body: request.body)
        default:
            MockResponse(status: 404, body: "404: Not Found")
        }
    }

    private static func state(of entity: String) -> MockResponse {
        guard let state = states[entity] else {
            return MockResponse(status: 404, body: #"{"message":"Entity not found."}"#)
        }
        return json(["entity_id": entity, "state": state])
    }

    /// Returns the entities that changed: those that exist and are available.
    private static func call(_ action: [String], body: Data) -> MockResponse {
        guard action.count == 2, services[action[0]]?.contains(action[1]) == true else {
            return MockResponse(status: 400, body: "400: Bad Request")
        }
        let target = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["entity_id"]
        let entities = (target as? [String]) ?? [target as? String].compactMap(\.self)
        let changed = entities.filter { states[$0] != nil && states[$0] != "unavailable" }
        return json(changed.map { ["entity_id": $0] })
    }

    private static func json(_ value: Any) -> MockResponse {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys) else {
            return MockResponse(status: 500, body: "500: Internal Server Error")
        }
        return MockResponse(body: String(decoding: data, as: UTF8.self))
    }
}
