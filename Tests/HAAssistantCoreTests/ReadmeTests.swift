import Foundation
import Testing

@testable import HAAssistantCore

@Suite("README")
struct ReadmeTests {
    @Test("the example configuration works as printed")
    func exampleIsValid() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let readme = try String(contentsOf: root.appending(path: "README.md"), encoding: .utf8)
        let example = try #require(
            readme.split(separator: "```json\n").dropFirst().first?.split(separator: "```").first)

        let config = try AppConfig.decode(from: Data(example.utf8))
        #expect(config.shortcuts.count > 1)
        #expect(ShortcutValidator.validate(config.shortcuts).problems.isEmpty)
    }
}
