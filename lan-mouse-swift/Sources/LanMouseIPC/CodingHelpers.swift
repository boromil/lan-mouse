import Foundation

// MARK: - RawCodingKey
// A string-keyed CodingKey used for encoding/decoding externally tagged enums.

struct RawCodingKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ string: String) { self.stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

// MARK: - AnyCodable
// A type-erased Encodable wrapper for heterogeneous JSON arrays.

struct AnyCodable: Encodable {
    private let _encode: (Encoder) throws -> Void

    init<T: Encodable>(_ value: T) {
        _encode = { encoder in
            try value.encode(to: encoder)
        }
    }

    // Convenience: optional strings encode as null
    init(_ value: String?) {
        _encode = { encoder in
            var c = encoder.singleValueContainer()
            if let v = value { try c.encode(v) } else { try c.encodeNil() }
        }
    }

    func encode(to encoder: Encoder) throws {
        try _encode(encoder)
    }
}
