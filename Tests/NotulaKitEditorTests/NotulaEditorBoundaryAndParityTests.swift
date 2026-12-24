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
private final class StubBoundaryParityHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var performEditCount = 0
  var flushExportCount = 0
  var highlightedBlockRange: ClosedRange<Int>?
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: 0, width: underlyingLayout.width, height: 320) }

  init(
    markdown: String,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  ) {
    self.attachmentAdapters = attachmentAdapters
    let document = NoteDocument(
      source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: attachmentAdapters))
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    underlyingLayout = NoteLayout(width: 480, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 480, height: 600))
  }

  func performEdit(_ action: () -> Void) {
    performEditCount += 1
    action()
    underlyingLayout.update(underlyingModel)
    onStateChange?()
  }

  func flushExport() {
    flushExportCount += 1
    hasPendingExport = false
  }

  func refreshAfterAttachmentPreview() {
    onStateChange?()
  }

  func notifySelectionChange() {
    onStateChange?()
  }

  func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {}

  func focus() {
    isFocused = true
    onStateChange?()
  }

  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {}

  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    highlightedBlockRange = range
  }

  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect
  }
}

@MainActor
struct NotulaEditorBoundaryAndParityTests {
  // MARK: - Properties

  private static let documentID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x01))

  // MARK: - Tests

  @Test func blocks_MoveDuplicateDeleteWithBlankLinesBOMAndCRLF_PreservesStructureAndUndoRedo() {
    // Arrange
    let source = "\u{FEFF}First\r\n\r\nSecond\r\n\r\nThird\r\n"
    let codec = GFMMarkdownCodec()
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubBoundaryParityHost(markdown: source)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let moveUpOutcome = session.blocks.moveUp()
    let afterMoveUp = host.underlyingModel.document.export(using: codec)
    let moveDownOutcome = session.blocks.moveDown()
    let afterMoveDown = host.underlyingModel.document.export(using: codec)
    let duplicateOutcome = session.blocks.duplicate()
    let afterDuplicate = host.underlyingModel.document.export(using: codec)
    let deleteOutcome = session.blocks.delete()
    let afterDelete = host.underlyingModel.document.export(using: codec)

    let undoDelete = session.formatting.undo()
    let afterUndoDelete = host.underlyingModel.document.export(using: codec)
    let undoDuplicate = session.formatting.undo()
    let undoMoveDown = session.formatting.undo()
    let undoMoveUp = session.formatting.undo()
    let afterUndoAll = host.underlyingModel.document.export(using: codec)
    let redoMoveUp = session.formatting.redo()
    let afterRedoMoveUp = host.underlyingModel.document.export(using: codec)

    // Assert
    #expect(moveUpOutcome == .applied)
    #expect(afterMoveUp.contains("\r\n"))
    #expect(!afterMoveUp.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    #expect(afterMoveUp.hasPrefix("\u{FEFF}"))
    #expect(moveDownOutcome == .applied)
    #expect(afterMoveDown == source)
    #expect(duplicateOutcome == .applied)
    #expect(afterDuplicate.components(separatedBy: "Second").count == 3)
    #expect(afterDuplicate.hasPrefix("\u{FEFF}"))
    #expect(deleteOutcome == .applied)
    #expect(afterDelete.components(separatedBy: "Second").count == 2)
    #expect(afterDelete.hasPrefix("\u{FEFF}"))
    #expect(!afterDelete.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    #expect(undoDelete == .applied)
    #expect(afterUndoDelete == afterDuplicate)
    #expect(undoDuplicate == .applied)
    #expect(undoMoveDown == .applied)
    #expect(undoMoveUp == .applied)
    #expect(afterUndoAll == source)
    #expect(redoMoveUp == .applied)
    #expect(afterRedoMoveUp == afterMoveUp)
  }

  @Test func session_BOMAndCRLFPreservation_PreservesOnEditAndExternalUpdate() {
    // Arrange
    let initial = "\u{FEFF}Alpha\r\nBeta\r\n"
    let external = "\u{FEFF}Gamma\r\nDelta\r\n"
    let codec = GFMMarkdownCodec()
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubBoundaryParityHost(markdown: initial)
    session.attachHost(host)

    // Act
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 5))
    let pasteOutcome = session.formatting.pasteAsPlainText("!")
    let afterEdit = host.underlyingModel.document.export(using: codec)
    let appliedExternal = host.underlyingModel.applyExternal(source: external, codec: codec)
    let afterExternal = host.underlyingModel.document.export(using: codec)

    // Assert
    #expect(pasteOutcome == .applied)
    #expect(afterEdit == "\u{FEFF}Alpha!\r\nBeta\r\n")
    #expect(appliedExternal == true)
    #expect(afterExternal == external)
  }

  @Test func attachments_ReplaceWithLinkAndTextWithTrailingBlankLines_PreservesLFAndCRLF() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let lfSource = "![[shot.png|200]]\n\n"
    let crlfSource = "![[shot.png|200]]\r\n\r\n"
    let lfHost = StubBoundaryParityHost(markdown: lfSource, attachmentAdapters: adapters)
    let crlfHost = StubBoundaryParityHost(markdown: crlfSource, attachmentAdapters: adapters)
    let lfSession = NotulaEditorSession(documentID: Self.documentID)
    let crlfSession = NotulaEditorSession(documentID: Self.documentID)
    lfSession.attachHost(lfHost)
    crlfSession.attachHost(crlfHost)

    // Act
    let lfLinkOutcome = lfSession.attachments.replaceWithLink(
      title: "Shot", url: "https://example.com/shot.png", atParagraph: 0)
    let lfAfterLink = lfHost.underlyingModel.document.export(using: codec)
    let lfUndo = lfSession.formatting.undo()
    let lfAfterUndo = lfHost.underlyingModel.document.export(using: codec)

    let crlfTextOutcome = crlfSession.attachments.replaceWithText("Caption", atParagraph: 0)
    let crlfAfterText = crlfHost.underlyingModel.document.export(using: codec)
    let crlfUndo = crlfSession.formatting.undo()
    let crlfAfterUndo = crlfHost.underlyingModel.document.export(using: codec)

    // Assert
    #expect(lfLinkOutcome == .applied)
    #expect(lfAfterLink == "[Shot](https://example.com/shot.png)\n\n")
    #expect(lfUndo == .applied)
    #expect(lfAfterUndo == lfSource)
    #expect(crlfTextOutcome == .applied)
    #expect(crlfAfterText == "Caption\r\n\r\n")
    #expect(crlfUndo == .applied)
    #expect(crlfAfterUndo == crlfSource)
  }

  @Test func formatting_PasteAsPlainTextSpanningTableDelimiter_RejectsWithoutMutation() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubBoundaryParityHost(markdown: source)
    session.attachHost(host)

    // Act
    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 0))
    let headerToDelimiterStart = session.formatting.pasteAsPlainText("X")

    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 2, offset: 1))
    let headerToBody = session.formatting.pasteAsPlainText("X")

    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    let inDelimiter = session.formatting.pasteAsPlainText("X")

    // Assert
    #expect(headerToDelimiterStart == .rejected(.unsupportedContext))
    #expect(headerToBody == .rejected(.unsupportedContext))
    #expect(inDelimiter == .rejected(.unsupportedContext))
    #expect(host.performEditCount == 0)
    #expect(host.underlyingModel.document.exportMarkdown() == source)
  }

  @Test func attachments_PreviewSizeDuringIME_RejectsComposingWithoutFlushingExport() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [ObsidianAttachmentSyntaxAdapter()]
    let source = "![[photo.png|200]]\nText"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubBoundaryParityHost(markdown: source, attachmentAdapters: adapters)
    session.attachHost(host)
    let attachmentID = host.underlyingModel.document.paragraphs[0].id
    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 4))
    host.underlyingModel.setMarked("かな", selected: 2..<2)

    // Act
    let outcome = session.attachments.previewSize(
      AttachmentSizeHint(width: 300), forParagraphID: attachmentID)

    // Assert
    #expect(outcome == .rejected(.composing))
    #expect(!session.attachments.hasActivePreview)
    #expect(host.flushExportCount == 0)
    #expect(host.underlyingModel.marked != nil)
  }

  @Test func search_NavigationDuringIME_CancelsMarkedForValidJumpAndPreservesForInvalidIndex() {
    // Arrange
    let source = "alpha beta alpha"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubBoundaryParityHost(markdown: source)
    session.attachHost(host)
    let matches = session.search.search("alpha")

    // Act
    host.underlyingModel.setMarked("あ", selected: 1..<1)
    let invalidJump = session.search.selectMatch(at: 99)
    let stillComposingAfterInvalid = host.underlyingModel.marked != nil

    let nextMatch = session.search.next()
    let composingAfterNext = host.underlyingModel.marked != nil

    host.underlyingModel.setMarked("い", selected: 1..<1)
    let prevMatch = session.search.previous()
    let composingAfterPrev = host.underlyingModel.marked != nil

    host.underlyingModel.setMarked("う", selected: 1..<1)
    let selectedMatch = session.search.selectMatch(at: 1)
    let composingAfterSelect = host.underlyingModel.marked != nil

    // Assert
    #expect(matches.count == 2)
    #expect(invalidJump == nil)
    #expect(stillComposingAfterInvalid == true)
    #expect(nextMatch != nil)
    #expect(composingAfterNext == false)
    #expect(prevMatch != nil)
    #expect(composingAfterPrev == false)
    #expect(selectedMatch == matches[1])
    #expect(composingAfterSelect == false)
  }

  @Test func viewport_ScrollMovesCaretDuringIME_FinishesMarkedText() {
    // Arrange
    let source = "First\nSecond\nThird"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubBoundaryParityHost(markdown: source)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 5))
    host.underlyingModel.setMarked("かな", selected: 2..<2)
    let anchor = host.underlyingModel.viewportAnchor(
      documentID: Self.documentID,
      layout: host.underlyingLayout,
      visibleRect: host.visibleRect)

    // Act
    let result = session.viewport.scroll(to: .anchor(anchor), movesCaret: true)

    // Assert
    if case .scrolled = result {
      #expect(host.underlyingModel.marked == nil)
      #expect(host.underlyingModel.document.paragraphs[0].content.string == "Firstかな")
    } else {
      Issue.record("Expected scroll to succeed, got \(result)")
    }
  }

  @Test func blocks_CollapseCalloutWithCaretAndMarkedText_EvacuatesAndCancelsComposition() {
    // Arrange
    let source = "> [!NOTE]\n> Body line"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubBoundaryParityHost(markdown: source)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 4))
    host.underlyingModel.setMarked("なか", selected: 2..<2)

    // Act
    _ = session.blocks.setCalloutCollapsed(true, atParagraph: 0)

    // Assert
    #expect(host.underlyingModel.marked == nil)
    #expect(host.underlyingModel.caret.paragraph == 0)
    #expect(host.underlyingModel.document.paragraphs[1].content.string == "Body line")
  }

  @Test func footnotesTablesAndAlerts_BoundaryPreservation_StaysValidAfterSessionOperations() {
    // Arrange
    let source = """
      Body[^1]

      > [!WARNING]
      > Alert body

      | H1 | H2 |
      | --- | --- |
      | C1 | C2 |

      [^1]: Footnote note
      """
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubBoundaryParityHost(markdown: source)
    session.attachHost(host)

    // Act
    let initialAlertHeader = host.underlyingModel.document.paragraphs[2].content.block.kind
    let initialTableDelimiter = host.underlyingModel.document.paragraphs[6].content.block.kind
    let footnoteCount = session.footnotes.allReferences().count
    host.underlyingModel.setCaret(TextPosition(paragraph: 3, offset: 0))
    let alertSwitchOutcome = session.blocks.setAlertKind(.tip)
    let switchedHeader = host.underlyingModel.document.paragraphs[2].content.block.kind
    let undoAlert = session.formatting.undo()

    // Assert
    #expect(initialAlertHeader == .alert(.warning))
    #expect(initialTableDelimiter.isTable)
    #expect(footnoteCount == 1)
    #expect(alertSwitchOutcome == .applied)
    #expect(switchedHeader == .alert(.tip))
    #expect(undoAlert == .applied)
    #expect(host.underlyingModel.document.paragraphs[2].content.block.kind == .alert(.warning))
    #expect(host.underlyingModel.document.paragraphs[6].content.block.kind == initialTableDelimiter)
  }

  #if os(macOS)
    @Test func appKit_DeleteToAtStructuralBoundaries_DelegatesToGuardsInsteadOfBypassing() throws {
      // Arrange
      let source =
        "| A | B |\n| --- | --- |\n| 1 | 2 |\n\n---\n\n> [!NOTE]\n> Tip\n\n```\ncode\n```"
      let (window, textView) = makeWindowedTextView(markdown: source)
      defer { window.orderOut(nil) }

      // Act
      let headerEnd = textView.model.document.paragraphs[0].length
      textView.model.setCaret(TextPosition(paragraph: 0, offset: headerEnd))
      textView.doCommand(by: #selector(NSResponder.deleteToEndOfParagraph(_:)))
      let delimiterAfterHeaderDeleteEnd = textView.model.document.paragraphs[1].content.block.kind

      textView.model.setCaret(TextPosition(paragraph: 0, offset: headerEnd))
      textView.doCommand(by: #selector(NSResponder.deleteWordForward(_:)))
      let delimiterAfterHeaderWordForward = textView.model.document.paragraphs[1].content.block.kind

      let alertIndex = try #require(
        textView.model.document.paragraphs.firstIndex { $0.content.block.kind == .alert(.note) })
      let paragraphBeforeAlert = textView.model.document.paragraphs[alertIndex - 1].id
      textView.model.setCaret(TextPosition(paragraph: alertIndex, offset: 0))
      textView.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
      let stillHasPreviousParagraph = textView.model.document.paragraphs.contains {
        $0.id == paragraphBeforeAlert
      }

      let ruleIndex = try #require(
        textView.model.document.paragraphs.firstIndex { $0.content.block.kind == .rule })
      textView.model.setCaret(TextPosition(paragraph: ruleIndex + 1, offset: 0))
      let docBeforeRuleDelete = textView.model.document.count
      textView.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
      let ruleRemovedCleanly = textView.model.document.count == docBeforeRuleDelete - 1

      // Assert
      #expect(delimiterAfterHeaderDeleteEnd.isTable)
      #expect(delimiterAfterHeaderWordForward.isTable)
      #expect(stillHasPreviousParagraph == true)
      #expect(ruleRemovedCleanly == true)
    }

    @Test func appKit_DeleteToAndActionsDuringIME_AreGuardedAndValidateFalse() {
      // Arrange
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      pasteboard.clearContents()
      pasteboard.setString("PASTED", forType: .string)
      let (window, textView) = makeWindowedTextView(markdown: "Hello world")
      defer { window.orderOut(nil) }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 11))
      textView.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
      let beforeComposition = textView.model.plainText()
      let undoDepthBeforeComposition = textView.model.history.depth

      // Act
      textView.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 2, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      let canUndoDuringIME = textView.validateUserInterfaceItem(
        NSMenuItem(title: "Undo", action: #selector(NoteTextView.undo(_:)), keyEquivalent: "z"))
      let canRedoDuringIME = textView.validateUserInterfaceItem(
        NSMenuItem(title: "Redo", action: #selector(NoteTextView.redo(_:)), keyEquivalent: "Z"))
      let canPasteDuringIME = textView.validateUserInterfaceItem(
        NSMenuItem(title: "Paste", action: #selector(NoteTextView.paste(_:)), keyEquivalent: "v"))
      let canPastePlainDuringIME = textView.validateUserInterfaceItem(
        NSMenuItem(
          title: "Paste Plain",
          action: #selector(NoteTextView.pasteAsPlainText(_:)),
          keyEquivalent: "V"))

      textView.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
      textView.doCommand(by: #selector(NSResponder.deleteWordForward(_:)))
      textView.doCommand(by: #selector(NSResponder.deleteToEndOfParagraph(_:)))
      textView.perform(#selector(NoteTextView.paste(_:)), with: nil)
      textView.perform(#selector(NoteTextView.pasteAsPlainText(_:)), with: nil)
      textView.undo(nil)
      textView.redo(nil)
      textView.toggle(.bold)
      let stillComposing = textView.hasMarkedText()
      textView.unmarkText()

      // Assert
      #expect(canUndoDuringIME == false)
      #expect(canRedoDuringIME == false)
      #expect(canPasteDuringIME == false)
      #expect(canPastePlainDuringIME == false)
      #expect(stillComposing == true)
      #expect(textView.model.plainText() == beforeComposition + "かな")
      #expect(textView.model.history.depth == undoDepthBeforeComposition)
    }

    @Test func appKit_PasteEmptyPlainText_FallsBackToHTMLAndSkipsNoOpWhenAlone() {
      // Arrange
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      let (window, textView) = makeWindowedTextView(markdown: "Base")
      defer { window.orderOut(nil) }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))

      // Act
      pasteboard.clearContents()
      pasteboard.setString("", forType: .string)
      let revisionBeforeEmpty = textView.model.revision
      let historyBeforeEmpty = textView.model.history.depth
      textView.perform(#selector(NoteTextView.paste(_:)), with: nil)
      textView.perform(#selector(NoteTextView.pasteAsPlainText(_:)), with: nil)
      let revisionAfterEmpty = textView.model.revision
      let historyAfterEmpty = textView.model.history.depth

      pasteboard.clearContents()
      pasteboard.setString("", forType: .string)
      pasteboard.setString("<p>FromHTML</p>", forType: .html)
      textView.perform(#selector(NoteTextView.paste(_:)), with: nil)
      let textAfterHTMLFallback = textView.model.plainText()

      // Assert
      #expect(revisionAfterEmpty == revisionBeforeEmpty)
      #expect(historyAfterEmpty == historyBeforeEmpty)
      #expect(textAfterHTMLFallback == "BaseFromHTML")
    }

    @Test func appKit_NavigationCommandsAndSelectAll_FinishMarkedText() {
      // Arrange
      let (window, textView) = makeWindowedTextView(markdown: "One two\nThree four")
      defer { window.orderOut(nil) }

      // Act
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      textView.setMarkedText(
        "あ", selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      textView.doCommand(by: #selector(NSResponder.moveWordRight(_:)))
      let markedAfterMoveWord = textView.hasMarkedText()

      textView.setMarkedText(
        "い", selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      textView.doCommand(by: #selector(NSResponder.moveToEndOfLine(_:)))
      let markedAfterMoveLine = textView.hasMarkedText()

      textView.setMarkedText(
        "う", selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      textView.doCommand(by: #selector(NSResponder.moveToBeginningOfParagraph(_:)))
      let markedAfterParagraphEdge = textView.hasMarkedText()

      textView.setMarkedText(
        "え", selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      textView.doCommand(by: #selector(NSResponder.moveToEndOfDocument(_:)))
      let markedAfterDocumentEdge = textView.hasMarkedText()

      textView.setMarkedText(
        "お", selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      textView.doCommand(by: #selector(NSResponder.pageUp(_:)))
      let markedAfterPageUp = textView.hasMarkedText()

      textView.setMarkedText(
        "か", selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      textView.selectAll(nil)
      let markedAfterSelectAll = textView.hasMarkedText()

      // Assert
      #expect(!markedAfterMoveWord)
      #expect(!markedAfterMoveLine)
      #expect(!markedAfterParagraphEdge)
      #expect(!markedAfterDocumentEdge)
      #expect(!markedAfterPageUp)
      #expect(!markedAfterSelectAll)
    }

    @Test func appKit_ShiftReturnAcrossTableDelimiter_DoesNotInsertLineBreakIntoDelimiter() throws {
      // Arrange
      let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
      let (window, textView) = makeWindowedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let event = try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: .shift,
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          characters: "\r",
          charactersIgnoringModifiers: "\r",
          isARepeat: false,
          keyCode: 36))

      // Act
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 3))
      textView.keyDown(with: event)
      let bodyTextAfterSingleCellBreak = textView.model.document.paragraphs[2].content.string
      let delimiterAfterSingleCellBreak = textView.model.document.paragraphs[1].content.block.kind

      textView.model.select(
        anchor: TextPosition(paragraph: 0, offset: 0),
        head: TextPosition(paragraph: 2, offset: 1))
      textView.keyDown(with: event)
      let allParagraphText = textView.model.document.paragraphs.map(\.content.string).joined(
        separator: "\n")

      // Assert
      #expect(bodyTextAfterSingleCellBreak.contains("<br>"))
      #expect(delimiterAfterSingleCellBreak.isTable)
      #expect(!allParagraphText.contains("--- | ---\n<br>") && !allParagraphText.contains("-<br>-"))
    }

    // MARK: - Private methods

    private func makeWindowedTextView(markdown: String) -> (NSWindow, NoteTextView) {
      let textView = NoteTextView(markdown: markdown)
      textView.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
      textView.isExportingImmediately = true
      let window = NSWindow(
        contentRect: textView.frame,
        styleMask: [.titled, .resizable],
        backing: .buffered,
        defer: false)
      window.contentView = textView
      window.makeFirstResponder(textView)
      textView.widthDidChange(480)
      return (window, textView)
    }
  #endif
}
