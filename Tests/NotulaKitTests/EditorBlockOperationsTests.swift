import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorBlockOperationsTests {
  // MARK: - Nested types

  private struct AutolinkCardAdapter: AttachmentSyntaxAdapterProtocol {
    let syntaxID = "autolink-card"

    func parseBlock(_ units: [UInt16]) -> AttachmentReference? {
      let line = String(decoding: units, as: UTF16.self)
      guard line.hasPrefix("<https://"), line.hasSuffix(">") else { return nil }
      let url = String(line.dropFirst().dropLast())
      guard !url.isEmpty else { return nil }
      return AttachmentReference(source: url, syntaxID: syntaxID)
    }

    func printBlock(_ reference: AttachmentReference) -> [UInt16]? {
      guard reference.syntaxID == syntaxID else { return nil }
      return Array("<\(reference.source)>".utf16)
    }
  }

  private struct AttachmentCardFixture {
    let label: String
    let source: String
    let cardIndex: Int
    let expectedAfterDelete: String
    let expectedAfterLink: String
  }

  // MARK: - Tests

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
    let problemsAfterMoveUp = RoundTrip.problems(
      model: model.document.contents, exported: afterMoveUp)
    let mismatchesAfterMoveUp = RoundTrip.mismatches(
      model.document.contents, MarkdownCodec.importMarkdown(afterMoveUp).lines,
      printed: afterMoveUp)
    let caretAfterMoveUp = model.caret
    let moveDownOutcome = EditorBlockOperations.moveDown(in: model)
    let afterMoveDown = model.document.exportMarkdown()
    let problemsAfterMoveDown = RoundTrip.problems(
      model: model.document.contents, exported: afterMoveDown)
    let mismatchesAfterMoveDown = RoundTrip.mismatches(
      model.document.contents, MarkdownCodec.importMarkdown(afterMoveDown).lines,
      printed: afterMoveDown)
    model.undo()
    let afterFirstUndo = model.document.exportMarkdown()
    model.undo()
    let afterSecondUndo = model.document.exportMarkdown()

    // Assert
    #expect(moveUpOutcome == .applied)
    #expect(
      afterMoveUp == """
        | A | B |
        | - | - |
        | 1 | 2 |

        Intro
        ```swift
        let value = 42
        ```
        """)
    #expect(problemsAfterMoveUp.isEmpty)
    #expect(mismatchesAfterMoveUp.isEmpty)
    #expect(caretAfterMoveUp == TextPosition(paragraph: 2, offset: 1))
    #expect(moveDownOutcome == .applied)
    #expect(
      afterMoveDown == """
        Intro

        | A | B |
        | - | - |
        | 1 | 2 |
        ```swift
        let value = 42
        ```
        """)
    #expect(problemsAfterMoveDown.isEmpty)
    #expect(mismatchesAfterMoveDown.isEmpty)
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

  @Test func moveUpAndDown_BlankSeparatedParagraphs_SwapsPreservingSeparatorsAndTrailingNewline() {
    // Arrange
    let original = "one\n\ntwo\n\nthree\n"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 2, offset: 1))

    // Act
    let moveUpOutcome = EditorBlockOperations.moveUp(in: model)
    let afterMoveUp = model.document.exportMarkdown()
    let caretAfterMoveUp = model.caret
    let moveDownToOriginal = EditorBlockOperations.moveDown(in: model)
    let afterReturn = model.document.exportMarkdown()
    let moveDownToBottom = EditorBlockOperations.moveDown(in: model)
    let afterMoveBottom = model.document.exportMarkdown()
    let caretAtBottom = model.caret
    let bottomBoundaryOutcome = EditorBlockOperations.moveDown(in: model)
    model.undo()
    let afterUndoBottom = model.document.exportMarkdown()
    model.undo()
    let afterUndoReturn = model.document.exportMarkdown()
    model.undo()
    let afterUndoAll = model.document.exportMarkdown()

    // Assert
    #expect(moveUpOutcome == .applied)
    #expect(afterMoveUp == "two\n\none\n\nthree\n")
    #expect(caretAfterMoveUp == TextPosition(paragraph: 0, offset: 1))
    #expect(moveDownToOriginal == .applied)
    #expect(afterReturn == original)
    #expect(moveDownToBottom == .applied)
    #expect(afterMoveBottom == "one\n\nthree\n\ntwo\n")
    #expect(caretAtBottom == TextPosition(paragraph: 4, offset: 1))
    #expect(bottomBoundaryOutcome == .rejected(.noChange))
    #expect(afterUndoBottom == original)
    #expect(afterUndoReturn == "two\n\none\n\nthree\n")
    #expect(afterUndoAll == original)
  }

  @Test
  func moveUpAndDown_MixedBlockTypesSeparatedByBlankLines_SwapsWholeBlocksPreservingSeparators() {
    // Arrange
    let original = """
      # Heading

      > Quote 1
      > Quote 2

      | A | B |
      | - | - |
      | 1 | 2 |

      ```swift
      let x = 1
      ```
      """
    let expectedAfterDown = """
      # Heading

      | A | B |
      | - | - |
      | 1 | 2 |

      > Quote 1
      > Quote 2

      ```swift
      let x = 1
      ```
      """
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 3, offset: 4))

    // Act
    let moveDownOutcome = EditorBlockOperations.moveDown(in: model)
    let afterMoveDown = model.document.exportMarkdown()
    let caretAfterMoveDown = model.caret
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(moveDownOutcome == .applied)
    #expect(afterMoveDown == expectedAfterDown)
    #expect(caretAfterMoveDown == TextPosition(paragraph: 7, offset: 4))
    #expect(afterUndo == original)
  }

  @Test
  func moveUpAndDown_MultipleAndLeadingTrailingBlankLines_PreservesBlanksAndRejectsBlankMoves() {
    // Arrange
    let original = "\nFirst\n\n\nSecond\n"
    let model = EditorModel(markdown: original)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let leadingBlankUp = EditorBlockOperations.moveUp(in: model)
    let leadingBlankDown = EditorBlockOperations.moveDown(in: model)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    let middleBlankUp = EditorBlockOperations.moveUp(in: model)
    let middleBlankDown = EditorBlockOperations.moveDown(in: model)
    model.setCaret(TextPosition(paragraph: 1, offset: 2))
    let firstTopBoundary = EditorBlockOperations.moveUp(in: model)
    let firstMoveDown = EditorBlockOperations.moveDown(in: model)
    let afterSwap = model.document.exportMarkdown()
    let caretAfterSwap = model.caret
    let bottomBoundary = EditorBlockOperations.moveDown(in: model)
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(leadingBlankUp == .rejected(.noChange))
    #expect(leadingBlankDown == .rejected(.noChange))
    #expect(middleBlankUp == .rejected(.noChange))
    #expect(middleBlankDown == .rejected(.noChange))
    #expect(firstTopBoundary == .rejected(.noChange))
    #expect(firstMoveDown == .applied)
    #expect(afterSwap == "\nSecond\n\n\nFirst\n")
    #expect(caretAfterSwap == TextPosition(paragraph: 4, offset: 2))
    #expect(bottomBoundary == .rejected(.noChange))
    #expect(afterUndo == original)
  }

  @Test func moveUpAndDown_BOMWithBlankSeparator_TransfersBOMAndRestoresOnSingleUndo() {
    // Arrange
    let original = "\u{FEFF}First\n\nSecond"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    let moveDownOutcome = EditorBlockOperations.moveDown(in: model)
    let afterMoveDown = model.document.exportMarkdown()
    let caretAfterMoveDown = model.caret
    let moveUpOutcome = EditorBlockOperations.moveUp(in: model)
    let afterMoveUp = model.document.exportMarkdown()
    let caretAfterMoveUp = model.caret
    model.undo()
    let afterFirstUndo = model.document.exportMarkdown()
    model.undo()
    let afterSecondUndo = model.document.exportMarkdown()

    // Assert
    #expect(moveDownOutcome == .applied)
    #expect(afterMoveDown == "\u{FEFF}Second\n\nFirst")
    #expect(afterMoveDown.components(separatedBy: "\u{FEFF}").count == 2)
    #expect(caretAfterMoveDown == TextPosition(paragraph: 2, offset: 2))
    #expect(moveUpOutcome == .applied)
    #expect(afterMoveUp == original)
    #expect(afterMoveUp.components(separatedBy: "\u{FEFF}").count == 2)
    #expect(caretAfterMoveUp == TextPosition(paragraph: 0, offset: 2))
    #expect(afterFirstUndo == "\u{FEFF}Second\n\nFirst")
    #expect(afterSecondUndo == original)
  }

  @Test func moveUpAndDown_LooseNestedList_SwapsChildrenPreservingBlankAndRespectsBoundary() {
    // Arrange
    let original = """
      - Parent
        - Child 1

        - Child 2
      - Other
      """
    let expectedSwapped = """
      - Parent
        - Child 2

        - Child 1
      - Other
      """
    let model = EditorModel(markdown: original)

    // Act
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    let innerBlankUp = EditorBlockOperations.moveUp(in: model)
    let innerBlankDown = EditorBlockOperations.moveDown(in: model)
    model.setCaret(TextPosition(paragraph: 1, offset: 3))
    let childTopBoundary = EditorBlockOperations.moveUp(in: model)
    let childMoveDown = EditorBlockOperations.moveDown(in: model)
    let afterChildDown = model.document.exportMarkdown()
    let caretAfterChildDown = model.caret
    let childBottomBoundary = EditorBlockOperations.moveDown(in: model)
    let childMoveUp = EditorBlockOperations.moveUp(in: model)
    let afterChildUp = model.document.exportMarkdown()
    model.undo()
    model.undo()

    // Assert
    #expect(innerBlankUp == .rejected(.noChange))
    #expect(innerBlankDown == .rejected(.noChange))
    #expect(childTopBoundary == .rejected(.noChange))
    #expect(childMoveDown == .applied)
    #expect(afterChildDown == expectedSwapped)
    #expect(caretAfterChildDown == TextPosition(paragraph: 3, offset: 3))
    #expect(childBottomBoundary == .rejected(.noChange))
    #expect(childMoveUp == .applied)
    #expect(afterChildUp == original)
    #expect(model.document.exportMarkdown() == original)
  }

  @Test func resolveRangeAndMove_AdjacentAlertsInMemory_TreatsEachAlertAsDistinctUnit() {
    // Arrange
    let contents = [
      LineContent(block: BlockStyle(kind: .alert(.note), quote: 1)),
      LineContent("A", block: BlockStyle(quote: 1)),
      LineContent(block: BlockStyle(kind: .alert(.tip), quote: 1)),
      LineContent("B", block: BlockStyle(quote: 1)),
    ]
    let document = NoteDocument(contents: contents, lineEnding: .lf)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 1))
    let firstAlertRange = EditorBlockOperations.resolveRange(in: model)
    model.setCaret(TextPosition(paragraph: 3, offset: 1))
    let secondAlertRange = EditorBlockOperations.resolveRange(in: model)
    let moveUpOutcome = EditorBlockOperations.moveUp(in: model)
    let afterMoveExport = model.document.exportMarkdown()
    let problemsAfterMove = RoundTrip.problems(
      model: model.document.contents, exported: afterMoveExport)
    let mismatchesAfterMove = RoundTrip.mismatches(
      model.document.contents, MarkdownCodec.importMarkdown(afterMoveExport).lines,
      printed: afterMoveExport)
    let kindsAfterMove = model.document.paragraphs.map(\.content.block.kind)
    let textsAfterMove = model.document.paragraphs.map(\.content.string)
    let caretAfterMove = model.caret
    model.undo()
    let kindsAfterUndo = model.document.paragraphs.map(\.content.block.kind)

    // Assert
    #expect(firstAlertRange == .success(EditorBlockRange(paragraphRange: 0...1)))
    #expect(secondAlertRange == .success(EditorBlockRange(paragraphRange: 2...3)))
    #expect(moveUpOutcome == .applied)
    #expect(afterMoveExport == "> [!TIP]\n> B\n\n> [!NOTE]\n> A")
    #expect(problemsAfterMove.isEmpty)
    #expect(mismatchesAfterMove.isEmpty)
    #expect(kindsAfterMove == [.alert(.tip), .paragraph, .paragraph, .alert(.note), .paragraph])
    #expect(textsAfterMove == ["", "B", "", "", "A"])
    #expect(caretAfterMove == TextPosition(paragraph: 1, offset: 1))
    #expect(kindsAfterUndo == [.alert(.note), .paragraph, .alert(.tip), .paragraph])
  }

  @Test func duplicate_BlocksRequiringSeparators_InsertsBlankLineAndRestoresOnSingleUndo() {
    // Arrange
    let paragraphOriginal = "one\n\ntwo\n\nthree\n"
    let paragraphModel = EditorModel(markdown: paragraphOriginal)
    paragraphModel.setCaret(TextPosition(paragraph: 2, offset: 2))

    let quoteOriginal = "> Quote 1\n> Quote 2"
    let quoteModel = EditorModel(markdown: quoteOriginal)
    quoteModel.setCaret(TextPosition(paragraph: 1, offset: 3))

    let alertOriginal = "> [!NOTE]\n> Body"
    let alertModel = EditorModel(markdown: alertOriginal)
    alertModel.setCaret(TextPosition(paragraph: 1, offset: 2))

    let tableOriginal = "| A | B |\n| - | - |\n| 1 | 2 |"
    let tableModel = EditorModel(markdown: tableOriginal)
    tableModel.setCaret(TextPosition(paragraph: 2, offset: 1))

    let htmlOriginal = "<div>\nhello\n</div>"
    let htmlModel = EditorModel(markdown: htmlOriginal)
    htmlModel.setCaret(TextPosition(paragraph: 1, offset: 2))

    // Act
    let paragraphOutcome = EditorBlockOperations.duplicate(in: paragraphModel)
    let paragraphAfter = paragraphModel.document.exportMarkdown()
    let paragraphCaret = paragraphModel.caret
    paragraphModel.undo()

    let quoteOutcome = EditorBlockOperations.duplicate(in: quoteModel)
    let quoteAfter = quoteModel.document.exportMarkdown()
    let quoteCaret = quoteModel.caret
    quoteModel.undo()

    let alertOutcome = EditorBlockOperations.duplicate(in: alertModel)
    let alertAfter = alertModel.document.exportMarkdown()
    let alertCaret = alertModel.caret
    alertModel.undo()

    let tableOutcome = EditorBlockOperations.duplicate(in: tableModel)
    let tableAfter = tableModel.document.exportMarkdown()
    let tableCaret = tableModel.caret
    tableModel.undo()

    let htmlOutcome = EditorBlockOperations.duplicate(in: htmlModel)
    let htmlAfter = htmlModel.document.exportMarkdown()
    let htmlCaret = htmlModel.caret
    htmlModel.undo()

    // Assert
    #expect(paragraphOutcome == .applied)
    #expect(paragraphAfter == "one\n\ntwo\n\ntwo\n\nthree\n")
    #expect(paragraphCaret == TextPosition(paragraph: 4, offset: 2))
    #expect(paragraphModel.document.exportMarkdown() == paragraphOriginal)

    #expect(quoteOutcome == .applied)
    #expect(quoteAfter == "> Quote 1\n> Quote 2\n\n> Quote 1\n> Quote 2")
    #expect(quoteCaret == TextPosition(paragraph: 4, offset: 3))
    #expect(quoteModel.document.exportMarkdown() == quoteOriginal)

    #expect(alertOutcome == .applied)
    #expect(alertAfter == "> [!NOTE]\n> Body\n\n> [!NOTE]\n> Body")
    #expect(alertCaret == TextPosition(paragraph: 4, offset: 2))
    #expect(alertModel.document.exportMarkdown() == alertOriginal)

    #expect(tableOutcome == .applied)
    #expect(tableAfter == "| A | B |\n| - | - |\n| 1 | 2 |\n\n| A | B |\n| - | - |\n| 1 | 2 |")
    #expect(tableCaret == TextPosition(paragraph: 6, offset: 1))
    #expect(tableModel.document.exportMarkdown() == tableOriginal)

    #expect(htmlOutcome == .applied)
    #expect(htmlAfter == "<div>\nhello\n</div>\n\n<div>\nhello\n</div>")
    #expect(htmlCaret == TextPosition(paragraph: 5, offset: 2))
    #expect(htmlModel.document.exportMarkdown() == htmlOriginal)
  }

  @Test func duplicate_BlocksNotRequiringSeparators_KeepsAdjacentAndRestoresOnSingleUndo() {
    // Arrange
    let headingModel = EditorModel(markdown: "# Title")
    headingModel.setCaret(TextPosition(paragraph: 0, offset: 2))

    let listModel = EditorModel(markdown: "- Item 1")
    listModel.setCaret(TextPosition(paragraph: 0, offset: 1))

    let ruleModel = EditorModel(markdown: "---")
    ruleModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let emptyModel = EditorModel(markdown: "")
    emptyModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let importedAttachment = MarkdownCodec.importMarkdown(
      "![alt](image.png)", attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let attachmentDocument = NoteDocument(
      contents: importedAttachment.lines, lineEnding: importedAttachment.lineEnding)
    let attachmentModel = EditorModel(
      document: attachmentDocument,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    attachmentModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let headingOutcome = EditorBlockOperations.duplicate(in: headingModel)
    let headingAfter = headingModel.document.exportMarkdown()
    let listOutcome = EditorBlockOperations.duplicate(in: listModel)
    let listAfter = listModel.document.exportMarkdown()
    let ruleOutcome = EditorBlockOperations.duplicate(in: ruleModel)
    let ruleAfter = ruleModel.document.exportMarkdown()
    let emptyOutcome = EditorBlockOperations.duplicate(in: emptyModel)
    let emptyAfter = emptyModel.document.exportMarkdown()
    let attachmentOutcome = EditorBlockOperations.duplicate(in: attachmentModel)
    let attachmentCount = attachmentModel.document.count

    // Assert
    #expect(headingOutcome == .applied)
    #expect(headingAfter == "# Title\n# Title")
    #expect(listOutcome == .applied)
    #expect(listAfter == "- Item 1\n- Item 1")
    #expect(ruleOutcome == .applied)
    #expect(ruleAfter == "---\n---")
    #expect(emptyOutcome == .applied)
    #expect(emptyAfter == "\n")
    #expect(attachmentOutcome == .applied)
    #expect(attachmentCount == 2)
  }

  @Test func delete_BlankSeparatedBlocks_PreservesSurroundingBlanksTransfersBOMAndUndoes() {
    // Arrange
    let bomOriginal = "\u{FEFF}First\n\nSecond"
    let bomModel = EditorModel(markdown: bomOriginal)
    bomModel.setCaret(TextPosition(paragraph: 0, offset: 1))

    let middleOriginal = "First\n\nSecond\n\nThird"
    let middleModel = EditorModel(markdown: middleOriginal)
    middleModel.setCaret(TextPosition(paragraph: 2, offset: 2))

    let lastOriginal = "First\n\nSecond"
    let lastModel = EditorModel(markdown: lastOriginal)
    lastModel.setCaret(TextPosition(paragraph: 2, offset: 1))

    let trailingOriginal = "one\n\ntwo\n\nthree\n"
    let trailingModel = EditorModel(markdown: trailingOriginal)
    trailingModel.setCaret(TextPosition(paragraph: 4, offset: 1))

    let blankOriginal = "First\n\n\nSecond"
    let blankModel = EditorModel(markdown: blankOriginal)
    blankModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let bomOutcome = EditorBlockOperations.delete(in: bomModel)
    let bomAfter = bomModel.document.exportMarkdown()
    let bomCaret = bomModel.caret
    let bomPreservedOnFirst = bomModel.document.paragraphs[0].content.hasLeadingBOM
    bomModel.undo()

    let middleOutcome = EditorBlockOperations.delete(in: middleModel)
    let middleAfter = middleModel.document.exportMarkdown()
    let middleCaret = middleModel.caret
    middleModel.undo()

    let lastOutcome = EditorBlockOperations.delete(in: lastModel)
    let lastAfter = lastModel.document.exportMarkdown()
    let lastCaret = lastModel.caret
    lastModel.undo()

    let trailingOutcome = EditorBlockOperations.delete(in: trailingModel)
    let trailingAfter = trailingModel.document.exportMarkdown()
    trailingModel.undo()

    let blankOutcome = EditorBlockOperations.delete(in: blankModel)
    let blankAfter = blankModel.document.exportMarkdown()
    blankModel.undo()

    // Assert
    #expect(bomOutcome == .applied)
    #expect(bomAfter == "\u{FEFF}\nSecond")
    #expect(bomPreservedOnFirst)
    #expect(bomCaret == TextPosition(paragraph: 0, offset: 0))
    #expect(bomModel.document.exportMarkdown() == bomOriginal)

    #expect(middleOutcome == .applied)
    #expect(middleAfter == "First\n\n\nThird")
    #expect(middleCaret == TextPosition(paragraph: 2, offset: 0))
    #expect(middleModel.document.exportMarkdown() == middleOriginal)

    #expect(lastOutcome == .applied)
    #expect(lastAfter == "First\n")
    #expect(lastCaret == TextPosition(paragraph: 1, offset: 0))
    #expect(lastModel.document.exportMarkdown() == lastOriginal)

    #expect(trailingOutcome == .applied)
    #expect(trailingAfter == "one\n\ntwo\n\n")
    #expect(trailingModel.document.exportMarkdown() == trailingOriginal)

    #expect(blankOutcome == .applied)
    #expect(blankAfter == "First\n\nSecond")
    #expect(blankModel.document.exportMarkdown() == blankOriginal)
  }

  @Test
  func deleteAndReplace_AttachmentCardFollowedByBlankLine_PreservesTrailingBlankAcrossLFAndCRLF() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [AutolinkCardAdapter()])
    let fixtures: [AttachmentCardFixture] = [
      AttachmentCardFixture(
        label: "leading-lf",
        source: "<https://example.com/b>\n\n後",
        cardIndex: 0,
        expectedAfterDelete: "\n後",
        expectedAfterLink: "[B](https://example.com/b)\n\n後"
      ),
      AttachmentCardFixture(
        label: "leading-crlf",
        source: "<https://example.com/b>\r\n\r\n後",
        cardIndex: 0,
        expectedAfterDelete: "\r\n後",
        expectedAfterLink: "[B](https://example.com/b)\r\n\r\n後"
      ),
      AttachmentCardFixture(
        label: "middle-lf",
        source: "前\n\n<https://example.com/b>\n\n後",
        cardIndex: 2,
        expectedAfterDelete: "前\n\n\n後",
        expectedAfterLink: "前\n\n[B](https://example.com/b)\n\n後"
      ),
      AttachmentCardFixture(
        label: "middle-crlf",
        source: "前\r\n\r\n<https://example.com/b>\r\n\r\n後",
        cardIndex: 2,
        expectedAfterDelete: "前\r\n\r\n\r\n後",
        expectedAfterLink: "前\r\n\r\n[B](https://example.com/b)\r\n\r\n後"
      ),
    ]

    // Act & Assert
    for fixture in fixtures {
      let replaceDoc = NoteDocument(source: fixture.source, codec: codec)
      let replaceModel = EditorModel(
        document: replaceDoc,
        history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
      let replaceOutcome = EditorAttachmentResizer.replaceWithLink(
        title: "B",
        url: "https://example.com/b",
        paragraph: fixture.cardIndex,
        in: replaceModel)
      let afterReplace = replaceModel.document.export(using: codec)
      replaceModel.undo()
      let afterReplaceUndo = replaceModel.document.export(using: codec)

      #expect(replaceOutcome == .applied, Comment(rawValue: "replace \(fixture.label)"))
      #expect(
        afterReplace.utf8.elementsEqual(fixture.expectedAfterLink.utf8),
        Comment(rawValue: "replace \(fixture.label): \(afterReplace.debugDescription)"))
      #expect(
        afterReplaceUndo.utf8.elementsEqual(fixture.source.utf8),
        Comment(rawValue: "replace undo \(fixture.label)"))

      let deleteDoc = NoteDocument(source: fixture.source, codec: codec)
      let deleteModel = EditorModel(
        document: deleteDoc,
        history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
      deleteModel.setCaret(TextPosition(paragraph: fixture.cardIndex, offset: 0))
      let deleteOutcome = EditorBlockOperations.delete(in: deleteModel)
      let afterDelete = deleteModel.document.export(using: codec)
      let caretAfterDelete = deleteModel.caret

      let linkLines = [
        LineContent("B", spans: [InlineSpan(0..<1, .link("https://example.com/b"))]),
        LineContent(),
      ]
      let insertPosition = ModelPosition(
        id: deleteModel.document.paragraphs[caretAfterDelete.paragraph].id,
        offset: caretAfterDelete.offset)
      let (insertOps, caretAfterInsert) = Edits.insertLines(
        deleteModel.document, at: insertPosition, linkLines)
      let insertApplied =
        deleteModel.run(insertOps, origin: .command, caretAfter: caretAfterInsert) != nil
      let afterDeleteAndInsert = deleteModel.document.export(using: codec)

      deleteModel.undo()
      deleteModel.undo()
      let afterDeleteUndo = deleteModel.document.export(using: codec)

      #expect(deleteOutcome == .applied, Comment(rawValue: "delete \(fixture.label)"))
      #expect(
        afterDelete.utf8.elementsEqual(fixture.expectedAfterDelete.utf8),
        Comment(rawValue: "delete \(fixture.label): \(afterDelete.debugDescription)"))
      #expect(
        caretAfterDelete == TextPosition(paragraph: fixture.cardIndex, offset: 0),
        Comment(rawValue: "delete caret \(fixture.label)"))
      #expect(insertApplied, Comment(rawValue: "insert \(fixture.label)"))
      #expect(
        afterDeleteAndInsert.utf8.elementsEqual(fixture.expectedAfterLink.utf8),
        Comment(
          rawValue: "delete+insert \(fixture.label): \(afterDeleteAndInsert.debugDescription)")
      )
      #expect(
        afterDeleteUndo.utf8.elementsEqual(fixture.source.utf8),
        Comment(rawValue: "delete undo \(fixture.label)"))
    }
  }

  @Test func delete_BlockBetweenQuotes_InsertsSeparatorUnlessFollowingAlert() {
    // Arrange
    let quotesOriginal = "> Quote A\n# Heading\n> Quote B"
    let quotesModel = EditorModel(markdown: quotesOriginal)
    quotesModel.setCaret(TextPosition(paragraph: 1, offset: 2))

    let alertBeforeOriginal = "> [!NOTE]\n> Alert\n# Heading\n> Quote B"
    let alertBeforeModel = EditorModel(markdown: alertBeforeOriginal)
    alertBeforeModel.setCaret(TextPosition(paragraph: 2, offset: 0))

    let alertAfterOriginal = "> Quote A\n# Heading\n> [!NOTE]\n> Alert"
    let alertAfterModel = EditorModel(markdown: alertAfterOriginal)
    alertAfterModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let quotesOutcome = EditorBlockOperations.delete(in: quotesModel)
    let quotesAfter = quotesModel.document.exportMarkdown()
    let quotesCaret = quotesModel.caret
    quotesModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    let firstQuoteRange = EditorBlockOperations.resolveRange(in: quotesModel)
    quotesModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    let secondQuoteRange = EditorBlockOperations.resolveRange(in: quotesModel)
    quotesModel.undo()

    let alertBeforeOutcome = EditorBlockOperations.delete(in: alertBeforeModel)
    let alertBeforeAfter = alertBeforeModel.document.exportMarkdown()
    alertBeforeModel.undo()

    let alertAfterOutcome = EditorBlockOperations.delete(in: alertAfterModel)
    let alertAfterExport = alertAfterModel.document.exportMarkdown()
    let alertAfterProblems = RoundTrip.problems(
      model: alertAfterModel.document.contents, exported: alertAfterExport)
    let alertAfterMismatches = RoundTrip.mismatches(
      alertAfterModel.document.contents,
      MarkdownCodec.importMarkdown(alertAfterExport).lines,
      printed: alertAfterExport)
    let alertAfterCount = alertAfterModel.document.count
    alertAfterModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    let quoteBeforeAlertRange = EditorBlockOperations.resolveRange(in: alertAfterModel)
    alertAfterModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    let alertRangeAfterDelete = EditorBlockOperations.resolveRange(in: alertAfterModel)
    alertAfterModel.undo()

    // Assert
    #expect(quotesOutcome == .applied)
    #expect(quotesAfter == "> Quote A\n\n> Quote B")
    #expect(quotesCaret == TextPosition(paragraph: 2, offset: 0))
    #expect(firstQuoteRange == .success(EditorBlockRange(paragraphRange: 0...0)))
    #expect(secondQuoteRange == .success(EditorBlockRange(paragraphRange: 2...2)))
    #expect(quotesModel.document.exportMarkdown() == quotesOriginal)

    #expect(alertBeforeOutcome == .applied)
    #expect(alertBeforeAfter == "> [!NOTE]\n> Alert\n\n> Quote B")
    #expect(alertBeforeModel.document.exportMarkdown() == alertBeforeOriginal)

    #expect(alertAfterOutcome == .applied)
    #expect(alertAfterCount == 4)
    #expect(alertAfterExport == "> Quote A\n\n> [!NOTE]\n> Alert")
    #expect(alertAfterProblems.isEmpty)
    #expect(alertAfterMismatches.isEmpty)
    #expect(quoteBeforeAlertRange == .success(EditorBlockRange(paragraphRange: 0...0)))
    #expect(alertRangeAfterDelete == .success(EditorBlockRange(paragraphRange: 2...3)))
    #expect(alertAfterModel.document.exportMarkdown() == alertAfterOriginal)
  }

  @Test(arguments: [
    "---\ntitle: Note\ntags: [a]\n---\n\nFirst\n\nSecond",
    "---\ntitle: Note\n...\n\nFirst\n\nSecond",
    "\u{FEFF}---\ntitle: Note\n---\n\nFirst\n\nSecond",
  ])
  func frontmatter_CapabilitiesAndCommands_ProtectsLeadingFrontmatterWithParity(source: String) {
    // Arrange
    let model = EditorModel(markdown: source)
    let fmRange = EditorBlockBoundary.leadingFrontmatterRange(in: model.document.paragraphs)
    let fmUpper = fmRange?.upperBound ?? 0
    let firstBodyIndex = fmUpper + 2

    // Act & Assert
    #expect(fmRange != nil, Comment(rawValue: source))

    for line in 0...fmUpper {
      model.setCaret(TextPosition(paragraph: line, offset: 0))
      let caps = EditorBlockOperations.capabilities(in: model)
      #expect(!caps.canMoveUp, Comment(rawValue: "\(source) line \(line)"))
      #expect(!caps.canMoveDown, Comment(rawValue: "\(source) line \(line)"))
      #expect(!caps.canDuplicate, Comment(rawValue: "\(source) line \(line)"))
      #expect(caps.canDelete, Comment(rawValue: "\(source) line \(line)"))
      #expect(!EditorBlockOperations.canMoveUp(in: model))
      #expect(!EditorBlockOperations.canMoveDown(in: model))
      #expect(!EditorBlockOperations.canDuplicate(in: model))
      #expect(EditorBlockOperations.canDelete(in: model))
      #expect(!EditorBlockOperations.moveUp(in: model).isApplied)
      #expect(!EditorBlockOperations.moveDown(in: model).isApplied)
      #expect(EditorBlockOperations.duplicate(in: model) == .rejected(.unsupportedContext))
      #expect(model.document.exportMarkdown() == source)
    }

    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: firstBodyIndex, offset: 5))
    let multiCaps = EditorBlockOperations.capabilities(in: model)
    #expect(!multiCaps.canMoveUp)
    #expect(!multiCaps.canMoveDown)
    #expect(!multiCaps.canDuplicate)
    #expect(!EditorBlockOperations.moveDown(in: model).isApplied)
    #expect(EditorBlockOperations.duplicate(in: model) == .rejected(.unsupportedContext))

    model.setCaret(TextPosition(paragraph: firstBodyIndex, offset: 0))
    let afterCaps = EditorBlockOperations.capabilities(in: model)
    #expect(!afterCaps.canMoveUp)
    #expect(afterCaps.canMoveDown)
    #expect(afterCaps.canDuplicate)
    #expect(EditorBlockOperations.moveUp(in: model) == .rejected(.noChange))
    #expect(EditorBlockOperations.moveDown(in: model) == .applied)
    #expect(model.document.exportMarkdown().contains("Second\n\nFirst"))
    model.undo()
    #expect(model.document.exportMarkdown() == source)

    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    let deleteOutcome = EditorBlockOperations.delete(in: model)
    let afterDelete = model.document.exportMarkdown()
    let expectedPrefix =
      source.hasPrefix("\u{FEFF}") ? "\u{FEFF}\nFirst\n\nSecond" : "\nFirst\n\nSecond"
    #expect(deleteOutcome == .applied)
    #expect(afterDelete == expectedPrefix)
    model.undo()
    #expect(model.document.exportMarkdown() == source)
  }

  @Test(arguments: [
    "$$\nx + 1\n$$\n\nAfter",
    "<div>\nhello\n</div>\n\nAfter",
  ])
  func frontmatter_NonFrontmatterBlocksAtStart_RemainMovableAndDuplicable(nonFrontmatter: String) {
    // Arrange
    let model = EditorModel(markdown: nonFrontmatter)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let caps = EditorBlockOperations.capabilities(in: model)
    model.setCaret(TextPosition(paragraph: 4, offset: 0))
    let canMoveUpAfterBlock = EditorBlockOperations.canMoveUp(in: model)

    // Assert
    #expect(caps.canMoveDown, Comment(rawValue: nonFrontmatter))
    #expect(caps.canDuplicate, Comment(rawValue: nonFrontmatter))
    #expect(canMoveUpAfterBlock, Comment(rawValue: nonFrontmatter))
  }

  @Test func duplicate_MultiBlockSelections_InsertsSeparatorWhenLastAndFirstCollide() {
    // Arrange
    struct DuplicateCase {
      let label: String
      let source: String
      let expected: String
    }

    let cases: [DuplicateCase] = [
      DuplicateCase(
        label: "para-and-quote",
        source: "para\n\n> q",
        expected: "para\n\n> q\n\npara\n\n> q"
      ),
      DuplicateCase(
        label: "para-and-table",
        source: "para\n\n| A | B |\n| --- | --- |\n| 1 | 2 |",
        expected:
          "para\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\npara\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
      ),
      DuplicateCase(
        label: "heading-and-html",
        source: "# Heading\n\n<div>\nhi\n</div>",
        expected: "# Heading\n\n<div>\nhi\n</div>\n\n# Heading\n\n<div>\nhi\n</div>"
      ),
    ]

    // Act & Assert
    for item in cases {
      let model = EditorModel(markdown: item.source)
      let lastIndex = model.document.count - 1
      model.select(
        anchor: TextPosition(paragraph: 0, offset: 0),
        head: TextPosition(
          paragraph: lastIndex, offset: model.document.paragraphs[lastIndex].length)
      )

      let outcome = EditorBlockOperations.duplicate(in: model)
      let exported = model.document.exportMarkdown()
      let problems = RoundTrip.problems(model: model.document.contents, exported: exported)
      let mismatches = RoundTrip.mismatches(
        model.document.contents, MarkdownCodec.importMarkdown(exported).lines, printed: exported)
      model.undo()
      let undone = model.document.exportMarkdown()

      #expect(outcome == .applied, Comment(rawValue: item.label))
      #expect(exported == item.expected, Comment(rawValue: item.label))
      #expect(problems.isEmpty, Comment(rawValue: "\(item.label): \(problems)"))
      #expect(mismatches.isEmpty, Comment(rawValue: "\(item.label): \(mismatches)"))
      #expect(undone == item.source, Comment(rawValue: item.label))
    }

    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let attachmentSource = "![alt](a.png)\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
    let attachmentModel = EditorModel(
      document: NoteDocument(source: attachmentSource, codec: codec),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let lastIdx = attachmentModel.document.count - 1
    attachmentModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(
        paragraph: lastIdx, offset: attachmentModel.document.paragraphs[lastIdx].length))
    let attachmentOutcome = EditorBlockOperations.duplicate(in: attachmentModel)
    let attachmentExported = attachmentModel.document.export(using: codec)
    let reopened = NoteDocument(source: attachmentExported, codec: codec)
    attachmentModel.undo()
    #expect(attachmentOutcome == .applied)
    #expect(
      attachmentExported
        == "![alt](a.png)\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\n![alt](a.png)\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
    )
    #expect(reopened.contents == attachmentModel.document.contents || reopened.count == 11)
    #expect(attachmentModel.document.export(using: codec) == attachmentSource)
  }

  @Test func swapAdjacentBlocks_TightBlocksWithoutBlankLines_InsertsRequiredSeparatorsAndUndoes() {
    // Arrange
    struct SwapCase {
      let label: String
      let source: String
      let caretParagraph: Int
      let isMovingUp: Bool
      let expected: String
    }

    let cases: [SwapCase] = [
      SwapCase(
        label: "rule-up-between-quotes",
        source: "> a\n---\n> b",
        caretParagraph: 1,
        isMovingUp: true,
        expected: "---\n> a\n\n> b"
      ),
      SwapCase(
        label: "rule-down-between-quotes",
        source: "> a\n---\n> b",
        caretParagraph: 1,
        isMovingUp: false,
        expected: "> a\n\n> b\n---"
      ),
      SwapCase(
        label: "quote-up-above-para",
        source: "para\n> a",
        caretParagraph: 1,
        isMovingUp: true,
        expected: "> a\n\npara"
      ),
      SwapCase(
        label: "quote-up-above-para-with-bom",
        source: "\u{FEFF}para\n> a",
        caretParagraph: 1,
        isMovingUp: true,
        expected: "\u{FEFF}> a\n\npara"
      ),
      SwapCase(
        label: "table-up-above-para",
        source: "para\n| A | B |\n| --- | --- |\n| 1 | 2 |",
        caretParagraph: 2,
        isMovingUp: true,
        expected: "| A | B |\n| --- | --- |\n| 1 | 2 |\n\npara"
      ),
      SwapCase(
        label: "html-up-above-para",
        source: "para\n<div>\nhi\n</div>",
        caretParagraph: 2,
        isMovingUp: true,
        expected: "<div>\nhi\n</div>\n\npara"
      ),
      SwapCase(
        label: "rule-down-mixed-tight-and-blank-quotes",
        source: "> a\n---\n\n> b",
        caretParagraph: 1,
        isMovingUp: false,
        expected: "> a\n\n> b\n\n---"
      ),
    ]

    // Act & Assert
    for item in cases {
      let model = EditorModel(markdown: item.source)
      model.setCaret(TextPosition(paragraph: item.caretParagraph, offset: 0))

      let outcome =
        item.isMovingUp
        ? EditorBlockOperations.moveUp(in: model)
        : EditorBlockOperations.moveDown(in: model)
      let exported = model.document.exportMarkdown()
      let problems = RoundTrip.problems(model: model.document.contents, exported: exported)
      let mismatches = RoundTrip.mismatches(
        model.document.contents, MarkdownCodec.importMarkdown(exported).lines, printed: exported)
      model.undo()
      let undone = model.document.exportMarkdown()
      model.redo()
      let redone = model.document.exportMarkdown()

      #expect(outcome == .applied, Comment(rawValue: item.label))
      #expect(exported == item.expected, Comment(rawValue: item.label))
      #expect(problems.isEmpty, Comment(rawValue: "\(item.label): \(problems)"))
      #expect(mismatches.isEmpty, Comment(rawValue: "\(item.label): \(mismatches)"))
      #expect(undone.utf8.elementsEqual(item.source.utf8), Comment(rawValue: item.label))
      #expect(redone.utf8.elementsEqual(exported.utf8), Comment(rawValue: item.label))
    }
  }
}
