import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct TableColumnWidthAndScrollTests {
  // MARK: - Tests

  @Test func blockStyle_TableColumnWidths_NormalizesClampsAndStripsNonDelimiter() {
    // Arrange
    let nonDelimiter = BlockStyle(kind: .paragraph, tableColumnWidths: [120, 200])
    let allNil = BlockStyle(
      kind: .tableDelimiter(alignments: [.none, .none]),
      tableColumnWidths: [nil, nil])
    let invalidValues = BlockStyle(
      kind: .tableDelimiter(alignments: [.none, .none, .none, .none]),
      tableColumnWidths: [0, -20, .nan, .infinity])
    let clamped = BlockStyle(
      kind: .tableDelimiter(alignments: [.none, .none, .none, .none]),
      tableColumnWidths: [10, 120, 5_000, nil])

    // Act
    let nonDelimiterWidths = nonDelimiter.tableColumnWidths
    let allNilWidths = allNil.tableColumnWidths
    let invalidWidths = invalidValues.tableColumnWidths
    let clampedWidths = clamped.tableColumnWidths

    // Assert
    #expect(nonDelimiterWidths == nil)
    #expect(allNilWidths == nil)
    #expect(invalidWidths == nil)
    #expect(clampedWidths == [36, 120, 2_000, nil])
  }

  @Test func blockStyle_DirectMutationAndCodecs_NormalizeAndClampExtremeValuesSafely() throws {
    // Arrange
    var style = BlockStyle(kind: .tableDelimiter(alignments: [.none, .none, .none]))
    style.tableColumnWidths = [1e20, .nan, .infinity]
    let lines = [
      LineContent("A\tB\tC", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: style),
      LineContent("1\t2\t3", block: BlockStyle(kind: .tableRow)),
    ]
    let fragment = RichTextFragment(lines: lines)

    // Act
    let normalizedAfterMutation = style.tableColumnWidths
    let html = HTMLCodec().encode(lines, metadata: DefaultDocumentMetadata())
    let encodedFragment = try #require(fragment.encodedData())
    style.kind = .paragraph
    let clearedAfterKindChange = style.tableColumnWidths

    // Assert
    #expect(normalizedAfterMutation == [2_000, nil, nil])
    #expect(html.contains("<col style=\"width:2000px\" />"))
    #expect(!encodedFragment.isEmpty)
    #expect(clearedAfterKindChange == nil)
  }

  @Test func structureRules_WhenTableHeaderColumnsChange_ResizesDelimiterColumnWidths() {
    // Arrange
    let model = EditorModel(markdown: "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |")
    _ = EditorTableOperations.setColumnWidth(120, at: 0, inTableAt: 0, in: model)
    _ = EditorTableOperations.setColumnWidth(240, at: 2, inTableAt: 0, in: model)
    let headerID = model.document.paragraphs[0].id
    let widenedHeader = LineContent(
      text: Array("A\tB\tC\tD".utf16),
      block: BlockStyle(kind: .tableHeader))
    let narrowedHeader = LineContent(
      text: Array("A\tB".utf16),
      block: BlockStyle(kind: .tableHeader))

    // Act
    model.run(
      [.setContent(id: headerID, content: widenedHeader)], origin: .command, caretAfter: nil)
    let widenedWidths = model.document.paragraphs[1].content.block.tableColumnWidths
    model.run(
      [.setContent(id: headerID, content: narrowedHeader)], origin: .command, caretAfter: nil)
    let narrowedWidths = model.document.paragraphs[1].content.block.tableColumnWidths

    // Assert
    #expect(widenedWidths == [120, nil, 240, nil])
    #expect(narrowedWidths == [120, nil])
  }

  @Test func htmlCodec_TableWithColumnWidths_EmitsColgroupAndRoundTrips() {
    // Arrange
    let model = EditorModel(markdown: "| A | B | C |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |")
    _ = EditorTableOperations.setColumnWidth(120.4, at: 0, inTableAt: 0, in: model)
    _ = EditorTableOperations.setColumnWidth(260.6, at: 2, inTableAt: 0, in: model)
    let codec = HTMLCodec()

    // Act
    let html = codec.encode(model.document.contents, metadata: DefaultDocumentMetadata())
    let decoded = codec.decode(html)

    // Assert
    #expect(
      html.contains(
        "<colgroup>\n<col style=\"width:120px\" />\n<col />\n<col style=\"width:261px\" />\n</colgroup>\n"
      ))
    #expect(decoded.lines.count == 3)
    #expect(decoded.lines[1].block.tableColumnWidths == [120, nil, 261])
  }

  @Test func htmlDecoder_TableWithHeaderCellWidthFallback_ParsesColumnWidths() {
    // Arrange
    let html = """
      <table>
      <thead>
      <tr>
      <th style="width: 140px">Name</th>
      <th width="220">Detail</th>
      <th style="width: 50%">Percent</th>
      </tr>
      </thead>
      <tbody>
      <tr><td>A</td><td>B</td><td>C</td></tr>
      </tbody>
      </table>
      """
    let decoder = HTMLDecoder()

    // Act
    let lines = decoder.decode(html)

    // Assert
    #expect(lines.count == 3)
    #expect(lines[1].block.tableColumnWidths == [140, 220, nil])
  }

  @Test func richTextFragment_TableColumnWidthsAndLegacyJSON_RoundTripsAndStaysCompatible() throws {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    _ = EditorTableOperations.setColumnWidth(180, at: 0, inTableAt: 0, in: model)
    let fragment = RichTextFragment(lines: model.document.contents)
    let legacyJSON = """
      {"version":1,"lines":[{"text":[65,9,66],"spans":[],"block":{"kind":{"tableHeader":{}},"depth":0,"quote":0,"hardBreak":"none","isListContinuation":false}},{"text":[],"spans":[],"block":{"kind":{"tableDelimiter":{"alignments":["none","none"]}},"depth":0,"quote":0,"hardBreak":"none","isListContinuation":false}}]}
      """
    let legacyData = Data(legacyJSON.utf8)

    // Act
    let encoded = try #require(fragment.encodedData())
    let restored = try #require(RichTextFragment(data: encoded))
    let restoredLines = restored.toLineContents()
    let legacyFragment = try #require(RichTextFragment(data: legacyData))
    let legacyLines = legacyFragment.toLineContents()

    // Assert
    #expect(restoredLines[1].block.tableColumnWidths == [180, nil])
    #expect(legacyLines.count == 2)
    #expect(legacyLines[1].block.tableColumnWidths == nil)
  }

  @Test func markdownCodec_TableWithColumnWidths_OmitsWidthsAndPreservesGFM() {
    // Arrange
    let source = "| A | B |\n| :--- | ---: |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)

    // Act
    let outcome = EditorTableOperations.setColumnWidth(160, at: 0, inTableAt: 0, in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(outcome == .applied)
    #expect(exported == "| A | B |\n| :-- | --: |\n| 1 | 2 |")
    #expect(reloaded.paragraphs[1].content.block.tableColumnWidths == nil)
  }

  @Test func noteLayout_ExplicitColumnWidths_AppliesWidthAndWrapsNarrowColumn() throws {
    // Arrange
    let model = EditorModel(
      markdown:
        "| Header One | Header Two |\n| --- | --- |\n| Very long cell text that wraps | Short |")
    _ = EditorTableOperations.setColumnWidth(72, at: 0, inTableAt: 0, in: model)
    _ = EditorTableOperations.setColumnWidth(200, at: 1, inTableAt: 0, in: model)
    let layout = NoteLayout(width: 800, theme: .standard(dark: false, bodySize: 16))
    layout.update(model)

    // Act
    let headerLayout = layout.layout(0)
    let bodyLayout = layout.layout(2)
    let table = try #require(headerLayout.table)

    // Assert
    #expect(table.columnWidths == [72, 200])
    #expect(bodyLayout.lineCount > 2)
  }

  @Test func noteLayout_ScrollMode_PreservesColumnWidthsAndOffsetsCaretAndHit() throws {
    // Arrange
    let markdown = """
      | ColumnOneLongHeader | ColumnTwoLongHeader | ColumnThreeLongHeader | ColumnFourLongHeader |
      | :--- | :--- | :--- | :--- |
      | ValueAlphaLong | ValueBetaLong | ValueGammaLong | ValueDeltaLong |
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 16))
    layout.update(model)
    let wrapMaxOffset = layout.maxTableHorizontalOffset(forTableAt: 0)
    let headerID = model.document.paragraphs[0].id

    // Act
    layout.tableOverflowMode = .scroll
    layout.update(model)
    let scrollTable = try #require(layout.layout(0).table)
    let maxOffset = layout.maxTableHorizontalOffset(forTableAt: 0)
    let clampedOver = layout.setTableHorizontalOffset(maxOffset + 500, forTableAt: 0)
    let clampedNegative = layout.setTableHorizontalOffset(-40, forTableAt: 0)
    let targetOffset = min(80, maxOffset)
    let appliedOffset = layout.setTableHorizontalOffset(targetOffset, forTableAt: 0)
    let readBackOffset = layout.tableHorizontalOffset(forHeaderParagraphID: headerID)

    let cellRanges = TableSyntax.cellRanges(model.document.paragraphs[2].content.text)
    let secondCellPosition = TextPosition(paragraph: 2, offset: cellRanges[1].lowerBound)
    let scrolledCaret = layout.caretRect(secondCellPosition)
    let hitAfterScroll = layout.position(
      at: CGPoint(x: scrolledCaret.minX + 1, y: scrolledCaret.midY))
    let selectionRects = layout.selectionRects(
      from: TextPosition(paragraph: 2, offset: 0),
      to: TextPosition(paragraph: 2, offset: model.document.paragraphs[2].length),
      model: model)
    let visibleMinX = layout.padding
    let visibleMaxX = layout.width - layout.padding

    _ = layout.setTableHorizontalOffset(0, forTableAt: 0)
    let unscrolledCaret = layout.caretRect(secondCellPosition)

    // Assert
    #expect(wrapMaxOffset == 0)
    #expect(maxOffset > 0)
    #expect(scrollTable.totalWidth > layout.width - layout.padding * 2)
    #expect(clampedOver == maxOffset)
    #expect(clampedNegative == 0)
    #expect(appliedOffset == targetOffset)
    #expect(readBackOffset == targetOffset)
    #expect(abs((unscrolledCaret.minX - scrolledCaret.minX) - targetOffset) < 0.01)
    #expect(hitAfterScroll == secondCellPosition)
    #expect(!selectionRects.isEmpty)
    #expect(
      selectionRects.allSatisfy { $0.minX >= visibleMinX - 0.01 && $0.maxX <= visibleMaxX + 0.01 })
  }

  @Test func columnResizer_PreviewCommitAndCancel_UpdatesLayoutWithoutPollutingUndo() throws {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    let layout = NoteLayout(width: 600, theme: .standard(dark: false, bodySize: 16))
    layout.update(model)
    let resizer = EditorTableColumnResizer()
    let headerID = model.document.paragraphs[0].id
    let initialWidth = try #require(layout.layout(0).table?.columnWidths.first)

    // Act
    let previewOutcome = resizer.previewColumnWidth(
      220, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    let isPreviewingAfterPreview = resizer.isPreviewing(headerParagraphID: headerID)
    let previewedWidth = try #require(layout.layout(0).table?.columnWidths.first)
    let canUndoDuringPreview = model.history.canUndo
    let cancelOutcome = resizer.cancelPreview(forHeaderParagraphID: headerID, layout: layout)
    let isPreviewingAfterCancel = resizer.isPreviewing(headerParagraphID: headerID)
    let widthAfterCancel = try #require(layout.layout(0).table?.columnWidths.first)

    _ = resizer.previewColumnWidth(180, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    _ = resizer.previewColumnWidth(240, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    let commitOutcome = resizer.commitColumnWidth(
      240, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    let isPreviewingAfterCommit = resizer.isPreviewing(headerParagraphID: headerID)
    let committedWidth = try #require(layout.layout(0).table?.columnWidths.first)
    let storedWidths = EditorTableOperations.columnWidths(
      in: model, at: TextPosition(paragraph: 0, offset: 0))
    model.undo()
    layout.update(model)
    let widthsAfterUndo = EditorTableOperations.columnWidths(
      in: model, at: TextPosition(paragraph: 0, offset: 0))

    // Assert
    #expect(previewOutcome == .applied)
    #expect(isPreviewingAfterPreview)
    #expect(previewedWidth == 220)
    #expect(!canUndoDuringPreview)
    #expect(cancelOutcome == .applied)
    #expect(!isPreviewingAfterCancel)
    #expect(widthAfterCancel == initialWidth)
    #expect(commitOutcome == .applied)
    #expect(!isPreviewingAfterCommit)
    #expect(committedWidth == 240)
    #expect(storedWidths == [240, nil])
    #expect(widthsAfterUndo == [nil, nil])
  }

  @Test func columnResizer_FailedCommitAndDeletedTable_ClearsPreviewState() {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    let layout = NoteLayout(width: 600, theme: .standard(dark: false, bodySize: 16))
    layout.update(model)
    let resizer = EditorTableColumnResizer()

    // Act
    _ = resizer.previewColumnWidth(200, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    let readOnlyCommit = resizer.commitColumnWidth(
      200, atColumn: 0, inTableAt: 0, in: model, layout: layout, isReadOnly: true)
    let hasPreviewAfterFailedCommit = resizer.hasActivePreview

    _ = resizer.previewColumnWidth(200, atColumn: 0, inTableAt: 0, in: model, layout: layout)
    _ = EditorTableOperations.deleteTable(in: model)
    layout.update(model)
    resizer.cancelAllPreviews(layout: layout)
    let hasPreviewAfterCancelAll = resizer.hasActivePreview

    // Assert
    #expect(readOnlyCommit == .rejected(.readOnly))
    #expect(!hasPreviewAfterFailedCommit)
    #expect(!hasPreviewAfterCancelAll)
  }

  @Test func noteLayout_ScrollOffset_ClearsOnWrapAndClampsOnWidthIncrease() {
    // Arrange
    let markdown = """
      | ColumnOneLongHeader | ColumnTwoLongHeader | ColumnThreeLongHeader | ColumnFourLongHeader |
      | :--- | :--- | :--- | :--- |
      | ValueAlphaLong | ValueBetaLong | ValueGammaLong | ValueDeltaLong |
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 300, theme: .standard(dark: false, bodySize: 16))
    layout.tableOverflowMode = .scroll
    layout.update(model)
    let headerID = model.document.paragraphs[0].id
    let applied = layout.setTableHorizontalOffset(120, forTableAt: 0)

    // Act
    layout.setWidth(1_200)
    layout.update(model)
    let offsetAfterWiden = layout.tableHorizontalOffset(forHeaderParagraphID: headerID)

    layout.setWidth(300)
    layout.update(model)
    _ = layout.setTableHorizontalOffset(80, forTableAt: 0)
    layout.tableOverflowMode = .wrap
    layout.update(model)
    layout.tableOverflowMode = .scroll
    layout.update(model)
    let offsetAfterWrapRoundTrip = layout.tableHorizontalOffset(forHeaderParagraphID: headerID)

    // Assert
    #expect(applied > 0)
    #expect(offsetAfterWiden == 0)
    #expect(offsetAfterWrapRoundTrip == 0)
  }
}
