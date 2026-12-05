import Foundation
import NotulaKit
import NotulaMathKit
import Testing

struct MathSyntaxDiagnosticsTests {
  @Test func parseWithDiagnostics_ValidExpressions_ReturnsEmptyErrorsAndIdenticalNode() {
    // Arrange
    let validExpressions = [
      "",
      "x + y = z",
      "\\frac{a}{b}",
      "\\dfrac{1}{2} + \\tfrac{3}{4}",
      "\\sqrt{x+1}",
      "\\sqrt[3]{x^2 + 1}",
      "x_i^2 + y^{n+1}",
      "\\alpha + \\beta \\leq \\Gamma \\times \\infty",
      "\\sin x + \\cos y = \\lim_{n \\to \\infty} \\frac{1}{n}",
      "\\text{if } n \\geq 0",
      "\\mathrm{d}x + \\operatorname{arg}(z)",
      "\\left(\\frac{1}{2}\\right)",
      "\\left. x^2 \\right|_0^1",
      "\\{ a \\% b \\$ c \\& d \\# e \\_ f \\| g \\\\ h \\}",
      "\\overset{a}{b} + \\underset{c}{d}",
      "\\begin{matrix} a & b \\\\ c & d \\end{matrix}",
      "\\begin{aligned} \\begin{cases} x \\end{cases} \\end{aligned}",
      "x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}",
      "e^{i\\pi} + 1 = 0",
      "\\sum_{i=1}^{n} i^2",
    ]

    // Act
    let results = validExpressions.map { MathTeXParser.parseWithDiagnostics($0) }

    // Assert
    for (source, result) in zip(validExpressions, results) {
      #expect(result.errors.isEmpty, "Unexpected errors for \(source): \(result.errors)")
      #expect(result.node == MathTeXParser.parse(source))
    }
  }

