import Foundation
import NotulaMarkdownKit
import Testing

@testable import NotulaKit

struct AuditEdgeCaseRegressionTests {
  // MARK: - Nested types

  struct NonTabularSample: CustomTestStringConvertible, Sendable {
    let name: String
    let text: String

    var testDescription: String { name }
  }

  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x20, 0x01))

  static let thousandsNumericSamples: [NonTabularSample] = [
    NonTabularSample(name: "four-digit thousands", text: "1,000\n2,000"),
    NonTabularSample(name: "seven-digit millions", text: "1,000,000\n2,000,000"),
    NonTabularSample(name: "yen currency amounts", text: "¥1,200\n¥3,400"),
    NonTabularSample(name: "dollar decimal amounts", text: "$1,200.50\n$3,400.00"),
    NonTabularSample(name: "signed thousands", text: "-1,500\n+2,300"),
    NonTabularSample(name: "signed dollar amounts", text: "-$1,200\n-$3,400"),
    NonTabularSample(name: "signed yen amounts", text: "-¥1,200\n+¥3,400"),
    NonTabularSample(name: "yen suffix amounts", text: "1,000円\n2,500円"),
  ]

  static let spacedQuotedCSVSamples: [NonTabularSample] = [
    NonTabularSample(name: "spaced quoted pairs", text: "\"foo\", \"bar\"\n\"baz\", \"qux\""),
    NonTabularSample(
      name: "spaced quoted commas", text: "\"a, b\", \"c, d\"\n\"e, f\", \"g, h\""),
  ]

  // MARK: - Tests

  @Test func statisticsTracker_AfterParagraphEditDeleteAndUndo_MatchesFreshFullComputation() {
    // Arrange
    let model = Self.makeModel(markdown: "Alpha\nBeta")
    let tracker = EditorDocumentStatisticsTracker()
    _ = tracker.statistics(for: model)

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 4))
    model.insert(" gamma delta")
    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    model.deleteBackward()
    model.undo()
    let incremental = tracker.statistics(for: model)
    let fresh = EditorDocumentStatisticsTracker().statistics(for: model)

    model.selectAll()
    let incrementalSelected = tracker.statistics(for: model)
    let freshSelected = EditorDocumentStatisticsTracker().statistics(for: model)

    // Assert
    #expect(incremental == fresh)
    #expect(incremental.characterCount == 21)
    #expect(incremental.wordCount == 4)
    #expect(incrementalSelected == freshSelected)
    #expect(incrementalSelected.selectionCharacterCount == 21)
    #expect(incrementalSelected.selectionWordCount == 4)
  }

  @Test func statisticsTracker_UnicodeHalfwidthVoiceMarksIterationExtGAndNFDHangul_CountsWords() {
    // Arrange
    let halfwidthVoiced = Array("ｶﾞ".utf16)
    let halfwidthSeries = Array("ﾊﾟﾋﾟﾌﾟﾍﾟﾎﾟ".utf16)
    let iterationMixed = Array("人々abc".utf16)
    let doubleIteration = Array("々々".utf16)
    let cjkExtensionG = Array("𰻞𰻞麺".utf16)
    let nfcHangul = Array("한글".utf16)
    let nfdHangul = Array("한글".decomposedStringWithCanonicalMapping.utf16)

    // Act
    let halfwidthVoicedStats = EditorDocumentStatisticsTracker.measure(units: halfwidthVoiced)
    let halfwidthSeriesStats = EditorDocumentStatisticsTracker.measure(units: halfwidthSeries)
    let iterationMixedStats = EditorDocumentStatisticsTracker.measure(units: iterationMixed)
    let doubleIterationStats = EditorDocumentStatisticsTracker.measure(units: doubleIteration)
    let cjkExtensionGStats = EditorDocumentStatisticsTracker.measure(units: cjkExtensionG)
    let nfcHangulStats = EditorDocumentStatisticsTracker.measure(units: nfcHangul)
    let nfdHangulStats = EditorDocumentStatisticsTracker.measure(units: nfdHangul)

    // Assert
    #expect(halfwidthVoicedStats.wordCount == 1)
    #expect(halfwidthSeriesStats.wordCount == 5)
    #expect(iterationMixedStats.wordCount == 3)
    #expect(doubleIterationStats.wordCount == 2)
    #expect(cjkExtensionGStats.wordCount == 3)
    #expect(nfcHangulStats.wordCount == 2)
    #expect(nfdHangulStats.wordCount == 2)
  }

  @Test func inlineCompletion_PairedDelimiterTrigger_RejectsClosedPairsAndMatchesNewOpen() throws {
    // Arrange
    let dollarTrigger = EditorInlineTrigger(
      prefix: "$",
      requiresLineStart: false,
      requiresLeadingBoundary: false,
      allowsWhitespaceInQuery: true,
      allowsInsideCode: false,
      terminator: "$")
    let boundedDollarTrigger = EditorInlineTrigger(
      prefix: "$",
      requiresLineStart: false,
      requiresLeadingBoundary: true,
      allowsWhitespaceInQuery: true,
      allowsInsideCode: false,
      terminator: "$")

    let closedModel = Self.makeModel(markdown: "$x$")
    closedModel.setCaret(TextPosition(paragraph: 0, offset: 3))

    let closedWithTrailingModel = Self.makeModel(markdown: "$x$ plus ")
    closedWithTrailingModel.setCaret(TextPosition(paragraph: 0, offset: 9))

    let secondOpenModel = Self.makeModel(markdown: "$x$ $y")
    secondOpenModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    let boundedClosedModel = Self.makeModel(markdown: "$x $ more")
    boundedClosedModel.setCaret(TextPosition(paragraph: 0, offset: 9))

    let inlineCodeDelimiterModel = Self.makeModel(markdown: "Use `$` for math: $alpha")
    inlineCodeDelimiterModel.setCaret(
      TextPosition(paragraph: 0, offset: inlineCodeDelimiterModel.document.paragraphs[0].length))

    // Act
    let closedMatch = EditorInlineCompletionOperations.match(
      for: [dollarTrigger], in: closedModel, documentID: Self.docID)
    let closedTrailingMatch = EditorInlineCompletionOperations.match(
      for: [dollarTrigger], in: closedWithTrailingModel, documentID: Self.docID)
    let secondOpenMatch = EditorInlineCompletionOperations.match(
      for: [dollarTrigger], in: secondOpenModel, documentID: Self.docID)
    let boundedClosedMatch = EditorInlineCompletionOperations.match(
      for: [boundedDollarTrigger], in: boundedClosedModel, documentID: Self.docID)
    let inlineCodeDelimiterMatch = EditorInlineCompletionOperations.match(
      for: [dollarTrigger], in: inlineCodeDelimiterModel, documentID: Self.docID)

    // Assert
    #expect(closedMatch == nil)
    #expect(closedTrailingMatch == nil)
    let matchedSecond = try #require(secondOpenMatch)
    #expect(matchedSecond.query == "y")
    #expect(matchedSecond.triggerRange == 4..<6)
    #expect(boundedClosedMatch == nil)
    let matchedAfterCode = try #require(inlineCodeDelimiterMatch)
    #expect(matchedAfterCode.query == "alpha")
  }

  @Test func insertionCoordinator_ItemsPreflight_BlocksTableAndCodeAndAllowsAlertEscape() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let tableModel = Self.makeModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    let tableAnchor = EditorInsertionCoordinator.capture(
      from: tableModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 0))
    let textThenAttachment: EditorInsertionPayload = .items([
      .text("lead"),
      .attachment(source: "![photo](https://example.com/a.png)"),
    ])
    let markdownThenAttachment: EditorInsertionPayload = .items([
      .markdown("lead"),
      .attachment(source: "![photo](https://example.com/a.png)"),
    ])
    let alertModel = Self.makeModel(markdown: "> [!NOTE]\n> Body")
    let alertAnchor = EditorInsertionCoordinator.capture(
      from: alertModel, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 0))

    // Act
    let tableTextPreflight = EditorInsertionCoordinator.preflightRejection(
      for: textThenAttachment, at: tableAnchor, in: tableModel, adapters: adapters)
    let tableMarkdownPreflight = EditorInsertionCoordinator.preflightRejection(
      for: markdownThenAttachment, at: tableAnchor, in: tableModel, adapters: adapters)
    let tableOutcome = EditorInsertionCoordinator.apply(
      markdownThenAttachment, at: tableAnchor, in: tableModel, documentID: Self.docID,
      adapters: adapters)
    let alertPreflight = EditorInsertionCoordinator.preflightRejection(
      for: textThenAttachment, at: alertAnchor, in: alertModel, adapters: adapters)
    let alertOutcome = EditorInsertionCoordinator.apply(
      textThenAttachment, at: alertAnchor, in: alertModel, documentID: Self.docID,
      adapters: adapters)

    // Assert
    #expect(tableTextPreflight == .unsupportedContext)
    #expect(tableMarkdownPreflight == .unsupportedContext)
    #expect(tableOutcome == .rejected(.unsupportedContext))
    #expect(alertPreflight == nil)
    #expect(alertOutcome == .applied)
  }

  @Test
  func insertionCoordinator_MarkdownInTableCell_SanitizesMultilineBlockAndTabWithoutBreakingTable()
  {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let multilineModel = Self.makeModel(markdown: source)
    let multilineAnchor = EditorInsertionCoordinator.capture(
      from: multilineModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    let blankLineModel = Self.makeModel(markdown: source)
    let blankLineAnchor = EditorInsertionCoordinator.capture(
      from: blankLineModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    let multiBulletModel = Self.makeModel(markdown: source)
    let multiBulletAnchor = EditorInsertionCoordinator.capture(
      from: multiBulletModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 0))

    let linkModel = Self.makeModel(markdown: source)
    let linkAnchor = EditorInsertionCoordinator.capture(
      from: linkModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    let ruleModel = Self.makeModel(markdown: source)
    let ruleAnchor = EditorInsertionCoordinator.capture(
      from: ruleModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    let tabModel = Self.makeModel(markdown: source)
    let tabAnchor = EditorInsertionCoordinator.capture(
      from: tabModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    // Act
    let multilineOutcome = EditorInsertionCoordinator.apply(
      .markdown("line1\nline2"), at: multilineAnchor, in: multilineModel, documentID: Self.docID)
    let blankLineOutcome = EditorInsertionCoordinator.apply(
      .markdown("line1\n\nline2"), at: blankLineAnchor, in: blankLineModel, documentID: Self.docID)
    let multiBulletOutcome = EditorInsertionCoordinator.apply(
      .markdown("- **first**\n- **second**"), at: multiBulletAnchor, in: multiBulletModel,
      documentID: Self.docID)
    let linkOutcome = EditorInsertionCoordinator.apply(
      .markdown("[docs](https://example.com)"), at: linkAnchor, in: linkModel,
      documentID: Self.docID)
    let ruleOutcome = EditorInsertionCoordinator.apply(
      .markdown("---"), at: ruleAnchor, in: ruleModel, documentID: Self.docID)
    let tabOutcome = EditorInsertionCoordinator.apply(
      .markdown("x\ty"), at: tabAnchor, in: tabModel, documentID: Self.docID)

    // Assert
    #expect(multilineOutcome == .applied)
    #expect(multilineModel.document.paragraphs[2].content.block.kind == .tableRow)
    #expect(
      multilineModel.document.exportMarkdown() == "| A | B |\n| --- | --- |\n| 1line1 line2 | 2 |")
    #expect(blankLineOutcome == .applied)
    #expect(
      blankLineModel.document.exportMarkdown() == "| A | B |\n| --- | --- |\n| 1line1 line2 | 2 |")
    #expect(multiBulletOutcome == .applied)
    #expect(multiBulletModel.document.paragraphs[2].content.block.kind == .tableRow)
    #expect(
      multiBulletModel.document.exportMarkdown()
        == "| A | B |\n| --- | --- |\n| **first** **second**1 | 2 |")
    #expect(linkOutcome == .applied)
    #expect(
      linkModel.document.exportMarkdown()
        == "| A | B |\n| --- | --- |\n| 1[docs](https://example.com) | 2 |")
    #expect(ruleOutcome == .applied)
    #expect(ruleModel.document.paragraphs[2].content.block.kind == .tableRow)
    #expect(ruleModel.document.exportMarkdown() == "| A | B |\n| --- | --- |\n| 1--- | 2 |")
    #expect(tabOutcome == .applied)
    #expect(tabModel.document.paragraphs[2].content.block.kind == .tableRow)
    #expect(tabModel.document.exportMarkdown() == "| A | B |\n| --- | --- |\n| 1x y | 2 |")
  }

  @Test(arguments: thousandsNumericSamples)
  func tabularParser_ThousandsGroupedNumbersOutsideTable_ReturnsNil(sample: NonTabularSample) {
    // Act
    let parsed = EditorTabularTextParser.parse(sample.text, insideTable: false)

    // Assert
    #expect(parsed == nil)
  }

  @Test func tabularParser_CompactNumericCSV_StillParsesAsCSV() {
    // Act
    let smallNumbers = EditorTabularTextParser.parse("1,2\n3,4", insideTable: false)
    let yearAndCount = EditorTabularTextParser.parse("2024,100\n2025,200", insideTable: false)
    let zeroPaddedIDs = EditorTabularTextParser.parse("001,200\n002,300", insideTable: false)
    let originCoords = EditorTabularTextParser.parse("0,100\n0,200", insideTable: false)

    // Assert
    #expect(
      smallNumbers == EditorParsedTabularText(format: .csv, rows: [["1", "2"], ["3", "4"]]))
    #expect(
      yearAndCount
        == EditorParsedTabularText(format: .csv, rows: [["2024", "100"], ["2025", "200"]]))
    #expect(
      zeroPaddedIDs
        == EditorParsedTabularText(format: .csv, rows: [["001", "200"], ["002", "300"]]))
    #expect(
      originCoords == EditorParsedTabularText(format: .csv, rows: [["0", "100"], ["0", "200"]]))
  }

  @Test func tabularParser_QuotedTabInsideCSV_ParsesAsCSVOutsideAndInsideTable() {
    // Arrange
    let input = "\"a\tb\",1\n\"c\td\",2"
    let midFieldQuoteInput = "5\" pipe,\"a\tb\"\n6\" pipe,\"c\td\""

    // Act
    let outside = EditorTabularTextParser.parse(input, insideTable: false)
    let inside = EditorTabularTextParser.parse(input, insideTable: true)
    let midFieldQuote = EditorTabularTextParser.parse(midFieldQuoteInput, insideTable: false)

    // Assert
    let expected = EditorParsedTabularText(format: .csv, rows: [["a\tb", "1"], ["c\td", "2"]])
    #expect(outside == expected)
    #expect(inside == expected)
    #expect(
      midFieldQuote
        == EditorParsedTabularText(
          format: .csv, rows: [["5\" pipe", "a\tb"], ["6\" pipe", "c\td"]]))
  }

  @Test(arguments: spacedQuotedCSVSamples)
  func tabularParser_SpacedQuotedCSVOutsideTable_ReturnsNil(sample: NonTabularSample) {
    // Act
    let parsed = EditorTabularTextParser.parse(sample.text, insideTable: false)

    // Assert
    #expect(parsed == nil)
  }

  @Test func pasteResolver_InsideTableDisabledWithCopiedPipeMarkdown_PrefersPlainText() {
    // Arrange
    let targetPos = TextPosition(paragraph: 2, offset: 0)

    // Act
    let resolution = EditorTablePasteResolver.resolve(
      fragmentData: nil,
      hasValidFragment: false,
      explicitMarkdown: "| 1 |\n| --- |",
      plainText: "1",
      htmlLines: [],
      isInsideTable: true,
      pastePosition: targetPos,
      tabularPasteMode: .disabled)

    // Assert
    #expect(resolution == .insertText("1"))
  }

  @Test func dropFallback_SchemeLessRelativeURL_ReturnsNil() throws {
    // Arrange
    let relativeURL = try #require(URL(string: "relative/path"))

    // Act
    let payload = EditorDropFallback.insertionPayload(for: [.url(relativeURL)])

    // Assert
    #expect(payload == nil)
  }

  // MARK: - Private methods

  private static func makeModel(markdown: String) -> EditorModel {
    let document = NoteDocument(source: markdown, codec: GFMMarkdownCodec())
    return EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
  }
}
