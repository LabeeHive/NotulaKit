import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

@MainActor
private final class StubAttachmentReplaceHost: EditorHostProtocol {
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
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
  var highlightedBlockRange: ClosedRange<Int>?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: 0, width: underlyingLayout.width, height: 600) }

  init(
    markdown: String,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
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
struct NotulaEditorAttachmentReplaceTests {
  private static let documentID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x06, 0x02))

  @Test func session_ReplaceWithTextAndLink_ReplacesInSingleUndoAndSupportsUndoRedo() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let markdown = """
      ![[dup.png|200]]
      ![[dup.png|200]]
      > ![カード](card.png "説明")
      """
    let host = StubAttachmentReplaceHost(markdown: markdown, attachmentAdapters: adapters)
    let session = NotulaEditorSession(documentID: Self.documentID)
    session.attachHost(host)

    // Act
    let textOutcome = session.attachments.replaceWithText("テキストへ置換", atParagraph: 1)
    let caretAfterText = host.underlyingModel.caret
    let linkOutcome = session.attachments.replaceWithLink(
      title: "通常リンク", url: "https://example.com/post", atParagraph: 2)
    let caretAfterLink = host.underlyingModel.caret
    let historyDepthAfterBoth = host.underlyingModel.history.depth
    let exportedAfterReplace = host.underlyingModel.document.export(using: codec)

    let undoLink = session.formatting.undo()
    let exportedAfterUndoLink = host.underlyingModel.document.export(using: codec)
    let undoText = session.formatting.undo()
    let exportedAfterUndoAll = host.underlyingModel.document.export(using: codec)
    let redoText = session.formatting.redo()
    let redoLink = session.formatting.redo()
    let exportedAfterRedoAll = host.underlyingModel.document.export(using: codec)

    // Assert
    #expect(textOutcome == .applied)
    #expect(caretAfterText == TextPosition(paragraph: 1, offset: "テキストへ置換".utf16.count))
    #expect(linkOutcome == .applied)
    #expect(caretAfterLink == TextPosition(paragraph: 2, offset: "通常リンク".utf16.count))
    #expect(historyDepthAfterBoth == 2)
    #expect(
      exportedAfterReplace == """
        ![[dup.png|200]]
        テキストへ置換
        > [通常リンク](https://example.com/post)
        """)
    #expect(undoLink == .applied)
    #expect(
      exportedAfterUndoLink == """
        ![[dup.png|200]]
        テキストへ置換
        > ![カード](card.png "説明")
        """)
    #expect(undoText == .applied)
    #expect(exportedAfterUndoAll == markdown)
    #expect(redoText == .applied)
    #expect(redoLink == .applied)
    #expect(exportedAfterRedoAll == exportedAfterReplace)
  }

  @Test func session_ReplaceDuringPreview_ClearsPreviewAndRestoresCommittedOnUndo() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [ObsidianAttachmentSyntaxAdapter()]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let markdown = "![[photo.png|180x90]]"
    let host = StubAttachmentReplaceHost(markdown: markdown, attachmentAdapters: adapters)
    let session = NotulaEditorSession(documentID: Self.documentID)
    session.attachHost(host)
    let paragraphID = host.underlyingModel.document.paragraphs[0].id

    // Act
    let previewOutcome = session.attachments.previewSize(
      AttachmentSizeHint(width: 360, height: 180), forParagraphID: paragraphID)
    let hasPreviewBeforeReplace = session.attachments.hasActivePreview
    let replaceOutcome = session.attachments.replaceWithLink(
      title: "", url: "https://example.com/image", atParagraph: 0)
    let hasPreviewAfterReplace = session.attachments.hasActivePreview
    let linkContent = host.underlyingModel.document.paragraphs[0].content
    let exportedAfterReplace = host.underlyingModel.document.export(using: codec)
    let historyDepth = host.underlyingModel.history.depth

    let undoOutcome = session.formatting.undo()
    let exportedAfterUndo = host.underlyingModel.document.export(using: codec)

    // Assert
    #expect(previewOutcome.isPreviewed)
    #expect(hasPreviewBeforeReplace)
    #expect(replaceOutcome == .applied)
    #expect(!hasPreviewAfterReplace)
    #expect(historyDepth == 1)
    let expectedURL = "https://example.com/image"
    #expect(linkContent.string == expectedURL)
    #expect(linkContent.spans == [InlineSpan(0..<expectedURL.utf16.count, .link(expectedURL))])
    #expect(exportedAfterReplace == expectedURL)
    #expect(undoOutcome == .applied)
    #expect(exportedAfterUndo == markdown)
  }

  @Test func session_ReplaceGuards_RejectsWithoutPerformingEdit() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [ObsidianAttachmentSyntaxAdapter()]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let markdown = "通常の段落\n![[photo.png|200]]"
    let detachedSession = NotulaEditorSession(documentID: Self.documentID)
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubAttachmentReplaceHost(markdown: markdown, attachmentAdapters: adapters)
    session.attachHost(host)

    // Act
    let detachedText = detachedSession.attachments.replaceWithText("x", atParagraph: 0)
    let detachedLink = detachedSession.attachments.replaceWithLink(
      title: "x", url: "https://example.com", atParagraph: 0)

    host.isReadOnly = true
    let readOnlyText = session.attachments.replaceWithText("x", atParagraph: 1)
    let readOnlyLink = session.attachments.replaceWithLink(
      title: "x", url: "https://example.com", atParagraph: 1)
    host.isReadOnly = false

    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    host.underlyingModel.setMarked("へんかん", selected: 0..<4)
    let composingText = session.attachments.replaceWithText("x", atParagraph: 1)
    let composingLink = session.attachments.replaceWithLink(
      title: "x", url: "https://example.com", atParagraph: 1)
    host.underlyingModel.cancelComposition()

    let nonAttachmentText = session.attachments.replaceWithText("x", atParagraph: 0)
    let nonAttachmentLink = session.attachments.replaceWithLink(
      title: "x", url: "https://example.com", atParagraph: 0)
    let outOfBoundsText = session.attachments.replaceWithText("x", atParagraph: 99)
    let emptyURLLink = session.attachments.replaceWithLink(
      title: "タイトル", url: "", atParagraph: 1)

    // Assert
    #expect(detachedText == .rejected(.detached))
    #expect(detachedLink == .rejected(.detached))
    #expect(readOnlyText == .rejected(.readOnly))
    #expect(readOnlyLink == .rejected(.readOnly))
    #expect(composingText == .rejected(.composing))
    #expect(composingLink == .rejected(.composing))
    #expect(nonAttachmentText == .rejected(.invalidRange))
    #expect(nonAttachmentLink == .rejected(.invalidRange))
    #expect(outOfBoundsText == .rejected(.invalidRange))
    #expect(emptyURLLink == .rejected(.invalidRange))
    #expect(host.performEditCount == 0)
    #expect(!host.underlyingModel.history.canUndo)
    #expect(host.underlyingModel.document.export(using: codec) == markdown)
  }
}
