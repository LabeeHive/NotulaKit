import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit
  @testable import NotulaKitAppKit
#endif

@MainActor
private final class StubAlertBlockHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var visibleY: CGFloat = 0
  var performEditCount = 0
  var highlightedBlockRange: ClosedRange<Int>?
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: visibleY, width: underlyingLayout.width, height: 240) }

  init(markdown: String, attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []) {
    self.attachmentAdapters = attachmentAdapters
    let document = NoteDocument(
      source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: attachmentAdapters))
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
    )
    underlyingLayout = NoteLayout(width: 320, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 320, height: 600))
  }

  func performEdit(_ action: () -> Void) {
    performEditCount += 1
    action()
    underlyingLayout.update(underlyingModel)
    onStateChange?()
  }

  func flushExport() {
    hasPendingExport = false
  }

  func refreshAfterAttachmentPreview() {
    onStateChange?()
  }

  func notifySelectionChange() {
    onStateChange?()
  }

  func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {
    visibleY = max(0, y)
    onStateChange?()
  }

  func focus() {
    isFocused = true
    onStateChange?()
  }

  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {}

  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    highlightedBlockRange = range
  }

  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect.offsetBy(dx: -visibleRect.minX, dy: -visibleRect.minY)
  }
}

@MainActor
struct NotulaEditorAlertAndBlockTests {
  private static let documentID = UUID(uuidString: "00000000-0000-0000-0000-000000000511")!

  @Test func session_AlertSetKindAcrossAllFiveKinds_UpdatesStateAndSupportsUndoRedo() {
    // Arrange
    let markdown = """
      > [!NOTE]
      > First line
      > Second line
      """
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    host.notifySelectionChange()

    // Act
    let initialAlert = session.currentAlert
    let initialProxyAlert = session.blocks.currentAlert
    var outcomes: [EditorCommandOutcome] = []
    var observedKinds: [AlertKind?] = []
    for kind in [AlertKind.tip, .important, .warning, .caution, .note] {
      outcomes.append(session.blocks.setAlertKind(kind))
      observedKinds.append(session.currentAlert?.kind)
    }
    let undoOutcome = session.formatting.undo()
    let kindAfterUndo = session.currentAlert?.kind
    let redoOutcome = session.formatting.redo()
    let kindAfterRedo = session.currentAlert?.kind

    // Assert
    #expect(initialAlert?.kind == .note)
    #expect(initialAlert?.startParagraph == 0)
    #expect(initialAlert?.endParagraph == 2)
    #expect(initialAlert?.isStandardGitHubAlert == true)
    #expect(initialProxyAlert == initialAlert)
    #expect(outcomes == Array(repeating: .applied, count: 5))
    #expect(observedKinds == [.tip, .important, .warning, .caution, .note])
    #expect(undoOutcome == .applied)
    #expect(kindAfterUndo == .caution)
    #expect(redoOutcome == .applied)
    #expect(kindAfterRedo == .note)
  }

