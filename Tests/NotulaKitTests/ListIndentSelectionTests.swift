import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ListIndentSelectionTests {
  @Test(arguments: [true, false])
  func indent_BulletSelectionEndingAtNextParagraphStart_DoesNotMoveFollowingItem(
    isForward: Bool
  ) {
    // Arrange
    let source = "- 親\n- 一\n- 二\n- 三"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 3, offset: 0)
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)

    // Act
    model.indent(by: 1)
    let indented = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: indented)
    model.undo()
    let undone = model.document.exportMarkdown()
    let undoneSelection = model.selection
    model.redo()
    let redone = model.document.exportMarkdown()

    // Assert
    #expect(indented == "- 親\n  - 一\n  - 二\n- 三")
    #expect(reloaded.exportMarkdown() == indented)
    #expect(reloaded.paragraphs[3].content.block.depth == 0)
    #expect(reloaded.paragraphs[3].content.string == "三")
    #expect(undone == source)
    #expect(undoneSelection?.start == start)
    #expect(undoneSelection?.end == end)
    #expect(redone == indented)
  }

  @Test(arguments: [true, false])
  func outdent_BulletSelectionEndingAtNextParagraphStart_DoesNotMoveFollowingItem(
    isForward: Bool
  ) {
    // Arrange
    let source = "- 親\n  - 一\n  - 二\n  - 三"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 3, offset: 0)
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)

    // Act
    model.indent(by: -1)
    let outdented = model.document.exportMarkdown()
    model.undo()

    // Assert
    #expect(outdented == "- 親\n- 一\n- 二\n  - 三")
    #expect(model.document.exportMarkdown() == source)
  }

  @Test func indent_OrderedAndChecklistWithLinks_PreservesFollowingItemStateAndLink() {
    // Arrange
    let orderedSource = "1. 親\n2. 一\n3. 二\n4. [三](https://example.org)"
    let ordered = EditorModel(markdown: orderedSource)
    ordered.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 3, offset: 0))

    let taskSource = "- [ ] 親\n- [ ] 一\n- [x] 二\n- [x] [三](https://example.org)"
    let task = EditorModel(markdown: taskSource)
    task.select(
      anchor: TextPosition(paragraph: 3, offset: 0), head: TextPosition(paragraph: 1, offset: 0))

    // Act
    ordered.indent(by: 1)
    task.indent(by: 1)

    // Assert
    #expect(ordered.document.paragraphs[3].content.block.depth == 0)
    #expect(ordered.document.paragraphs[3].content.string == "三")
    #expect(
      ordered.document.paragraphs[3].content.spans
        == [InlineSpan(0..<1, .link("https://example.org"))])
    #expect(
      task.document.exportMarkdown()
        == "- [ ] 親\n  - [ ] 一\n  - [x] 二\n- [x] [三](https://example.org)")
    #expect(task.document.paragraphs[3].content.block.kind.task == .done)
    #expect(task.document.paragraphs[3].content.block.depth == 0)
  }

  @Test func indent_SelectionIncludingFirstCharacterOfLastParagraph_IncludesLastParagraph() {
    // Arrange
    let model = EditorModel(markdown: "- 親\n- 一\n- 二\n- 三")
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 3, offset: 1))

    // Act
    model.indent(by: 1)

    // Assert
    #expect(model.document.exportMarkdown() == "- 親\n  - 一\n  - 二\n  - 三")
  }

  @Test func indent_SingleParagraphSelectionAndEmptyItem_IndentsTargetOnly() {
    // Arrange
    let model = EditorModel(markdown: "- 親\n- 一\n- ")
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 1, offset: 1))

    // Act
    model.indent(by: 1)
    let afterSingle = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    model.indent(by: 1)

    // Assert
    #expect(afterSingle == "- 親\n  - 一\n- ")
    #expect(model.document.paragraphs[2].content.block.depth == 1)
  }

  @Test func indent_SelectionEndingAtEmptyFollowingItem_ExcludesEmptyItem() {
    // Arrange
    let model = EditorModel(markdown: "- 親\n- 一\n- 二\n- ")
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 3, offset: 0))

    // Act
    model.indent(by: 1)

    // Assert
    #expect(model.document.paragraphs[1].content.block.depth == 1)
    #expect(model.document.paragraphs[2].content.block.depth == 1)
    #expect(model.document.paragraphs[3].content.block.depth == 0)
  }

  @Test func indent_WithNestedChildrenAndListContinuation_PreservesUnselectedContinuation() {
    // Arrange
    let source = "- 親\n  - 一\n    - 子\n  - 二\n  - 三\n    三続き"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 4, offset: 0))

    // Act
    model.indent(by: -1)
    let outdented = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: outdented)

    // Assert
    #expect(model.document.paragraphs[1].content.block.depth == 0)
    #expect(model.document.paragraphs[2].content.block.depth == 1)
    #expect(model.document.paragraphs[3].content.block.depth == 0)
    #expect(model.document.paragraphs[4].content.block.depth == 1)
    #expect(model.document.paragraphs[5].content.block.isListContinuation)
    #expect(model.document.paragraphs[5].content.block.depth == 1)
    #expect(reloaded.paragraphs[5].content.block.isListContinuation)
    #expect(reloaded.paragraphs[5].content.string == "三続き")
  }

  @Test(arguments: [true, false])
  func indentThenOutdent_AfterUndoRedo_MatchesPathWithoutHistory(isForward: Bool) {
    // Arrange
    let source = "1. 親\n2. 一\n3. 二\n4. 三"
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 2, offset: 1)
    let direct = EditorModel(markdown: source)
    let viaHistory = EditorModel(markdown: source)
    for model in [direct, viaHistory] {
      model.select(anchor: isForward ? start : end, head: isForward ? end : start)
      model.indent(by: 1)
    }
    let selectionAfterIndent = viaHistory.selection

    // Act
    viaHistory.undo()
    viaHistory.redo()
    let selectionAfterRedo = viaHistory.selection
    direct.indent(by: -1)
    viaHistory.indent(by: -1)

    // Assert
    #expect(selectionAfterRedo?.start == selectionAfterIndent?.start)
    #expect(selectionAfterRedo?.end == selectionAfterIndent?.end)
    #expect(viaHistory.document.exportMarkdown() == direct.document.exportMarkdown())
    #expect(viaHistory.document.exportMarkdown() == source)
  }

  @Test func tabAndShiftTabPath_OnListSelection_IndentsAndOutdentsWithoutMovingNextItem() {
    // Arrange
    let source = "- 親\n- 一\n- 二\n- 三"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 3, offset: 0))

    // Act
    if !model.moveCell(forward: true) { model.indent(by: 1) }
    let afterTab = model.document.exportMarkdown()
    if !model.moveCell(forward: false) { model.indent(by: -1) }
    let afterShiftTab = model.document.exportMarkdown()

    // Assert
    #expect(afterTab == "- 親\n  - 一\n  - 二\n- 三")
    #expect(afterShiftTab == source)
  }
}
