//
//  Expression.swift
//  Winamp23
//
//  A small NS-EEL–style expression evaluator — the C-like language MilkDrop
//  presets use for per_frame / per_pixel / init code. Source is compiled once
//  into a tree of closures bound to a variable context (variables resolve to
//  array indices, not string lookups) so it runs fast enough for a per-vertex
//  warp mesh. Math is "safe": division by zero and domain errors yield 0 and
//  assignments sanitize non-finite results, so a bad preset can't poison the
//  whole mesh with NaNs.
//

import Foundation

enum ExpressionError: Error, Equatable {
    case unexpectedToken(String)
    case unexpectedEnd
    case unknownFunction(String)
    case badArity(String)
}

/// Holds the named variables shared by a preset's expressions. Variables are
/// addressed by index; names are case-insensitive (MilkDrop is).
final class ExpressionContext {
    private(set) var values: [Double] = []
    private var indexByName: [String: Int] = [:]

    /// Returns the storage index for `name`, allocating one if needed.
    func index(of name: String) -> Int {
        let key = name.lowercased()
        if let i = indexByName[key] { return i }
        let i = values.count
        indexByName[key] = i
        values.append(0)
        return i
    }

    func value(_ name: String) -> Double { values[index(of: name)] }

    func setValue(_ v: Double, for name: String) { values[index(of: name)] = v }

    subscript(index: Int) -> Double {
        get { values[index] }
        set { values[index] = newValue }
    }

    /// Zeroes every register (used between init and per-frame passes).
    func zeroAll() { for i in values.indices { values[i] = 0 } }
}

/// A compiled sequence of statements. Compile once, `run` every frame/vertex.
struct ExpressionProgram {
    private let statements: [(ExpressionContext) -> Double]

    static func compile(_ source: String, into context: ExpressionContext) throws -> ExpressionProgram {
        var tokenizer = Tokenizer(source)
        let tokens = try tokenizer.tokenize()
        var parser = Parser(tokens: tokens, context: context)
        let statements = try parser.parseProgram()
        return ExpressionProgram(statements: statements)
    }

    /// Runs all statements; returns the value of the last one.
    @discardableResult
    func run(_ context: ExpressionContext) -> Double {
        var last = 0.0
        for statement in statements { last = statement(context) }
        return last
    }

    var isEmpty: Bool { statements.isEmpty }
}

// MARK: - Tokenizer

private enum Token: Equatable {
    case number(Double)
    case ident(String)
    case symbol(String) // operators and punctuation
}

private struct Tokenizer {
    private let chars: [Character]
    private var pos = 0

    init(_ source: String) { chars = Array(source) }

    /// Multi-character operators, longest first.
    private static let multiOps = ["==", "!=", "<=", ">=", "&&", "||", "+=", "-=", "*=", "/="]

    mutating func tokenize() throws -> [Token] {
        var tokens: [Token] = []
        while pos < chars.count {
            let c = chars[pos]
            if c.isWhitespace { pos += 1; continue }
            // Line comments: // ... and MilkDrop also uses '//' only.
            if c == "/", pos + 1 < chars.count, chars[pos + 1] == "/" {
                while pos < chars.count, chars[pos] != "\n" { pos += 1 }
                continue
            }
            if c.isNumber || (c == "." && pos + 1 < chars.count && chars[pos + 1].isNumber) {
                tokens.append(.number(readNumber()))
                continue
            }
            if c.isLetter || c == "_" {
                tokens.append(.ident(readIdentifier()))
                continue
            }
            if let op = readMultiOp() {
                tokens.append(.symbol(op))
                continue
            }
            if "+-*/%^<>=!?:(),;".contains(c) {
                tokens.append(.symbol(String(c)))
                pos += 1
                continue
            }
            throw ExpressionError.unexpectedToken(String(c))
        }
        return tokens
    }

    private mutating func readNumber() -> Double {
        let start = pos
        while pos < chars.count, chars[pos].isNumber || chars[pos] == "." { pos += 1 }
        if pos < chars.count, chars[pos] == "e" || chars[pos] == "E" {
            pos += 1
            if pos < chars.count, chars[pos] == "+" || chars[pos] == "-" { pos += 1 }
            while pos < chars.count, chars[pos].isNumber { pos += 1 }
        }
        return Double(String(chars[start..<pos])) ?? 0
    }

    private mutating func readIdentifier() -> String {
        let start = pos
        while pos < chars.count, chars[pos].isLetter || chars[pos].isNumber || chars[pos] == "_" {
            pos += 1
        }
        return String(chars[start..<pos])
    }

    private mutating func readMultiOp() -> String? {
        for op in Self.multiOps where matches(op) {
            pos += op.count
            return op
        }
        return nil
    }