  @Test func session_RevertAlertToQuote_ConvertsMultiParagraphAlertWithSingleStepUndoRedo() {
    // Arrange
    let markdown = """
      > [!WARNING]
      > Line A
      > Line B
      """
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 2))
    host.notifySelectionChange()

    // Act
    let revertOutcome = session.blocks.revertAlertToQuote()
    let markdownAfterRevert = host.underlyingModel.document.exportMarkdown()
    let alertAfterRevert = session.currentAlert
    let undoOutcome = session.formatting.undo()
    let alertAfterUndo = session.currentAlert
    let redoOutcome = session.formatting.redo()
    let alertAfterRedo = session.currentAlert

    // Assert
    #expect(revertOutcome == .applied)
    #expect(markdownAfterRevert == "> Line A\n> Line B")
    #expect(alertAfterRevert == nil)
    #expect(undoOutcome == .applied)
    #expect(alertAfterUndo?.kind == .warning)
    #expect(redoOutcome == .applied)
    #expect(alertAfterRedo == nil)
  }

  @Test func session_ObsidianTitleFoldAndUnknownAlert_RejectsWithoutModifyingDocument() {
    // Arrange
    let titleSession = NotulaEditorSession(documentID: Self.documentID)
    let titleHost = StubAlertBlockHost(markdown: "> [!NOTE] Custom Title\n> Body")
    titleSession.attachHost(titleHost)

    let foldSession = NotulaEditorSession(documentID: Self.documentID)
    let foldHost = StubAlertBlockHost(markdown: "> [!TIP]-\n> Folded body")
    foldSession.attachHost(foldHost)

    let unknownSession = NotulaEditorSession(documentID: Self.documentID)
    let unknownHost = StubAlertBlockHost(markdown: "> [!CUSTOM]\n> Unknown body")
    unknownSession.attachHost(unknownHost)

    // Act
    let titleInfo = titleSession.currentAlert
    let titleSetOutcome = titleSession.blocks.setAlertKind(.warning)
    let titleRevertOutcome = titleSession.blocks.revertAlertToQuote()

    let foldInfo = foldSession.currentAlert
    let foldSetOutcome = foldSession.blocks.setAlertKind(.caution)
    let foldRevertOutcome = foldSession.blocks.revertAlertToQuote()

    let unknownInfo = unknownSession.currentAlert
    let unknownSetOutcome = unknownSession.blocks.setAlertKind(.note)
    let unknownRevertOutcome = unknownSession.blocks.revertAlertToQuote()

    // Assert
    #expect(titleInfo?.hasCustomTitle == true)
    #expect(titleInfo?.isStandardGitHubAlert == false)
    #expect(titleSetOutcome == .rejected(.unsupportedContext))
    #expect(titleRevertOutcome == .rejected(.unsupportedContext))
    #expect(titleHost.underlyingModel.document.exportMarkdown() == "> [!NOTE] Custom Title\n> Body")

    #expect(foldInfo?.foldState == .collapsed)
    #expect(foldInfo?.isStandardGitHubAlert == false)
    #expect(foldSetOutcome == .rejected(.unsupportedContext))
    #expect(foldRevertOutcome == .rejected(.unsupportedContext))
    #expect(foldHost.underlyingModel.document.exportMarkdown() == "> [!TIP]-\n> Folded body")

    #expect(unknownInfo == nil)
    #expect(unknownSetOutcome == .rejected(.unsupportedContext))
    #expect(unknownRevertOutcome == .rejected(.noChange))
    #expect(unknownHost.underlyingModel.document.exportMarkdown() == "> [!CUSTOM]\n> Unknown body")
  }

  @Test func session_AlertOperationsWhenReadOnlyComposingOrDetached_RejectsWithoutMutation() {
    // Arrange
    let markdown = "> [!NOTE]\n> Body"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    host.notifySelectionChange()

    // Act
    host.isReadOnly = true
    let readOnlySet = session.blocks.setAlertKind(.tip)
    let readOnlyRevert = session.blocks.revertAlertToQuote()

    host.isReadOnly = false
    host.performEdit {
      host.underlyingModel.setMarked("へんかん", selected: 0..<4)
    }
    let composingSet = session.blocks.setAlertKind(.tip)
    let composingRevert = session.blocks.revertAlertToQuote()
    host.performEdit {
      host.underlyingModel.cancelComposition()
    }

    host.isAlive = false
    let detachedAlert = session.blocks.currentAlert
    let detachedSet = session.blocks.setAlertKind(.tip)
    let detachedRevert = session.blocks.revertAlertToQuote()

    // Assert
    #expect(readOnlySet == .rejected(.readOnly))
    #expect(readOnlyRevert == .rejected(.readOnly))
    #expect(composingSet == .rejected(.composing))
    #expect(composingRevert == .rejected(.composing))
    #expect(detachedAlert == nil)
    #expect(detachedSet == .rejected(.detached))
    #expect(detachedRevert == .rejected(.detached))
    #expect(host.underlyingModel.document.exportMarkdown() == markdown)
    #expect(!host.underlyingModel.history.canUndo)
  }

  @Test func session_BlockCapabilities_MatchesExecutionAndUpdatesOnSelectionChange() {
    // Arrange
    let markdown = "First\nSecond\nThird"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown)
    session.attachHost(host)

    // Act
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    host.notifySelectionChange()
    let firstCaps = session.blockCapabilities
    let firstMoveUpOutcome = session.blocks.moveUp()

    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    host.notifySelectionChange()
    let lastCaps = session.blockCapabilities
    let lastMoveDownOutcome = session.blocks.moveDown()

    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    host.notifySelectionChange()
    let middleCaps = session.blockCapabilities
    let middleProxyCaps = session.blocks.capabilities
    let middleMoveUpOutcome = session.blocks.moveUp()

    // Assert
    #expect(firstCaps.targetRange == 0...0)
    #expect(!firstCaps.canMoveUp)
    #expect(firstCaps.canMoveDown)
    #expect(firstCaps.canDuplicate)
    #expect(firstCaps.canDelete)
    #expect(firstMoveUpOutcome == .rejected(.noChange))

    #expect(lastCaps.targetRange == 2...2)
    #expect(lastCaps.canMoveUp)
    #expect(!lastCaps.canMoveDown)
    #expect(lastCaps.canDuplicate)
    #expect(lastCaps.canDelete)
    #expect(lastMoveDownOutcome == .rejected(.noChange))

    #expect(middleCaps == middleProxyCaps)
    #expect(middleCaps.targetRange == 1...1)
    #expect(middleCaps.canMoveUp)
    #expect(middleCaps.canMoveDown)
    #expect(middleCaps.canDuplicate)
    #expect(middleCaps.canDelete)
    #expect(middleMoveUpOutcome == .applied)
    #expect(session.blockCapabilities.targetRange == 0...0)
    #expect(!session.blockCapabilities.canMoveUp)
  }

  @Test func session_BlockCapabilities_HandlesEmptyReadOnlyComposingAndMixedDepthSelection() {
    // Arrange
    let emptySession = NotulaEditorSession(documentID: Self.documentID)
    let emptyHost = StubAlertBlockHost(markdown: "")
    emptySession.attachHost(emptyHost)

    let listSession = NotulaEditorSession(documentID: Self.documentID)
    let listHost = StubAlertBlockHost(markdown: "- Parent\n  - Child\n- Sibling")
    listSession.attachHost(listHost)

    // Act
    let emptyCaps = emptySession.blockCapabilities
    let emptyDeleteOutcome = emptySession.blocks.delete()

    listHost.isReadOnly = true
    listHost.notifySelectionChange()
    let readOnlyCaps = listSession.blockCapabilities

    listHost.isReadOnly = false
    listHost.performEdit {
      listHost.underlyingModel.setMarked("あい", selected: 0..<2)
    }
    let composingCaps = listSession.blockCapabilities
    listHost.performEdit {
      listHost.underlyingModel.cancelComposition()
    }

    listHost.underlyingModel.select(
      anchor: TextPosition(paragraph: 1, offset: 0),
      head: TextPosition(paragraph: 2, offset: 3)
    )
    listHost.notifySelectionChange()
    let mixedDepthCaps = listSession.blockCapabilities
    let mixedDepthMoveOutcome = listSession.blocks.moveDown()

    // Assert
    #expect(emptyCaps.targetRange == 0...0)
    #expect(!emptyCaps.canMoveUp)
    #expect(!emptyCaps.canMoveDown)
    #expect(emptyCaps.canDuplicate)
    #expect(!emptyCaps.canDelete)
    #expect(emptyDeleteOutcome == .rejected(.noChange))

    #expect(readOnlyCaps.isReadOnly)
    #expect(readOnlyCaps.targetRange == 0...1)
    #expect(!readOnlyCaps.canMoveUp)
    #expect(!readOnlyCaps.canMoveDown)
    #expect(!readOnlyCaps.canDuplicate)
    #expect(!readOnlyCaps.canDelete)

    #expect(!composingCaps.canMoveUp)
    #expect(!composingCaps.canMoveDown)
    #expect(!composingCaps.canDuplicate)
    #expect(!composingCaps.canDelete)

    #expect(mixedDepthCaps.targetRange == nil)
    #expect(!mixedDepthCaps.canMoveUp)
    #expect(!mixedDepthCaps.canMoveDown)
    #expect(!mixedDepthCaps.canDuplicate)
    #expect(!mixedDepthCaps.canDelete)
    #expect(mixedDepthMoveOutcome == .rejected(.unsupportedContext))
  }

  @Test func session_HighlightTargetRange_UpdatesHostWithoutMutatingModelOrHistory() {
    // Arrange
    let markdown = "Alpha\nBeta\nGamma"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    host.notifySelectionChange()
    let initialRevision = host.underlyingModel.revision

    // Act
    session.blocks.beginHighlightTargetRange()
    let begunSessionRange = session.highlightedBlockRange
    let begunProxyRange = session.blocks.highlightedRange
    let begunHostRange = host.highlightedBlockRange

    session.blocks.highlightTargetRange(0...2)
    let explicitHostRange = host.highlightedBlockRange

    session.blocks.endHighlightTargetRange()
    let clearedHostRange = host.highlightedBlockRange

    // Assert
    #expect(begunSessionRange == 1...1)
    #expect(begunProxyRange == 1...1)
    #expect(begunHostRange == 1...1)
    #expect(explicitHostRange == 0...2)
    #expect(clearedHostRange == nil)
    #expect(session.highlightedBlockRange == nil)
    #expect(host.underlyingModel.revision == initialRevision)
    #expect(!host.underlyingModel.history.canUndo)
    #expect(host.underlyingModel.document.exportMarkdown() == markdown)
  }

  #if os(macOS)
    @Test func appKitHost_BlockHighlightLifecycle_PreservesDocumentAndClearsOnLoadOrDetach() {
      // Arrange
      let markdown = "# Heading\nParagraph one\nParagraph two"
      let textView = NoteTextView(markdown: markdown)
      textView.frame = NSRect(x: 0, y: 0, width: 320, height: 240)
      textView.widthDidChange(320)
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      let initialRevision = textView.model.revision

      // Act
      session.blocks.highlightTargetRange(0...1)
      let highlightedOnView = textView.highlightedBlockRange
      let highlightedOnSession = session.highlightedBlockRange
      let rep = textView.bitmapImageRepForCachingDisplay(in: textView.bounds)
      if let rep {
        textView.cacheDisplay(in: textView.bounds, to: rep)
      }
      let revisionAfterHighlight = textView.model.revision
      let canUndoAfterHighlight = textView.model.history.canUndo
      let markdownAfterHighlight = textView.model.document.exportMarkdown()

      textView.load(markdown: "Reloaded")
      let afterLoadViewRange = textView.highlightedBlockRange
      let afterLoadSessionRange = session.highlightedBlockRange

      session.blocks.beginHighlightTargetRange()
      let rehighlightedRange = textView.highlightedBlockRange
      session.detachView(textView)
      let afterDetachViewRange = textView.highlightedBlockRange
      let afterDetachSessionRange = session.highlightedBlockRange

      // Assert
      #expect(highlightedOnView == 0...1)
      #expect(highlightedOnSession == 0...1)
      #expect(rep != nil)
      #expect(revisionAfterHighlight == initialRevision)
      #expect(!canUndoAfterHighlight)
      #expect(markdownAfterHighlight == markdown)
      #expect(afterLoadViewRange == nil)
      #expect(afterLoadSessionRange == nil)
      #expect(rehighlightedRange == 0...0)
      #expect(afterDetachViewRange == nil)
      #expect(afterDetachSessionRange == nil)
    }
  #endif

  @Test func session_OutlineCollapseAllAndExpandAll_SyncsStateAndReturnsHeightDelta() {
    // Arrange
    let markdown = """
      # First
      Body one
      ## Nested
      Body two
      # Second
      Body three
      """
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown)
    session.attachHost(host)
    let initialHeight = host.underlyingLayout.totalHeight

    // Act
    let collapseDelta = session.outline.collapseAll()
    let allCollapsed = session.outline.headings().allSatisfy(\.isCollapsed)
    let collapsedHeight = host.underlyingLayout.totalHeight
    let expandDelta = session.outline.expandAll()
    let allExpanded = session.outline.headings().allSatisfy { !$0.isCollapsed }
    let restoredHeight = host.underlyingLayout.totalHeight

    // Assert
    #expect(collapseDelta <= 0)
    #expect(allCollapsed)
    #expect(collapsedHeight < initialHeight)
    #expect(expandDelta >= 0)
    #expect(allExpanded)
    #expect(abs(restoredHeight - initialHeight) < 0.5)
    #expect(host.performEditCount == 0)
  }

  @Test func session_FormattingIndentToggleTaskPastePlain_AppliesAndGuardsWithoutSideEffects() {
    // Arrange
    let markdown = "- [ ] First task\n- [ ] Second task\nPlain"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    host.notifySelectionChange()

    // Act
    let indentOutcome = session.formatting.indent(by: 1)
    let indentedDepth = host.underlyingModel.document.paragraphs[1].content.block.depth
    let outdentOutcome = session.formatting.indent(by: -1)
    let outdentNoOpOutcome = session.formatting.indent(by: -1)
    let toggleCurrentOutcome = session.formatting.toggleTask()
    let toggleIndexedOutcome = session.formatting.toggleTask(atParagraph: 0)
    let toggleNonTaskOutcome = session.formatting.toggleTask(atParagraph: 2)
    let toggleOutOfBounds = session.formatting.toggleTask(atParagraph: 99)

    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 5))
    let pasteOutcome = session.formatting.pasteAsPlainText(" **raw**")
    let pastedText = host.underlyingModel.document.paragraphs[2].content.string
    let emptyPasteOutcome = session.formatting.pasteAsPlainText("")

    let editsBeforeGuards = host.performEditCount
    host.isReadOnly = true
    let roIndent = session.formatting.indent(by: 1)
    let roToggle = session.formatting.toggleTask(atParagraph: 0)
    let roPaste = session.formatting.pasteAsPlainText("x")
    host.isReadOnly = false

    host.underlyingModel.setMarked("あい", selected: 0..<2)
    let compIndent = session.formatting.indent(by: 1)
    let compToggle = session.formatting.toggleTask(atParagraph: 0)
    let compPaste = session.formatting.pasteAsPlainText("x")
    host.underlyingModel.cancelComposition()
    let editsAfterGuards = host.performEditCount

    // Assert
    #expect(indentOutcome == .applied)
    #expect(indentedDepth == 1)
    #expect(outdentOutcome == .applied)
    #expect(outdentNoOpOutcome == .rejected(.noChange))
    #expect(toggleCurrentOutcome == .applied)
    #expect(toggleIndexedOutcome == .applied)
    #expect(toggleNonTaskOutcome == .rejected(.unsupportedContext))
    #expect(toggleOutOfBounds == .rejected(.invalidRange))
    #expect(pasteOutcome == .applied)
    #expect(pastedText == "Plain **raw**")
    #expect(emptyPasteOutcome == .rejected(.noChange))
    #expect(roIndent == .rejected(.readOnly))
    #expect(roToggle == .rejected(.readOnly))
    #expect(roPaste == .rejected(.readOnly))
    #expect(compIndent == .rejected(.composing))
    #expect(compToggle == .rejected(.composing))
    #expect(compPaste == .rejected(.composing))
    #expect(editsAfterGuards == editsBeforeGuards)
  }

  @Test func session_BlockConvertToParagraph_ConvertsMultipleKindsWithUndoRedo() {
    // Arrange
    let markdown = "## Title\n```swift\nlet x = 1\n```"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown)
    session.attachHost(host)

    // Act
    let headingOutcome = session.blocks.convert(to: .paragraph)
    let headingNoChange = session.blocks.convert(to: .paragraph)
    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    let codeOutcome = session.blocks.convert(to: .paragraph)
    let afterConvert = host.underlyingModel.document.exportMarkdown()
    let undoCode = session.formatting.undo()
    let undoHeading = session.formatting.undo()
    let restored = host.underlyingModel.document.exportMarkdown()

    // Assert
    #expect(headingOutcome == .applied)
    #expect(headingNoChange == .rejected(.noChange))
    #expect(codeOutcome == .applied)
    #expect(afterConvert == "Title\nlet x = 1")
    #expect(undoCode == .applied)
    #expect(undoHeading == .applied)
    #expect(restored == markdown)
  }

  @Test func session_AttachmentUpdateMetadata_UpdatesCurrentAndIndexedParagraphWithGuards() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let markdown = "![old](img.png \"t\")\n![[pic.png|180]]"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAlertBlockHost(markdown: markdown, attachmentAdapters: adapters)
    session.attachHost(host)

    // Act
    let currentOutcome = session.attachments.updateMetadata(alt: "new", title: "Title")
    let indexedOutcome = session.attachments.updateMetadata(
      alt: "Diagram", title: "Arch", atParagraph: 1)
    let noChangeOutcome = session.attachments.updateMetadata(
      alt: "new", title: "Title", atParagraph: 0)
    let editsBeforeGuards = host.performEditCount
    host.isReadOnly = true
    let roOutcome = session.attachments.updateMetadata(alt: "x", title: nil, atParagraph: 0)
    host.isReadOnly = false
    host.underlyingModel.setMarked("か", selected: 0..<1)
    let compOutcome = session.attachments.updateMetadata(alt: "x", title: nil, atParagraph: 0)
    host.underlyingModel.cancelComposition()
    let editsAfterGuards = host.performEditCount

    let gfmRef = session.attachments.attachment(at: 0)
    let obsidianRef = session.attachments.attachment(at: 1)

    // Assert
    #expect(currentOutcome == .applied)
    #expect(indexedOutcome == .applied)
    #expect(noChangeOutcome == .rejected(.noChange))
    #expect(roOutcome == .rejected(.readOnly))
    #expect(compOutcome == .rejected(.composing))
    #expect(editsAfterGuards == editsBeforeGuards)
    #expect(gfmRef?.alt == "new")
    #expect(gfmRef?.title == "Title")
    #expect(obsidianRef?.alt == "Diagram")
    #expect(obsidianRef?.title == "Arch")
    #expect(obsidianRef?.rawOptions == "180")
    #expect(obsidianRef?.sizeHint == AttachmentSizeHint(width: 180, height: nil))
  }
}
