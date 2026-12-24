import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct TableWave2EdgeCaseTests {
  // MARK: - Tests

  @Test func tabularParser_CSVBoundariesQuotesAndDelimiters_AppliesExactRules() {
    // Arrange
    let exact40 = String(repeating: "a", count: 40)
    let over40 = String(repeating: "a", count: 41)

    // Act
    let midBlankCSV = EditorTabularTextParser.parse("a,b\n\nc,d", insideTable: false)
    let trailingBlankCSV = EditorTabularTextParser.parse("a,b\nc,d\n\n\n", insideTable: false)
    let quoted40Inside = EditorTabularTextParser.parse("\"\(exact40)\",b", insideTable: true)
    let quoted41Inside = EditorTabularTextParser.parse("\"\(over40)\",b", insideTable: true)
    let trailingGarbageAfterQuote = EditorTabularTextParser.parse(
      "\"hello\" extra,world", insideTable: true)
    let unclosedQuoteCSV = EditorTabularTextParser.parse("\"unclosed,b\nc,d", insideTable: false)
    let unclosedSecondColCSV = EditorTabularTextParser.parse(
      "a,b\nc,\"unclosed", insideTable: false)
    let unclosedSecondColInside = EditorTabularTextParser.parse(
      "\"ok\",\"unclosed\nc,d", insideTable: true)
    let setextLikeTSV = EditorTabularTextParser.parse("A | B\tC\n---", insideTable: true)
    let standaloneCRTSV = EditorTabularTextParser.parse("a\tb\rc\td", insideTable: false)
    let tabAndCommaMixed = EditorTabularTextParser.parse("a,1\tb,2\nc,3\td,4", insideTable: false)
    let singleColMultiRowQuotedTSV = EditorTabularTextParser.parse("\"a\tb\"\nc", insideTable: true)
    let emojiTSV = EditorTabularTextParser.parse("😀\t👨‍👩‍👧‍👦\n🚀\t✅", insideTable: false)

    // Assert
    #expect(midBlankCSV == nil)
    #expect(
      trailingBlankCSV == EditorParsedTabularText(format: .csv, rows: [["a", "b"], ["c", "d"]]))
    #expect(quoted40Inside == EditorParsedTabularText(format: .csv, rows: [[exact40, "b"]]))
    #expect(quoted41Inside == nil)
    #expect(trailingGarbageAfterQuote == nil)
    #expect(unclosedQuoteCSV == nil)
    #expect(unclosedSecondColCSV == nil)
    #expect(unclosedSecondColInside == nil)
    #expect(
      setextLikeTSV == EditorParsedTabularText(format: .tsv, rows: [["A | B", "C"], ["---", ""]]))
    #expect(
      standaloneCRTSV == EditorParsedTabularText(format: .tsv, rows: [["a", "b"], ["c", "d"]]))
    #expect(
      tabAndCommaMixed
        == EditorParsedTabularText(format: .tsv, rows: [["a,1", "b,2"], ["c,3", "d,4"]]))
    #expect(
      singleColMultiRowQuotedTSV == EditorParsedTabularText(format: .tsv, rows: [["a\tb"], ["c"]]))
    #expect(
      emojiTSV == EditorParsedTabularText(format: .tsv, rows: [["😀", "👨‍👩‍👧‍👦"], ["🚀", "✅"]]))
  }

  @Test func tabularParser_MalformedPipeTableLines_DistinguishesValidAndInvalidDelimiters() {
    // Arrange
    let colonOnlyDelimiter = "| A | B |\n| : | --- |"
    let letterInDelimiter = "| A | B |\n| --a | --- |"
    let missingPipeHeader = "A B\n| --- | --- |"
    let validAlignedPipeTable = "  | A | B |  \n  | :--- | ---: |  "

    // Act
    let isColonOnly = EditorTabularTextParser.isMarkdownPipeTable(colonOnlyDelimiter)
    let isLetterDelimiter = EditorTabularTextParser.isMarkdownPipeTable(letterInDelimiter)
    let isMissingPipe = EditorTabularTextParser.isMarkdownPipeTable(missingPipeHeader)
    let isValidAligned = EditorTabularTextParser.isMarkdownPipeTable(validAlignedPipeTable)

    // Assert
    #expect(!isColonOnly)
    #expect(!isLetterDelimiter)
    #expect(!isMissingPipe)
    #expect(isValidAligned)
  }

  @Test
  func
    clipboardFormatterAndSelection_HeaderOnlyMismatchedAlignmentsAndNegativeFactories_NormalizeSafely()
    throws
  {
    // Arrange
    let singleHeaderRow = [["Only"]]
    let specialRows = [["H1", "H2"], ["a\rb", "😀|pipe"]]

    // Act
    let headerOnlyData = EditorTableClipboardFormatter.format(
      rows: singleHeaderRow, includesHeaderRow: true, alignments: [.center, .right, .left])
    let shortAlignmentsData = EditorTableClipboardFormatter.format(
      rows: specialRows, includesHeaderRow: true, alignments: [.right])
    let roundTripped = try #require(
      EditorTabularTextParser.parse(shortAlignmentsData.plainTextTSV, insideTable: true))
    let negativeRowFactory = EditorTableCellSelection.row(
      -2, columnCount: -5, tableStartParagraph: -3)
    let negativeColFactory = EditorTableCellSelection.column(
      -4, rowCount: -1, tableStartParagraph: -6)

    // Assert
    #expect(!headerOnlyData.html.contains("<tbody>"))
    #expect(
      headerOnlyData.html
        == "<table><thead><tr><th style=\"text-align:center\">Only</th></tr></thead></table>")
    #expect(shortAlignmentsData.html.contains("<td style=\"text-align:right\">a<br>b</td>"))
    #expect(shortAlignmentsData.html.contains("<td>😀|pipe</td>"))
    #expect(shortAlignmentsData.markdown.contains("😀\\|pipe"))
    #expect(roundTripped.rows == [["H1", "H2"], ["a\nb", "😀|pipe"]])
    #expect(negativeRowFactory.tableStartParagraph == 0)
    #expect(negativeRowFactory.rowRange == 0...0)
    #expect(negativeRowFactory.columnRange == 0...0)
    #expect(negativeColFactory.tableStartParagraph == 0)
    #expect(negativeColFactory.rowRange == 0...0)
    #expect(negativeColFactory.columnRange == 0...0)
  }

  @Test func htmlDecoderAndCodec_ColSpanPriorityInvalidWidthsAndEdgeTables_ParseAndSanitize() {
    // Arrange
    let colSpanAndPriorityHTML = """
      <table>
      <colgroup>
      <col span="2" style="width: 110px !important" />
      <col span="0" style="width: 90px" />
      <col span="-3" style="width: 90px" />
      <col style="width: 10px" />
      <col style="width: 99999px" />
      </colgroup>
      <thead><tr><th style="width: 300px">A</th><th>B</th><th>C</th><th>D</th><th>E</th><th>F</th></tr></thead>
      <tbody><tr><td>1</td><td>2</td><td>3</td><td>4</td><td>5</td><td>6</td></tr></tbody>
      </table>
      """
    let directColAndInvalidWidthsHTML = """
      <table>
      <col style="width: 0px" />
      <col style="width: -50px" />
      <col style="width: NaNpx" />
      <col style="width: Infinitypx" />
      <col style="width: 10em" />
      <col style="width: auto" />
      <col style="width: 50%" />
      <col width="abc" />
      <thead><tr><th>1</th><th>2</th><th>3</th><th>4</th><th>5</th><th>6</th><th>7</th><th>8</th></tr></thead>
      <tbody><tr><td>a</td><td>b</td><td>c</td><td>d</td><td>e</td><td>f</td><td>g</td><td>h</td></tr></tbody>
      </table>
      """
    let headerOnlyHTML = "<table><thead><tr><th>Solo</th></tr></thead></table>"
    let shortWidthsLines = [
      LineContent("A\tB\tC", block: BlockStyle(kind: .tableHeader)),
      LineContent(
        block: BlockStyle(
          kind: .tableDelimiter(alignments: [.none, .none, .none]), tableColumnWidths: [120])),
      LineContent("1\t2\t3", block: BlockStyle(kind: .tableRow)),
    ]
    let orphanHeaderLines = [LineContent("Orphan", block: BlockStyle(kind: .tableHeader))]
    let decoder = HTMLDecoder()
    let codec = HTMLCodec()

    // Act
    let parsedPriority = decoder.decode(colSpanAndPriorityHTML)
    let parsedInvalid = decoder.decode(directColAndInvalidWidthsHTML)
    let parsedHeaderOnly = decoder.decode(headerOnlyHTML)
    let encodedShortWidths = codec.encode(shortWidthsLines, metadata: DefaultDocumentMetadata())
    let encodedOrphan = codec.encode(orphanHeaderLines, metadata: DefaultDocumentMetadata())

    // Assert
    #expect(parsedPriority[1].block.tableColumnWidths == [110, 110, 90, 90, 36, 2_000])
    #expect(parsedInvalid[1].block.tableColumnWidths == nil)
    #expect(parsedHeaderOnly.count == 2)
    #expect(parsedHeaderOnly[0].block.kind == .tableHeader)
    #expect(
      encodedShortWidths.contains(
        "<colgroup>\n<col style=\"width:120px\" />\n<col />\n<col />\n</colgroup>\n"))
    #expect(!encodedOrphan.contains("<colgroup>"))
  }

  @Test func blockStyleAndFragment_BoundaryWidthsAndCraftedJSON_ClampAndRejectUnknownVersion()
    throws
  {
    // Arrange
    let exactBounds = BlockStyle(
      kind: .tableDelimiter(alignments: [.none, .none, .none, .none]),
      tableColumnWidths: [36, 2_000, -.infinity, nil])
    let emptyWidths = BlockStyle(
      kind: .tableDelimiter(alignments: [.none]), tableColumnWidths: [])
    let craftedOutOfBoundsJSON = """
      {"version":1,"lines":[{"text":[65,9,66],"spans":[],"block":{"kind":{"tableHeader":{}},"depth":0,"quote":0,"hardBreak":"none","isListContinuation":false}},{"text":[],"spans":[],"block":{"kind":{"tableDelimiter":{"alignments":["none","none"]}},"depth":0,"quote":0,"hardBreak":"none","isListContinuation":false,"tableColumnWidths":[5,99999]}}]}
      """
    let futureVersionJSON = """
      {"version":2,"lines":[]}
      """

    // Act
    let craftedFragment = try #require(RichTextFragment(data: Data(craftedOutOfBoundsJSON.utf8)))
    let craftedLines = craftedFragment.toLineContents()
    let futureFragment = RichTextFragment(data: Data(futureVersionJSON.utf8))

    // Assert
    #expect(exactBounds.tableColumnWidths == [36, 2_000, nil, nil])
    #expect(emptyWidths.tableColumnWidths == nil)
    #expect(craftedLines[1].block.tableColumnWidths == [36, 2_000])
    #expect(futureFragment == nil)
  }

  @Test func noteLayout_ScrollGuardsOffscreenClipsPreviewShrinkAndCollapsedTable_BehaveSafely()
    throws
  {
    // Arrange
    let markdown = """
      # Section

      | ColumnAlphaLong | ColumnBetaLong | ColumnGammaLong | ColumnDeltaLong |
      | :--- | :--- | :--- | :--- |
      | ValueAlphaLong | ValueBetaLong | ValueGammaLong | ValueDeltaLong |
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 280, theme: .standard(dark: false, bodySize: 16))
    layout.tableOverflowMode = .scroll
    layout.update(model)
    let headerID = model.document.paragraphs[2].id
    let maxOffset = layout.maxTableHorizontalOffset(forTableAt: 2)

    // Act
    let nanOffset = layout.setTableHorizontalOffset(.nan, forTableAt: 2)
    let posInfOffset = layout.setTableHorizontalOffset(.infinity, forTableAt: 2)
    let negInfOffset = layout.setTableHorizontalOffset(-.infinity, forTableAt: 2)
    let invalidIndexOffset = layout.setTableHorizontalOffset(50, forTableAt: 99)
    let unknownHeaderIDOffset = layout.tableHorizontalOffset(forHeaderParagraphID: 999_999)

    _ = layout.setTableHorizontalOffset(maxOffset, forTableAt: 2)
    let scrolledGeometry = try #require(layout.tableControlGeometry(forTableAt: 2))
    let firstColCellWidthWhenScrolledEnd = scrolledGeometry.cellRects[0][0].width
    let firstColHandleWidthWhenScrolledEnd = scrolledGeometry.columnHandleRects[0].width
    let firstColBoundaryWidthWhenScrolledEnd = scrolledGeometry.columnBoundaryRects[0].width
    let offscreenSelectionRects = layout.selectionRects(
      from: TextPosition(paragraph: 4, offset: 0),
      to: TextPosition(paragraph: 4, offset: 5),
      model: model)
    let hitBeforeLeftEdge = layout.position(
      at: CGPoint(x: 0, y: scrolledGeometry.cellRects[1][3].midY))

    layout.setPreviewTableColumnWidths(
      [40, 40, 40, 40], forHeaderParagraphID: headerID, visibleRect: nil)
    let offsetAfterPreviewShrink = layout.tableHorizontalOffset(forHeaderParagraphID: headerID)
    layout.setPreviewTableColumnWidths(nil, forHeaderParagraphID: headerID, visibleRect: nil)

    let bodyIDs = layout.headingBodyParagraphIDs(forHeadingAt: 0, in: model.document)
    _ = layout.setCollapsed(
      true, paragraphIDs: bodyIDs, visible: CGRect(x: 0, y: 0, width: 280, height: 400))
    let collapsedGeometry = layout.tableControlGeometry(forTableAt: 2)

    // Assert
    #expect(maxOffset > 0)
    #expect(nanOffset == 0)
    #expect(posInfOffset == 0)
    #expect(negInfOffset == 0)
    #expect(invalidIndexOffset == 0)
    #expect(unknownHeaderIDOffset == 0)
    #expect(firstColCellWidthWhenScrolledEnd == 0)
    #expect(firstColHandleWidthWhenScrolledEnd == 0)
    #expect(firstColBoundaryWidthWhenScrolledEnd == 0)
    #expect(offscreenSelectionRects.isEmpty)
    #expect(hitBeforeLeftEdge.paragraph == 4)
    #expect(hitBeforeLeftEdge.offset > 0)
    #expect(offsetAfterPreviewShrink == 0)
    #expect(collapsedGeometry == nil)
  }

  @Test func noteLayout_QuotedScrollPartialExplicitWidthAndStackedTable_HandleGeometry() throws {
    // Arrange
    let quotedWide = """
      > | ColumnAlphaLong | ColumnBetaLong | ColumnGammaLong |
      > | --- | --- | --- |
      > | ValueAlphaLong | ValueBetaLong | ValueGammaLong |
      """
    let quotedModel = EditorModel(markdown: quotedWide)
    let quotedLayout = NoteLayout(width: 260, theme: .standard(dark: false, bodySize: 16))
    quotedLayout.tableOverflowMode = .scroll
    quotedLayout.update(quotedModel)

    let partialModel = EditorModel(
      markdown:
        "| HeaderOne | HeaderTwo |\n| --- | --- |\n| Long wrapping content inside first column | Unconstrained wide column text |"
    )
    _ = EditorTableOperations.setColumnWidth(80, at: 0, inTableAt: 0, in: partialModel)
    let partialLayout = NoteLayout(width: 220, theme: .standard(dark: false, bodySize: 16))
    partialLayout.tableOverflowMode = .scroll
    partialLayout.update(partialModel)

    let stackedModel = EditorModel(
      markdown: "| A | B | C | D | E |\n| --- | --- | --- | --- | --- |\n| 1 | 2 | 3 | 4 | 5 |")
    let stackedLayout = NoteLayout(width: 100, theme: .standard(dark: false, bodySize: 16))
    stackedLayout.tableOverflowMode = .wrap
    stackedLayout.update(stackedModel)

    // Act
    let quotedMaxScroll = quotedLayout.maxTableHorizontalOffset(forTableAt: 0)
    let partialWidths = try #require(partialLayout.tableColumnWidths(forTableAt: 0))
    let stackedGeometry = try #require(stackedLayout.tableControlGeometry(forTableAt: 0))

    // Assert
    #expect(quotedMaxScroll > 0)
    #expect(partialWidths[0] == 80)
    #expect(partialWidths[1] > 80)
    #expect(stackedGeometry.columnHandleRects.allSatisfy { $0.width == 0 })
    #expect(stackedGeometry.columnBoundaryRects.allSatisfy { $0.width == 0 })
  }

  @Test func structureRules_ShrinkingHeaderToUnsetColumns_ClearsTableColumnWidthsToNil() {
    // Arrange
    let model = EditorModel(markdown: "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |")
    _ = EditorTableOperations.setColumnWidth(240, at: 2, inTableAt: 0, in: model)
    let headerID = model.document.paragraphs[0].id
    let narrowedHeader = LineContent(
      text: Array("A\tB".utf16), block: BlockStyle(kind: .tableHeader))

    // Act
    model.run(
      [.setContent(id: headerID, content: narrowedHeader)], origin: .command, caretAfter: nil)
    let widthsAfterShrink = model.document.paragraphs[1].content.block.tableColumnWidths

    // Assert
    #expect(widthsAfterShrink == nil)
  }

  @Test func columnResizer_GuardsSingleTableDeleteLeakAndColumnCountChange_MaintainCleanState()
    throws
  {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    let layout = NoteLayout(width: 600, theme: .standard(dark: false, bodySize: 16))
    layout.update(model)
    let resizer = EditorTableColumnResizer()
    let headerID = model.document.paragraphs[0].id
    let originalWidth = try #require(layout.tableColumnWidths(forTableAt: 0)?.first)

    // Act
    let readOnlyPreview = resizer.previewColumnWidth(
      120, atColumn: 0, inTableAt: 0, in: model, layout: layout, isReadOnly: true)
    model.setMarked("あ", selected: 1..<1)
    let composingPreview = resizer.previewColumnWidth(
      120, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    let composingCommit = resizer.commitColumnWidth(
      120, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    model.cancelComposition()
    let badParagraphPreview = resizer.previewColumnWidth(
      120, atColumn: 0, inTableAt: 99, in: model, layout: layout)
    let badColumnPreview = resizer.previewColumnWidth(
      120, atColumn: 5, inTableAt: 0, in: model, layout: layout)
    let nanWidthPreview = resizer.previewColumnWidth(
      .nan, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    let zeroWidthPreview = resizer.previewColumnWidth(
      0, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    let cancelNoActive = resizer.cancelPreview(forHeaderParagraphID: headerID, layout: layout)

    _ = resizer.previewColumnWidth(240, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    _ = EditorTableOperations.appendColumn(inTableAt: 0, in: model)
    layout.update(model)
    let previewAfterColChange = resizer.previewColumnWidth(
      260, atColumn: 2, inTableAt: 0, in: model, layout: layout)
    let widthsAfterColChangePreview = try #require(layout.tableColumnWidths(forTableAt: 0))

    let resetCommit = resizer.commitColumnWidth(
      nil, atColumn: 0, inTableAt: 0, in: model, layout: layout)

    _ = resizer.previewColumnWidth(300, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    _ = EditorTableOperations.deleteTable(in: model)
    layout.update(model)
    let insertedAfterDelete = EditorTableOperations.paste([["X", "Y"], ["1", "2"]], in: model)
    layout.update(model)
    let reinsertedFirstWidth = try #require(layout.tableColumnWidths(forTableAt: 0)?.first)
    let previewSecondColAfterReuse = resizer.previewColumnWidth(
      180, atColumn: 1, inTableAt: 0, in: model, layout: layout)
    let widthsAfterReusePreview = try #require(layout.tableColumnWidths(forTableAt: 0))

    let multiTableModel = EditorModel(
      markdown: "| T1A | T1B |\n| --- | --- |\n| 1 | 2 |\n\n| T2A | T2B |\n| --- | --- |\n| 3 | 4 |"
    )
    let multiLayout = NoteLayout(width: 600, theme: .standard(dark: false, bodySize: 16))
    multiLayout.update(multiTableModel)
    let multiResizer = EditorTableColumnResizer()
    let table1HeaderID = multiTableModel.document.paragraphs[0].id
    let table2HeaderID = multiTableModel.document.paragraphs[4].id
    _ = multiResizer.previewColumnWidth(
      210, atColumn: 0, inTableAt: 0, in: multiTableModel, layout: multiLayout)
    _ = multiResizer.previewColumnWidth(
      250, atColumn: 0, inTableAt: 4, in: multiTableModel, layout: multiLayout)
    multiTableModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    _ = EditorTableOperations.deleteTable(in: multiTableModel)
    multiLayout.update(multiTableModel)
    let table1PreviewAfterDelete = multiLayout.hasPreviewTableColumnWidths(
      forHeaderParagraphID: table1HeaderID)
    let table2PreviewPreserved = multiLayout.hasPreviewTableColumnWidths(
      forHeaderParagraphID: table2HeaderID)

    // Assert
    #expect(readOnlyPreview == .rejected(.readOnly))
    #expect(composingPreview == .rejected(.composing))
    #expect(composingCommit == .rejected(.composing))
    #expect(badParagraphPreview == .rejected(.invalidRange))
    #expect(badColumnPreview == .rejected(.invalidRange))
    #expect(nanWidthPreview == .rejected(.invalidRange))
    #expect(zeroWidthPreview == .rejected(.invalidRange))
    #expect(cancelNoActive == .rejected(.noChange))
    #expect(previewAfterColChange == .applied)
    #expect(widthsAfterColChangePreview.count == 3)
    #expect(widthsAfterColChangePreview[2] == 260)
    #expect(resetCommit == .rejected(.noChange))
    #expect(insertedAfterDelete == .applied)
    #expect(abs(reinsertedFirstWidth - originalWidth) < 2)
    #expect(previewSecondColAfterReuse == .applied)
    #expect(widthsAfterReusePreview[0] != 300)
    #expect(widthsAfterReusePreview[1] == 180)
    #expect(!table1PreviewAfterDelete)
    #expect(table2PreviewPreserved)
  }

  @Test func tableOperations_EdgeTablesReverseMovesQuotedAndCodePaste_RespectBoundsAndContext() {
    // Arrange
    let headerOnlyModel = EditorModel(markdown: "| Solo |\n| --- |")
    let multiModel = EditorModel(
      markdown: "| H1 | H2 | H3 |\n| :--- | :---: | ---: |\n| 😀a | b | c |\n| d | e | f |")
    let quotedModel = EditorModel(markdown: "> | A | B |\n> | --- | --- |\n> | 1 | 2 |")
    let codeModel = EditorModel(markdown: "```swift\nlet x = 1\n```")
    codeModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let headerOnlyAppendRow = EditorTableOperations.appendRow(inTableAt: 0, in: headerOnlyModel)
    let headerOnlyAppendCol = EditorTableOperations.appendColumn(inTableAt: 0, in: headerOnlyModel)
    let headerOnlyMoveCol = EditorTableOperations.moveColumn(
      from: 0, to: 1, inTableAt: 0, in: headerOnlyModel)

    multiModel.setCaret(TextPosition(paragraph: 2, offset: 2))
    let reverseMoveCol = EditorTableOperations.moveColumn(
      from: 2, to: 0, inTableAt: 0, in: multiModel)
    let reverseMoveRow = EditorTableOperations.moveRow(
      from: 2, to: 1, inTableAt: 0, in: multiModel)
    let setWidthOnDelimiter = EditorTableOperations.setColumnWidth(
      140, at: 0, inTableAt: 1, in: multiModel)
    let invalidClearRect = EditorTableOperations.clearCellRect(
      in: multiModel, tableStartParagraph: 0, rowRange: 0...9, columnRange: 0...1)
    let invalidReadRect = EditorTableOperations.readCellRect(
      in: multiModel, tableStartParagraph: 0, rowRange: 0...1, columnRange: 0...9)

    let quotedAppendRow = EditorTableOperations.appendRow(inTableAt: 0, in: quotedModel)
    let quotedAppendCol = EditorTableOperations.appendColumn(inTableAt: 0, in: quotedModel)

    let pasteInCode = EditorTableOperations.paste([["A", "B"], ["1", "2"]], in: codeModel)
    codeModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    let pasteInFence = EditorTableOperations.paste([["A", "B"], ["1", "2"]], in: codeModel)

    // Assert
    #expect(headerOnlyAppendRow == .applied)
    #expect(headerOnlyAppendCol == .applied)
    #expect(headerOnlyMoveCol == .applied)
    #expect(reverseMoveCol == .applied)
    #expect(multiModel.document.paragraphs[0].content.string == "H3\tH1\tH2")
    #expect(reverseMoveRow == .applied)
    #expect(multiModel.document.paragraphs[2].content.string == "f\td\te")
    #expect(setWidthOnDelimiter == .applied)
    #expect(invalidClearRect == .rejected(.invalidRange))
    #expect(invalidReadRect == nil)
    #expect(quotedAppendRow == .applied)
    #expect(quotedAppendCol == .applied)
    #expect(quotedModel.document.paragraphs[3].content.block.quote == 1)
    #expect(pasteInCode == .rejected(.unsupportedContext))
    #expect(pasteInFence == .rejected(.unsupportedContext))
  }
}
