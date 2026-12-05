import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct OrderedListIndentRoundTripTests {
  @Test(arguments: [true, false])
  func indent_OrderedListSelection_UndoRedoAndReloadPreservesLinesDepthAndLink(
    isForward: Bool
  ) {
    // Arrange
    let source = "1. 親\n2. 一\n3. 二\n4. [三](https://example.org)"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 3, offset: 0)
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)

    // Act
    model.indent(by: 1)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let exported = model.document.exportMarkdown()
    model.selectAll()
    let copiedBeforeReload = model.selectedPlainText()

    let reloaded = EditorModel(markdown: exported)
    reloaded.selectAll()
    let copiedAfterReload = reloaded.selectedPlainText()

    // Assert
    #expect(afterUndo == source)
    #expect(exported == "1. 親\n   1. 一\n   2. 二\n2. [三](https://example.org)")
    #expect(copiedBeforeReload == "親\n一\n二\n三")
    #expect(copiedAfterReload == "親\n一\n二\n三")
    #expect(reloaded.document.count == 4)
    #expect(reloaded.document.paragraphs.map(\.content.block.depth) == [0, 1, 1, 0])
    #expect(
      reloaded.document.paragraphs[3].content.spans
        == [InlineSpan(0..<1, .link("https://example.org"))])
  }

  @Test func outdent_NestedOrderedListItems_ReloadInsertsNoBlankLineBeforeRemainingChild() {
    // Arrange
    let source = "1. 親\n   1. 一\n   2. 二\n   3. 三"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 3, offset: 0))

    // Act
    model.indent(by: -1)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.selectAll()

    // Assert
    #expect(afterUndo == source)
    #expect(exported == "1. 親\n2. 一\n3. 二\n   1. 三")
    #expect(reloaded.document.count == 4)
    #expect(reloaded.document.paragraphs.map(\.content.block.depth) == [0, 0, 0, 1])
    #expect(reloaded.selectedPlainText() == "親\n一\n二\n三")
  }

  @Test func deleteBackward_AtStartOfNestedOrderedItem_RenumbersRemainingChildren() {
    // Arrange
    let source = "1. 親\n   1. 一\n   2. 二\n   3. 三"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    model.deleteBackward()
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)

    // Assert
    #expect(exported == "1. 親\n2. 一\n   1. 二\n   2. 三")
    #expect(reloaded.document.count == 4)
    #expect(reloaded.document.paragraphs.map(\.content.block.depth) == [0, 0, 1, 1])
  }

  @Test func indentAndOutdent_TwoDigitOrderedList_PreservesDepthAndLineCountOnReload() {
    // Arrange
    let source = "10. 親\n11. 一\n12. 二\n13. 三"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 3, offset: 0))

    // Act
    model.indent(by: 1)
    let afterIndent = model.document.exportMarkdown()
    let reloadedAfterIndent = EditorModel(markdown: afterIndent)
    reloadedAfterIndent.selectAll()

    model.indent(by: -1)
    let afterOutdent = model.document.exportMarkdown()
    let reloadedAfterOutdent = EditorModel(markdown: afterOutdent)

    // Assert
    #expect(afterIndent == "10. 親\n    1. 一\n    2. 二\n11. 三")
    #expect(reloadedAfterIndent.document.count == 4)
    #expect(reloadedAfterIndent.document.paragraphs.map(\.content.block.depth) == [0, 1, 1, 0])
    #expect(reloadedAfterIndent.selectedPlainText() == "親\n一\n二\n三")
    #expect(afterOutdent == source)
    #expect(reloadedAfterOutdent.document.paragraphs.map(\.content.block.depth) == [0, 0, 0, 0])
  }

  @Test func outdent_NestedItemsUnderTwoDigitParent_ReloadPreservesRemainingChildDepth() {
    // Arrange
    let source = "10. 親\n    1. 一\n    2. 二\n    3. 三"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 3, offset: 0))

    // Act
    model.indent(by: -1)
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.selectAll()

    // Assert
    #expect(exported == "10. 親\n11. 一\n12. 二\n    1. 三")
    #expect(reloaded.document.count == 4)
    #expect(reloaded.document.paragraphs.map(\.content.block.depth) == [0, 0, 0, 1])
    #expect(reloaded.selectedPlainText() == "親\n一\n二\n三")
  }

  @Test func outdent_MarkerGrowsToTwoDigitsBeforeUnselectedNestedBullet_PreservesChildDepth() {
    // Arrange
    let source = "8. 親\n   1. 一\n   2. 二\n   - 三"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 3, offset: 0))

    // Act
    model.indent(by: -1)
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.selectAll()

    // Assert
    #expect(exported == "8. 親\n9. 一\n10. 二\n    - 三")
    #expect(reloaded.document.count == 4)
    #expect(reloaded.document.paragraphs.map(\.content.block.depth) == [0, 0, 0, 1])
    #expect(reloaded.selectedPlainText() == "親\n一\n二\n三")
  }

  @Test func indent_DocumentWithExistingBlankLine_PreservesOriginalBlankLineWithoutAddingExtra() {
    // Arrange
    let source = "1. 親\n\n2. 一\n3. 二"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0), head: TextPosition(paragraph: 3, offset: 1))

    // Act
    model.indent(by: 1)
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)

    // Assert
    #expect(exported == "1. 親\n\n   1. 一\n   2. 二")
    #expect(reloaded.document.count == 4)
    #expect(reloaded.document.paragraphs[1].content.isEmpty)
    #expect(reloaded.document.paragraphs.map(\.content.block.depth) == [0, 0, 1, 1])
  }

  @Test func indent_UnrelatedOrderedListAfterParagraph_KeepsOriginalStartNumber() {
    // Arrange
    let source = "1. 親\n2. 一\n3. 二\n\n本文\n\n5. 別\n6. リスト"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    model.indent(by: 1)
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == "1. 親\n   1. 一\n2. 二\n\n本文\n\n5. 別\n6. リスト")
  }
}
