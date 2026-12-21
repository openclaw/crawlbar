import Foundation

extension CrawlNativeConfigStore {
    // Swift treats CRLF as a single Character. Keep ranges into the source so
    // each edit spans the full assignment and preserves surrounding line endings.
    static func statements(in source: String, insideTable: Bool = false) throws -> [Substring] {
        var statements: [Substring] = []
        var multilineQuote: Unicode.Scalar?
        var closers: [Unicode.Scalar] = []
        var start = source.startIndex
        for line in source.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
            if line.startIndex == source.endIndex { break }
            let characters = Array(line.unicodeScalars)
            var index = 0
            var quote: Unicode.Scalar?
            while index < characters.count {
                let character = characters[index]
                let isTriple = index + 2 < characters.count
                    && characters[index + 1] == character && characters[index + 2] == character
                if let delimiter = multilineQuote {
                    if delimiter == "\"", character == "\\" {
                        index += 2
                    } else if character == delimiter, isTriple {
                        multilineQuote = nil
                        index += 3
                        // TOML permits one or two content quotes immediately before the closing triple.
                        while index < characters.count, characters[index] == delimiter {
                            index += 1
                        }
                    } else {
                        index += 1
                    }
                    continue
                }
                if let delimiter = quote {
                    if delimiter == "\"", character == "\\" {
                        index += 2
                        continue
                    }
                    if character == delimiter { quote = nil }
                    index += 1
                    continue
                }
                if insideTable, closers.isEmpty, character == "," || character == "}" {
                    let end = line.unicodeScalars.index(line.startIndex, offsetBy: index)
                    statements.append(source[start..<end])
                    if character == "}" { return statements }
                    start = source.index(after: end)
                }
                if character == "#" { break }
                if character == "\"" || character == "'" {
                    if isTriple {
                        multilineQuote = character
                        index += 3
                    } else {
                        quote = character
                        index += 1
                    }
                    continue
                }
                if character == "[" || character == "{" {
                    closers.append(character == "[" ? "]" : "}")
                } else if character == "]" || character == "}" {
                    guard closers.popLast() == character else { throw CocoaError(.fileReadCorruptFile) }
                }
                index += 1
            }
            guard quote == nil else { throw CocoaError(.fileReadCorruptFile) }
            if multilineQuote == nil, closers.isEmpty {
                statements.append(source[start..<line.endIndex])
                start = line.endIndex == source.endIndex ? source.endIndex : source.index(after: line.endIndex)
            }
        }
        // An unterminated statement has no safe end offset for replacement.
        guard !insideTable, start == source.endIndex else { throw CocoaError(.fileReadCorruptFile) }
        return statements
    }

    struct Assignment {
        let path: [String]
        let sectionDepth: Int
        let source: Substring
        let key: String
        let rawValue: String

        var isCollection: Bool { self.rawValue.hasPrefix("[") || self.rawValue.hasPrefix("{") }
    }

    static func assignments(in statements: [Substring], under parent: [String] = []) throws -> [Assignment] {
        var section: [String]? = parent
        return try statements.compactMap { statement in
            if let header = Self.tableHeader(statement) {
                section = header.isArray ? nil : Self.keyPathComponents(header.name)
                return nil
            }
            let parts = Self.splitKey(statement, separator: "=", maxSplits: 1)
            if parts[0].unicodeScalars.first == "#" || (parts.count == 1 && parts[0].isEmpty) { return nil }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty, parts[1].unicodeScalars.first != "#" else {
                throw CocoaError(.fileReadCorruptFile)
            }
            guard let section else { return nil }
            let key = parts[0]
            return Assignment(
                path: section + Self.keyPathComponents(key),
                sectionDepth: section.count,
                source: statement,
                key: key,
                rawValue: parts[1])
        }
    }

    static func isMultiline(_ statement: Substring) -> Bool {
        statement.contains { $0 == "\n" || $0 == "\r\n" }
    }

    static func keyPathTokens(_ key: String) -> [String] {
        Self.splitKey(key[...], separator: ".", maxSplits: .max)
    }

    private static func splitKey(_ text: Substring, separator: Unicode.Scalar, maxSplits: Int) -> [String] {
        var quote: Unicode.Scalar?
        var escaped = false
        return text.unicodeScalars.split(maxSplits: maxSplits, omittingEmptySubsequences: false) { character in
            if let delimiter = quote {
                if escaped {
                    escaped = false
                } else if delimiter == "\"", character == "\\" {
                    escaped = true
                } else if character == delimiter {
                    quote = nil
                }
                return false
            }
            if character == "\"" || character == "'" { quote = character }
            return character == separator
        }.map { String($0).trimmingCharacters(in: .whitespaces) }
    }

    static func keyPathComponents(_ key: String) -> [String] {
        Self.keyPathTokens(key).map { value in
            if value.hasPrefix("'"), value.hasSuffix("'"), value.count >= 2 {
                return String(value.dropFirst().dropLast())
            }
            return Self.decodeTomlBasicString(value)
        }
    }

    static func encodeTomlBasicString(_ value: String) -> String {
        var encoded = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\":
                encoded += "\\\\"
            case "\"":
                encoded += "\\\""
            case "\u{8}":
                encoded += "\\b"
            case "\t":
                encoded += "\\t"
            case "\n":
                encoded += "\\n"
            case "\u{c}":
                encoded += "\\f"
            case "\r":
                encoded += "\\r"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    let hex = String(scalar.value, radix: 16)
                    encoded += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    encoded.unicodeScalars.append(scalar)
                }
            }
        }
        return encoded
    }

    static func decodeTomlBasicString(_ value: String) -> String {
        let scalars = value.unicodeScalars
        guard scalars.first == "\"", scalars.last == "\"", scalars.count >= 2 else { return value }
        // Escape tokens are scalars: a combining mark may share a Character with a hex digit.
        let characters = Array(scalars.dropFirst().dropLast())
        let escapes: [Unicode.Scalar: String] = [
            "b": "\u{8}", "t": "\t", "n": "\n", "f": "\u{c}", "r": "\r", "\"": "\"", "\\": "\\",
        ]
        var decoded = ""
        var index = 0
        while index < characters.count {
            guard characters[index] == "\\" else {
                decoded.unicodeScalars.append(characters[index])
                index += 1
                continue
            }
            index += 1
            guard index < characters.count else { return value }
            let escape = characters[index]
            index += 1
            if let replacement = escapes[escape] {
                decoded += replacement
            } else if escape == "u" || escape == "U" {
                let length = escape == "u" ? 4 : 8
                guard index + length <= characters.count,
                      let code = UInt32(String(String.UnicodeScalarView(characters[index..<(index + length)])), radix: 16),
                      let scalar = UnicodeScalar(code)
                else { return value }
                decoded.unicodeScalars.append(scalar)
                index += length
            } else {
                return value
            }
        }
        return decoded
    }
}
