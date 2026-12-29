import Foundation

/// The part of TOML 1.0 that Codex's configuration needs. Numbers and dates are recognised, not read.
struct CodexConfigParser {
    private struct Damaged: Error {}

    /// Anyone could have written the file, so neither a key nor a value may nest without end.
    private static let depthLimit = 32

    private let scalars: [Unicode.Scalar]
    private var position = 0
    private var root: [String: CodexConfigValue] = [:]
    private var openTable: [String] = []
    /// The tables that had a header of their own; a second one is an error.
    private var declared: Set<[String]> = []

    init(_ text: String) {
        scalars = Array(text.unicodeScalars)
    }

    mutating func document() throws -> [String: CodexConfigValue] {
        while true {
            skipBlank(acrossLines: true)
            guard let next = peek() else { return root }
            if next == "[" {
                try header()
            } else {
                let path = openTable + (try keyPath())
                try expect("=")
                let value = try value(depth: 0)
                try Self.update(path[...], in: &root) { place in
                    guard place == nil else { throw Damaged() }
                    place = value
                }
            }
            skipBlank(acrossLines: false)
            guard peek() == nil || take("\n") else { throw Damaged() }
        }
    }

    // MARK: - tables and keys

    private mutating func header() throws {
        try expect("[")
        let isArray = take("[")
        let path = try keyPath()
        try expect("]")
        if isArray {
            guard take("]") else { throw Damaged() }
            declared = declared.filter { !$0.starts(with: path) }
            try Self.update(path[...], in: &root) { place in
                let items: [CodexConfigValue]
                switch place {
                case nil: items = []
                case .array(let earlier): items = earlier
                default: throw Damaged()
                }
                place = .array(items + [.table([:])])
            }
        } else {
            guard declared.insert(path).inserted else { throw Damaged() }
            try Self.update(path[...], in: &root) { place in
                switch place {
                case nil: place = .table([:])
                case .table: break
                default: throw Damaged()
                }
            }
        }
        openTable = path
    }

    private mutating func keyPath() throws -> [String] {
        var path: [String] = []
        repeat {
            skipBlank(acrossLines: false)
            path.append(try key())
            guard path.count <= Self.depthLimit else { throw Damaged() }
            skipBlank(acrossLines: false)
        } while take(".")
        return path
    }

