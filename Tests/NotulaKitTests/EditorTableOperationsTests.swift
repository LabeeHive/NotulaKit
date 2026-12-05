import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorTableOperationsTests {
  // MARK: - Tests

  @Test func cellCoordinate_OnHeaderAndBodyRows_ReturnsAccurateIndicesAndBounds() {
    // Arrange
    let markdown =
      "導入\n\n| A | B | C |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |\n\n結び"
    let model = EditorModel(markdown: markdown)

    // Act
    let headerCoord = EditorTableOperations.cellCoordinate(
      in: model, at: TextPosition(paragraph: 2, offset: 2))
    let bodyCoord = EditorTableOperations.cellCoordinate(
      in: model, at: TextPosition(paragraph: 5, offset: 4))

    // Assert
    #expect(
      headerCoord
        == EditorTableCellCoordinate(
          tableStartParagraph: 2,
          tableEndParagraph: 5,
          rowIndex: 0,
          columnIndex: 1,
          rowCount: 3,
          columnCount: 3,
          isHeader: true))
    #expect(
      bodyCoord
        == EditorTableCellCoordinate(
          tableStartParagraph: 2,
          tableEndParagraph: 5,
          rowIndex: 2,
          columnIndex: 2,
          rowCount: 3,
          columnCount: 3,
          isHeader: false))
  }

  @Test func cellCoordinate_OutsideTableAndOnDelimiter_ReturnsNil() {
    // Arrange
    let model = EditorModel(markdown: "本文\n\n| A | B |\n| --- | --- |\n| 1 | 2 |")

    // Act
    let outside = EditorTableOperations.cellCoordinate(
      in: model, at: TextPosition(paragraph: 0, offset: 0))
    let delimiter = EditorTableOperations.cellCoordinate(
      in: model, at: TextPosition(paragraph: 3, offset: 0))

    // Assert
    #expect(outside == nil)
    #expect(delimiter == nil)
  }

  @Test func insertRowAbove_OnBodyRow_InsertsAboveAndMaintainsColumnCaret() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 3, offset: 2))

    // Act
    let outcome = EditorTableOperations.insertRowAbove(in: model)
    let afterCoord = EditorTableOperations.cellCoordinate(in: model)
    let afterInsert = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterCoord?.rowIndex == 2)
    #expect(afterCoord?.columnIndex == 1)
    #expect(afterCoord?.rowCount == 4)
    #expect(model.document.paragraphs[3].content.string == "\t")
    #expect(afterUndo == source)
    #expect(afterRedo == afterInsert)
  }

  @Test func insertRowAbove_OnHeader_RejectsWithUnsupportedContext() {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorTableOperations.insertRowAbove(in: model)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.count == 3)
  }

  @Test func insertRowBelow_OnHeaderAndBodyRow_InsertsBelowAndMaintainsColumnCaret() {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    let fromHeader = EditorTableOperations.insertRowBelow(in: model)
    let headerInsertCoord = EditorTableOperations.cellCoordinate(in: model)
    let fromBody = EditorTableOperations.insertRowBelow(in: model)
    let bodyInsertCoord = EditorTableOperations.cellCoordinate(in: model)

    // Assert
    #expect(fromHeader == .applied)
    #expect(headerInsertCoord?.rowIndex == 1)
    #expect(headerInsertCoord?.columnIndex == 1)
    #expect(fromBody == .applied)
    #expect(bodyInsertCoord?.rowIndex == 2)
    #expect(bodyInsertCoord?.columnIndex == 1)
    #expect(bodyInsertCoord?.rowCount == 4)
  }

  @Test func deleteRow_OnBodyRow_RemovesRowAndSupportsSingleUndoRedo() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 2))

    // Act
    let firstDelete = EditorTableOperations.deleteRow(in: model)
    let firstCoord = EditorTableOperations.cellCoordinate(in: model)
    let afterFirstDelete = model.document.exportMarkdown()
    let secondDelete = EditorTableOperations.deleteRow(in: model)
    let secondCoord = EditorTableOperations.cellCoordinate(in: model)
    model.undo()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(firstDelete == .applied)
    #expect(firstCoord?.rowIndex == 1)
    #expect(firstCoord?.columnIndex == 1)
    #expect(firstCoord?.rowCount == 2)
    #expect(secondDelete == .applied)
    #expect(secondCoord?.isHeader == true)
    #expect(secondCoord?.columnIndex == 1)
    #expect(secondCoord?.rowCount == 1)
    #expect(afterUndo == source)
    #expect(afterRedo == afterFirstDelete)
  }

  @Test func deleteRow_OnHeaderAndDelimiter_RejectsWithUnsupportedContext() {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let onHeader = EditorTableOperations.deleteRow(in: model)
    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    let onDelimiter = EditorTableOperations.deleteRow(in: model)

    // Assert
    #expect(onHeader == .rejected(.unsupportedContext))
    #expect(onDelimiter == .rejected(.unsupportedContext))
    #expect(model.document.count == 3)
  }

  @Test func moveRowUpAndDown_OnBodyRows_SwapsRowsAndProtectsHeaderAndDelimiter() {
    // Arrange
    let source = "| H1 | H2 |\n| --- | --- |\n| r1a | r1b |\n| r2a | r2b |"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let headerUp = EditorTableOperations.moveRowUp(in: model)
    let headerDown = EditorTableOperations.moveRowDown(in: model)
    model.setCaret(TextPosition(paragraph: 2, offset: 1))
    let firstBodyUp = EditorTableOperations.moveRowUp(in: model)
    model.setCaret(TextPosition(paragraph: 3, offset: 5))
    let secondBodyUp = EditorTableOperations.moveRowUp(in: model)
    let afterMoveUpCoord = EditorTableOperations.cellCoordinate(in: model)
    let afterMoveUpRows = [
      model.document.paragraphs[2].content.string,
      model.document.paragraphs[3].content.string,
    ]
    let movedBackDown = EditorTableOperations.moveRowDown(in: model)
    let lastBodyDown = EditorTableOperations.moveRowDown(in: model)
    model.undo()
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(headerUp == .rejected(.unsupportedContext))
    #expect(headerDown == .rejected(.unsupportedContext))
    #expect(firstBodyUp == .rejected(.noChange))
    #expect(secondBodyUp == .applied)
    #expect(afterMoveUpCoord?.rowIndex == 1)
    #expect(afterMoveUpCoord?.columnIndex == 1)
    #expect(afterMoveUpRows == ["r2a\tr2b", "r1a\tr1b"])
    #expect(movedBackDown == .applied)
    #expect(lastBodyDown == .rejected(.noChange))
    #expect(afterUndo == source)
  }

  @Test func insertColumnLeftAndRight_OnTable_UpdatesAllRowsAndSupportsUndoRedo() {
    // Arrange
    let source = "| A | B |\n| :--- | ---: |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 2))

    // Act
    let leftOutcome = EditorTableOperations.insertColumnLeft(in: model)
    let leftCoord = EditorTableOperations.cellCoordinate(in: model)
    let afterLeft = model.document.exportMarkdown()
    let rightOutcome = EditorTableOperations.insertColumnRight(in: model)
    let rightCoord = EditorTableOperations.cellCoordinate(in: model)
    model.undo()
    let afterOneUndo = model.document.exportMarkdown()
    model.undo()
    let afterTwoUndos = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(leftOutcome == .applied)
    #expect(leftCoord?.columnIndex == 1)
    #expect(leftCoord?.columnCount == 3)
    #expect(rightOutcome == .applied)
    #expect(rightCoord?.columnIndex == 2)
    #expect(rightCoord?.columnCount == 4)
    #expect(afterOneUndo == afterLeft)
    #expect(afterTwoUndos == source)
    #expect(afterRedo == afterLeft)
  }

  @Test func deleteColumn_WithMultipleAndSingleColumn_RemovesOrRejects() {
    // Arrange
    let source = "| A | B |\n| :--- | ---: |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let firstDelete = EditorTableOperations.deleteColumn(in: model)
    let remainingCoord = EditorTableOperations.cellCoordinate(in: model)
    let remainingAlignments = alignments(in: model, paragraph: 1)
    let secondDelete = EditorTableOperations.deleteColumn(in: model)
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(firstDelete == .applied)
    #expect(remainingCoord?.columnCount == 1)
    #expect(remainingCoord?.columnIndex == 0)
    #expect(remainingAlignments == [.right])
    #expect(secondDelete == .rejected(.unsupportedContext))
    #expect(afterUndo == source)
  }

  @Test func moveColumnLeftAndRight_OnTable_MovesCellsAndAlignmentsTogether() {
    // Arrange
    let source = "| A | B | C |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 2))

    // Act
    let moveLeft = EditorTableOperations.moveColumnLeft(in: model)
    let leftCoord = EditorTableOperations.cellCoordinate(in: model)
    let leftAlignments = alignments(in: model, paragraph: 1)
    let leftHeader = model.document.paragraphs[0].content.string
    let leftBody = model.document.paragraphs[2].content.string
    let leftBlocked = EditorTableOperations.moveColumnLeft(in: model)
    let moveRight = EditorTableOperations.moveColumnRight(in: model)
    let rightCoord = EditorTableOperations.cellCoordinate(in: model)
    let rightAlignments = alignments(in: model, paragraph: 1)
    model.undo()
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(moveLeft == .applied)
    #expect(leftCoord?.columnIndex == 0)
    #expect(leftAlignments == [.center, .left, .right])
    #expect(leftHeader == "B\tA\tC")
    #expect(leftBody == "2\t1\t3")
    #expect(leftBlocked == .rejected(.noChange))
    #expect(moveRight == .applied)
    #expect(rightCoord?.columnIndex == 1)
    #expect(rightAlignments == [.left, .center, .right])
    #expect(afterUndo == source)
  }

  @Test func setAlignment_AtColumn_UpdatesDelimiterAndValidatesBounds() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let setCurrent = EditorTableOperations.setAlignment(.right, in: model)
    let setExplicit = EditorTableOperations.setAlignment(.center, at: 1, in: model)
    let noChange = EditorTableOperations.setAlignment(.center, at: 1, in: model)
    let outOfRange = EditorTableOperations.setAlignment(.left, at: 5, in: model)
    let updatedAlignments = alignments(in: model, paragraph: 1)
    model.undo()
    let afterOneUndo = alignments(in: model, paragraph: 1)

    // Assert
    #expect(setCurrent == .applied)
    #expect(setExplicit == .applied)
    #expect(noChange == .rejected(.noChange))
    #expect(outOfRange == .rejected(.invalidRange))
    #expect(updatedAlignments == [.right, .center])
    #expect(afterOneUndo == [.right, .none])
  }

  @Test func tableOperations_WithEmptyEscapedPipeCodeLinkAndJapanese_PreservesCellsAfterReload() {
    // Arrange
    let source =
      "| 項目 | コード | リンク | 空欄 |\n| :--- | --- | ---: | --- |\n| 日本語\\|区切り | `a\\|b` | [例](https://example.com) |  |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let moveRight = EditorTableOperations.moveColumnRight(in: model)
    let insertRow = EditorTableOperations.insertRowBelow(in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(moveRight == .applied)
    #expect(insertRow == .applied)
    #expect(reloaded.count == 4)
    #expect(cellTexts(in: reloaded.paragraphs[0].content) == ["コード", "項目", "リンク", "空欄"])
    #expect(
      cellTexts(in: reloaded.paragraphs[2].content)
        == ["a|b", "日本語|区切り", "例", ""])
    #expect(cellTexts(in: reloaded.paragraphs[3].content) == ["", "", "", ""])
    let reloadedRow = reloaded.paragraphs[2].content
    #expect(reloadedRow.spans.contains { $0.style == .code })
    #expect(
      reloadedRow.spans.contains {
        if case .link(let url, _) = $0.style { return url == "https://example.com" }
        return false
      })
  }

  @Test func tableOperations_WhenReadOnlyOrComposingOrOutsideTable_RejectsAppropriately() {
    // Arrange
    let model = EditorModel(markdown: "本文\n\n| A | B |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outsideResult = EditorTableOperations.insertRowBelow(in: model)
    model.setCaret(TextPosition(paragraph: 4, offset: 0))
    let readOnlyResult = EditorTableOperations.insertColumnRight(in: model, isReadOnly: true)
    model.setMarked("あ", selected: 1..<1)
    let composingResult = EditorTableOperations.deleteRow(in: model)
    let composingPaste = EditorTableOperations.paste([["x"]], in: model)
    model.cancelComposition()

    // Assert
    #expect(outsideResult == .rejected(.unsupportedContext))
    #expect(readOnlyResult == .rejected(.readOnly))
    #expect(composingResult == .rejected(.composing))
    #expect(composingPaste == .rejected(.composing))
  }

  @Test func planPaste_OnExistingTableOverflow_ReportsRequiredExpansion() {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 2, offset: 2))
    let grid = [["x", "y", "z"], ["p", "q"]]

    // Act
    let plan = EditorTableOperations.planPaste(grid, in: model)

    // Assert
    #expect(plan.canApply == true)
    #expect(plan.isExpandingTable == true)
    #expect(plan.rowCount == 2)
    #expect(plan.columnCount == 3)
    #expect(plan.requiredAdditionalRows == 1)
    #expect(plan.requiredAdditionalColumns == 2)
    #expect(plan.hasUnsupportedNewlines == false)
  }

  @Test func planPaste_WithNewlineInCell_ReportsUnsupportedNewlinesAndRejects() {
    // Arrange
    let model = EditorModel(markdown: "")
    let grid = [["A", "B"], ["line1\nline2", "ok"]]

    // Act
    let plan = EditorTableOperations.planPaste(grid, in: model)
    let outcome = EditorTableOperations.paste(grid, in: model)

    // Assert
    #expect(plan.hasUnsupportedNewlines == true)
    #expect(plan.canApply == false)
    #expect(plan.rejection == .unsupportedContext)
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.exportMarkdown() == "")
  }

  @Test
  func paste_OutsideTableWithRaggedRowsAndSpecialCharacters_CreatesNormalizedTableAndRoundTrips() {
    // Arrange
    let model = EditorModel(markdown: "")
    let grid = [
      ["項目", "値", ""],
      ["a|b", "c\\d"],
      ["🚀", "日本語", ""],
    ]

    // Act
    let outcome = EditorTableOperations.paste(grid, in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(reloaded.count == 4)
    #expect(cellTexts(in: reloaded.paragraphs[0].content) == ["項目", "値", ""])
    #expect(cellTexts(in: reloaded.paragraphs[2].content) == ["a|b", "c\\d", ""])
    #expect(cellTexts(in: reloaded.paragraphs[3].content) == ["🚀", "日本語", ""])
    #expect(afterUndo == "")
    #expect(afterRedo == exported)
  }

  @Test func paste_IntoExistingTableWithExpansion_PreservesUntouchedCellsAndSupportsSingleUndoRedo()
  {
    // Arrange
    let source =
      "| **見出し** | 値 |\n| :--- | ---: |\n| [詳細](https://example.com) | 10 |\n| 末尾 | 20 |"
    let model = EditorModel(markdown: source)
    let targetOffset = TableSyntax.cellRanges(model.document.paragraphs[3].content.text)[1]
      .lowerBound
    model.setCaret(TextPosition(paragraph: 3, offset: targetOffset))
    let grid = [
      ["p|1", "p\\2"],
      ["🎉", ""],
    ]

    // Act
    let outcome = EditorTableOperations.paste(grid, in: model)
    let afterCoord = EditorTableOperations.cellCoordinate(in: model)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterCoord?.rowIndex == 2)
    #expect(afterCoord?.columnIndex == 1)
    #expect(afterCoord?.rowCount == 4)
    #expect(afterCoord?.columnCount == 3)
    #expect(cellTexts(in: reloaded.paragraphs[0].content) == ["見出し", "値", ""])
    #expect(cellTexts(in: reloaded.paragraphs[2].content) == ["詳細", "10", ""])
    #expect(cellTexts(in: reloaded.paragraphs[3].content) == ["末尾", "p|1", "p\\2"])
    #expect(cellTexts(in: reloaded.paragraphs[4].content) == ["", "🎉", ""])
    #expect(reloaded.paragraphs[0].content.spans.contains { $0.style == .bold })
    #expect(
      reloaded.paragraphs[2].content.spans.contains {
        if case .link(let url, _) = $0.style { return url == "https://example.com" }
        return false
      })
    #expect(afterUndo == source)
    #expect(afterRedo == exported)
  }

  @Test func deleteTable_InMiddleOfDocument_RemovesTableMovesCaretAndSupportsSingleUndoRedo() {
    // Arrange
    let source = "冒頭\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |\n\n結び"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 4, offset: 0))

    // Act
    let outcome = EditorTableOperations.deleteTable(in: model)
    let afterDelete = model.document.exportMarkdown()
    let caretAfterDelete = model.caret
    let isInTableAfterDelete = model.isInTable
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterDelete == "冒頭\n\n\n結び")
    #expect(caretAfterDelete == TextPosition(paragraph: 2, offset: 0))
    #expect(!isInTableAfterDelete)
    #expect(afterUndo == source)
    #expect(afterRedo == afterDelete)
  }

  @Test func deleteTable_AtEndOfDocument_MovesCaretToPreviousParagraph() {
    // Arrange
    let source = "見出し\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let outcome = EditorTableOperations.deleteTable(in: model)
    let caretAfterDelete = model.caret
    let countAfterDelete = model.document.count
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(countAfterDelete == 2)
    #expect(caretAfterDelete == TextPosition(paragraph: 1, offset: 0))
    #expect(afterUndo == source)
  }

  @Test func deleteTable_WhenDocumentContainsOnlyTable_LeavesSingleEmptyParagraphAndSupportsUndo() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorTableOperations.deleteTable(in: model)
    let countAfterDelete = model.document.count
    let remainingContent = model.document.paragraphs[0].content
    let caretAfterDelete = model.caret
    let exportedAfterDelete = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(countAfterDelete == 1)
    #expect(remainingContent.block == .paragraph)
    #expect(remainingContent.isEmpty)
    #expect(caretAfterDelete == TextPosition(paragraph: 0, offset: 0))
    #expect(exportedAfterDelete == "")
    #expect(afterUndo == source)
    #expect(afterRedo == "")
  }

  @Test func deleteTable_WhenOutsideTableReadOnlyOrComposing_RejectsAppropriately() {
    // Arrange
    let source = "本文\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outsideResult = EditorTableOperations.deleteTable(in: model)
    model.setCaret(TextPosition(paragraph: 4, offset: 0))
    let readOnlyResult = EditorTableOperations.deleteTable(in: model, isReadOnly: true)
    model.setMarked("あ", selected: 1..<1)
    let composingResult = EditorTableOperations.deleteTable(in: model)
    model.cancelComposition()

    // Assert
    #expect(outsideResult == .rejected(.unsupportedContext))
    #expect(readOnlyResult == .rejected(.readOnly))
    #expect(composingResult == .rejected(.composing))
    #expect(model.document.exportMarkdown() == source)
  }

  // MARK: - Private methods

  private func cellTexts(in content: LineContent) -> [String] {
    TableSyntax.cellRanges(content.text).map { range in
      String(decoding: content.text[range], as: UTF16.self)
    }
  }

  private func alignments(in model: EditorModel, paragraph: Int) -> [TableAlignment] {
    guard
      case .tableDelimiter(let alignments) = model.document.paragraphs[paragraph].content.block.kind
    else {
      return []
    }
    return alignments
  }
}