    private func matches(_ op: String) -> Bool {
        let opChars = Array(op)
        guard pos + opChars.count <= chars.count else { return false }
        for (i, ch) in opChars.enumerated() where chars[pos + i] != ch { return false }
        return true
    }
}

// MARK: - Parser (compiles to closures)

private typealias Eval = (ExpressionContext) -> Double

private struct Parser {
    let tokens: [Token]
    let context: ExpressionContext
    var pos = 0

    private func peek() -> Token? { pos < tokens.count ? tokens[pos] : nil }
    private func peek(_ ahead: Int) -> Token? {
        pos + ahead < tokens.count ? tokens[pos + ahead] : nil
    }
    private mutating func advance() -> Token? {
        guard pos < tokens.count else { return nil }
        defer { pos += 1 }
        return tokens[pos]
    }
    private mutating func match(symbol: String) -> Bool {
        if case .symbol(let s)? = peek(), s == symbol { pos += 1; return true }
        return false
    }
    private func check(symbol: String) -> Bool {
        if case .symbol(let s)? = peek(), s == symbol { return true }
        return false
    }
    private mutating func expect(symbol: String) throws {
        guard match(symbol: symbol) else {
            throw ExpressionError.unexpectedToken(describe(peek()))
        }
    }

    mutating func parseProgram() throws -> [Eval] {
        var statements: [Eval] = []
        while peek() != nil {
            if match(symbol: ";") { continue } // allow empty/trailing
            statements.append(try parseAssignment())
            if !match(symbol: ";") { break }
        }
        if pos < tokens.count {
            throw ExpressionError.unexpectedToken(describe(peek()))
        }
        return statements
    }

    private static let assignOps: Set<String> = ["=", "+=", "-=", "*=", "/="]

    private mutating func parseAssignment() throws -> Eval {
        // A bare identifier directly followed by an assignment operator is a store.
        if case .ident(let name)? = peek(),
           case .symbol(let op)? = peek(1), Self.assignOps.contains(op) {
            pos += 2
            let index = context.index(of: name)
            let rhs = try parseAssignment()
            switch op {
            case "=":  return { ctx in store(ctx, index, rhs(ctx)) }
            case "+=": return { ctx in store(ctx, index, ctx.values[index] + rhs(ctx)) }
            case "-=": return { ctx in store(ctx, index, ctx.values[index] - rhs(ctx)) }
            case "*=": return { ctx in store(ctx, index, ctx.values[index] * rhs(ctx)) }
            case "/=": return { ctx in store(ctx, index, safeDiv(ctx.values[index], rhs(ctx))) }
            default:   break
            }
        }
        return try parseTernary()
    }

    private mutating func parseTernary() throws -> Eval {
        let condition = try parseBinary(minPrecedence: 0)
        if match(symbol: "?") {
            let whenTrue = try parseAssignment()
            try expect(symbol: ":")
            let whenFalse = try parseAssignment()
            return { ctx in condition(ctx) != 0 ? whenTrue(ctx) : whenFalse(ctx) }
        }
        return condition
    }

    // Precedence-climbing for the binary operators.
    private static let precedence: [String: Int] = [
        "||": 1, "&&": 2,
        "==": 3, "!=": 3,
        "<": 4, ">": 4, "<=": 4, ">=": 4,
        "+": 5, "-": 5,
        "*": 6, "/": 6, "%": 6,
        "^": 7,
    ]

    private mutating func parseBinary(minPrecedence: Int) throws -> Eval {
        var left = try parseUnary()
        while case .symbol(let op)? = peek(), let prec = Self.precedence[op], prec >= minPrecedence {
            pos += 1
            let rightAssoc = (op == "^")
            let right = try parseBinary(minPrecedence: rightAssoc ? prec : prec + 1)
            left = Self.combine(op, left, right)
        }
        return left
    }

    private static func combine(_ op: String, _ l: @escaping Eval, _ r: @escaping Eval) -> Eval {
        switch op {
        case "+": return { l($0) + r($0) }
        case "-": return { l($0) - r($0) }
        case "*": return { l($0) * r($0) }
        case "/": return { safeDiv(l($0), r($0)) }
        case "%": return { let b = r($0); return b == 0 ? 0 : l($0).truncatingRemainder(dividingBy: b) }
        case "^": return { pow(l($0), r($0)) }
        case "<": return { l($0) < r($0) ? 1 : 0 }
        case ">": return { l($0) > r($0) ? 1 : 0 }
        case "<=": return { l($0) <= r($0) ? 1 : 0 }
        case ">=": return { l($0) >= r($0) ? 1 : 0 }
        case "==": return { l($0) == r($0) ? 1 : 0 }
        case "!=": return { l($0) != r($0) ? 1 : 0 }
        case "&&": return { (l($0) != 0 && r($0) != 0) ? 1 : 0 }
        case "||": return { (l($0) != 0 || r($0) != 0) ? 1 : 0 }
        default: return { _ in 0 }
        }
    }

