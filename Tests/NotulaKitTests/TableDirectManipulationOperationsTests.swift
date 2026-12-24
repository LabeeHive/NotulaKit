import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct TableDirectManipulationOperationsTests {
  // MARK: - Tests

  @Test func appendRow_OnTable_AppendsEmptyRowWithUndoAndGuards() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)

    // Act
    let readOnlyOutcome = EditorTableOperations.appendRow(
      inTableAt: 0, in: model, isReadOnly: true)
    model.setMarked("x", selected: 1..<1)
    let composingOutcome = EditorTableOperations.appendRow(inTableAt: 0, in: model)
    model.cancelComposition()
    let appliedOutcome = EditorTableOperations.appendRow(inTableAt: 0, in: model)
    let countAfterAppend = model.document.count
    let appendedRowText = model.document.paragraphs[3].content.string
    let caretAfterAppend = model.caret
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let countAfterRedo = model.document.count

    // Assert
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(composingOutcome == .rejected(.composing))
    #expect(appliedOutcome == .applied)
    #expect(countAfterAppend == 4)
    #expect(appendedRowText == "\t")
    #expect(caretAfterAppend == TextPosition(paragraph: 3, offset: 0))
    #expect(afterUndo == source)
    #expect(countAfterRedo == 4)
  }

  @Test func appendColumn_OnTableWithWidths_AppendsColumnAndExtendsWidths() {
    // Arrange
    let source = "| A | B |\n| :--- | ---: |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)
    _ = EditorTableOperations.setColumnWidth(110, at: 0, inTableAt: 0, in: model)

    // Act
    let readOnlyOutcome = EditorTableOperations.appendColumn(
      inTableAt: 0, in: model, isReadOnly: true)
    let appliedOutcome = EditorTableOperations.appendColumn(inTableAt: 0, in: model)
    let widthsAfterAppend = EditorTableOperations.columnWidths(
      in: model, at: TextPosition(paragraph: 0, offset: 0))
    let headerAfterAppend = model.document.paragraphs[0].content.string
    let bodyAfterAppend = model.document.paragraphs[2].content.string
    model.undo()
    let widthsAfterUndo = EditorTableOperations.columnWidths(
      in: model, at: TextPosition(paragraph: 0, offset: 0))
    let headerAfterUndo = model.document.paragraphs[0].content.string

    // Assert
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(appliedOutcome == .applied)
    #expect(widthsAfterAppend == [110, nil, nil])
    #expect(headerAfterAppend == "A\tB\t")
    #expect(bodyAfterAppend == "1\t2\t")
    #expect(widthsAfterUndo == [110, nil])
    #expect(headerAfterUndo == "A\tB")
  }

  @Test func moveRow_BetweenBodyRowsAndHeader_ReordersOrRejects() {
    // Arrange
    let source = "| H1 | H2 |\n| --- | --- |\n| R1 | A |\n| R2 | B |\n| R3 | C |"
    let model = EditorModel(markdown: source)

    // Act
    let moveHeaderSource = EditorTableOperations.moveRow(
      from: 0, to: 2, inTableAt: 0, in: model)
    let moveHeaderDest = EditorTableOperations.moveRow(
      from: 2, to: 0, inTableAt: 0, in: model)
    let sameRow = EditorTableOperations.moveRow(from: 1, to: 1, inTableAt: 0, in: model)
    let outOfBounds = EditorTableOperations.moveRow(from: 1, to: 9, inTableAt: 0, in: model)
    let moved = EditorTableOperations.moveRow(from: 1, to: 3, inTableAt: 0, in: model)
    let rowOrderAfterMove = [
      model.document.paragraphs[2].content.string,
      model.document.paragraphs[3].content.string,
      model.document.paragraphs[4].content.string,
    ]
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let firstBodyAfterRedo = model.document.paragraphs[2].content.string

    // Assert
    #expect(moveHeaderSource == .rejected(.unsupportedContext))
    #expect(moveHeaderDest == .rejected(.unsupportedContext))
    #expect(sameRow == .rejected(.noChange))
    #expect(outOfBounds == .rejected(.invalidRange))
    #expect(moved == .applied)
    #expect(rowOrderAfterMove == ["R2\tB", "R3\tC", "R1\tA"])
    #expect(afterUndo == source)
    #expect(firstBodyAfterRedo == "R2\tB")
  }

  @Test func moveRow_BetweenIdenticalBodyRows_ReturnsNoChange() {
    // Arrange
    let model = EditorModel(markdown: "| H1 | H2 |\n| --- | --- |\n| Same | Val |\n| Same | Val |")

    // Act
    let outcome = EditorTableOperations.moveRow(from: 1, to: 2, inTableAt: 0, in: model)

    // Assert
    #expect(outcome == .rejected(.noChange))
  }

  @Test func moveColumn_AcrossMultipleColumns_ReordersCellsAlignmentsAndWidths() {
    // Arrange
    let source = "| A | B | C |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |"
    let model = EditorModel(markdown: source)
    _ = EditorTableOperations.setColumnWidth(100, at: 0, inTableAt: 0, in: model)
    _ = EditorTableOperations.setColumnWidth(250, at: 2, inTableAt: 0, in: model)

    // Act
    let noChange = EditorTableOperations.moveColumn(from: 1, to: 1, inTableAt: 0, in: model)
    let moved = EditorTableOperations.moveColumn(from: 0, to: 2, inTableAt: 0, in: model)
    let headerAfterMove = model.document.paragraphs[0].content.string
    let bodyAfterMove = model.document.paragraphs[2].content.string
    let widthsAfterMove = EditorTableOperations.columnWidths(
      in: model, at: TextPosition(paragraph: 0, offset: 0))
    let alignmentsAfterMove = alignments(in: model, paragraph: 1)
    model.undo()
    let headerAfterUndo = model.document.paragraphs[0].content.string
    let widthsAfterUndo = EditorTableOperations.columnWidths(
      in: model, at: TextPosition(paragraph: 0, offset: 0))

    // Assert
    #expect(noChange == .rejected(.noChange))
    #expect(moved == .applied)
    #expect(headerAfterMove == "B\tC\tA")
    #expect(bodyAfterMove == "2\t3\t1")
    #expect(widthsAfterMove == [nil, 250, 100])
    #expect(alignmentsAfterMove == [.center, .right, .left])
    #expect(headerAfterUndo == "A\tB\tC")
    #expect(widthsAfterUndo == [100, nil, 250])
  }

  @Test func setColumnWidth_AndExistingColumnEdits_PreservesWidthSynchronization() {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let setFirst = EditorTableOperations.setColumnWidth(150, at: 0, in: model)
    let setSame = EditorTableOperations.setColumnWidth(150, at: 0, in: model)
    let insertRight = EditorTableOperations.insertColumnRight(in: model)
    let widthsAfterInsert = EditorTableOperations.columnWidths(in: model)
    let setAlign = EditorTableOperations.setAlignment(.center, at: 0, in: model)
    let widthsAfterAlign = EditorTableOperations.columnWidths(in: model)
    let deleteMiddle = EditorTableOperations.deleteColumn(in: model)
    let widthsAfterDelete = EditorTableOperations.columnWidths(in: model)
    let clearFirst = EditorTableOperations.setColumnWidth(nil, at: 0, in: model)
    let widthsAfterClear = EditorTableOperations.columnWidths(in: model)

    // Assert
    #expect(setFirst == .applied)
    #expect(setSame == .rejected(.noChange))
    #expect(insertRight == .applied)
    #expect(widthsAfterInsert == [150, nil, nil])
    #expect(setAlign == .applied)
    #expect(widthsAfterAlign == [150, nil, nil])
    #expect(deleteMiddle == .applied)
    #expect(widthsAfterDelete == [150, nil])
    #expect(clearFirst == .applied)
    #expect(widthsAfterClear == [nil, nil])
  }

  @Test func cellTextRange_InsideAndOutsideTable_ReturnsUTF16OffsetsOrNil() {
    // Arrange
    let model = EditorModel(markdown: "Body\n\n| Alpha | Beta |\n| --- | --- |\n| 12 | 345 |")

    // Act
    let outsideRange = EditorTableOperations.cellTextRange(
      in: model, at: TextPosition(paragraph: 0, offset: 0))
    let delimiterRange = EditorTableOperations.cellTextRange(
      in: model, at: TextPosition(paragraph: 3, offset: 0))
    let firstCellRange = EditorTableOperations.cellTextRange(
      in: model, at: TextPosition(paragraph: 2, offset: 2))
    let secondCellRange = EditorTableOperations.cellTextRange(
      in: model, at: TextPosition(paragraph: 4, offset: 4))

    // Assert
    #expect(outsideRange == nil)
    #expect(delimiterRange == nil)
    #expect(firstCellRange == 0..<5)
    #expect(secondCellRange == 3..<6)
  }

  @Test func readAndClearCellRect_AcrossSubrange_ReadsAndClearsWithSingleUndo() throws {
    // Arrange
    let source = "| A | B | C |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |"
    let model = EditorModel(markdown: source)

    // Act
    let headerRect = try #require(
      EditorTableOperations.readCellRect(
        in: model, tableStartParagraph: 0, rowRange: 0...1, columnRange: 0...1))
    let bodyRect = try #require(
      EditorTableOperations.readCellRect(
        in: model, tableStartParagraph: 0, rowRange: 1...2, columnRange: 1...2))
    let outOfRange = EditorTableOperations.readCellRect(
      in: model, tableStartParagraph: 0, rowRange: 0...5, columnRange: 0...1)
    let readOnlyClear = EditorTableOperations.clearCellRect(
      in: model, tableStartParagraph: 0, rowRange: 1...2, columnRange: 1...2, isReadOnly: true)
    let clearOutcome = EditorTableOperations.clearCellRect(
      in: model, tableStartParagraph: 0, rowRange: 1...2, columnRange: 1...2)
    let bodyAfterClear = try #require(
      EditorTableOperations.readCellRect(
        in: model, tableStartParagraph: 0, rowRange: 1...2, columnRange: 0...2))
    let secondClearNoChange = EditorTableOperations.clearCellRect(
      in: model, tableStartParagraph: 0, rowRange: 1...2, columnRange: 1...2)
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(headerRect.rows == [["A", "B"], ["1", "2"]])
    #expect(headerRect.alignments == [.left, .center])
    #expect(headerRect.includesHeader)
    #expect(bodyRect.rows == [["2", "3"], ["5", "6"]])
    #expect(bodyRect.alignments == [.center, .right])
    #expect(!bodyRect.includesHeader)
    #expect(outOfRange == nil)
    #expect(readOnlyClear == .rejected(.readOnly))
    #expect(clearOutcome == .applied)
    #expect(bodyAfterClear.rows == [["1", "", ""], ["4", "", ""]])
    #expect(secondClearNoChange == .rejected(.noChange))
    #expect(afterUndo == source)
  }

  @Test func tableControlGeometryAndHit_ForAllControlsAndCells_ReturnsExpectedTargets() throws {
    // Arrange
    let model = EditorModel(
      markdown:
        "Intro\n\n| H1 | H2 | H3 |\n| --- | --- | --- |\n| R1C1 | R1C2 | R1C3 |\n| R2C1 | R2C2 | R2C3 |"
    )
    let layout = NoteLayout(width: 640, theme: .standard(dark: false, bodySize: 16))
    layout.update(model)

    // Act
    let geometry = try #require(layout.tableControlGeometry(forTableAt: 2))
    let addRowHit = layout.tableControlHit(
      at: CGPoint(x: geometry.addRowButtonRect.midX, y: geometry.addRowButtonRect.midY))
    let addColumnHit = layout.tableControlHit(
      at: CGPoint(x: geometry.addColumnButtonRect.midX, y: geometry.addColumnButtonRect.midY))
    let rowHandleHit = layout.tableControlHit(
      at: CGPoint(x: geometry.rowHandleRects[1].midX, y: geometry.rowHandleRects[1].midY))
    let columnHandleHit = layout.tableControlHit(
      at: CGPoint(x: geometry.columnHandleRects[2].midX, y: geometry.columnHandleRects[2].midY))
    let resizeHit = layout.tableControlHit(
      at: CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY))
    let cellCoord = layout.tableCellCoordinate(
      at: CGPoint(x: geometry.cellRects[2][1].midX, y: geometry.cellRects[2][1].midY))
    let outsideCoord = layout.tableCellCoordinate(at: CGPoint(x: layout.padding, y: 2))

    // Assert
    #expect(geometry.tableStartParagraph == 2)
    #expect(geometry.tableEndParagraph == 5)
    #expect(geometry.headerParagraphID == model.document.paragraphs[2].id)
    #expect(geometry.rowCount == 3)
    #expect(geometry.columnCount == 3)
    #expect(geometry.rowHandleRects.count == 3)
    #expect(geometry.columnHandleRects.count == 3)
    #expect(geometry.columnBoundaryRects.count == 3)
    #expect(geometry.cellRects.count == 3)
    #expect(geometry.cellRects[0].count == 3)
    #expect(addRowHit == .addRow(tableStartParagraph: 2))
    #expect(addColumnHit == .addColumn(tableStartParagraph: 2))
    #expect(rowHandleHit == .rowHandle(tableStartParagraph: 2, rowIndex: 1))
    #expect(columnHandleHit == .columnHandle(tableStartParagraph: 2, columnIndex: 2))
    #expect(resizeHit == .columnResizeBoundary(tableStartParagraph: 2, columnIndex: 0))
    #expect(
      cellCoord
        == EditorTableCellCoordinate(
          tableStartParagraph: 2,
          tableEndParagraph: 5,
          rowIndex: 2,
          columnIndex: 1,
          rowCount: 3,
          columnCount: 3,
          isHeader: false))
    #expect(outsideCoord == nil)
  }

  // MARK: - Private methods

  private func alignments(in model: EditorModel, paragraph: Int) -> [TableAlignment] {
    guard
      case .tableDelimiter(let alignments) = model.document.paragraphs[paragraph].content.block.kind
    else {
      return []
    }
    return alignments
  }
}
