import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorBlockOperationsTests {
  @Test func resolveRange_NestedListAndContinuation_GroupsEntireSubtree() {
    // Arrange
    let markdown = """
      - Parent
        - Child 1
        - Child 2
        Continued line
      - Sibling
      """
    let model = EditorModel(markdown: markdown)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let parentRange = EditorBlockOperations.resolveRange(in: model)
    model.setCaret(TextPosition(paragraph: 3, offset: 2))
    let continuationRange = EditorBlockOperations.resolveRange(in: model)
    model.setCaret(TextPosition(paragraph: 1, offset: 1))
    let childRange = EditorBlockOperations.resolveRange(in: model)

    // Assert
    #expect(parentRange == .success(EditorBlockRange(paragraphRange: 0...3)))
    #expect(continuationRange == .success(EditorBlockRange(paragraphRange: 0...3)))
    #expect(childRange == .success(EditorBlockRange(paragraphRange: 1...1)))
  }

  @Test func resolveRange_QuoteTableFenceAndAttachment_GroupsWholeBlocks() {
    // Arrange
    let source = """
      > Quote 1
      > Quote 2

      | A | B |
      | - | - |
      | 1 | 2 |

      ```swift
      let x = 1
      ```

      ![alt](image.png)
      """
    let imported = MarkdownCodec.importMarkdown(
      source, attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let document = NoteDocument(contents: imported.lines, lineEnding: imported.lineEnding)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let quoteRange = EditorBlockOperations.resolveRange(in: model)
    model.setCaret(TextPosition(paragraph: 4, offset: 0))
    let tableRange = EditorBlockOperations.resolveRange(in: model)
    model.setCaret(TextPosition(paragraph: 8, offset: 3))
    let fenceRange = EditorBlockOperations.resolveRange(in: model)
    let attachmentIndex = document.count - 1
    model.setCaret(TextPosition(paragraph: attachmentIndex, offset: 0))
    let attachmentRange = EditorBlockOperations.resolveRange(in: model)

    // Assert
    #expect(quoteRange == .success(EditorBlockRange(paragraphRange: 0...1)))
    #expect(tableRange == .success(EditorBlockRange(paragraphRange: 3...5)))
    #expect(fenceRange == .success(EditorBlockRange(paragraphRange: 7...9)))
    #expect(
      attachmentRange
        == .success(EditorBlockRange(paragraphRange: attachmentIndex...attachmentIndex)))
  }

  @Test func resolveRange_PartialSelectionAcrossTableFenceOrQuote_RejectsUnsupportedContext() {
    // Arrange
    let source = """
      | A | B |
      | - | - |
      | 1 | 2 |
      ```swift
      let x = 1
      ```
      > Quote 1
      > Quote 2
      After
      """
    let model = EditorModel(markdown: source)

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1)
    )
    let singleCellInTable = EditorBlockOperations.resolveRange(in: model)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 0)
    )
    let partialTable = EditorBlockOperations.resolveRange(in: model)
    model.select(
      anchor: TextPosition(paragraph: 4, offset: 0),
      head: TextPosition(paragraph: 5, offset: 0)
    )
    let partialFence = EditorBlockOperations.resolveRange(in: model)
    model.select(
      anchor: TextPosition(paragraph: 7, offset: 0),
      head: TextPosition(paragraph: 8, offset: 2)
    )
    let partialQuoteToOutside = EditorBlockOperations.resolveRange(in: model)
    let moveOutcome = EditorBlockOperations.moveUp(in: model)

    // Assert
    #expect(singleCellInTable == .success(EditorBlockRange(paragraphRange: 0...2)))
    #expect(partialTable == .failure(.unsupportedContext))
    #expect(partialFence == .failure(.unsupportedContext))
    #expect(partialQuoteToOutside == .failure(.unsupportedContext))
    #expect(moveOutcome == .rejected(.unsupportedContext))
  }

  @Test func moveUpAndDown_TableFenceQuoteAndNestedList_MovesWholeUnitInSingleUndo() {
    // Arrange
    let original = """
      Intro
      | A | B |
      | - | - |
      | 1 | 2 |
      ```swift
      let value = 42
      ```
      """
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 3, offset: 1))

    // Act
    let moveUpOutcome = EditorBlockOperations.moveUp(in: model)
    let afterMoveUp = model.document.exportMarkdown()
    let caretAfterMoveUp = model.caret
    let moveDownOutcome = EditorBlockOperations.moveDown(in: model)
    let afterMoveDown = model.document.exportMarkdown()
    model.undo()
    let afterFirstUndo = model.document.exportMarkdown()
    model.undo()
    let afterSecondUndo = model.document.exportMarkdown()

    // Assert
    #expect(moveUpOutcome == .applied)
    #expect(afterMoveUp.hasPrefix("| A | B |\n"))
    #expect(caretAfterMoveUp == TextPosition(paragraph: 2, offset: 1))
    #expect(moveDownOutcome == .applied)
    #expect(afterMoveDown == original)
    #expect(afterFirstUndo == afterMoveUp)
    #expect(afterSecondUndo == original)
  }

  @Test func moveUpAndDown_NestedListSubtree_MovesWholeSubtreeAndRespectsBoundaries() {
    // Arrange
    let original = """
      - First
        - Child A
        - Child B
      - Second
      """
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    let topBoundaryOutcome = EditorBlockOperations.moveUp(in: model)
    let moveSubtreeDown = EditorBlockOperations.moveDown(in: model)
    let afterSubtreeDown = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 2, offset: 1))
    let childTopBoundary = EditorBlockOperations.moveUp(in: model)
    let childMoveDown = EditorBlockOperations.moveDown(in: model)
    let afterChildMoveDown = model.document.exportMarkdown()
    model.undo()
    model.undo()

    // Assert
    #expect(topBoundaryOutcome == .rejected(.noChange))
    #expect(moveSubtreeDown == .applied)
    #expect(
      afterSubtreeDown == """
        - Second
        - First
          - Child A
          - Child B
        """)
    #expect(childTopBoundary == .rejected(.noChange))
    #expect(childMoveDown == .applied)
    #expect(
      afterChildMoveDown == """
        - Second
        - First
          - Child B
          - Child A
        """)
    #expect(model.document.exportMarkdown() == original)
  }

  @Test func duplicate_FencedCodeBlock_DuplicatesWholeBlockAndRestoresOnSingleUndo() {
    // Arrange
    let original = """
      ```swift
      print("hi")
      ```
      After
      """
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 1, offset: 5))

    // Act
    let outcome = EditorBlockOperations.duplicate(in: model)
    let duplicatedMarkdown = model.document.exportMarkdown()
    let caretAfterDuplicate = model.caret
    model.undo()
    let restoredMarkdown = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(
      duplicatedMarkdown == """
        ```swift
        print("hi")
        ```
        ```swift
        print("hi")
        ```
        After
        """)
    #expect(caretAfterDuplicate == TextPosition(paragraph: 4, offset: 5))
    #expect(restoredMarkdown == original)
  }

  @Test func delete_LastAndSingleParagraph_LeavesEmptyParagraphAndUndoesCleanly() {
    // Arrange
    let model = EditorModel(markdown: "# Title")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    let deleteOutcome = EditorBlockOperations.delete(in: model)
    let emptyAfterDelete = model.document.exportMarkdown()
    let countAfterDelete = model.document.count
    let blockAfterDelete = model.document.paragraphs[0].content.block
    let caretAfterDelete = model.caret
    let secondDeleteOutcome = EditorBlockOperations.delete(in: model)
    model.undo()
    let restored = model.document.exportMarkdown()

    // Assert
    #expect(deleteOutcome == .applied)
    #expect(countAfterDelete == 1)
    #expect(emptyAfterDelete == "")
    #expect(blockAfterDelete == .paragraph)
    #expect(caretAfterDelete == TextPosition(paragraph: 0, offset: 0))
    #expect(secondDeleteOutcome == .rejected(.noChange))
    #expect(restored == "# Title")
    #expect(model.caret == TextPosition(paragraph: 0, offset: 2))
  }

  @Test func operations_BOMAndMixedLineEndings_PreservesBOMAndRoundTripsUndoRedo() {
    // Arrange
    let original = "\u{FEFF}First\r\nSecond\nThird"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    let moveOutcome = EditorBlockOperations.moveDown(in: model)
    let afterMove = model.document.exportMarkdown()
    let duplicateOutcome = EditorBlockOperations.duplicate(in: model)
    let afterDuplicate = model.document.exportMarkdown()
    model.undo()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(moveOutcome == .applied)
    #expect(afterMove.hasPrefix("\u{FEFF}Second"))
    #expect(duplicateOutcome == .applied)
    #expect(afterDuplicate.hasPrefix("\u{FEFF}Second"))
    #expect(afterDuplicate.components(separatedBy: "\u{FEFF}").count == 2)
    #expect(afterUndo == original)
    #expect(afterRedo == afterMove)
  }

  @Test func operations_ReadOnlyAndComposing_RejectWithoutMutation() {
    // Arrange
    let original = "First\nSecond"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let readOnlyMove = EditorBlockOperations.moveUp(in: model, isReadOnly: true)
    let readOnlyDuplicate = EditorBlockOperations.duplicate(in: model, isReadOnly: true)
    let readOnlyDelete = EditorBlockOperations.delete(in: model, isReadOnly: true)
    model.setMarked("へんかん", selected: 0..<4)
    let composingMove = EditorBlockOperations.moveUp(in: model)
    let composingCanDelete = EditorBlockOperations.canDelete(in: model)

    // Assert
    #expect(readOnlyMove == .rejected(.readOnly))
    #expect(readOnlyDuplicate == .rejected(.readOnly))
    #expect(readOnlyDelete == .rejected(.readOnly))
    #expect(composingMove == .rejected(.composing))
    #expect(!composingCanDelete)
    #expect(model.document.exportMarkdown() == original)
  }

  @Test func moveUpAndDown_SiblingAfterGrandchildList_SkipsSubtreeAndRestoresOrder() {
    // Arrange
    let original = "- parent\n  - child1\n    - grand\n  - child2"
    let expected = "- parent\n  - child2\n  - child1\n    - grand"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 3, offset: 0))

    // Act
    let canMoveUpBefore = EditorBlockOperations.canMoveUp(in: model)
    let moveUpOutcome = EditorBlockOperations.moveUp(in: model)
    let afterMoveUp = model.document.exportMarkdown()
    let moveDownOutcome = EditorBlockOperations.moveDown(in: model)
    let afterMoveDown = model.document.exportMarkdown()

    // Assert
    #expect(canMoveUpBefore)
    #expect(moveUpOutcome == .applied)
    #expect(afterMoveUp == expected)
    #expect(moveDownOutcome == .applied)
    #expect(afterMoveDown == original)
  }
}
