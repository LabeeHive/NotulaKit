import Foundation
import NotulaMarkdownKit
import Testing

@testable import NotulaKit

struct CoreChangeCoverageTests {
  // MARK: - Nested types

  struct CellMarkdownSample: CustomTestStringConvertible, Sendable {
    let name: String
    let markdown: String
    let expectedCellText: String

    var testDescription: String { name }
  }

  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x30, 0x01))
  private static let tableSource = "| A | B |\n| --- | --- |\n| 1 | 2 |"

  static let cellMarkdownSamples: [CellMarkdownSample] = [
    CellMarkdownSample(
      name: "CRLF lines", markdown: "line1\r\nline2", expectedCellText: "1line1 line2"),
    CellMarkdownSample(name: "heading", markdown: "# Title", expectedCellText: "1Title"),
    CellMarkdownSample(name: "quote", markdown: "> quoted", expectedCellText: "1quoted"),
    CellMarkdownSample(name: "task item", markdown: "- [ ] todo", expectedCellText: "1todo"),
    CellMarkdownSample(name: "Japanese text", markdown: "日本語\n2行目", expectedCellText: "1日本語 2行目"),
  ]

  static let thousandsOutsideTableSamples: [String] = [
    "1,000\r\n2,000",
    "1,000\n2,000\n",
    "1,000\n2,000\n\n",
    "12,345,678\n9,876,543",
    "1,234.5%\n2,345.25%",
  ]

  static let numericCSVSamples: [(String, [[String]])] = [
    ("1,000\nfoo,bar", [["1", "000"], ["foo", "bar"]]),
    ("1,2345\n2,3456", [["1", "2345"], ["2", "3456"]]),
    ("1000,200\n3000,400", [["1000", "200"], ["3000", "400"]]),
    ("1,23\n4,56", [["1", "23"], ["4", "56"]]),
  ]

  // MARK: - Tests

  @Test(arguments: cellMarkdownSamples)
  func insertMarkdownInTableCell_BlockSyntax_FlattensIntoTheCellAndKeepsTheTable(
    sample: CellMarkdownSample
  ) throws {
    // Arrange
    let model = Self.makeModel(markdown: Self.tableSource)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .markdown(sample.markdown), at: anchor, in: model, documentID: Self.docID)
    let reopened = Self.makeModel(markdown: model.document.exportMarkdown())

    // Assert
    #expect(outcome == .applied)
    #expect(reopened.document.count == 3)
    #expect(reopened.document.paragraphs[2].content.block.kind == .tableRow)
    let cells = TableCellLayout.cellRanges(reopened.document.paragraphs[2].content.text)
    #expect(cells.count == 2)
    let firstCell = try #require(cells.first)
    let cellText = String(
      decoding: reopened.document.paragraphs[2].content.text[firstCell], as: UTF16.self)
    #expect(cellText == sample.expectedCellText)
  }

  @Test func insertMarkdownInTableCell_PipeCharacter_KeepsTwoCellsAfterReopening() {
    // Arrange
    let model = Self.makeModel(markdown: Self.tableSource)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .markdown("a | b"), at: anchor, in: model, documentID: Self.docID)
    let reopened = Self.makeModel(markdown: model.document.exportMarkdown())

    // Assert
    #expect(outcome == .applied)
    #expect(TableCellLayout.cellRanges(reopened.document.paragraphs[2].content.text).count == 2)
  }

  @Test func insertMarkdownInTableCell_ThenUndo_RestoresTheOriginalBytes() {
    // Arrange
    let model = Self.makeModel(markdown: Self.tableSource)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))
    EditorInsertionCoordinator.apply(
      .markdown("line1\nline2"), at: anchor, in: model, documentID: Self.docID)

    // Act
    model.undo()

    // Assert
    #expect(model.document.exportMarkdown() == Self.tableSource)
  }

  @Test(arguments: ["\n\n", "\n", " \n ", "\r\n"])
  func insertMarkdownInTableCell_OnlyLineBreaks_MatchesPlainTextInsertion(text: String) {
    // Arrange
    let markdownModel = Self.makeModel(markdown: Self.tableSource)
    let markdownAnchor = EditorInsertionCoordinator.capture(
      from: markdownModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))
    let textModel = Self.makeModel(markdown: Self.tableSource)
    let textAnchor = EditorInsertionCoordinator.capture(
      from: textModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    // Act
    let markdownOutcome = EditorInsertionCoordinator.apply(
      .markdown(text), at: markdownAnchor, in: markdownModel, documentID: Self.docID)
    let textOutcome = EditorInsertionCoordinator.apply(
      .text(text), at: textAnchor, in: textModel, documentID: Self.docID)

    // Assert
    #expect(markdownOutcome == textOutcome)
    #expect(markdownModel.document.exportMarkdown() == textModel.document.exportMarkdown())
    #expect(markdownModel.document.count == 3)
  }

  @Test func insertMarkdownInTableCell_DocumentWithBOM_KeepsTheBOM() {
    // Arrange
    let source = "\u{FEFF}| A | B |\n| --- | --- |\n| 1 | 2 |"
    let model = Self.makeModel(markdown: source)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 1))

    // Act
    EditorInsertionCoordinator.apply(
      .markdown("x\ny"), at: anchor, in: model, documentID: Self.docID)

    // Assert
    #expect(model.document.exportMarkdown() == "\u{FEFF}| Ax y | B |\n| --- | --- |\n| 1 | 2 |")
  }

  @Test(arguments: thousandsOutsideTableSamples)
  func tabularParser_ThousandsGroupedVariantsOutsideTable_ReturnsNil(text: String) {
    // Act
    let parsed = EditorTabularTextParser.parse(text, insideTable: false)

    // Assert
    #expect(parsed == nil)
  }

  @Test(arguments: ["1,000\n2,000", "¥1,200\n¥3,400", "1,000,000\n2,000,000"])
  func tabularParser_ThousandsGroupedNumbersInsideTable_DoesNotSplitTheNumbers(text: String) {
    // Act
    let parsed = EditorTabularTextParser.parse(text, insideTable: true)

    // Assert
    #expect(parsed == nil)
  }

  @Test func pasteResolver_ThousandsGroupedColumnInsideTable_InsertsTextWithoutSplitting() {
    // Arrange
    let position = TextPosition(paragraph: 2, offset: 1)

    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil, hasValidFragment: false, explicitMarkdown: nil,
      plainText: "1,000\n2,000", htmlLines: [], isInsideTable: true, pastePosition: position,
      tabularPasteMode: .automatic)

    // Assert
    #expect(resolution == .insertText("1,000\n2,000"))
  }

  @Test(arguments: [
    ("1,000\nfoo,bar", [["1", "000"], ["foo", "bar"]]),
    ("\"1,000\",2\n\"3,000\",4", [["1,000", "2"], ["3,000", "4"]]),
    ("1,23\n4,56", [["1", "23"], ["4", "56"]]),
  ])
  func tabularParser_NumbersThatAreNotThousandsGroupsInsideTable_ParseAsCSV(
    text: String, rows: [[String]]
  ) {
    // Act
    let parsed = EditorTabularTextParser.parse(text, insideTable: true)

    // Assert
    #expect(parsed == EditorParsedTabularText(format: .csv, rows: rows))
  }

  @Test(arguments: numericCSVSamples)
  func tabularParser_NumbersThatAreNotThousandsGroups_ParseAsCSV(text: String, rows: [[String]]) {
    // Act
    let parsed = EditorTabularTextParser.parse(text, insideTable: false)

    // Assert
    #expect(parsed == EditorParsedTabularText(format: .csv, rows: rows))
  }

  @Test func tabularParser_QuotedTabsInsideTSVCells_ParseAsTSV() {
    // Arrange
    let text = "\"x\ty\"\tz\n\"p\tq\"\tr"

    // Act
    let parsed = EditorTabularTextParser.parse(text, insideTable: false)

    // Assert
    #expect(parsed?.format == .tsv)
    #expect(parsed?.rows == [["x\ty", "z"], ["p\tq", "r"]])
  }

  @Test func pasteResolver_InsideTableInsideTableOnlyWithPipeMarkdown_PastesRows() {
    // Arrange
    let position = TextPosition(paragraph: 2, offset: 1)

    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil, hasValidFragment: false,
      explicitMarkdown: "| a | b |\n| --- | --- |\n| 1 | 2 |", plainText: "a\tb\n1\t2",
      htmlLines: [], isInsideTable: true, pastePosition: position,
      tabularPasteMode: .insideTableOnly)

    // Assert
    #expect(
      resolution == .pasteTableRows([["a", "b"], ["1", "2"]], at: position, hasHeaderRow: false))
  }

  @Test(arguments: ["", "  \n "])
  func pasteResolver_InsideTableDisabledWithPipeMarkdownAndNoPlainText_InsertsTheMarkdownAsText(
    plainText: String
  ) {
    // Arrange
    let markdown = "| a | b |\n| --- | --- |\n| 1 | 2 |"

    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil, hasValidFragment: false, explicitMarkdown: markdown,
      plainText: plainText, htmlLines: [], isInsideTable: true,
      pastePosition: TextPosition(paragraph: 2, offset: 1), tabularPasteMode: .disabled)

    // Assert
    #expect(resolution == .insertText(markdown))
  }

  @Test(arguments: [
    EditorInsertionPayload.items([
      .text("a"), .attachment(source: "![p](https://example.com/a.png)"),
    ]),
    .items([.markdown("a"), .attachment(source: "![p](https://example.com/a.png)")]),
  ])
  func insertionCoordinator_ItemsEndingWithAttachmentInCodeBlock_AreRejectedWholly(
    payload: EditorInsertionPayload
  ) {
    // Arrange
    let source = "```\ncode\n```"
    let model = Self.makeModel(markdown: source)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 1, offset: 4))

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      payload, at: anchor, in: model, documentID: Self.docID,
      adapters: [GFMAttachmentSyntaxAdapter()])

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.exportMarkdown() == source)
  }

  @Test func insertionCoordinator_MarkdownThenAttachmentInParagraph_InsertsBothWithOneUndo() {
    // Arrange
    let model = Self.makeModel(markdown: "Hello")
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 5))
    let payload = EditorInsertionPayload.items([
      .markdown(" world\n\n"), .attachment(source: "![p](https://example.com/a.png)"),
    ])

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      payload, at: anchor, in: model, documentID: Self.docID,
      adapters: [GFMAttachmentSyntaxAdapter()])
    let inserted = model.document.exportMarkdown()
    model.undo()

    // Assert
    #expect(outcome == .applied)
    #expect(inserted.contains("Hello world"))
    #expect(inserted.contains("![p](https://example.com/a.png)"))
    #expect(model.document.exportMarkdown() == "Hello")
  }

  @Test func insertMarkdownInTableCell_HeaderRow_StaysAHeaderRow() {
    // Arrange
    let model = Self.makeModel(markdown: Self.tableSource)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 1))

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .markdown("**x**\ny"), at: anchor, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.paragraphs[0].content.block.kind == .tableHeader)
    #expect(model.document.exportMarkdown() == "| A**x** y | B |\n| --- | --- |\n| 1 | 2 |")
  }

  @Test func insertMarkdownInTableCell_CRLFDocument_KeepsLineEndings() {
    // Arrange
    let source = "| A | B |\r\n| --- | --- |\r\n| 1 | 2 |\r\n"
    let model = Self.makeModel(markdown: source)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    // Act
    EditorInsertionCoordinator.apply(.markdown("x"), at: anchor, in: model, documentID: Self.docID)

    // Assert
    #expect(model.document.exportMarkdown() == "| A | B |\r\n| --- | --- |\r\n| 1x | 2 |\r\n")
  }

  @Test func match_WikiLinkOpenedInsideAnotherOpenOne_UsesTheNearestOpening() throws {
    // Arrange
    let model = Self.makeModel(markdown: "[[a [[b")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "b")
  }

  @Test func match_WikiLinkClosedThenReopenedOnTheSameLine_MatchesOnlyTheLastOpening() throws {
    // Arrange
    let model = Self.makeModel(markdown: "[[a]] text [[b]] more [[c")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "c")
    #expect(match.triggerRange == 22..<25)
  }

  @Test func match_CaretRightAfterClosingTerminator_ReturnsNil() {
    // Arrange
    let model = Self.makeModel(markdown: "see [[page]]")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.wikiLink], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test(
    arguments: [
      ("abc\u{1100}\u{1161}", 2),
      ("\u{1100}\u{1161}\u{11A8}\u{1100}\u{1161}", 2),
      ("\u{1161}", 1),
      ("ｶﾞｷﾞ", 2),
      ("ﾞ", 0),
    ]
  )
  func measure_HangulJamoAndHalfwidthVoiceMarks_CountWordsBySyllable(text: String, words: Int) {
    // Act
    let measured = EditorDocumentStatisticsTracker.measure(units: Array(text.utf16))

    // Assert
    #expect(measured.wordCount == words)
  }

  // MARK: - Private methods

  private static func makeModel(markdown: String) -> EditorModel {
    let document = NoteDocument(source: markdown, codec: GFMMarkdownCodec())
    let model = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let last = max(0, document.count - 1)
    model.setCaret(TextPosition(paragraph: last, offset: document.paragraphs[last].length))
    return model
  }
}
