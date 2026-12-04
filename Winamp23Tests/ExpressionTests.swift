//
//  ExpressionTests.swift
//  Winamp23Tests
//
//  Validates the NS-EEL expression evaluator used by the MilkDrop engine.
//

import Testing
import Foundation
@testable import Winamp23

struct ExpressionTests {

    /// Compiles `source`, runs it against a fresh context, and returns the
    /// value of the last statement.
    private func eval(_ source: String, _ context: ExpressionContext = ExpressionContext()) throws -> Double {
        let program = try ExpressionProgram.compile(source, into: context)
        return program.run(context)
    }

    @Test func arithmeticAndPrecedence() throws {
        #expect(try eval("1 + 2 * 3") == 7)
        #expect(try eval("(1 + 2) * 3") == 9)
        #expect(try eval("10 - 2 - 3") == 5)       // left associative
        #expect(try eval("2 ^ 3 ^ 2") == 512)      // right associative (2^(3^2))
        #expect(try eval("-2 + 5") == 3)
        #expect(try eval("7 % 3") == 1)
    }

    @Test func safeDivisionAndDomains() throws {
        #expect(try eval("5 / 0") == 0)            // no NaN/inf
        #expect(try eval("5 % 0") == 0)
        #expect(try eval("log(0)") == 0)
        #expect(try eval("sqrt(-4)") == 0)
    }

    @Test func comparisonsAndLogic() throws {
        #expect(try eval("3 > 2") == 1)
        #expect(try eval("3 < 2") == 0)
        #expect(try eval("2 == 2") == 1)
        #expect(try eval("2 != 2") == 0)
        #expect(try eval("(1 > 0) && (2 > 3)") == 0)
        #expect(try eval("(1 > 0) || (2 > 3)") == 1)
        #expect(try eval("!0") == 1)
    }

    @Test func functions() throws {
        #expect(try eval("abs(-5)") == 5)
        #expect(try eval("min(3, 7)") == 3)
        #expect(try eval("max(3, 7)") == 7)
        #expect(try eval("int(3.9)") == 3)
        #expect(try eval("floor(3.9)") == 3)
        #expect(try eval("ceil(3.1)") == 4)
        #expect(try eval("sign(-2)") == -1)
        #expect(try eval("pow(2, 10)") == 1024)
        #expect(abs(try eval("sin(0)")) < 1e-9)
        #expect(try eval("above(5, 2)") == 1)
        #expect(try eval("below(5, 2)") == 0)
    }

    @Test func ifAndTernary() throws {
        #expect(try eval("if(1, 10, 20)") == 10)
        #expect(try eval("if(0, 10, 20)") == 20)
        #expect(try eval("5 > 3 ? 100 : 200") == 100)
        #expect(try eval("5 < 3 ? 100 : 200") == 200)
    }

    @Test func variablesAndAssignment() throws {
        let ctx = ExpressionContext()
        #expect(try eval("a = 5; b = a * 2; b + 1", ctx) == 11)
        #expect(ctx.value("a") == 5)
        #expect(ctx.value("b") == 10)
    }

    @Test func compoundAssignment() throws {
        let ctx = ExpressionContext()
        _ = try eval("x = 10; x += 5; x *= 2; x -= 3", ctx)
        #expect(ctx.value("x") == 27)
    }

    @Test func caseInsensitiveVariables() throws {
        let ctx = ExpressionContext()
        _ = try eval("Zoom = 2; zoom", ctx)
        #expect(ctx.value("ZOOM") == 2)
    }

    @Test func inputsPersistAcrossRuns() throws {
        // Mimics the engine: set inputs, run per-frame code, read outputs.
        let ctx = ExpressionContext()
        let program = try ExpressionProgram.compile("zoom = 1 + bass * 0.5", into: ctx)
        ctx.setValue(1.0, for: "bass")
        program.run(ctx)
        #expect(ctx.value("zoom") == 1.5)
        ctx.setValue(0.0, for: "bass")
        program.run(ctx)
        #expect(ctx.value("zoom") == 1.0)
    }

    @Test func realisticPerFrameSnippet() throws {
        let ctx = ExpressionContext()
        ctx.setValue(0.4, for: "bass")
        ctx.setValue(0.2, for: "treb")
        let src = """
        // a typical per_frame block
        zoom = 1.0 + 0.02*bass;
        rot = rot + 0.01*treb;
        decay = 0.98;
        wave_r = 0.5 + 0.5*sin(time*1.3);
        """
        let program = try ExpressionProgram.compile(src, into: ctx)
        ctx.setValue(0.0, for: "time")
        program.run(ctx)
        #expect(abs(ctx.value("zoom") - 1.008) < 1e-9)
        #expect(abs(ctx.value("decay") - 0.98) < 1e-9)
        #expect(ctx.value("wave_r") == 0.5)  // sin(0) == 0
    }

    @Test func assignmentSanitizesNonFinite() throws {
        let ctx = ExpressionContext()
        _ = try eval("x = 1/0", ctx)   // safeDiv -> 0, finite
        #expect(ctx.value("x") == 0)
    }

    @Test func unknownFunctionThrows() {
        #expect(throws: ExpressionError.self) {
            _ = try ExpressionProgram.compile("notafunc(1)", into: ExpressionContext())
        }
    }
}
