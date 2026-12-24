import Foundation
import Testing

@testable import NotulaKit

struct EditorTablePasteResolverTests {
  // MARK: - Tests

  @Test func resolve_FragmentAndPriorityMatrix_HonorsPrecedenceAndCorruptFallback() {
    // Arrange
    let fragmentBytes = Data([0x01, 0x02, 0x03])
    let richHTML = [LineContent("bold", spans: [InlineSpan(0..<4, .bold)])]
    let plainHTML = [LineContent("plain")]

    // Act
    let validFragment = EditorTablePasteResolver.resolve(
      fragmentData: fragmentBytes,
      hasValidFragment: true,
      explicitMarkdown: "| A | B |\n| --- | --- |\n| 1 | 2 |",
      plainText: "A\tB\n1\t2",
      htmlLines: richHTML,
      isInsideTable: true,
      pastePosition: TextPosition(paragraph: 2, offset: 0))
    let corruptFragmentFallsThrough = EditorTablePasteResolver.resolve(
      fragmentData: fragmentBytes,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: "A\tB\n1\t2",
      htmlLines: [],
      isInsideTable: false,
      pastePosition: nil)
    let richHTMLBeatsTSVOutsideTable = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: "A\tB\n1\t2",
      htmlLines: richHTML,
      isInsideTable: false,
      pastePosition: nil)
    let plainHTMLWithEmptyPlainText = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: "",
      htmlLines: plainHTML,
      isInsideTable: false,
      pastePosition: nil)
    let plainHTMLWithNilPlainText = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: plainHTML,
      isInsideTable: false,
      pastePosition: nil)
    let plainTextBeatsPlainHTML = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: "hello",
      htmlLines: plainHTML,
      isInsideTable: false,
      pastePosition: nil)
    let explicitMarkdownSuppressesHTML = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: "**explicit**",
      plainText: "explicit",
      htmlLines: richHTML,
      isInsideTable: false,
      pastePosition: nil)
    let emptyExplicitMarkdownFallsThrough = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: "",
      plainText: "A\tB\n1\t2",
      htmlLines: [],
      isInsideTable: false,
      pastePosition: nil)
    let allEmpty = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: "",
      htmlLines: [],
      isInsideTable: false,
      pastePosition: nil)

    // Assert
    #expect(validFragment == .insertFragment(fragmentBytes))
    #expect(
      corruptFragmentFallsThrough
        == .pasteTableRows([["A", "B"], ["1", "2"]], at: nil, hasHeaderRow: true))
    #expect(richHTMLBeatsTSVOutsideTable == .insertDecodedLines(richHTML))
    #expect(plainHTMLWithEmptyPlainText == .insertDecodedLines(plainHTML))
    #expect(plainHTMLWithNilPlainText == .insertDecodedLines(plainHTML))
    #expect(plainTextBeatsPlainHTML == .insertText("hello"))
    #expect(explicitMarkdownSuppressesHTML == .insertText("**explicit**"))
    #expect(
      emptyExplicitMarkdownFallsThrough
        == .pasteTableRows([["A", "B"], ["1", "2"]], at: nil, hasHeaderRow: true))
    #expect(allEmpty == .none)
  }

  @Test func resolve_InsideTableHTMLShapes_ExtractsSingleTableAndFallsBackForMixedHTML() {
    // Arrange
    let targetPosition = TextPosition(paragraph: 2, offset: 0)
    let surroundingBlankTable: [LineContent] = [
      LineContent(""),
      LineContent("H1\tH2\tH3", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none, .none]))),
      LineContent("R1", block: BlockStyle(kind: .tableRow)),
      LineContent(""),
    ]
    let headerOnlyTable: [LineContent] = [
      LineContent("Only1\tOnly2", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
    ]
    let mixedParagraphAndTable: [LineContent] = [
      LineContent("Before", spans: [InlineSpan(0..<6, .bold)]),
      LineContent("H1\tH2", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
      LineContent("1\t2", block: BlockStyle(kind: .tableRow)),
    ]
    let twoTables: [LineContent] = [
      LineContent("A\tB", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
      LineContent("1\t2", block: BlockStyle(kind: .tableRow)),
      LineContent("C\tD", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
      LineContent("3\t4", block: BlockStyle(kind: .tableRow)),
    ]
    let invalidTableMissingDelimiter: [LineContent] = [
      LineContent("A\tB", block: BlockStyle(kind: .tableHeader)),
      LineContent("1\t2", block: BlockStyle(kind: .tableRow)),
    ]
    let quoteMismatchTable: [LineContent] = [
      LineContent("A\tB", block: BlockStyle(kind: .tableHeader, quote: 1)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]), quote: 0)),
      LineContent("1\t2", block: BlockStyle(kind: .tableRow, quote: 1)),
    ]

    // Act
    let singlePadded = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: surroundingBlankTable,
      isInsideTable: true,
      pastePosition: targetPosition)
    let headerOnly = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: headerOnlyTable,
      isInsideTable: true,
      pastePosition: targetPosition)
    let mixed = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: "Before",
      htmlLines: mixedParagraphAndTable,
      isInsideTable: true,
      pastePosition: targetPosition)
    let doubleTable = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: twoTables,
      isInsideTable: true,
      pastePosition: targetPosition)
    let invalidTable = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: invalidTableMissingDelimiter,
      isInsideTable: true,
      pastePosition: targetPosition)
    let quoteMismatch = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: quoteMismatchTable,
      isInsideTable: true,
      pastePosition: targetPosition)

    // Assert
    #expect(
      singlePadded
        == .pasteTableRows(
          [["H1", "H2", "H3"], ["R1", "", ""]], at: targetPosition, hasHeaderRow: false))
    #expect(
      headerOnly == .pasteTableRows([["Only1", "Only2"]], at: targetPosition, hasHeaderRow: false))
    #expect(mixed == .insertDecodedLines(mixedParagraphAndTable))
    #expect(doubleTable == .insertDecodedLines(twoTables))
    #expect(invalidTable == .insertDecodedLines(invalidTableMissingDelimiter))
    #expect(quoteMismatch == .insertDecodedLines(quoteMismatchTable))
  }

  @Test func resolve_InsideTableExplicitPipeMarkdownWithPlainText_HandlesSingleCellColumnAndBlanks()
  {
    // Arrange
    let targetPosition = TextPosition(paragraph: 2, offset: 0)
    let pipeMarkdown = "| A |\n| --- |\n| 1 |"

    // Act
    let singleCell = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: pipeMarkdown,
      plainText: "val",
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPosition)
    let singleColumnWithTrailingBlanks = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: pipeMarkdown,
      plainText: "A\n1\n\n",
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPosition)
    let blankOnlyPlainText = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: pipeMarkdown,
      plainText: "\n\n",
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPosition)
    let emptyInsideTable = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: nil,
      plainText: nil,
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPosition)

    // Assert
    #expect(singleCell == .pasteTableRows([["val"]], at: targetPosition, hasHeaderRow: false))
    #expect(
      singleColumnWithTrailingBlanks
        == .pasteTableRows([["A"], ["1"]], at: targetPosition, hasHeaderRow: false))
    #expect(blankOnlyPlainText == .insertText(pipeMarkdown))
    #expect(emptyInsideTable == .none)
  }
}