    private mutating func parseUnary() throws -> Eval {
        if match(symbol: "-") { let e = try parseUnary(); return { -e($0) } }
        if match(symbol: "+") { return try parseUnary() }
        if match(symbol: "!") { let e = try parseUnary(); return { e($0) == 0 ? 1 : 0 } }
        return try parsePrimary()
    }

    private mutating func parsePrimary() throws -> Eval {
        guard let token = advance() else { throw ExpressionError.unexpectedEnd }
        switch token {
        case .number(let n):
            return { _ in n }
        case .symbol("("):
            let inner = try parseAssignment()
            try expect(symbol: ")")
            return inner
        case .ident(let name):
            if match(symbol: "(") {
                var args: [Eval] = []
                if !check(symbol: ")") {
                    repeat { args.append(try parseAssignment()) } while match(symbol: ",")
                }
                try expect(symbol: ")")
                return try makeCall(name.lowercased(), args)
            }
            let index = context.index(of: name)
            return { ctx in ctx.values[index] }
        default:
            throw ExpressionError.unexpectedToken(describe(token))
        }
    }

    private func makeCall(_ name: String, _ args: [Eval]) throws -> Eval {
        if name == "if" {
            guard args.count == 3 else { throw ExpressionError.badArity(name) }
            let (c, t, f) = (args[0], args[1], args[2])
            return { ctx in c(ctx) != 0 ? t(ctx) : f(ctx) }
        }
        if let fn = Functions.unary[name] {
            guard args.count == 1 else { throw ExpressionError.badArity(name) }
            let a = args[0]
            return { fn(a($0)) }
        }
        if let fn = Functions.binary[name] {
            guard args.count == 2 else { throw ExpressionError.badArity(name) }
            let (a, b) = (args[0], args[1])
            return { fn(a($0), b($0)) }
        }
        throw ExpressionError.unknownFunction(name)
    }

    private func describe(_ token: Token?) -> String {
        switch token {
        case .number(let n): return "\(n)"
        case .ident(let s): return s
        case .symbol(let s): return s
        case nil: return "<eof>"
        }
    }
}

// MARK: - Runtime helpers

/// Division that returns 0 instead of NaN/±inf (MilkDrop behavior).
private func safeDiv(_ a: Double, _ b: Double) -> Double { b == 0 ? 0 : a / b }

/// Writes a value to a register, sanitizing non-finite results to 0.
@discardableResult
private func store(_ ctx: ExpressionContext, _ index: Int, _ value: Double) -> Double {
    let v = value.isFinite ? value : 0
    ctx[index] = v
    return v
}

private enum Functions {
    static let unary: [String: (Double) -> Double] = [
        "sin": sin, "cos": cos, "tan": tan,
        "asin": { asin(max(-1, min(1, $0))) },
        "acos": { acos(max(-1, min(1, $0))) },
        "atan": atan,
        "exp": exp,
        "log": { $0 > 0 ? log($0) : 0 },
        "log10": { $0 > 0 ? log10($0) : 0 },
        "sqrt": { $0 > 0 ? sqrt($0) : 0 },
        "invsqrt": { $0 > 0 ? 1 / sqrt($0) : 0 },
        "abs": abs,
        "int": { $0.rounded(.towardZero) },
        "floor": { $0.rounded(.down) },
        "ceil": { $0.rounded(.up) },
        "sqr": { $0 * $0 },
        "sign": { $0 > 0 ? 1 : ($0 < 0 ? -1 : 0) },
        "bnot": { $0 == 0 ? 1 : 0 },
        "rand": { $0 > 0 ? Double.random(in: 0..<$0) : 0 },
    ]

    static let binary: [String: (Double, Double) -> Double] = [
        "atan2": atan2,
        "pow": pow,
        "min": { Swift.min($0, $1) },
        "max": { Swift.max($0, $1) },
        "sigmoid": { x, t in 1 / (1 + exp(-x * t)) },
        "band": { ($0 != 0 && $1 != 0) ? 1 : 0 },
        "bor": { ($0 != 0 || $1 != 0) ? 1 : 0 },
        "above": { $0 > $1 ? 1 : 0 },
        "below": { $0 < $1 ? 1 : 0 },
        "equal": { $0 == $1 ? 1 : 0 },
    ]
}
