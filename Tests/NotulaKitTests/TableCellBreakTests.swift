import CoreGraphics
import CoreText
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct TableCellBreakTests {
  // MARK: - Tests

  @Test(arguments: ["<br>", "<br/>", "<br />", "<BR>", "<Br />"])
  func layout_TableCellWithBreakTag_RendersMultipleLinesWithoutLiteralTag(tag: String) throws {
    // Arrange
    let singleLineSource = "| Col1 | Col2 |\n| --- | --- |\n| First | Ok |"
    let multiLineSource = "| Col1 | Col2 |\n| --- | --- |\n| First\(tag)Second | Ok |"
    let singleModel = EditorModel(markdown: singleLineSource)
    let multiModel = EditorModel(markdown: multiLineSource)
    let singleLayout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    let multiLayout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    singleLayout.update(singleModel)
    multiLayout.update(multiModel)

    // Act
    let singleRow = singleLayout.layout(2)
    let multiRow = multiLayout.layout(2)
    let paragraph = multiModel.document.paragraphs[2]
    let transformed = ParagraphLayout.transformTableCellBreaks(
      units: paragraph.content.text, content: paragraph.content, marked: nil)
    let displayText = String(decoding: transformed.displayUnits, as: UTF16.self)
    let column0Lines = multiRow.lines.filter { $0.column == 0 }

    // Assert
    #expect(multiRow.height > singleRow.height)
    #expect(column0Lines.count == 2)
    #expect(!multiRow.offsetMap.isIdentity)
    #expect(transformed.breakRanges == [5..<(5 + tag.utf16.count)])
    #expect(displayText == "First\nSecond\tOk")
    #expect(!displayText.lowercased().contains("<br"))
    let firstCTLine = try #require(column0Lines[0].line)
    let secondCTLine = try #require(column0Lines[1].line)
    #expect(CTLineGetStringRange(firstCTLine).length == 5)
    #expect(CTLineGetStringRange(secondCTLine).length == 6)
  }

  @Test func layout_InlineCodeBreakTag_RemainsLiteralWithoutLineBreak() {
    // Arrange
    let plainSource = "| Col1 | Col2 |\n| --- | --- |\n| code | Ok |"
    let codeBreakSource = "| Col1 | Col2 |\n| --- | --- |\n| `<br>` | Ok |"
    let mixedSource = "| Col1 | Col2 |\n| --- | --- |\n| `<br>`<br>Next | Ok |"
    let plainModel = EditorModel(markdown: plainSource)
    let codeModel = EditorModel(markdown: codeBreakSource)
    let mixedModel = EditorModel(markdown: mixedSource)
    let plainLayout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    let codeLayout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    let mixedLayout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    plainLayout.update(plainModel)
    codeLayout.update(codeModel)
    mixedLayout.update(mixedModel)

    // Act
    let plainRow = plainLayout.layout(2)
    let codeRow = codeLayout.layout(2)
    let mixedRow = mixedLayout.layout(2)
    let codeParagraph = codeModel.document.paragraphs[2]
    let codeTransform = ParagraphLayout.transformTableCellBreaks(
      units: codeParagraph.content.text, content: codeParagraph.content, marked: nil)
    let mixedParagraph = mixedModel.document.paragraphs[2]
    let mixedTransform = ParagraphLayout.transformTableCellBreaks(
      units: mixedParagraph.content.text, content: mixedParagraph.content, marked: nil)

    // Assert
    #expect(codeRow.offsetMap.isIdentity)
    #expect(codeRow.lineCount == 1)
    #expect(codeRow.height == plainRow.height)
    #expect(codeTransform.breakRanges.isEmpty)
    #expect(String(decoding: codeTransform.displayUnits, as: UTF16.self) == "<br>\tOk")
    #expect(mixedTransform.breakRanges == [4..<8])
    #expect(String(decoding: mixedTransform.displayUnits, as: UTF16.self) == "<br>\nNext\tOk")
    #expect(mixedRow.height > plainRow.height)
    #expect(mixedRow.lines.filter { $0.column == 0 }.count == 2)
  }

  @Test func layout_EscapedBreakTagInTableCell_RemainsLiteralWithoutLineBreak() {
    // Arrange
    let source = "| Col1 | Col2 |\n| --- | --- |\n| First\\<br>Second | Ok |"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    layout.update(model)

    // Act
    let row = layout.layout(2)
    let paragraph = model.document.paragraphs[2]
    let transformed = ParagraphLayout.transformTableCellBreaks(
      units: paragraph.content.text, content: paragraph.content, marked: nil)

    // Assert
    #expect(row.offsetMap.isIdentity)
    #expect(row.lineCount == 1)
    #expect(transformed.breakRanges.isEmpty)
    #expect(String(decoding: transformed.displayUnits, as: UTF16.self) == "First<br>Second\tOk")
  }

  @Test(arguments: [900, 260])
  func geometry_AroundCellBreak_MapsCaretHitSelectionAndOffsetMapAccurately(width: Int) throws {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| Alpha<br>Beta | Gamma |\n| Delta | Epsilon |"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(
      width: CGFloat(width), theme: .standard(dark: false, bodySize: 17))
    layout.update(model)
    let row = layout.layout(2)
    let cells = TableSyntax.cellRanges(model.document.paragraphs[2].content.text)
    let firstCell = try #require(cells.first)
    let beforeBreak = 5
    let afterBreak = 9

    // Act
    let beforeCaret = row.caretRect(at: beforeBreak)
    let afterCaret = row.caretRect(at: afterBreak)
    let endCaret = row.caretRect(at: firstCell.upperBound)
    let hitBefore = row.hit(at: CGPoint(x: beforeCaret.minX + 0.5, y: beforeCaret.midY))
    let hitAfter = row.hit(at: CGPoint(x: afterCaret.minX + 0.5, y: afterCaret.midY))
    let hitEnd = row.hit(at: CGPoint(x: endCaret.minX + 0.5, y: endCaret.midY))
    let wholeCellRects = row.rects(for: firstCell)
    let breakOnlyRects = row.rects(for: beforeBreak..<afterBreak)
    let moveDown = layout.vertical(
      from: TextPosition(paragraph: 2, offset: 0), up: false,
      goalX: layout.caretRect(TextPosition(paragraph: 2, offset: 0)).minX)
    let moveDownToNextRow = layout.vertical(
      from: moveDown.position, up: false,
      goalX: layout.caretRect(moveDown.position).minX)

    // Assert
    #expect(row.offsetMap.modelToDisplay(0) == 0)
    #expect(row.offsetMap.modelToDisplay(beforeBreak) == 5)
    #expect(row.offsetMap.modelToDisplay(afterBreak) == 6)
    #expect(row.offsetMap.displayToModel(5) == beforeBreak)
    #expect(row.offsetMap.displayToModel(6) == afterBreak)
    #expect(afterCaret.minY > beforeCaret.minY)
    #expect(beforeCaret.minX > afterCaret.minX)
    #expect(hitBefore.offset == beforeBreak)
    #expect(hitAfter.offset == afterBreak)
    #expect(hitEnd.offset == firstCell.upperBound)
    #expect(wholeCellRects.count >= 2)
    #expect(Set(wholeCellRects.map(\.minY)).count >= 2)
    #expect(breakOnlyRects.count == 1)
    #expect(moveDown.position.paragraph == 2)
    #expect(moveDown.position.offset >= afterBreak)
    #expect(moveDownToNextRow.position.paragraph == 3)
  }

  @Test func geometry_EdgeCaseBreaks_HandlesLeadingTrailingAndConsecutiveBreaks() {
    // Arrange
    let source = "| A | B | C |\n| --- | --- | --- |\n| <br>Tail | Head<br> | X<br><br>Y |"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    layout.update(model)

    // Act
    let row = layout.layout(2)
    let cells = TableSyntax.cellRanges(model.document.paragraphs[2].content.text)
    let leadingBefore = row.caretRect(at: cells[0].lowerBound)
    let leadingAfter = row.caretRect(at: cells[0].lowerBound + 4)
    let trailingBefore = row.caretRect(at: cells[1].lowerBound + 4)
    let trailingAfter = row.caretRect(at: cells[1].upperBound)
    let doubleLine0 = row.caretRect(at: cells[2].lowerBound)
    let doubleLine1 = row.caretRect(at: cells[2].lowerBound + 5)
    let doubleLine2 = row.caretRect(at: cells[2].lowerBound + 9)

    // Assert
    #expect(leadingAfter.minY > leadingBefore.minY)
    #expect(trailingAfter.minY > trailingBefore.minY)
    #expect(doubleLine1.minY > doubleLine0.minY)
    #expect(doubleLine2.minY > doubleLine1.minY)
    #expect(
      row.hit(at: CGPoint(x: trailingAfter.minX + 0.5, y: trailingAfter.midY)).offset
        == cells[1].upperBound)
    #expect(
      row.hit(at: CGPoint(x: doubleLine1.minX + 0.5, y: doubleLine1.midY)).offset
        == cells[2].lowerBound + 5)
  }

  @Test func layout_OverflowingWrappedTableWithCellBreak_WrapsLongLinesAndHonorsHardBreak() throws {
    // Arrange
    let source = """
      | 作業 | 備考 | 進捗 |
      | :--- | :--- | ---: |
      | 設計確認 | 画面サイズ別に確認する<br>検証結果をまとめる | 80% |
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 260, theme: .standard(dark: false, bodySize: 17))
    layout.update(model)

    // Act
    let row = layout.layout(2)
    let cells = TableSyntax.cellRanges(model.document.paragraphs[2].content.text)
    let noteCell = try #require(cells.dropFirst().first)
    let noteText = String(
      decoding: model.document.paragraphs[2].content.text[noteCell], as: UTF16.self)
    let breakOffsetInCell = try #require(noteText.range(of: "<br>")).lowerBound.utf16Offset(
      in: noteText)
    let beforeBreak = noteCell.lowerBound + breakOffsetInCell
    let afterBreak = beforeBreak + 4
    let beforeCaret = row.caretRect(at: beforeBreak)
    let afterCaret = row.caretRect(at: afterBreak)
    let noteLines = row.lines.filter { $0.column == 1 }

    // Assert
    #expect(try #require(row.table).totalWidth <= 260 - layout.padding * 2 + 0.01)
    #expect(noteLines.count >= 2)
    #expect(afterCaret.minY > beforeCaret.minY)
    #expect(
      row.hit(at: CGPoint(x: beforeCaret.minX + 0.5, y: beforeCaret.midY)).offset == beforeBreak)
    #expect(row.hit(at: CGPoint(x: afterCaret.minX + 0.5, y: afterCaret.midY)).offset == afterBreak)
  }

  @Test func insertLineBreak_InsideTableCell_InsertsBreakSupportsSingleUndoRedoAndRoundTrips() {
    // Arrange
    let source = "| Item | Note |\n| --- | --- |\n| Alpha | Beta |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 2))

    // Act
    model.insertLineBreak()
    let afterInsertCaret = model.caret
    let afterInsertMarkdown = model.document.exportMarkdown()
    let afterInsertSources = model.document.paragraphs[2].content.inlineSources
    let reloaded = NoteDocument(markdown: afterInsertMarkdown)
    let layout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    layout.update(model)
    let beforeRect = layout.caretRect(TextPosition(paragraph: 2, offset: 2))
    let afterRect = layout.caretRect(afterInsertCaret)
    model.undo()
    let afterUndoMarkdown = model.document.exportMarkdown()
    let afterUndoCaret = model.caret
    model.redo()
    let afterRedoMarkdown = model.document.exportMarkdown()
    let afterRedoCaret = model.caret

    // Assert
    #expect(afterInsertCaret == TextPosition(paragraph: 2, offset: 6))
    #expect(afterInsertMarkdown == "| Item | Note |\n| --- | --- |\n| Al<br>pha | Beta |")
    #expect(afterInsertSources.contains(InlineSourceAnnotation(2..<6, source: "<br>")))
    #expect(reloaded.paragraphs[2].content.string == "Al<br>pha\tBeta")
    #expect(afterRect.minY > beforeRect.minY)
    #expect(afterUndoMarkdown == source)
    #expect(afterUndoCaret == TextPosition(paragraph: 2, offset: 2))
    #expect(afterRedoMarkdown == afterInsertMarkdown)
    #expect(afterRedoCaret == afterInsertCaret)
  }

  @Test func insertLineBreak_WithSelectionInTableCellAndOutsideTable_ReplacesOrSplitsProperly() {
    // Arrange
    let source = "Intro\n\n| A | B |\n| --- | --- |\n| HelloWorld | Ok |"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 4, offset: 3), head: TextPosition(paragraph: 4, offset: 7))

    // Act
    model.insertLineBreak()
    let cellAfterReplace = model.document.paragraphs[4].content.string
    let caretAfterReplace = model.caret
    model.undo()
    let cellAfterUndo = model.document.paragraphs[4].content.string
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.insertLineBreak()
    let paragraphCountOutside = model.document.count
    let firstOutsideLine = model.document.paragraphs[0].content.string
    let secondOutsideLine = model.document.paragraphs[1].content.string

    // Assert
    #expect(cellAfterReplace == "Hel<br>rld\tOk")
    #expect(caretAfterReplace == TextPosition(paragraph: 4, offset: 7))
    #expect(cellAfterUndo == "HelloWorld\tOk")
    #expect(paragraphCountOutside == 6)
    #expect(firstOutsideLine == "In")
    #expect(secondOutsideLine == "tro")
  }

  @Test func movementAndDeletion_AcrossTableCellBreak_StepsAndDeletesBreakAtomically() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| Ab<br>Cd | Ok |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 2))

    // Act
    model.moveHorizontally(forward: true, extending: false)
    let afterMoveRight = model.caret
    model.moveHorizontally(forward: false, extending: false)
    let afterMoveLeft = model.caret
    model.moveHorizontally(forward: true, extending: false)
    model.deleteBackward()
    let afterBackspace = model.document.paragraphs[2].content.string
    let caretAfterBackspace = model.caret
    model.undo()
    model.setCaret(TextPosition(paragraph: 2, offset: 2))
    model.deleteForward()
    let afterDeleteForward = model.document.paragraphs[2].content.string
    let caretAfterDeleteForward = model.caret

    // Assert
    #expect(afterMoveRight == TextPosition(paragraph: 2, offset: 6))
    #expect(afterMoveLeft == TextPosition(paragraph: 2, offset: 2))
    #expect(afterBackspace == "AbCd\tOk")
    #expect(caretAfterBackspace == TextPosition(paragraph: 2, offset: 2))
    #expect(afterDeleteForward == "AbCd\tOk")
    #expect(caretAfterDeleteForward == TextPosition(paragraph: 2, offset: 2))
  }

  @Test func paste_WithHTMLBreakNewlineMode_RendersMultilineCellAndExpandsRowHeight() {
    // Arrange
    let singleModel = EditorModel(markdown: "| Item | Note |\n| --- | --- |\n| Plan | Line1 |")
    let model = EditorModel(markdown: "")
    let grid = [
      ["Item", "Note"],
      ["Plan", "Line1\nLine2\nLine3"],
    ]

    // Act
    let outcome = EditorTableOperations.paste(grid, newlineMode: .htmlBreak, in: model)
    let singleLayout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    let pastedLayout = NoteLayout(width: 900, theme: .standard(dark: false, bodySize: 17))
    singleLayout.update(singleModel)
    pastedLayout.update(model)
    let singleRow = singleLayout.layout(2)
    let pastedRow = pastedLayout.layout(2)
    let noteColumnLines = pastedRow.lines.filter { $0.column == 1 }
    let paragraph = model.document.paragraphs[2]
    let transformed = ParagraphLayout.transformTableCellBreaks(
      units: paragraph.content.text, content: paragraph.content, marked: nil)
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(outcome == .applied)
    #expect(noteColumnLines.count == 3)
    #expect(pastedRow.height > singleRow.height)
    #expect(
      String(decoding: transformed.displayUnits, as: UTF16.self) == "Plan\tLine1\nLine2\nLine3")
    #expect(exported == "| Item | Note |\n| --- | --- |\n| Plan | Line1<br>Line2<br>Line3 |")
    #expect(reloaded.paragraphs[2].content.string == "Plan\tLine1<br>Line2<br>Line3")
  }
}
