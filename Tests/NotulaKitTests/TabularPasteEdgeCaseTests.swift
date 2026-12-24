import Foundation
import Testing

@testable import NotulaKit

struct TabularPasteEdgeCaseTests {
  // MARK: - Nested types

  struct TextSample: CustomTestStringConvertible, Sendable {
    let name: String
    let text: String

    var testDescription: String { name }
  }

  struct RowsSample: CustomTestStringConvertible, Sendable {
    let name: String
    let text: String
    let format: EditorTabularTextFormat
    let rows: [[String]]

    var testDescription: String { name }
  }

  // MARK: - Properties

  static let tabularSamples: [RowsSample] = [
    RowsSample(
      name: "CSV with trailing newline", text: "a,b\n1,2\n", format: .csv,
      rows: [["a", "b"], ["1", "2"]]),
    RowsSample(
      name: "CSV with CRLF line endings", text: "a,b\r\n1,2\r\n", format: .csv,
      rows: [["a", "b"], ["1", "2"]]),
    RowsSample(
      name: "CSV with trailing blank lines", text: "a,b\n1,2\n\n\n", format: .csv,
      rows: [["a", "b"], ["1", "2"]]),
    RowsSample(
      name: "CSV with trailing row of empty fields", text: "a,b\n1,2\n,", format: .csv,
      rows: [["a", "b"], ["1", "2"]]),
    RowsSample(
      name: "CSV with escaped quotes", text: "\"say \"\"hi\"\"\",b\nc,d", format: .csv,
      rows: [["say \"hi\"", "b"], ["c", "d"]]),
    RowsSample(
      name: "CSV with empty middle fields", text: "a,,c\n1,,3", format: .csv,
      rows: [["a", "", "c"], ["1", "", "3"]]),
    RowsSample(
      name: "TSV with CRLF line endings", text: "a\tb\r\n1\t2\r\n", format: .tsv,
      rows: [["a", "b"], ["1", "2"]]),
    RowsSample(
      name: "TSV cells containing commas", text: "a,1\tb\nc,2\td", format: .tsv,
      rows: [["a,1", "b"], ["c,2", "d"]]),
  ]

  static let nonTabularSamples: [TextSample] = [
    TextSample(name: "empty text", text: ""),
    TextSample(name: "ideographic comma", text: "東京、日本\n大阪、日本"),
    TextSample(name: "full-width comma", text: "東京，日本\n大阪，日本"),
    TextSample(name: "uneven comma counts", text: "a,b\nc,d,e"),
    TextSample(name: "semicolon separated", text: "a;b\n1;2"),
    TextSample(name: "unclosed quote", text: "\"a,b\n1,2"),
    TextSample(name: "blank line between CSV rows", text: "a,b\n\n1,2"),
    TextSample(name: "single TSV row", text: "a\tb\tc"),
    TextSample(name: "single CSV row", text: "a,b,c"),
    TextSample(name: "TSV with only one multi-column row", text: "a\nb\tc"),
  ]

  // MARK: - Tests

  @Test(arguments: tabularSamples)
  func parse_TabularTextOutsideTable_ReturnsItsRowsAndFormat(sample: RowsSample) throws {
    // Act
    let parsed = try #require(EditorTabularTextParser.parse(sample.text, insideTable: false))

    // Assert
    #expect(parsed.format == sample.format)
    #expect(parsed.rows == sample.rows)
  }

  @Test(arguments: nonTabularSamples)
  func parse_NonTabularTextOutsideTable_ReturnsNil(sample: TextSample) {
    // Act
    let parsed = EditorTabularTextParser.parse(sample.text, insideTable: false)

    // Assert
    #expect(parsed == nil)
  }

  @Test func parse_UnquotedSingleRowCSVInsideTable_ReturnsNil() {
    // Act
    let parsed = EditorTabularTextParser.parse("a,b", insideTable: true)

    // Assert
    #expect(parsed == nil)
  }

  @Test func parse_QuotedSingleRowCSVWithFieldOverFortyCharactersInsideTable_ReturnsNil() {
    // Arrange
    let longField = String(repeating: "x", count: 41)

    // Act
    let parsed = EditorTabularTextParser.parse("\"\(longField)\",b", insideTable: true)

    // Assert
    #expect(parsed == nil)
  }

  @Test func resolve_EmptyPasteboard_ReturnsNone() {
    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil, hasValidFragment: false, explicitMarkdown: "", plainText: "",
      htmlLines: [], isInsideTable: false, pastePosition: nil)

    // Assert
    #expect(resolution == EditorTablePasteResolution.none)
  }

  @Test(arguments: [false, true])
  func resolve_PlainTextWithoutDelimiters_InsertsText(isInsideTable: Bool) {
    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil, hasValidFragment: false, explicitMarkdown: nil, plainText: "word",
      htmlLines: [], isInsideTable: isInsideTable, pastePosition: nil)

    // Assert
    #expect(resolution == .insertText("word"))
  }

  @Test(arguments: [EditorTabularPasteMode.automatic, .insideTableOnly, .disabled])
  func resolve_ValidFragment_InsertsFragmentInEveryMode(mode: EditorTabularPasteMode) {
    // Arrange
    let fragment = Data("fragment".utf8)

    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: fragment, hasValidFragment: true, explicitMarkdown: "a,b\n1,2",
      plainText: "a,b\n1,2", htmlLines: [], isInsideTable: false, pastePosition: nil,
      tabularPasteMode: mode)

    // Assert
    #expect(resolution == .insertFragment(fragment))
  }

  @Test(arguments: [EditorTabularPasteMode.automatic, .insideTableOnly, .disabled])
  func resolve_ExplicitMarkdownListWithCommasOutsideTable_InsertsMarkdownInEveryMode(
    mode: EditorTabularPasteMode
  ) {
    // Arrange
    let markdown = "- 東京, 日本\n- 大阪, 日本"

    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil, hasValidFragment: false, explicitMarkdown: markdown,
      plainText: markdown, htmlLines: [], isInsideTable: false, pastePosition: nil,
      tabularPasteMode: mode)

    // Assert
    #expect(resolution == .insertText(markdown))
  }
}
