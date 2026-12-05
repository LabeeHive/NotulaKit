import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct WrappedTableLayoutTests {
  private static let source = """
    | 作業 | 担当 | 予定 | 備考 | 進捗 |
    | :--- | :---: | ---: | :--- | ---: |
    | デザインの最終確認 | 鈴木 | 12月20日 | 画面サイズ別にすべての確認を行う | 80% |
    | 実装 | 田中 | 12月23日 | iPhone・iPad と macOS の両方を検証する | 45% |
    """

  @Test(arguments: [320, 402, 520], [17, 34])
  func hit_OverflowingRows_ReachesEveryCell(width: Int, bodySize: Int) throws {
    // Arrange
    let model = EditorModel(markdown: Self.source)
    let layout = NoteLayout(
      width: CGFloat(width), theme: .standard(dark: false, bodySize: CGFloat(bodySize)))
    layout.update(model)

    // Act
    layout.prepare(visible: CGRect(x: 0, y: 0, width: CGFloat(width), height: 2_000))
    let header = try #require(layout.layout(0).table)

    // Assert
    #expect(header.totalWidth <= CGFloat(width) - layout.padding * 2 + 0.01)
    for (index, paragraph) in model.document.paragraphs.enumerated()
    where paragraph.content.block.kind.isTableCells {
      let row = layout.layout(index)
      #expect(row.table == header)
      let boundaries = TableSyntax.cellRanges(paragraph.content.text).flatMap {
        [$0.lowerBound, $0.upperBound]
      }
      for offset in boundaries {
        let position = TextPosition(paragraph: index, offset: offset)
        let caret = layout.caretRect(position)
        #expect(caret.minX >= layout.padding)
        #expect(caret.maxX <= CGFloat(width) - layout.padding)
        #expect(layout.position(at: CGPoint(x: caret.minX + 0.25, y: caret.midY)) == position)
      }
    }
    #expect(model.document.exportMarkdown().utf8.elementsEqual(Self.source.utf8))
  }

  @Test(arguments: [320, 378, 402])
  func layout_ShortPercentageBesideLongNotes_KeepsTheUnitOnTheSameLine(width: Int) throws {
    // Arrange
    let model = EditorModel(markdown: Self.source)
    let layout = NoteLayout(
      width: CGFloat(width), theme: .standard(dark: false, bodySize: 17))
    layout.update(model)
    let cells = TableSyntax.cellRanges(model.document.paragraphs[2].content.text)
    let percentage = try #require(cells.last)

    // Act
    let row = layout.layout(2)
    let start = row.caretRect(at: percentage.lowerBound)
    let end = row.caretRect(at: percentage.upperBound)

    // Assert
    #expect(start.minY == end.minY)
    #expect(row.rects(for: percentage).count == 1)
    #expect(row.rects(for: cells[3]).count > 1)
  }

  @Test func update_ResizingTheTable_ReflowsAndRestoresItsNaturalWidth() {
    // Arrange
    let model = EditorModel(markdown: Self.source)
    let layout = NoteLayout(width: 1_200, theme: .standard(dark: false, bodySize: 17))
    layout.update(model)
    let original = layout.layout(3)

    // Act
    layout.setWidth(320)
    layout.update(model)
    let narrow = layout.layout(3)
    layout.setWidth(1_200)
    layout.update(model)
    let restored = layout.layout(3)

    // Assert
    #expect(original.lineCount == 1)
    #expect(narrow.height > original.height)
    #expect(narrow.table?.columnWidths.count == 5)
    #expect(restored.table == original.table)
    #expect(restored.height == original.height)
  }

  @Test func insert_LastColumn_KeepsTheCaretVisibleAfterEditingAndUndo() {
    // Arrange
    let model = EditorModel(markdown: Self.source)
    let layout = NoteLayout(width: 402, theme: .standard(dark: false, bodySize: 17))
    layout.update(model)
    let end = TextPosition(paragraph: 3, offset: model.document.paragraphs[3].length)
    model.setCaret(end)

    // Act
    model.insert("!")
    layout.update(model)
    let edited = model.document.exportMarkdown()
    let caret = layout.caretRect(model.caret)
    let hit = layout.position(at: CGPoint(x: caret.minX + 0.25, y: caret.midY))
    model.undo()
    layout.update(model)

    // Assert
    #expect(edited.hasSuffix("45%! |"))
    #expect(caret.maxX < layout.width)
    #expect(hit == TextPosition(paragraph: 3, offset: end.offset + 1))
    #expect(model.document.exportMarkdown().utf8.elementsEqual(Self.source.utf8))
    #expect(layout.caretRect(end).maxX < layout.width)
  }

  @Test func vertical_MultilineCell_MovesWithinTheCellAndAcrossRows() throws {
    // Arrange
    let model = EditorModel(markdown: Self.source)
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 17))
    layout.update(model)
    let cells = TableSyntax.cellRanges(model.document.paragraphs[2].content.text)
    try #require(cells.count == 5)
    let target = try #require(
      TableSyntax.cellRanges(model.document.paragraphs[3].content.text).last)
    let start = TextPosition(paragraph: 2, offset: cells[3].lowerBound)
    let end = TextPosition(paragraph: 2, offset: cells[4].upperBound)

    // Act
    let nextLine = layout.vertical(from: start, up: false, goalX: layout.caretRect(start).minX)
    let nextRow = layout.vertical(from: end, up: false, goalX: layout.caretRect(end).minX)
    let selection = layout.layout(2).rects(for: cells[3])

    // Assert
    #expect(nextLine.position.paragraph == 2)
    #expect(nextLine.position.offset > start.offset)
    #expect(cells[3].contains(nextLine.position.offset))
    #expect(nextRow.position.paragraph == 3)
    #expect((target.lowerBound...target.upperBound).contains(nextRow.position.offset))
    #expect(selection.count > 1)
    #expect(selection.allSatisfy { $0.maxX < layout.width - layout.padding * 2 })
  }

  @Test func setMarked_LastCell_ReflowsCompositionWithoutEditingTheDocument() {
    // Arrange
    let model = EditorModel(markdown: Self.source)
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 17))
    model.setCaret(TextPosition(paragraph: 3, offset: model.document.paragraphs[3].length))
    layout.update(model)
    let before = layout.caretRect(model.caret)

    // Act
    model.setMarked("最終確認中", selected: 5..<5)
    layout.update(model)
    let composing = layout.caretRect(model.displayCaret)
    let hit = layout.position(at: CGPoint(x: composing.minX + 0.25, y: composing.midY))
    let position = model.displayCaret
    model.cancelComposition()
    layout.update(model)

    // Assert
    #expect(composing.maxX < layout.width)
    #expect(hit == position)
    #expect(layout.caretRect(model.caret) == before)
    #expect(model.document.exportMarkdown().utf8.elementsEqual(Self.source.utf8))
  }

  @Test func hit_StackedQuotedTable_PreservesEmptyCellsAndComposedCharacters() {
    // Arrange
    let source = """
      > | a | b | c | d | e |
      > | - | - | - | - | - |
      > | | | 👩‍💻日本語 | | |
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 220, theme: .standard(dark: false, bodySize: 32))
    layout.update(model)

    // Act
    let row = layout.layout(2)
    let cells = TableSyntax.cellRanges(model.document.paragraphs[2].content.text)
    let starts = cells.map { row.caretRect(at: $0.lowerBound) }
    let separator = row.rects(for: 0..<1)

    // Assert
    #expect(cells.count == 5)
    #expect(starts.map(\.minY) == starts.map(\.minY).sorted())
    #expect(Set(starts.map(\.minY)).count == 5)
    #expect(separator.count == 1)
    #expect(separator.first?.minX == starts.first?.minX)
    for (cell, rect) in zip(cells, starts) {
      #expect(rect.minX >= 14 + TableGeometry.padding)
      #expect(row.index(at: CGPoint(x: rect.minX + 1, y: rect.midY)) == cell.lowerBound)
    }
    #expect(model.document.exportMarkdown() == source)
  }
}
