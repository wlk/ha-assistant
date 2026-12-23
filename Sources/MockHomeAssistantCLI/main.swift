import Foundation
import MockHomeAssistant

setvbuf(stdout, nil, _IOLBF, 0)

let server = try MockHomeAssistantServer { call in
    print("\(call.action) \(call.body)")
}
let address = try await server.start()
print("Mock Home Assistant at \(address), token \(MockHomeAssistantServer.token)")

while true {
    try await Task.sleep(for: .seconds(3600))
}
