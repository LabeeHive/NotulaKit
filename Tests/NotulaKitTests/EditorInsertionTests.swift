import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorInsertionTests {
  private static let firstDocID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x11))
  private static let secondDocID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x12))

  @Test func apply_CaretMovedDuringDelay_InsertsAtCapturedAnchorOnly() {
    // Arrange
    let model = EditorModel(markdown: "First line\nSecond line")
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)
    model.setCaret(TextPosition(paragraph: 1, offset: 6))

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .text(" inserted"), at: anchor, in: model, documentID: Self.firstDocID
    )

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.paragraphs[0].content.string == "First inserted line")
    #expect(model.document.paragraphs[1].content.string == "Second line")
  }

  @Test func apply_DocumentSwitchedOrAnchorDeleted_RejectsSafely() {
    // Arrange
    let model = EditorModel(markdown: "Line A\nLine B")
    model.setCaret(TextPosition(paragraph: 1, offset: 3))
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    // Act
    let wrongDoc = EditorInsertionCoordinator.apply(
      .text("X"), at: anchor, in: model, documentID: Self.secondDocID
    )
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 6),
      head: TextPosition(paragraph: 1, offset: 6)
    )
    model.deleteSelection()
    let deletedAnchor = EditorInsertionCoordinator.apply(
      .text("X"), at: anchor, in: model, documentID: Self.firstDocID
    )

    // Assert
    #expect(wrongDoc == .rejected(.inactiveDocument))
    #expect(deletedAnchor == .rejected(.invalidRange))
    #expect(model.document.exportMarkdown() == "Line A")
  }

  @Test func apply_AttachmentInMiddleOfParagraphAndMultipleItems_PreservesOrderAndUndoesInOneStep()
  {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let model = EditorModel(markdown: "前文後文")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .items([
        .attachment(source: "![one](one.png)"),
        .attachment(source: "![two](two.png)"),
      ]),
      at: anchor,
      in: model,
      documentID: Self.firstDocID,
      adapters: adapters
    )
    let afterInsert = model.document.paragraphs.map(\.content.block.kind)
    let headText = model.document.paragraphs[0].content.string
    let tailText = model.document.paragraphs[3].content.string
    model.undo()

    // Assert
    #expect(outcome == .applied)
    #expect(afterInsert.count == 4)
    #expect(headText == "前文")
    #expect(tailText == "後文")
    #expect(afterInsert[1].isAttachment)
    #expect(afterInsert[2].isAttachment)
    #expect(model.document.exportMarkdown() == "前文後文")
  }

  @Test func apply_DeclinedOrCodeContextOrComposing_BehavesSafely() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let model = EditorModel(markdown: "```swift\nlet x = 1\n```\nHello")
    model.setCaret(TextPosition(paragraph: 1, offset: 3))
    let codeAnchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    model.setCaret(TextPosition(paragraph: 3, offset: 5))
    let normalAnchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    // Act
    let codeRejected = EditorInsertionCoordinator.apply(
      .attachment(source: "![img](a.png)"),
      at: codeAnchor,
      in: model,
      documentID: Self.firstDocID,
      adapters: adapters
    )
    let declinedFallback = EditorInsertionCoordinator.apply(
      .declined(fallbackPlainText: " World"),
      at: normalAnchor,
      in: model,
      documentID: Self.firstDocID
    )
    model.setMarked("へんかん", selected: 0..<4)
    let composingRejected = EditorInsertionCoordinator.apply(
      .attachment(source: "![img](a.png)"),
      at: normalAnchor,
      in: model,
      documentID: Self.firstDocID,
      adapters: adapters
    )

    // Assert
    #expect(codeRejected == .rejected(.unsupportedContext))
    #expect(declinedFallback == .applied)
    #expect(model.document.paragraphs[3].content.string == "Hello World")
    #expect(composingRejected == .rejected(.composing))
  }

  @Test func apply_SingleParagraphSelectionWithMarkdown_ReplacesOnlySelectionAndPreservesUndoRedo()
  {
    // Arrange
    let model = EditorModel(markdown: "abcd", history: Live.makeHistory())
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 3)
    )
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .markdown("**X**"), at: anchor, in: model, documentID: Self.firstDocID
    )
    let afterInsert = model.document.exportMarkdown()
    let caretAfterInsert = model.caret
    model.insert("Z")
    let afterTyping = model.document.exportMarkdown()
    let plainAfterTyping = model.document.paragraphs[0].content.string
    model.undo()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    let selectionAfterUndo = model.selection
    model.redo()
    let afterRedo = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: afterRedo).exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterInsert == "a**X**d")
    #expect(caretAfterInsert == TextPosition(paragraph: 0, offset: 2))
    #expect(afterTyping == "a**XZ**d")
    #expect(plainAfterTyping == "aXZd")
    #expect(afterUndo == "abcd")
    #expect(selectionAfterUndo?.start == TextPosition(paragraph: 0, offset: 1))
    #expect(selectionAfterUndo?.end == TextPosition(paragraph: 0, offset: 3))
    #expect(afterRedo == "a**X**d")
    #expect(reloaded == "a**X**d")
  }

  @Test
  func apply_MultiParagraphSelectionWithMarkdown_ReplacesOnlySelectionAndPreservesStylesAndLinks() {
    // Arrange
    let simpleModel = EditorModel(markdown: "abc\ndef", history: Live.makeHistory())
    simpleModel.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 1, offset: 2)
    )
    let simpleAnchor = EditorInsertionCoordinator.capture(
      from: simpleModel, documentID: Self.firstDocID
    )

    let styledSource = "**bold** abc\ndef [link](https://example.com)"
    let styledModel = EditorModel(markdown: styledSource, history: Live.makeHistory())
    styledModel.select(
      anchor: TextPosition(paragraph: 0, offset: 6),
      head: TextPosition(paragraph: 1, offset: 2)
    )
    let styledAnchor = EditorInsertionCoordinator.capture(
      from: styledModel, documentID: Self.firstDocID
    )

    // Act
    let simpleOutcome = EditorInsertionCoordinator.apply(
      .markdown("**X**"), at: simpleAnchor, in: simpleModel, documentID: Self.firstDocID
    )
    let simpleAfter = simpleModel.document.exportMarkdown()

    let styledOutcome = EditorInsertionCoordinator.apply(
      .markdown("**X**\n*Y*"), at: styledAnchor, in: styledModel, documentID: Self.firstDocID
    )
    let styledAfter = styledModel.document.exportMarkdown()
    let styledCaret = styledModel.caret
    styledModel.insert("!")
    let styledAfterTyping = styledModel.document.exportMarkdown()
    styledModel.undo()
    styledModel.undo()
    let styledAfterUndo = styledModel.document.exportMarkdown()
    styledModel.redo()
    let styledAfterRedo = styledModel.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: styledAfterRedo).exportMarkdown()

    // Assert
    #expect(simpleOutcome == .applied)
    #expect(simpleAfter == "a**X**f")
    #expect(styledOutcome == .applied)
    #expect(styledAfter == "**bold** a**X**\n*Y*f [link](https://example.com)")
    #expect(styledCaret == TextPosition(paragraph: 1, offset: 1))
    #expect(styledAfterTyping == "**bold** a**X**\n*Y*!f [link](https://example.com)")
    #expect(styledAfterUndo == styledSource)
    #expect(styledAfterRedo == "**bold** a**X**\n*Y*f [link](https://example.com)")
    #expect(reloaded == "**bold** a**X**\n*Y*f [link](https://example.com)")
  }

  @Test func apply_MultiParagraphSelectionWithAttachment_ReplacesOnlySelectionAndPreservesUndoRedo()
  {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let model = EditorModel(markdown: "abc\ndef", history: Live.makeHistory())
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 1, offset: 2)
    )
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![test](a.png)"),
      at: anchor,
      in: model,
      documentID: Self.firstDocID,
      adapters: adapters
    )
    let afterInsert = model.document.exportMarkdown()
    model.insert("Z")
    let afterTyping = model.document.exportMarkdown()
    model.undo()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()
    let reloaded = NoteDocument(
      source: afterRedo, codec: GFMMarkdownCodec(attachmentAdapters: adapters)
    ).exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterInsert == "a\n![test](a.png)\nf")
    #expect(afterTyping == "a\n![test](a.png)\nZf")
    #expect(afterUndo == "abc\ndef")
    #expect(afterRedo == "a\n![test](a.png)\nf")
    #expect(reloaded == "a\n![test](a.png)\nf")
  }

  @Test func apply_ReverseSelectionAndParagraphEdges_ReplacesOnlySelectionForAllPayloadTypes() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]

    let textModel = EditorModel(markdown: "abc\ndef", history: Live.makeHistory())
    textModel.select(
      anchor: TextPosition(paragraph: 1, offset: 2),
      head: TextPosition(paragraph: 0, offset: 1)
    )
    let textAnchor = EditorInsertionCoordinator.capture(
      from: textModel, documentID: Self.firstDocID)

    let linkModel = EditorModel(markdown: "abc\ndef", history: Live.makeHistory())
    linkModel.select(
      anchor: TextPosition(paragraph: 1, offset: 2),
      head: TextPosition(paragraph: 0, offset: 1)
    )
    let linkAnchor = EditorInsertionCoordinator.capture(
      from: linkModel, documentID: Self.firstDocID)

    let startEdgeModel = EditorModel(markdown: "hello", history: Live.makeHistory())
    startEdgeModel.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 0, offset: 0)
    )
    let startEdgeAnchor = EditorInsertionCoordinator.capture(
      from: startEdgeModel, documentID: Self.firstDocID
    )

    let endEdgeModel = EditorModel(markdown: "hello", history: Live.makeHistory())
    endEdgeModel.select(
      anchor: TextPosition(paragraph: 0, offset: 5),
      head: TextPosition(paragraph: 0, offset: 2)
    )
    let endEdgeAnchor = EditorInsertionCoordinator.capture(
      from: endEdgeModel, documentID: Self.firstDocID
    )

    let fullParagraphModel = EditorModel(markdown: "hello", history: Live.makeHistory())
    fullParagraphModel.select(
      anchor: TextPosition(paragraph: 0, offset: 5),
      head: TextPosition(paragraph: 0, offset: 0)
    )
    let fullParagraphAnchor = EditorInsertionCoordinator.capture(
      from: fullParagraphModel, documentID: Self.firstDocID
    )

    // Act
    let textOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: textAnchor, in: textModel, documentID: Self.firstDocID
    )
    let linkOutcome = EditorInsertionCoordinator.apply(
      .link(title: "Ex", url: "https://example.com"),
      at: linkAnchor,
      in: linkModel,
      documentID: Self.firstDocID
    )
    let startEdgeOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![s](s.png)"),
      at: startEdgeAnchor,
      in: startEdgeModel,
      documentID: Self.firstDocID,
      adapters: adapters
    )
    let endEdgeOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![e](e.png)"),
      at: endEdgeAnchor,
      in: endEdgeModel,
      documentID: Self.firstDocID,
      adapters: adapters
    )
    let fullOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![f](f.png)"),
      at: fullParagraphAnchor,
      in: fullParagraphModel,
      documentID: Self.firstDocID,
      adapters: adapters
    )

    // Assert
    #expect(textOutcome == .applied)
    #expect(textModel.document.exportMarkdown() == "aXf")
    #expect(linkOutcome == .applied)
    #expect(linkModel.document.exportMarkdown() == "a[Ex](https://example.com)f")
    #expect(startEdgeOutcome == .applied)
    #expect(startEdgeModel.document.exportMarkdown() == "![s](s.png)\nllo")
    #expect(endEdgeOutcome == .applied)
    #expect(endEdgeModel.document.exportMarkdown() == "he\n![e](e.png)")
    #expect(fullOutcome == .applied)
    #expect(fullParagraphModel.document.exportMarkdown() == "![f](f.png)")
  }

  @Test func apply_SelectionAroundEmoji_ReplacesOnlySelectionWithoutCorruptingSurrogatePairs() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let source = "😀abc🎉"
    let mdModel = EditorModel(markdown: source, history: Live.makeHistory())
    mdModel.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 0, offset: 5)
    )
    let mdAnchor = EditorInsertionCoordinator.capture(from: mdModel, documentID: Self.firstDocID)

    let imgModel = EditorModel(markdown: source, history: Live.makeHistory())
    imgModel.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 0, offset: 5)
    )
    let imgAnchor = EditorInsertionCoordinator.capture(from: imgModel, documentID: Self.firstDocID)

    // Act
    let mdOutcome = EditorInsertionCoordinator.apply(
      .markdown("**X**"), at: mdAnchor, in: mdModel, documentID: Self.firstDocID
    )
    let mdAfter = mdModel.document.exportMarkdown()
    mdModel.undo()
    let mdAfterUndo = mdModel.document.exportMarkdown()
    mdModel.redo()
    let mdAfterRedo = mdModel.document.exportMarkdown()

    let imgOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![pic](p.png)"),
      at: imgAnchor,
      in: imgModel,
      documentID: Self.firstDocID,
      adapters: adapters
    )
    let imgAfter = imgModel.document.exportMarkdown()
    imgModel.undo()
    let imgAfterUndo = imgModel.document.exportMarkdown()
    imgModel.redo()
    let imgAfterRedo = imgModel.document.exportMarkdown()

    // Assert
    #expect(mdOutcome == .applied)
    #expect(mdAfter == "😀**X**🎉")
    #expect(mdAfterUndo == source)
    #expect(mdAfterRedo == "😀**X**🎉")
    #expect(imgOutcome == .applied)
    #expect(imgAfter == "😀\n![pic](p.png)\n🎉")
    #expect(imgAfterUndo == source)
    #expect(imgAfterRedo == "😀\n![pic](p.png)\n🎉")
  }

  @Test func apply_MixedItemsFailingAtEndWithEmptyHistory_PreservesBodySelectionAndEmptyRedo() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let model = EditorModel(markdown: "abcd", history: Live.makeHistory())
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 2)
    )
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .items([.text("X"), .attachment(source: "bogus")]),
      at: anchor,
      in: model,
      documentID: Self.firstDocID,
      adapters: adapters
    )
    let canUndoAfter = model.history.canUndo
    let canRedoAfter = model.history.canRedo
    let selectionAfter = model.selection
    let caretAfter = model.caret
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.exportMarkdown() == "abcd")
    #expect(!canUndoAfter)
    #expect(!canRedoAfter)
    #expect(selectionAfter?.start == TextPosition(paragraph: 0, offset: 1))
    #expect(selectionAfter?.end == TextPosition(paragraph: 0, offset: 2))
    #expect(caretAfter == TextPosition(paragraph: 0, offset: 2))
    #expect(afterRedo == "abcd")
  }

  @Test func apply_MixedItemsFailingAtStartMiddleEndAndNested_PreservesExistingUndoAndRedo() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let payloads: [EditorInsertionPayload] = [
      .items([.attachment(source: "bogus"), .text("X")]),
      .items([.text("A"), .attachment(source: "bogus"), .text("B")]),
      .items([.text("A"), .markdown("**B**"), .attachment(source: "bogus")]),
      .items([.text("A"), .items([.text("B"), .items([.attachment(source: "bogus")])])]),
    ]
    var outcomes: [EditorCommandOutcome] = []
    var bodiesAfterFailure: [String] = []
    var redosMatchOriginal: [Bool] = []
    var undosMatchOriginal: [Bool] = []
    var selectionsMatchOriginal: [Bool] = []

    // Act
    for payload in payloads {
      let model = EditorModel(
        markdown: "abcd", history: History(groupDelay: 0, maxEntries: 50, now: { 0 })
      )
      model.setCaret(TextPosition(paragraph: 0, offset: 4))
      model.insert("1")
      model.setCaret(TextPosition(paragraph: 0, offset: 5))
      model.insert("2")
      model.undo()
      model.select(
        anchor: TextPosition(paragraph: 0, offset: 1),
        head: TextPosition(paragraph: 0, offset: 3)
      )
      let expectedBody = model.document.exportMarkdown()
      let expectedSelection = model.selection
      let expectedCaret = model.caret
      let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

      let outcome = EditorInsertionCoordinator.apply(
        payload, at: anchor, in: model, documentID: Self.firstDocID, adapters: adapters
      )
      outcomes.append(outcome)
      bodiesAfterFailure.append(model.document.exportMarkdown())
      selectionsMatchOriginal.append(
        model.selection?.start == expectedSelection?.start
          && model.selection?.end == expectedSelection?.end
          && model.caret == expectedCaret
      )

      model.redo()
      redosMatchOriginal.append(model.document.exportMarkdown() == "abcd12")
      model.undo()
      model.undo()
      undosMatchOriginal.append(
        model.document.exportMarkdown() == "abcd" && expectedBody == "abcd1"
      )
    }

    // Assert
    #expect(outcomes.allSatisfy { $0 == .rejected(.unsupportedContext) })
    #expect(bodiesAfterFailure.allSatisfy { $0 == "abcd1" })
    #expect(selectionsMatchOriginal.allSatisfy { $0 })
    #expect(redosMatchOriginal.allSatisfy { $0 })
    #expect(undosMatchOriginal.allSatisfy { $0 })
  }

  @Test func apply_MixedItemsFailingMidExecutionInCodeBlock_RollsBackDocumentAndPreservesHistory() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
    let model = EditorModel(markdown: "abcd", history: Live.makeHistory())
    model.setCaret(TextPosition(paragraph: 0, offset: 4))
    model.insert("1")
    model.undo()
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 3)
    )
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)
    var editCallbackCount = 0
    model.onEdit = { editCallbackCount += 1 }

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .items([
        .markdown("```swift\nlet x = 1"),
        .attachment(source: "![ok](a.png)"),
      ]),
      at: anchor,
      in: model,
      documentID: Self.firstDocID,
      adapters: adapters
    )
    let bodyAfterFailure = model.document.exportMarkdown()
    let selectionAfterFailure = model.selection
    let canRedoAfterFailure = model.history.canRedo
    model.redo()
    let bodyAfterOriginalRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(bodyAfterFailure == "abcd")
    #expect(selectionAfterFailure?.start == TextPosition(paragraph: 0, offset: 1))
    #expect(selectionAfterFailure?.end == TextPosition(paragraph: 0, offset: 3))
    #expect(canRedoAfterFailure)
    #expect(bodyAfterOriginalRedo == "abcd1")
    #expect(editCallbackCount == 1)
  }

  @Test func apply_MultipleMixedItemsAllSucceed_AppliesInOrderAndUndoesRedoesInOneStep() {
    // Arrange
    let model = EditorModel(markdown: "abcd", history: Live.makeHistory())
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 3)
    )
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .items([
        .text("A"),
        .items([
          .markdown("**B**"),
          .link(title: "L", url: "https://example.com"),
        ]),
      ]),
      at: anchor,
      in: model,
      documentID: Self.firstDocID
    )
    let afterInsert = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    let selectionAfterUndo = model.selection
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterInsert == "aA**B**[L](https://example.com)d")
    #expect(afterUndo == "abcd")
    #expect(selectionAfterUndo?.start == TextPosition(paragraph: 0, offset: 1))
    #expect(selectionAfterUndo?.end == TextPosition(paragraph: 0, offset: 3))
    #expect(afterRedo == "aA**B**[L](https://example.com)d")
  }

  @Test func apply_EditedBeforeApply_RejectsWithStaleRevisionAndPreservesNewContent() {
    // Arrange
    let insertModel = EditorModel(markdown: "abcd", history: Live.makeHistory())
    insertModel.setCaret(TextPosition(paragraph: 0, offset: 2))
    let insertAnchor = EditorInsertionCoordinator.capture(
      from: insertModel, documentID: Self.firstDocID
    )
    insertModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    insertModel.insert("123")

    let replaceModel = EditorModel(markdown: "abcd", history: Live.makeHistory())
    replaceModel.setCaret(TextPosition(paragraph: 0, offset: 2))
    let replaceAnchor = EditorInsertionCoordinator.capture(
      from: replaceModel, documentID: Self.firstDocID
    )
    replaceModel.selectAll()
    replaceModel.insert("other")

    // Act
    let insertOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: insertAnchor, in: insertModel, documentID: Self.firstDocID
    )
    let replaceOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: replaceAnchor, in: replaceModel, documentID: Self.firstDocID
    )

    // Assert
    #expect(insertOutcome == .rejected(.staleRevision))
    #expect(insertModel.document.exportMarkdown() == "123abcd")
    #expect(replaceOutcome == .rejected(.staleRevision))
    #expect(replaceModel.document.exportMarkdown() == "other")
  }

  @Test func apply_SameAnchorAppliedTwice_RejectsSecondApplyWithoutDuplication() {
    // Arrange
    let model = EditorModel(markdown: "abcd", history: Live.makeHistory())
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.firstDocID)

    // Act
    let firstOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: anchor, in: model, documentID: Self.firstDocID
    )
    let secondOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: anchor, in: model, documentID: Self.firstDocID
    )

    // Assert
    #expect(firstOutcome == .applied)
    #expect(secondOutcome == .rejected(.staleRevision))
    #expect(model.document.exportMarkdown() == "abXcd")
  }

  @Test func apply_SelectionCapturedThenDeletedReplacedUndoneOrRedone_RejectsSafely() {
    // Arrange
    let deleteModel = EditorModel(markdown: "abcd", history: Live.makeHistory())
    deleteModel.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 3)
    )
    let deleteAnchor = EditorInsertionCoordinator.capture(
      from: deleteModel, documentID: Self.firstDocID
    )
    deleteModel.deleteSelection()

    let undoModel = EditorModel(markdown: "abcd", history: Live.makeHistory())
    undoModel.setCaret(TextPosition(paragraph: 0, offset: 4))
    undoModel.insert("!")
    undoModel.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 3)
    )
    let undoAnchor = EditorInsertionCoordinator.capture(
      from: undoModel, documentID: Self.firstDocID
    )
    undoModel.undo()

    let redoModel = EditorModel(markdown: "abcd", history: Live.makeHistory())
    redoModel.setCaret(TextPosition(paragraph: 0, offset: 4))
    redoModel.insert("!")
    redoModel.undo()
    redoModel.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 3)
    )
    let redoAnchor = EditorInsertionCoordinator.capture(
      from: redoModel, documentID: Self.firstDocID
    )
    redoModel.redo()

    let moveOnlyModel = EditorModel(markdown: "abcd", history: Live.makeHistory())
    moveOnlyModel.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 3)
    )
    let moveOnlyAnchor = EditorInsertionCoordinator.capture(
      from: moveOnlyModel, documentID: Self.firstDocID
    )
    moveOnlyModel.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    let deleteOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: deleteAnchor, in: deleteModel, documentID: Self.firstDocID
    )
    let undoOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: undoAnchor, in: undoModel, documentID: Self.firstDocID
    )
    let redoOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: redoAnchor, in: redoModel, documentID: Self.firstDocID
    )
    let moveOnlyOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: moveOnlyAnchor, in: moveOnlyModel, documentID: Self.firstDocID
    )

    // Assert
    #expect(deleteOutcome == .rejected(.staleRevision))
    #expect(deleteModel.document.exportMarkdown() == "ad")
    #expect(undoOutcome == .rejected(.staleRevision))
    #expect(undoModel.document.exportMarkdown() == "abcd")
    #expect(redoOutcome == .rejected(.staleRevision))
    #expect(redoModel.document.exportMarkdown() == "abcd!")
    #expect(moveOnlyOutcome == .applied)
    #expect(moveOnlyModel.document.exportMarkdown() == "aXd")
  }

  @Test func apply_TabInTableCell_ReplacesTabWithSpaceAndKeepsColumnCount() {
    // Arrange
    let source = "| a | b |\n| --- | --- |\n| 1 | 2 |"
    let textModel = EditorModel(markdown: source, history: Live.makeHistory())
    let textAnchor = EditorInsertionCoordinator.capture(
      from: textModel, documentID: Self.firstDocID, at: TextPosition(paragraph: 2, offset: 1)
    )

    let linkModel = EditorModel(markdown: source, history: Live.makeHistory())
    let linkAnchor = EditorInsertionCoordinator.capture(
      from: linkModel, documentID: Self.firstDocID, at: TextPosition(paragraph: 2, offset: 1)
    )

    // Act
    let textOutcome = EditorInsertionCoordinator.apply(
      .text("x\ty"), at: textAnchor, in: textModel, documentID: Self.firstDocID
    )
    let linkOutcome = EditorInsertionCoordinator.apply(
      .link(title: "x\ty", url: "https://example.com"),
      at: linkAnchor,
      in: linkModel,
      documentID: Self.firstDocID
    )

    // Assert
    let textRow = textModel.document.paragraphs[2].content
    let linkRow = linkModel.document.paragraphs[2].content
    #expect(textOutcome == .applied)
    #expect(textRow.string == "1x y\t2")
    #expect(TableCellLayout.cellRanges(textRow.text).count == 2)
    #expect(linkOutcome == .applied)
    #expect(linkRow.string == "1x y\t2")
    #expect(TableCellLayout.cellRanges(linkRow.text).count == 2)
  }

  @Test func apply_LinkTitleWithCarriageReturn_RemovesRawCRFromParagraphText() {
    // Arrange
    let model = EditorModel(markdown: "hello", history: Live.makeHistory())
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.firstDocID, at: TextPosition(paragraph: 0, offset: 5)
    )

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .link(title: "a\rb", url: "https://example.com"),
      at: anchor,
      in: model,
      documentID: Self.firstDocID
    )

    // Assert
    let paragraph = model.document.paragraphs[0].content
    #expect(outcome == .applied)
    #expect(!paragraph.text.contains(0x0D))
  }

  @Test func apply_TextAtTableDelimiter_RejectsWithoutDetachingTableRow() {
    // Arrange
    let source = "| a | b |\n| --- | --- |\n| 1 | 2 |"
    let model = EditorModel(markdown: source, history: Live.makeHistory())
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.firstDocID, at: TextPosition(paragraph: 1, offset: 0)
    )

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .text("hello"), at: anchor, in: model, documentID: Self.firstDocID
    )

    // Assert
    let delimiter = model.document.paragraphs[1].content
    let dataRow = model.document.paragraphs[2].content
    let isDelimiterKind: Bool
    if case .tableDelimiter = delimiter.block.kind {
      isDelimiterKind = true
    } else {
      isDelimiterKind = false
    }
    #expect(outcome != .applied)
    #expect(isDelimiterKind)
    #expect(delimiter.text.isEmpty)
    #expect(dataRow.block.kind == .tableRow)
    #expect(dataRow.string == "1\t2")
  }

  @Test func apply_NonTextPayloadsAtTableDelimiter_RejectsWithUnsupportedContext() {
    // Arrange
    let source = "| a | b |\n| --- | --- |\n| 1 | 2 |"
    let payloads: [EditorInsertionPayload] = [
      .markdown("**x**"),
      .link(title: "t", url: "https://example.com"),
      .declined(fallbackPlainText: "x"),
      .items([.text("a"), .markdown("b")]),
    ]
    var outcomes: [EditorCommandOutcome] = []
    var delimitersStayEmpty: [Bool] = []
    var rowsStayIntact: [Bool] = []

    // Act
    for payload in payloads {
      let model = EditorModel(markdown: source, history: Live.makeHistory())
      let anchor = EditorInsertionCoordinator.capture(
        from: model, documentID: Self.firstDocID, at: TextPosition(paragraph: 1, offset: 0)
      )
      outcomes.append(
        EditorInsertionCoordinator.apply(
          payload, at: anchor, in: model, documentID: Self.firstDocID
        )
      )
      let delimiter = model.document.paragraphs[1].content
      let row = model.document.paragraphs[2].content
      if case .tableDelimiter = delimiter.block.kind {
        delimitersStayEmpty.append(delimiter.text.isEmpty)
      } else {
        delimitersStayEmpty.append(false)
      }
      rowsStayIntact.append(row.block.kind == .tableRow && row.string == "1\t2")
    }

    // Assert
    #expect(outcomes.allSatisfy { $0 == .rejected(.unsupportedContext) })
    #expect(delimitersStayEmpty.allSatisfy { $0 })
    #expect(rowsStayIntact.allSatisfy { $0 })
  }
}
