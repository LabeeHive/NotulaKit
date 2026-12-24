import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorTablePasteTests {
  // MARK: - Properties

  private static let documentID = UUID(
    uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x03, 0x01))
  private static let otherDocumentID = UUID(
    uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x03, 0x02))

  // MARK: - Tests

  @Test func paste_AtAnchorInsideTableIndependentOfCaret_OverwritesTargetAndSupportsSingleUndoRedo()
  {
    // Arrange
    let source = "冒頭\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |\n\n末尾"
    let model = EditorModel(markdown: source)
    let targetOffset = TableSyntax.cellRanges(model.document.paragraphs[4].content.text)[1]
      .lowerBound
    let targetPosition = TextPosition(paragraph: 4, offset: targetOffset)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.documentID, at: targetPosition)
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let grid = [
      ["X", "Y"],
      ["Z", "W"],
    ]

    // Act
    let plan = EditorTableOperations.planPaste(
      grid, at: anchor, documentID: Self.documentID, in: model)
    let outcome = EditorTableOperations.paste(
      grid, at: anchor, documentID: Self.documentID, in: model)
    let afterPaste = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: afterPaste)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    let caretAfterUndo = model.caret
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(plan.canApply == true)
    #expect(plan.requiredAdditionalRows == 0)
    #expect(plan.requiredAdditionalColumns == 1)
    #expect(outcome == .applied)
    #expect(cellTexts(in: reloaded.paragraphs[2].content) == ["A", "B", ""])
    #expect(cellTexts(in: reloaded.paragraphs[4].content) == ["1", "X", "Y"])
    #expect(cellTexts(in: reloaded.paragraphs[5].content) == ["3", "Z", "W"])
    #expect(reloaded.paragraphs[0].content.string == "冒頭")
    #expect(reloaded.paragraphs[7].content.string == "末尾")
    #expect(afterUndo == source)
    #expect(caretAfterUndo == TextPosition(paragraph: 0, offset: 1))
    #expect(afterRedo == afterPaste)
  }

  @Test func paste_AtAnchorOutsideTableIndependentOfCaret_InsertsAtAnchorWithSingleUndoRedo() {
    // Arrange
    let source = "段落1\n\n段落2"
    let model = EditorModel(markdown: source)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.documentID, at: TextPosition(paragraph: 0, offset: 3))
    model.setCaret(TextPosition(paragraph: 2, offset: 3))
    let grid = [["項目", "値"], ["a", "1"]]

    // Act
    let outcome = EditorTableOperations.paste(
      grid, at: anchor, documentID: Self.documentID, in: model)
    let afterPaste = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: afterPaste)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterPaste == "段落1\n\n| 項目 | 値 |\n| --- | --- |\n| a | 1 |\n\n段落2")
    #expect(reloaded.paragraphs[2].content.block.kind == .tableHeader)
    #expect(reloaded.paragraphs[4].content.block.kind == .tableRow)
    #expect(RoundTrip.problems(model: model.document.contents, exported: afterPaste).isEmpty)
    #expect(afterUndo == source)
    #expect(afterRedo == afterPaste)
  }

  @Test func paste_AtExplicitPositionIndependentOfCaret_UpdatesPositionAndRejectsOutOfRange() {
    // Arrange
    let source = "| H1 | H2 |\n| --- | --- |\n| r1 | r2 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let targetOffset = TableSyntax.cellRanges(model.document.paragraphs[2].content.text)[1]
      .lowerBound

    // Act
    let outOfRangeOutcome = EditorTableOperations.paste(
      [["x"]], at: TextPosition(paragraph: 99, offset: 0), in: model)
    let appliedOutcome = EditorTableOperations.paste(
      [["updated"]], at: TextPosition(paragraph: 2, offset: targetOffset), in: model)
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(outOfRangeOutcome == .rejected(.invalidRange))
    #expect(appliedOutcome == .applied)
    #expect(exported == "| H1 | H2 |\n| --- | --- |\n| r1 | updated |")
  }

  @Test func paste_WithStaleRevisionOrWrongDocumentID_RejectsWithoutMutation() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.documentID, at: TextPosition(paragraph: 2, offset: 0))

    // Act
    let wrongDocOutcome = EditorTableOperations.paste(
      [["x"]], at: anchor, documentID: Self.otherDocumentID, in: model)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("!")
    let afterEdit = model.document.exportMarkdown()
    let staleOutcome = EditorTableOperations.paste(
      [["x"]], at: anchor, documentID: Self.documentID, in: model)

    // Assert
    #expect(wrongDocOutcome == .rejected(.inactiveDocument))
    #expect(staleOutcome == .rejected(.staleRevision))
    #expect(model.document.exportMarkdown() == afterEdit)
  }

  @Test func readCells_OnExistingTable_ReturnsExactMatrixAndPadsOutOfBoundsWithEmptyStrings() {
    // Arrange
    let source = "| H1 | H2 |\n| --- | --- |\n| a |  |\n| b | c |"
    let model = EditorModel(markdown: source)
    let secondColOffset = TableSyntax.cellRanges(model.document.paragraphs[0].content.text)[1]
      .lowerBound
    let headerAnchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.documentID, at: TextPosition(paragraph: 0, offset: 0))
    let bodyAnchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.documentID,
      at: TextPosition(paragraph: 2, offset: secondColOffset))

    // Act
    let fromHeader = EditorTableOperations.readCells(
      in: model, at: headerAnchor, documentID: Self.documentID, rowCount: 3, columnCount: 2)
    let fromBodyExpanded = EditorTableOperations.readCells(
      in: model, at: bodyAnchor, documentID: Self.documentID, rowCount: 3, columnCount: 2)
    let zeroSize = EditorTableOperations.readCells(
      in: model, at: headerAnchor, documentID: Self.documentID, rowCount: 0, columnCount: 2)
    let negativeSize = EditorTableOperations.readCells(
      in: model, at: headerAnchor, documentID: Self.documentID, rowCount: -1, columnCount: 2)

    // Assert
    #expect(fromHeader == [["H1", "H2"], ["a", ""], ["b", "c"]])
    #expect(fromBodyExpanded == [["", ""], ["c", ""], ["", ""]])
    #expect(zeroSize == [])
    #expect(negativeSize == nil)
  }

  @Test func readCells_OutsideTableOnDelimiterOrInvalidAnchor_ReturnsNil() {
    // Arrange
    let model = EditorModel(markdown: "本文\n\n| A | B |\n| --- | --- |\n| 1 | 2 |")
    let validAnchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.documentID, at: TextPosition(paragraph: 4, offset: 0))

    // Act
    let onParagraph = EditorTableOperations.readCells(
      in: model, at: TextPosition(paragraph: 0, offset: 0), rowCount: 1, columnCount: 1)
    let onDelimiter = EditorTableOperations.readCells(
      in: model, at: TextPosition(paragraph: 3, offset: 0), rowCount: 1, columnCount: 1)
    let wrongDoc = EditorTableOperations.readCells(
      in: model, at: validAnchor, documentID: Self.otherDocumentID, rowCount: 1, columnCount: 1)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("x")
    let staleAnchor = EditorTableOperations.readCells(
      in: model, at: validAnchor, documentID: Self.documentID, rowCount: 1, columnCount: 1)

    // Assert
    #expect(onParagraph == nil)
    #expect(onDelimiter == nil)
    #expect(wrongDoc == nil)
    #expect(staleAnchor == nil)
  }

  @Test func paste_WithHasHeaderRowFalse_CreatesBlankHeaderAndBodyRowsAndRoundTrips() {
    // Arrange
    let model = EditorModel(markdown: "")
    let grid = [
      ["10", "20"],
      ["30", "40"],
    ]

    // Act
    let outcome = EditorTableOperations.paste(grid, hasHeaderRow: false, in: model)
    let coordAfter = EditorTableOperations.cellCoordinate(in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(coordAfter?.isHeader == false)
    #expect(coordAfter?.rowIndex == 1)
    #expect(coordAfter?.columnIndex == 0)
    #expect(exported == "|  |  |\n| --- | --- |\n| 10 | 20 |\n| 30 | 40 |")
    #expect(reloaded.count == 4)
    #expect(reloaded.paragraphs[0].content.block.kind == .tableHeader)
    #expect(cellTexts(in: reloaded.paragraphs[0].content) == ["", ""])
    #expect(cellTexts(in: reloaded.paragraphs[2].content) == ["10", "20"])
    #expect(cellTexts(in: reloaded.paragraphs[3].content) == ["30", "40"])
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
    #expect(afterUndo == "")
    #expect(afterRedo == exported)
  }

  @Test func paste_SingleColumnWithHasHeaderRowFalse_RoundTripsAsTable() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    let outcome = EditorTableOperations.paste([["only"]], hasHeaderRow: false, in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(outcome == .applied)
    #expect(exported == "|  |\n| --- |\n| only |")
    #expect(reloaded.paragraphs[0].content.block.kind == .tableHeader)
    #expect(reloaded.paragraphs[2].content.block.kind == .tableRow)
    #expect(cellTexts(in: reloaded.paragraphs[2].content) == ["only"])
  }

  @Test func paste_NewTableAfterParagraph_InsertsBlankLineSeparatorAndReimportsAsTable() {
    // Arrange
    let model = EditorModel(markdown: "導入段落")
    model.setCaret(TextPosition(paragraph: 0, offset: 4))
    let grid = [["列1", "列2"], ["値1", "値2"]]

    // Act
    let outcome = EditorTableOperations.paste(grid, in: model)
    let contentsAfterPaste = model.document.contents
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(exported == "導入段落\n\n| 列1 | 列2 |\n| --- | --- |\n| 値1 | 値2 |")
    #expect(reloaded.count == 5)
    #expect(reloaded.paragraphs[0].content.block.kind == .paragraph)
    #expect(reloaded.paragraphs[1].content.isEmpty)
    #expect(reloaded.paragraphs[2].content.block.kind == .tableHeader)
    #expect(reloaded.paragraphs[4].content.block.kind == .tableRow)
    #expect(RoundTrip.problems(model: contentsAfterPaste, exported: exported).isEmpty)
    #expect(afterUndo == "導入段落")
  }

  @Test func paste_NewTableOnEmptyLineRightAfterParagraph_KeepsBlankLineSeparator() {
    // Arrange
    let model = EditorModel(markdown: "導入段落\n")
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let outcome = EditorTableOperations.paste([["A", "B"], ["1", "2"]], in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(outcome == .applied)
    #expect(exported == "導入段落\n\n| A | B |\n| --- | --- |\n| 1 | 2 |")
    #expect(reloaded.paragraphs[2].content.block.kind == .tableHeader)
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func paste_NewTableAfterQuotedParagraph_InsertsQuotedBlankLineSeparator() {
    // Arrange
    let model = EditorModel(markdown: "> 引用テキスト")
    model.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    let outcome = EditorTableOperations.paste([["A", "B"], ["1", "2"]], in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(outcome == .applied)
    #expect(exported == "> 引用テキスト\n>\n> | A | B |\n> | --- | --- |\n> | 1 | 2 |")
    #expect(reloaded.paragraphs[2].content.block.kind == .tableHeader)
    #expect(reloaded.paragraphs[2].content.block.quote == 1)
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func paste_WithHTMLBreakNewlineMode_ConvertsLineBreaksAndRoundTripsWithoutBreakingRows() {
    // Arrange
    let model = EditorModel(markdown: "")
    let grid = [
      ["見出し", "説明"],
      ["line1\nline2", "a\r\nb\rc"],
      ["*a*\n*b*", "x\ty"],
    ]

    // Act
    let plan = EditorTableOperations.planPaste(grid, newlineMode: .htmlBreak, in: model)
    let outcome = EditorTableOperations.paste(grid, newlineMode: .htmlBreak, in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(plan.canApply == true)
    #expect(plan.hasUnsupportedNewlines == false)
    #expect(outcome == .applied)
    #expect(exported.contains("line1<br>line2"))
    #expect(exported.contains("a<br>b<br>c"))
    #expect(exported.contains("<br>"))
    #expect(!exported.contains("\\<br>"))
    #expect(reloaded.count == 4)
    #expect(reloaded.paragraphs[0].content.block.kind == .tableHeader)
    #expect(cellTexts(in: reloaded.paragraphs[2].content) == ["line1<br>line2", "a<br>b<br>c"])
    #expect(cellTexts(in: reloaded.paragraphs[3].content) == ["*a*<br>*b*", "x y"])
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func paste_WithSpaceNewlineMode_ReplacesLineBreaksWithSingleSpace() {
    // Arrange
    let model = EditorModel(markdown: "")
    let grid = [["A", "B"], ["line1\r\nline2", "x\ny\rz"]]

    // Act
    let plan = EditorTableOperations.planPaste(grid, newlineMode: .space, in: model)
    let outcome = EditorTableOperations.paste(grid, newlineMode: .space, in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(plan.canApply == true)
    #expect(plan.hasUnsupportedNewlines == false)
    #expect(outcome == .applied)
    #expect(cellTexts(in: reloaded.paragraphs[2].content) == ["line1 line2", "x y z"])
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func paste_WhenReadOnlyOrComposing_RejectsBothPositionAndAnchorOverloads() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    let position = TextPosition(paragraph: 2, offset: 0)
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.documentID, at: position)

    // Act
    let readOnlyPosition = EditorTableOperations.paste(
      [["x"]], at: position, in: model, isReadOnly: true)
    let readOnlyAnchor = EditorTableOperations.paste(
      [["x"]], at: anchor, documentID: Self.documentID, in: model, isReadOnly: true)
    model.setMarked("あ", selected: 1..<1)
    let composingPosition = EditorTableOperations.paste([["x"]], at: position, in: model)
    let composingAnchor = EditorTableOperations.paste(
      [["x"]], at: anchor, documentID: Self.documentID, in: model)
    let capturedWhileComposing = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.documentID, at: position)
    model.cancelComposition()
    let composingAtCaptureAnchor = EditorTableOperations.paste(
      [["x"]], at: capturedWhileComposing, documentID: Self.documentID, in: model)

    // Assert
    #expect(readOnlyPosition == .rejected(.readOnly))
    #expect(readOnlyAnchor == .rejected(.readOnly))
    #expect(composingPosition == .rejected(.composing))
    #expect(composingAnchor == .rejected(.composing))
    #expect(composingAtCaptureAnchor == .rejected(.composing))
    #expect(model.document.exportMarkdown() == source)
  }

  // MARK: - Private methods

  private func cellTexts(in content: LineContent) -> [String] {
    TableSyntax.cellRanges(content.text).map { range in
      String(decoding: content.text[range], as: UTF16.self)
    }
  }
}