  @Test func parseWithDiagnostics_MissingArguments_ReportsKindAndExactRange() {
    // Arrange
    let fracNone = "\\frac"
    let fracOne = "\\frac{a}"
    let sqrtNone = "\\sqrt"
    let sqrtBracketOnly = "\\sqrt[3]"
    let textNone = "\\text"
    let oversetOne = "\\overset{a}"
    let beginNone = "\\begin"
    let endNone = "\\end"

    // Act
    let fracNoneResult = MathTeXParser.parseWithDiagnostics(fracNone)
    let fracOneResult = MathTeXParser.parseWithDiagnostics(fracOne)
    let sqrtNoneResult = MathTeXParser.parseWithDiagnostics(sqrtNone)
    let sqrtBracketResult = MathTeXParser.parseWithDiagnostics(sqrtBracketOnly)
    let textNoneResult = MathTeXParser.parseWithDiagnostics(textNone)
    let oversetOneResult = MathTeXParser.parseWithDiagnostics(oversetOne)
    let beginNoneResult = MathTeXParser.parseWithDiagnostics(beginNone)
    let endNoneResult = MathTeXParser.parseWithDiagnostics(endNone)

    // Assert
    #expect(
      fracNoneResult.errors == [
        MathSyntaxError(kind: .missingArgument(command: "frac"), range: 0..<5)
      ]
    )
    #expect(
      fracOneResult.errors == [
        MathSyntaxError(kind: .missingArgument(command: "frac"), range: 0..<5)
      ]
    )
    #expect(
      sqrtNoneResult.errors == [
        MathSyntaxError(kind: .missingArgument(command: "sqrt"), range: 0..<5)
      ]
    )
    #expect(
      sqrtBracketResult.errors
        == [MathSyntaxError(kind: .missingArgument(command: "sqrt"), range: 0..<5)])
    #expect(
      textNoneResult.errors == [
        MathSyntaxError(kind: .missingArgument(command: "text"), range: 0..<5)
      ]
    )
    #expect(
      oversetOneResult.errors
        == [MathSyntaxError(kind: .missingArgument(command: "overset"), range: 0..<8)])
    #expect(
      beginNoneResult.errors
        == [MathSyntaxError(kind: .missingArgument(command: "begin"), range: 0..<6)])
    #expect(
      endNoneResult.errors == [
        MathSyntaxError(kind: .missingArgument(command: "end"), range: 0..<4)
      ])
  }

  @Test func parseWithDiagnostics_Braces_ReportsUnclosedAndUnexpectedClosingBraces() {
    // Arrange
    let unclosed = "{a+b"
    let unexpectedClose = "a+b}"
    let nestedUnclosed = "{{a+b}"
    let unclosedText = "\\text{abc"

    // Act
    let unclosedResult = MathTeXParser.parseWithDiagnostics(unclosed)
    let unexpectedCloseResult = MathTeXParser.parseWithDiagnostics(unexpectedClose)
    let nestedUnclosedResult = MathTeXParser.parseWithDiagnostics(nestedUnclosed)
    let unclosedTextResult = MathTeXParser.parseWithDiagnostics(unclosedText)

    // Assert
    #expect(unclosedResult.errors == [MathSyntaxError(kind: .unclosedBrace, range: 0..<1)])
    #expect(
      unexpectedCloseResult.errors
        == [MathSyntaxError(kind: .unexpectedClosingBrace, range: 3..<4)])
    #expect(nestedUnclosedResult.errors == [MathSyntaxError(kind: .unclosedBrace, range: 0..<1)])
    #expect(unclosedTextResult.errors == [MathSyntaxError(kind: .unclosedBrace, range: 5..<6)])
  }

  @Test func parseWithDiagnostics_Delimiters_ReportsUnmatchedLeftRightAndBracket() {
    // Arrange
    let unmatchedLeft = "\\left(a + b"
    let unmatchedRight = "a + \\right)"
    let unclosedBracket = "\\sqrt[3{x}"
    let missingLeftDelimiter = "\\left"
    let missingRightDelimiter = "\\left(a\\right"

    // Act
    let leftResult = MathTeXParser.parseWithDiagnostics(unmatchedLeft)
    let rightResult = MathTeXParser.parseWithDiagnostics(unmatchedRight)
    let bracketResult = MathTeXParser.parseWithDiagnostics(unclosedBracket)
    let missingLeftResult = MathTeXParser.parseWithDiagnostics(missingLeftDelimiter)
    let missingRightResult = MathTeXParser.parseWithDiagnostics(missingRightDelimiter)

    // Assert
    #expect(
      leftResult.errors == [MathSyntaxError(kind: .unmatchedDelimiter("\\left"), range: 0..<6)])
    #expect(
      rightResult.errors == [MathSyntaxError(kind: .unmatchedDelimiter("\\right"), range: 4..<11)])
    #expect(
      bracketResult.errors == [
        MathSyntaxError(kind: .unmatchedDelimiter("["), range: 5..<6),
        MathSyntaxError(kind: .missingArgument(command: "sqrt"), range: 0..<5),
      ])
    #expect(
      missingLeftResult.errors == [
        MathSyntaxError(kind: .missingArgument(command: "left"), range: 0..<5),
        MathSyntaxError(kind: .unmatchedDelimiter("\\left"), range: 0..<5),
      ])
    #expect(
      missingRightResult.errors
        == [MathSyntaxError(kind: .missingArgument(command: "right"), range: 7..<13)])
  }

  @Test func parseWithDiagnostics_UnknownCommand_ReportsNameAndRange() {
    // Arrange
    let unknown = "x + \\notacommand + 1"
    let trailingBackslash = "a + b\\"

    // Act
    let unknownResult = MathTeXParser.parseWithDiagnostics(unknown)
    let trailingResult = MathTeXParser.parseWithDiagnostics(trailingBackslash)

    // Assert
    #expect(
      unknownResult.errors
        == [MathSyntaxError(kind: .unknownCommand(name: "notacommand"), range: 4..<16)])
    #expect(
      trailingResult.errors == [MathSyntaxError(kind: .unknownCommand(name: ""), range: 5..<6)])
  }

  @Test func parseWithDiagnostics_Environments_ReportsUnclosedMismatchedAndUnexpectedEnd() {
    // Arrange
    let unclosed = "\\begin{matrix} a"
    let mismatched = "\\begin{matrix} a \\end{cases}"
    let unexpectedEnd = "\\end{matrix}"
    let nestedUnclosed = "\\begin{aligned} \\begin{matrix} a \\end{aligned}"

    // Act
    let unclosedResult = MathTeXParser.parseWithDiagnostics(unclosed)
    let mismatchedResult = MathTeXParser.parseWithDiagnostics(mismatched)
    let unexpectedEndResult = MathTeXParser.parseWithDiagnostics(unexpectedEnd)
    let nestedUnclosedResult = MathTeXParser.parseWithDiagnostics(nestedUnclosed)

    // Assert
    #expect(
      unclosedResult.errors
        == [MathSyntaxError(kind: .unclosedEnvironment(name: "matrix"), range: 0..<14)])
    #expect(
      mismatchedResult.errors
        == [
          MathSyntaxError(
            kind: .mismatchedEnvironment(expected: "matrix", actual: "cases"), range: 17..<28)
        ])
    #expect(
      unexpectedEndResult.errors
        == [MathSyntaxError(kind: .unexpectedEndEnvironment(name: "matrix"), range: 0..<12)])
    #expect(
      nestedUnclosedResult.errors
        == [MathSyntaxError(kind: .unclosedEnvironment(name: "matrix"), range: 16..<30)])
  }

  @Test func parseWithDiagnostics_ScriptOperators_ReportsMissingArgumentAndRange() {
    // Arrange
    let trailingCaret = "x^"
    let trailingUnderscore = "x_"
    let caretBeforeBrace = "{x^}"
    let doubleCaret = "x^^2"

    // Act
    let caretResult = MathTeXParser.parseWithDiagnostics(trailingCaret)
    let underscoreResult = MathTeXParser.parseWithDiagnostics(trailingUnderscore)
    let braceResult = MathTeXParser.parseWithDiagnostics(caretBeforeBrace)
    let doubleCaretResult = MathTeXParser.parseWithDiagnostics(doubleCaret)

    // Assert
    #expect(
      caretResult.errors == [
        MathSyntaxError(kind: .missingScriptArgument(operator: "^"), range: 1..<2)
      ]
    )
    #expect(
      underscoreResult.errors
        == [MathSyntaxError(kind: .missingScriptArgument(operator: "_"), range: 1..<2)])
    #expect(
      braceResult.errors == [
        MathSyntaxError(kind: .missingScriptArgument(operator: "^"), range: 2..<3)
      ]
    )
    #expect(
      doubleCaretResult.errors
        == [MathSyntaxError(kind: .missingScriptArgument(operator: "^"), range: 1..<2)])
  }

  @Test func parseWithDiagnostics_JapaneseAndEmojiPrefix_ReportsExactUTF16Ranges() {
    // Arrange
    let japaneseSource = "\\text{数式} + \\foobar"
    let emojiSource = "🧮\\frac{a}"
    let zwjEmojiSource = "👨‍👩‍👧‍👦 + x^"

    // Act
    let japaneseResult = MathTeXParser.parseWithDiagnostics(japaneseSource)
    let emojiResult = MathTeXParser.parseWithDiagnostics(emojiSource)
    let zwjResult = MathTeXParser.parseWithDiagnostics(zwjEmojiSource)

    // Assert
    #expect(
      japaneseResult.errors
        == [MathSyntaxError(kind: .unknownCommand(name: "foobar"), range: 12..<19)])
    #expect(utf16Slice(japaneseSource, japaneseResult.errors[0].range) == "\\foobar")

    #expect(
      emojiResult.errors == [MathSyntaxError(kind: .missingArgument(command: "frac"), range: 2..<7)]
    )
    #expect(utf16Slice(emojiSource, emojiResult.errors[0].range) == "\\frac")

    let zwjUTF16Length = "👨‍👩‍👧‍👦".utf16.count
    let expectedCaretStart = zwjUTF16Length + 4
    #expect(
      zwjResult.errors
        == [
          MathSyntaxError(
            kind: .missingScriptArgument(operator: "^"),
            range: expectedCaretStart..<(expectedCaretStart + 1))
        ])
    #expect(utf16Slice(zwjEmojiSource, zwjResult.errors[0].range) == "^")
  }

  @Test func parseWithDiagnostics_MultipleErrorsInOneExpression_ReportsAllErrorsInOrder() throws {
    // Arrange
    let source = "\\unknown + {\\frac{a}} + } + x^"

    // Act
    let result = MathTeXParser.parseWithDiagnostics(source)

    // Assert
    try #require(result.errors.count == 4)
    #expect(
      result.errors == [
        MathSyntaxError(kind: .unknownCommand(name: "unknown"), range: 0..<8),
        MathSyntaxError(kind: .missingArgument(command: "frac"), range: 12..<17),
        MathSyntaxError(kind: .unexpectedClosingBrace, range: 24..<25),
        MathSyntaxError(kind: .missingScriptArgument(operator: "^"), range: 29..<30),
      ])
    #expect(utf16Slice(source, result.errors[0].range) == "\\unknown")
    #expect(utf16Slice(source, result.errors[1].range) == "\\frac")
    #expect(utf16Slice(source, result.errors[2].range) == "}")
    #expect(utf16Slice(source, result.errors[3].range) == "^")
  }

  @Test func parseWithDiagnostics_MalformedInputs_MatchesParseNodeAndRendersWithoutCrash() {
    // Arrange
    let malformedInputs = [
      "{a + b",
      "a + b}",
      "a + b\\",
      "\\frac{a}",
      "\\frac",
      "\\sqrt",
      "\\overset{a}",
      "\\left(a + b",
      "\\right)",
      "\\begin{matrix} a",
      "\\begin{matrix} a \\end{cases}",
      "\\end{matrix}",
      "\\unknowncmd + x^",
      "{{{}}}}}^^^___",
    ]
    let renderer = NotulaMathRenderer()

    // Act
    let results = malformedInputs.map { source in
      (
        source: source,
        diagnostic: MathTeXParser.parseWithDiagnostics(source),
        direct: MathTeXParser.parse(source),
        metrics: renderer.measure(
          MathRenderRequest(
            latex: source, isDisplay: false, fontSize: 16, themeIdentifier: 1, maxWidth: 400))
      )
    }

    // Assert
    for entry in results {
      #expect(!entry.diagnostic.errors.isEmpty, "Expected errors for \(entry.source)")
      #expect(entry.diagnostic.node == entry.direct)
      #expect(entry.metrics != nil)
    }
  }

  private func utf16Slice(_ source: String, _ range: Range<Int>) -> String {
    let nsString = source as NSString
    return nsString.substring(with: NSRange(location: range.lowerBound, length: range.count))
  }
}
