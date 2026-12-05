import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct TableCodePipeTests {
  @Test(arguments: [
    ("c|d", "| `c\\|d` |"),
    (#"c\|d"#, #"`c\\|d`"#),
    (#"c\\|d"#, #"`c\\\|d`"#),
    (#"c\\\|d"#, #"`c\\\\|d`"#),
    (#"x\|"#, #"`x\\|`"#),
    (#"x\\"#, #"`x\\`"#),
  ])
  func export_CodeSpanWithBackslashesAndPipeInTableCell_PreservesCodeSpan(
    cellText: String, expectedFragment: String
  ) throws {
    // Arrange
    let lines = makeSingleColumnTable(
      cellText: cellText, spans: [InlineSpan(0..<cellText.utf16.count, .code)])

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    let row = try #require(reparsed.last)
    #expect(exported.contains(expectedFragment))
    #expect(row.block.kind == .tableRow)
    #expect(row.string == cellText)
    #expect(row.spans == [InlineSpan(0..<cellText.utf16.count, .code)])
    #expect(RoundTrip.problems(model: lines, exported: exported).isEmpty)
  }

  @Test(arguments: [
    "c|d",
    #"c\|d"#,
    #"c\\|d"#,
  ])
  func export_PlainTextWithBackslashesAndPipeInTableCell_RoundTrips(cellText: String) throws {
    // Arrange
    let lines = makeSingleColumnTable(cellText: cellText, spans: [])

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    let row = try #require(reparsed.last)
    #expect(row.block.kind == .tableRow)
    #expect(row.string == cellText)
    #expect(row.spans.isEmpty)
    #expect(RoundTrip.problems(model: lines, exported: exported).isEmpty)
  }

  @Test func export_MultiBacktickAndNestedBoldCodeWithBackslashPipe_RoundTrips() throws {
    // Arrange
    let firstCell = #"c\|`d"#
    let secondCell = #"c\|d"#
    let rowText = firstCell + "\t" + secondCell
    let secondStart = firstCell.utf16.count + 1
    let secondEnd = secondStart + secondCell.utf16.count
    let spans = [
      InlineSpan(0..<firstCell.utf16.count, .code),
      InlineSpan(secondStart..<secondEnd, .bold),
      InlineSpan(secondStart..<secondEnd, .code),
    ]
    let lines = [
      LineContent(text: Array("a\tb".utf16), block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
      LineContent(text: Array(rowText.utf16), spans: spans, block: BlockStyle(kind: .tableRow)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    let row = try #require(reparsed.last)
    #expect(row.string == rowText)
    #expect(row.spans == spans)
    #expect(RoundTrip.problems(model: lines, exported: exported).isEmpty)
  }

  @Test func import_CodeSpanPipeBoundaries_RespectsUnescapedPipesAndEscapedBackticks() {
    // Act & Assert
    #expect(TableSyntax.cells(Array(#"| `a|b` |"#.utf16))?.map(decode) == ["`a", "b`"])
    #expect(TableSyntax.cells(Array(#"| `a\\|b |"#.utf16))?.map(decode) == [#"`a\\"#, "b"])
    #expect(TableSyntax.cells(Array(#"| \`a\\|b` |"#.utf16))?.map(decode) == [#"\`a\\"#, "b`"])
    #expect(TableSyntax.cells(Array(#"| `a\\`| |"#.utf16))?.map(decode) == [#"`a\\`"#, ""])
    #expect(TableSyntax.cells(Array(#"`c\\|d`"#.utf16)) == nil)
  }

  private func makeSingleColumnTable(cellText: String, spans: [InlineSpan]) -> [LineContent] {
    [
      LineContent(text: Array("h".utf16), block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none]))),
      LineContent(
        text: Array(cellText.utf16), spans: spans, block: BlockStyle(kind: .tableRow)),
    ]
  }

  private func decode(_ units: [UInt16]) -> String {
    String(decoding: units, as: UTF16.self)
  }
}