    private mutating func key() throws -> String {
        if take("\"") { return try basicString() }
        if take("'") { return try literalString() }
        let name = takeWhile { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "-" || $0 == "_") }
        guard !name.isEmpty else { throw Damaged() }
        return name
    }

    /// Changes the place `path` leads to. A list of tables on the way stands for its last table.
    private static func update(
        _ path: ArraySlice<String>,
        in table: inout [String: CodexConfigValue],
        _ change: (inout CodexConfigValue?) throws -> Void
    ) throws {
        guard let name = path.first else { throw Damaged() }
        let rest = path.dropFirst()
        var place = table.removeValue(forKey: name)
        if rest.isEmpty {
            try change(&place)
        } else {
            switch place {
            case nil:
                var fields: [String: CodexConfigValue] = [:]
                try update(rest, in: &fields, change)
                place = .table(fields)
            case .table(var fields):
                try update(rest, in: &fields, change)
                place = .table(fields)
            case .array(var items):
                guard case .table(var fields) = items.popLast() else { throw Damaged() }
                try update(rest, in: &fields, change)
                place = .array(items + [.table(fields)])
            default:
                throw Damaged()
            }
        }
        table[name] = place
    }

    // MARK: - values

    private mutating func value(depth: Int) throws -> CodexConfigValue {
        guard depth < Self.depthLimit else { throw Damaged() }
        skipBlank(acrossLines: false)
        if take("\"\"\"") { return .string(try multilineString(quote: "\"", escapes: true)) }
        if take("'''") { return .string(try multilineString(quote: "'", escapes: false)) }
        if take("\"") { return .string(try basicString()) }
        if take("'") { return .string(try literalString()) }
        if take("[") { return .array(try items(depth: depth)) }
        if take("{") { return .table(try fields(depth: depth)) }
        return try bareValue()
    }

    private mutating func items(depth: Int) throws -> [CodexConfigValue] {
        var items: [CodexConfigValue] = []
        while true {
            skipBlank(acrossLines: true)
            if take("]") { return items }
            items.append(try value(depth: depth + 1))
            skipBlank(acrossLines: true)
            if take("]") { return items }
            try expect(",")
        }
    }

    private mutating func fields(depth: Int) throws -> [String: CodexConfigValue] {
        var fields: [String: CodexConfigValue] = [:]
        skipBlank(acrossLines: false)
        if take("}") { return fields }
        while true {
            let path = try keyPath()
            try expect("=")
            let value = try value(depth: depth + 1)
            try Self.update(path[...], in: &fields) { place in
                guard place == nil else { throw Damaged() }
                place = value
            }
            skipBlank(acrossLines: false)
            if take("}") { return fields }
            try expect(",")
        }
    }

    private mutating func bareValue() throws -> CodexConfigValue {
        let text = takeWhile { !",]}#\n".unicodeScalars.contains($0) }.trimmingCharacters(in: .whitespaces)
        if text == "true" { return .bool(true) }
        if text == "false" { return .bool(false) }
        let number = #"[+-]?([0-9][0-9A-Za-z_.+-]*|inf|nan)"#
        let time = #"[0-9]{2}:[0-9:.]+(Z|z|[+-][0-9]{2}:[0-9]{2})?"#
        let date = #"[0-9]{4}-[0-9]{2}-[0-9]{2}"#
        guard text.range(of: "\\A(\(number)|\(time)|\(date)([Tt ]\(time))?)\\z", options: .regularExpression) != nil else {
            throw Damaged()
        }
        return .other
    }

    // MARK: - strings

    private mutating func basicString() throws -> String {
        var text = String.UnicodeScalarView()
        while let next = advance(), next != "\n" {
            switch next {
            case "\"": return String(text)
            case "\\": text.append(try escape())
            default: text.append(next)
            }
        }
        throw Damaged()
    }

    private mutating func literalString() throws -> String {
        let text = takeWhile { $0 != "'" && $0 != "\n" }
        guard take("'") else { throw Damaged() }
        return text
    }

    private mutating func multilineString(quote: Unicode.Scalar, escapes: Bool) throws -> String {
        if !take("\r\n") { _ = take("\n") }
        var text = String.UnicodeScalarView()
        while let next = advance() {
            if next == quote {
                // Up to two quotes may stand right before the closing three.
                let run = 1 + takeWhile { $0 == quote }.unicodeScalars.count
                guard run <= 5 else { throw Damaged() }
                text.append(contentsOf: repeatElement(quote, count: run < 3 ? run : run - 3))
                if run >= 3 { return String(text) }
            } else if escapes, next == "\\" {
                if endsLine() {
                    _ = takeWhile { " \t\r\n".unicodeScalars.contains($0) }
                } else {
                    text.append(try escape())
                }
            } else {
                text.append(next)
            }
        }
        throw Damaged()
    }

    /// Whether only blanks are left on this line.
    private func endsLine() -> Bool {
        scalars[position...].first { $0 != " " && $0 != "\t" && $0 != "\r" } == "\n"
    }

    private mutating func escape() throws -> Unicode.Scalar {
        switch advance() {
        case "b": return "\u{8}"
        case "t": return "\t"
        case "n": return "\n"
        case "f": return "\u{C}"
        case "r": return "\r"
        case "\"": return "\""
        case "\\": return "\\"
        case "u": return try codePoint(digits: 4)
        case "U": return try codePoint(digits: 8)
        default: throw Damaged()
        }
    }

    private mutating func codePoint(digits: Int) throws -> Unicode.Scalar {
        var code: UInt32 = 0
        for _ in 0..<digits {
            guard let next = advance(), next.isASCII, let digit = Character(next).hexDigitValue else { throw Damaged() }
            code = code << 4 | UInt32(digit)
        }
        guard let scalar = Unicode.Scalar(code) else { throw Damaged() }
        return scalar
    }

    // MARK: - scanning

    private func peek() -> Unicode.Scalar? {
        position < scalars.count ? scalars[position] : nil
    }

    private mutating func advance() -> Unicode.Scalar? {
        guard let next = peek() else { return nil }
        position += 1
        return next
    }

    private mutating func take(_ text: String) -> Bool {
        guard scalars[position...].starts(with: text.unicodeScalars) else { return false }
        position += text.unicodeScalars.count
        return true
    }

    private mutating func expect(_ text: String) throws {
        skipBlank(acrossLines: false)
        guard take(text) else { throw Damaged() }
    }

    private mutating func takeWhile(_ isTaken: (Unicode.Scalar) -> Bool) -> String {
        let start = position
        while let next = peek(), isTaken(next) { position += 1 }
        return String(String.UnicodeScalarView(scalars[start..<position]))
    }

    private mutating func skipBlank(acrossLines: Bool) {
        while let next = peek() {
            if next == "#" {
                _ = takeWhile { $0 != "\n" }
            } else if next == " " || next == "\t" || next == "\r" || (acrossLines && next == "\n") {
                position += 1
            } else {
                return
            }
        }
    }
}
