import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct BlockBoundaryInsertionTests {
  private static let documentID = UUID(
    uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x01)
  )

  @Test func insertMarkdown_FencedCodeBlockMidParagraph_SplitsParagraphAndRestoresOnSingleUndo() {
    // Arrange
    let source = "Hello world"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    model.insertMarkdown("```swift\nlet x = 1\n```")
    let paragraphs = model.document.paragraphs.map(\.content)
    let caretAfter = model.caret
    let historyDepth = model.history.depth
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(paragraphs.count == 5)
    #expect(paragraphs[0].block.kind == .paragraph)
    #expect(paragraphs[0].string == "Hello ")
    #expect(paragraphs[1].block.kind == .fence(marker: "```"))
    #expect(paragraphs[1].string == "swift")
    #expect(paragraphs[2].block.kind == .code)
    #expect(paragraphs[2].string == "let x = 1")
    #expect(paragraphs[3].block.kind == .fence(marker: "```"))
    #expect(paragraphs[3].string == "")
    #expect(paragraphs[4].block.kind == .paragraph)
    #expect(paragraphs[4].string == "world")
    #expect(caretAfter == TextPosition(paragraph: 3, offset: 0))
    #expect(historyDepth == 1)
    #expect(afterUndo == source)
  }

  @Test func insertMarkdown_FencedCodeBlockAtEndOfParagraph_InsertsAfterAndRestoresOnSingleUndo() {
    // Arrange
    let source = "Intro "
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    model.insertMarkdown("```swift\nlet x = 1\n```")
    let paragraphs = model.document.paragraphs.map(\.content)
    let caretAfter = model.caret
    let historyDepth = model.history.depth
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(paragraphs.count == 4)
    #expect(paragraphs[0].block.kind == .paragraph)
    #expect(paragraphs[0].string == "Intro ")
    #expect(paragraphs[1].block.kind == .fence(marker: "```"))
    #expect(paragraphs[1].string == "swift")
    #expect(paragraphs[2].block.kind == .code)
    #expect(paragraphs[2].string == "let x = 1")
    #expect(paragraphs[3].block.kind == .fence(marker: "```"))
    #expect(caretAfter == TextPosition(paragraph: 3, offset: 0))
    #expect(historyDepth == 1)
    #expect(afterUndo == source)
  }

  @Test func insertMarkdown_FencedCodeBlockAtStartOfParagraph_InsertsBeforeAndRestoresOnSingleUndo()
  {
    // Arrange
    let source = "world"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    model.insertMarkdown("```swift\nlet x = 1\n```")
    let paragraphs = model.document.paragraphs.map(\.content)
    let caretAfter = model.caret
    let historyDepth = model.history.depth
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(paragraphs.count == 4)
    #expect(paragraphs[0].block.kind == .fence(marker: "```"))
    #expect(paragraphs[0].string == "swift")
    #expect(paragraphs[1].block.kind == .code)
    #expect(paragraphs[1].string == "let x = 1")
    #expect(paragraphs[2].block.kind == .fence(marker: "```"))
    #expect(paragraphs[3].block.kind == .paragraph)
    #expect(paragraphs[3].string == "world")
    #expect(caretAfter == TextPosition(paragraph: 2, offset: 0))
    #expect(historyDepth == 1)
    #expect(afterUndo == source)
  }

  @Test func insertMarkdown_TableMidParagraphAndAtEnd_PreservesTableStructureAndSingleUndo() {
    // Arrange
    let tableMarkdown = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let midModel = EditorModel(markdown: "Hello world")
    midModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    let endModel = EditorModel(markdown: "Intro ")
    endModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    midModel.insertMarkdown(tableMarkdown)
    let midParagraphs = midModel.document.paragraphs.map(\.content)
    let midDepth = midModel.history.depth
    midModel.undo()
    let midAfterUndo = midModel.document.exportMarkdown()

    endModel.insertMarkdown(tableMarkdown)
    let endParagraphs = endModel.document.paragraphs.map(\.content)
    let endDepth = endModel.history.depth
    endModel.undo()
    let endAfterUndo = endModel.document.exportMarkdown()

    // Assert
    #expect(midParagraphs.count == 5)
    #expect(midParagraphs[0].block.kind == .paragraph)
    #expect(midParagraphs[0].string == "Hello ")
    #expect(midParagraphs[1].block.kind == .tableHeader)
    #expect(midParagraphs[1].string == "A\tB")
    #expect(midParagraphs[2].block.kind == .tableDelimiter(alignments: [.none, .none]))
    #expect(midParagraphs[3].block.kind == .tableRow)
    #expect(midParagraphs[3].string == "1\t2")
    #expect(midParagraphs[4].block.kind == .paragraph)
    #expect(midParagraphs[4].string == "world")
    #expect(midDepth == 1)
    #expect(midAfterUndo == "Hello world")

    #expect(endParagraphs.count == 4)
    #expect(endParagraphs[0].block.kind == .paragraph)
    #expect(endParagraphs[0].string == "Intro ")
    #expect(endParagraphs[1].block.kind == .tableHeader)
    #expect(endParagraphs[2].block.kind == .tableDelimiter(alignments: [.none, .none]))
    #expect(endParagraphs[3].block.kind == .tableRow)
    #expect(endDepth == 1)
    #expect(endAfterUndo == "Intro ")
  }

  @Test func insertMarkdown_AlertMidParagraphAndAtEnd_PreservesAlertAndRestoresOnSingleUndo() {
    // Arrange
    let alertMarkdown = "> [!NOTE]\n> body"
    let midModel = EditorModel(markdown: "Hello world")
    midModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    let endModel = EditorModel(markdown: "Intro ")
    endModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    midModel.insertMarkdown(alertMarkdown)
    let midParagraphs = midModel.document.paragraphs.map(\.content)
    let midDepth = midModel.history.depth
    midModel.undo()
    let midAfterUndo = midModel.document.exportMarkdown()

    endModel.insertMarkdown(alertMarkdown)
    let endParagraphs = endModel.document.paragraphs.map(\.content)
    let endDepth = endModel.history.depth
    endModel.undo()
    let endAfterUndo = endModel.document.exportMarkdown()

    // Assert
    #expect(midParagraphs.count == 4)
    #expect(midParagraphs[0].block == BlockStyle(kind: .paragraph, quote: 0))
    #expect(midParagraphs[0].string == "Hello ")
    #expect(midParagraphs[1].block == BlockStyle(kind: .alert(.note), quote: 1))
    #expect(midParagraphs[2].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(midParagraphs[2].string == "body")
    #expect(midParagraphs[3].block == BlockStyle(kind: .paragraph, quote: 0))
    #expect(midParagraphs[3].string == "world")
    #expect(midDepth == 1)
    #expect(midAfterUndo == "Hello world")

    #expect(endParagraphs.count == 3)
    #expect(endParagraphs[0].block == BlockStyle(kind: .paragraph, quote: 0))
    #expect(endParagraphs[0].string == "Intro ")
    #expect(endParagraphs[1].block == BlockStyle(kind: .alert(.note), quote: 1))
    #expect(endParagraphs[2].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(endParagraphs[2].string == "body")
    #expect(endDepth == 1)
    #expect(endAfterUndo == "Intro ")
  }

  @Test func insertMarkdown_HorizontalRuleAtStartMiddleAndEnd_PreservesRuleAndSingleUndo() {
    // Arrange
    let midModel = EditorModel(markdown: "Hello world")
    midModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    let endModel = EditorModel(markdown: "Intro ")
    endModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    let startModel = EditorModel(markdown: "world")
    startModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    midModel.insertMarkdown("---")
    let midParagraphs = midModel.document.paragraphs.map(\.content)
    let midDepth = midModel.history.depth
    midModel.undo()
    let midAfterUndo = midModel.document.exportMarkdown()

    endModel.insertMarkdown("---")
    let endParagraphs = endModel.document.paragraphs.map(\.content)
    let endDepth = endModel.history.depth
    endModel.undo()
    let endAfterUndo = endModel.document.exportMarkdown()

    startModel.insertMarkdown("---")
    let startParagraphs = startModel.document.paragraphs.map(\.content)
    let startDepth = startModel.history.depth
    startModel.undo()
    let startAfterUndo = startModel.document.exportMarkdown()

    // Assert
    #expect(midParagraphs.count == 3)
    #expect(midParagraphs[0].block.kind == .paragraph)
    #expect(midParagraphs[0].string == "Hello ")
    #expect(midParagraphs[1].block.kind == .rule)
    #expect(midParagraphs[1].string == "")
    #expect(midParagraphs[2].block.kind == .paragraph)
    #expect(midParagraphs[2].string == "world")
    #expect(midDepth == 1)
    #expect(midAfterUndo == "Hello world")

    #expect(endParagraphs.count == 2)
    #expect(endParagraphs[0].block.kind == .paragraph)
    #expect(endParagraphs[0].string == "Intro ")
    #expect(endParagraphs[1].block.kind == .rule)
    #expect(endDepth == 1)
    #expect(endAfterUndo == "Intro ")

    #expect(startParagraphs.count == 2)
    #expect(startParagraphs[0].block.kind == .rule)
    #expect(startParagraphs[1].block.kind == .paragraph)
    #expect(startParagraphs[1].string == "world")
    #expect(startDepth == 1)
    #expect(startAfterUndo == "world")
  }

  @Test func apply_AttachmentInsideBlockquote_PreservesQuoteDepthAndRestoresOnSingleUndo() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let source = "> Hello world"
    let midModel = EditorModel(markdown: source)
    midModel.setCaret(TextPosition(paragraph: 0, offset: 6))
    let midAnchor = EditorInsertionCoordinator.capture(
      from: midModel, documentID: Self.documentID
    )

    let endModel = EditorModel(markdown: source)
    endModel.setCaret(TextPosition(paragraph: 0, offset: 11))
    let endAnchor = EditorInsertionCoordinator.capture(
      from: endModel, documentID: Self.documentID
    )

    let startModel = EditorModel(markdown: source)
    startModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    let startAnchor = EditorInsertionCoordinator.capture(
      from: startModel, documentID: Self.documentID
    )

    // Act
    let midOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![pic](a.png)"),
      at: midAnchor,
      in: midModel,
      documentID: Self.documentID,
      adapters: adapters
    )
    let midParagraphs = midModel.document.paragraphs.map(\.content)
    let midDepth = midModel.history.depth
    midModel.undo()
    let midAfterUndo = midModel.document.exportMarkdown()

    let endOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![pic](a.png)"),
      at: endAnchor,
      in: endModel,
      documentID: Self.documentID,
      adapters: adapters
    )
    let endParagraphs = endModel.document.paragraphs.map(\.content)
    let endDepth = endModel.history.depth
    endModel.undo()
    let endAfterUndo = endModel.document.exportMarkdown()

    let startOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![pic](a.png)"),
      at: startAnchor,
      in: startModel,
      documentID: Self.documentID,
      adapters: adapters
    )
    let startParagraphs = startModel.document.paragraphs.map(\.content)
    let startDepth = startModel.history.depth
    startModel.undo()
    let startAfterUndo = startModel.document.exportMarkdown()

    // Assert
    #expect(midOutcome == .applied)
    #expect(midParagraphs.count == 3)
    #expect(midParagraphs[0].string == "Hello ")
    #expect(midParagraphs[0].block.quote == 1)
    #expect(midParagraphs[1].block.kind.isAttachment)
    #expect(midParagraphs[1].block.quote == 1)
    #expect(midParagraphs[2].string == "world")
    #expect(midParagraphs[2].block.quote == 1)
    #expect(midDepth == 1)
    #expect(midAfterUndo == source)

    #expect(endOutcome == .applied)
    #expect(endParagraphs.count == 2)
    #expect(endParagraphs[0].block.quote == 1)
    #expect(endParagraphs[1].block.kind.isAttachment)
    #expect(endParagraphs[1].block.quote == 1)
    #expect(endDepth == 1)
    #expect(endAfterUndo == source)

    #expect(startOutcome == .applied)
    #expect(startParagraphs.count == 2)
    #expect(startParagraphs[0].block.kind.isAttachment)
    #expect(startParagraphs[0].block.quote == 1)
    #expect(startParagraphs[1].block.quote == 1)
    #expect(startDepth == 1)
    #expect(startAfterUndo == source)
  }
}
