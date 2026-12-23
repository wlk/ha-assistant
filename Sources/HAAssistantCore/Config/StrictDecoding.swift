/// Any key of a JSON object.
private struct AnyKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        nil
    }
}

extension Decoder {
    /// Reads an object and refuses settings that `Key` does not list.
    ///
    /// Ignoring them would hide typos: with `"enable": false` a shortcut would stay active, and the next
    /// save would drop the line.
    func strictContainer<Key: CodingKey & CaseIterable>(
        keyedBy type: Key.Type
    ) throws -> KeyedDecodingContainer<Key> {
        let known = Set(Key.allCases.map(\.stringValue))
        let unknown = try container(keyedBy: AnyKey.self).allKeys
            .filter { !known.contains($0.stringValue) }
            .min { $0.stringValue < $1.stringValue }
        if let unknown { throw ConfigError.unknownSetting(unknown, in: codingPath) }
        return try container(keyedBy: type)
    }
}
