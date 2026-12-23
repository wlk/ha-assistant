import Foundation
import Testing

@testable import HAAssistantCore

@Suite("JSON values")
struct JSONValueTests {
    @Test("keeps types apart through a round trip")
    func roundTrip() throws {
        let text = #"{"a":1,"b":1.5,"c":true,"d":null,"e":"x","f":[1,"two",false],"g":{"h":0}}"#
        let object = try JSONValue.parseObject(text)
        #expect(object["a"] == .integer(1))
        #expect(object["b"] == .number(1.5))
        #expect(object["c"] == .bool(true))
        #expect(object["d"] == .null)
        #expect(object["e"] == .string("x"))
        #expect(object["f"] == .array([.integer(1), .string("two"), .bool(false)]))
        #expect(object["g"] == .object(["h": .integer(0)]))

        let encoded = try JSONEncoder().encode(object)
        #expect(try JSONDecoder().decode([String: JSONValue].self, from: encoded) == object)
    }

    @Test("does not lose digits of large integers")
    func largeInteger() throws {
        let object = try JSONValue.parseObject(#"{"id":9007199254740993}"#)
        #expect(object["id"] == .integer(9_007_199_254_740_993))
        #expect(String(decoding: try JSONEncoder().encode(object), as: UTF8.self) == #"{"id":9007199254740993}"#)
    }

    @Test(
        "a number means the same after it was saved and read again",
        arguments: ["2.0", "1e2", "0.1", "-0.0", "1.5e300", "1e18", "1e19", "12345678901234567890", "1e-7"])
    func stableNumbers(number: String) throws {
        let object = try JSONValue.parseObject(#"{"a":\#(number)}"#)
        #expect(try JSONValue.parseObject(JSONValue.format(object)) == object)
    }

    @Test("treats blank text as an empty object", arguments: ["", "  \n "])
    func blankIsEmpty(text: String) throws {
        #expect(try JSONValue.parseObject(text).isEmpty)
    }

    @Test("rejects anything that is not an object", arguments: ["[1]", "3", "{", "{\"a\":}", "nonsense"])
    func rejectsNonObjects(text: String) {
        #expect(throws: JSONValueError.notAnObject) { try JSONValue.parseObject(text) }
    }

    @Test("formats objects for editing with stable key order")
    func formatsForEditing() {
        #expect(JSONValue.format([:]) == "")
        #expect(
            JSONValue.format(["b": .integer(2), "a": .string("x/y")]) == """
                {
                  "a" : "x/y",
                  "b" : 2
                }
                """)
    }
}
