import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

@MainActor
private final class StubEditorHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var visibleY: CGFloat = 0
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onBeforeRichPaste: ((EditorRawPasteContent, TextPosition) -> Bool)?
  var onDropItems: (([EditorDropItem], TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
  var highlightedMatches: [FindMatch] = []
  var activeHighlightIndex: Int?
  var highlightedBlockRange: ClosedRange<Int>?
  var defaultPasteCount = 0
  var performEditCount = 0

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: visibleY, width: underlyingLayout.width, height: 240) }

  init(
    markdown: String,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  ) {
    self.attachmentAdapters = attachmentAdapters
    let document = NoteDocument(
      source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: attachmentAdapters)
    )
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

  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {
    highlightedMatches = matches
    activeHighlightIndex = activeIndex
  }

  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    highlightedBlockRange = range
  }

  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect.offsetBy(dx: -visibleRect.minX, dy: -visibleRect.minY)
  }

  func simulatePaste(_ text: String?) {
    if let onBeforePaste, onBeforePaste(text, underlyingModel.caret) {
      return
    }
    guard let text else { return }
    defaultPasteCount += 1
    performEdit {
      underlyingModel.insertMarkdown(text)
    }
  }
}

@MainActor
struct NotulaEditorSessionTests {
  private static let docOneID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x02, 0x01))
  private static let docTwoID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x02, 0x02))

  @Test func session_TwoIndependentDocumentsAndDetach_NeverCrossContaminates() {
    // Arrange
    let sessionOne = NotulaEditorSession(documentID: Self.docOneID)
    let sessionTwo = NotulaEditorSession(documentID: Self.docTwoID)
    let hostOne = StubEditorHost(markdown: "文書1の本文")
    let hostTwo = StubEditorHost(markdown: "文書2の本文")
    hostOne.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 3)
    )
    sessionOne.attachHost(hostOne)
    sessionTwo.attachHost(hostTwo)

    // Act
    sessionOne.attachHost(hostTwo)
    let applied = sessionOne.formatting.toggle(.bold)
    hostTwo.isAlive = false
    let rejectedAfterDealloc = sessionTwo.formatting.toggle(.bold)

    // Assert
    #expect(applied == .applied)
    #expect(hostOne.underlyingModel.document.exportMarkdown() == "**文書1**の本文")
    #expect(hostTwo.underlyingModel.document.exportMarkdown() == "文書2の本文")
    #expect(rejectedAfterDealloc == .rejected(.detached))
    #expect(!sessionTwo.isAttached)
  }

  @Test func session_SearchOutlineBlocksTableAndViewportProxies_WorkThroughPublicAPI() {
    // Arrange
    let markdown = """
      # 見出し1
      本文アルファとアルファ
      ## 見出し2
      詳細テキスト

      | A | B |
      | - | - |
      | 1 | 2 |

      ```swift
      let x = 1
      ```
      """
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubEditorHost(markdown: markdown)
    session.attachHost(host)

    // Act
    let matches = session.search.search("アルファ")
    let replaceOutcome = session.search.replaceAll(with: "ベータ")
    let undoOutcome = session.formatting.undo()
    let headings = session.outline.headings()
    let codeBlocks = session.codeBlocks.visible()
    host.underlyingModel.setCaret(TextPosition(paragraph: 7, offset: 0))
    let tableCoord = session.table.cellCoordinate()
    let insertRowOutcome = session.table.insertRowBelow()
    let scrollResult = session.viewport.scroll(to: .markdownLine(2), movesCaret: false)

    // Assert
    #expect(matches.count == 2)
    #expect(replaceOutcome == .applied)
    #expect(undoOutcome == .applied)
    #expect(host.underlyingModel.document.paragraphs[1].content.string == "本文アルファとアルファ")
    #expect(headings.count == 2)
    #expect(codeBlocks.count == 1)
    #expect(codeBlocks.first?.language == "swift")
    #expect(tableCoord?.rowIndex == 1)
    #expect(insertRowOutcome == .applied)
    #expect(scrollResult == .scrolled(TextPosition(paragraph: 2, offset: 0)))
  }

  @Test func session_InsertionMathFootnoteAndAttachmentProxies_WorkThroughPublicAPI() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [ObsidianAttachmentSyntaxAdapter()]
    let markdown = """
      数式 $x^2$ と脚注[^n1]

      ![[photo.png|200]]

      [^n1]: 脚注の説明
      """
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubEditorHost(markdown: markdown, attachmentAdapters: adapters)
    session.attachHost(host)

    // Act
    let mathTarget = session.math.target(at: TextPosition(paragraph: 0, offset: 4))
    let mathOutcome = mathTarget.map { session.math.replaceLatex(of: $0, with: "y^3") }
    let footnotes = session.footnotes.allReferences()
    let jumpPos = footnotes.first.flatMap { session.footnotes.jumpToDefinition(from: $0) }
    let returnPos = footnotes.first.flatMap { session.footnotes.returnToReference($0) }
    let attachmentID = host.underlyingModel.document.paragraphs[2].id
    let resizeOutcome = session.attachments.commitSize(
      AttachmentSizeHint(width: 320, height: nil), forParagraphID: attachmentID
    )
    let anchor = session.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
    let insertOutcome = anchor.map { session.insertion.apply(.text("先頭:"), at: $0) }

    // Assert
    #expect(mathOutcome == .applied)
    #expect(footnotes.count == 1)
    #expect(jumpPos?.paragraph == 4)
    #expect(returnPos?.paragraph == 0)
    #expect(resizeOutcome.isApplied)
    #expect(insertOutcome == .applied)
    #expect(host.underlyingModel.document.paragraphs[0].content.string.hasPrefix("先頭:数式 $y^3$"))
  }

  @Test func session_SearchHighlights_SyncsMatchesAndIndexWithoutMutatingModel() {
    // Arrange
    let markdown = "アルファとベータとアルファ"
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubEditorHost(markdown: markdown)
    session.attachHost(host)
    let initialRevision = host.underlyingModel.revision
    let initialHistoryDepth = host.underlyingModel.history.depth
    let initialMarkdown = host.underlyingModel.document.exportMarkdown()

    // Act
    let found = session.search.search("アルファ")
    let afterSearchMatches = host.highlightedMatches
    let afterSearchActive = host.activeHighlightIndex
    _ = session.search.next()
    let afterFirstNextActive = host.activeHighlightIndex
    _ = session.search.next()
    let afterSecondNextActive = host.activeHighlightIndex
    session.search.clear()

    // Assert
    #expect(found.count == 2)
    #expect(afterSearchMatches == found)
    #expect(afterSearchActive == 0)
    #expect(afterFirstNextActive == 0)
    #expect(afterSecondNextActive == 1)
    #expect(host.highlightedMatches.isEmpty)
    #expect(host.activeHighlightIndex == nil)
    #expect(host.underlyingModel.revision == initialRevision)
    #expect(host.underlyingModel.history.depth == initialHistoryDepth)
    #expect(host.underlyingModel.document.exportMarkdown() == initialMarkdown)
  }

  @Test func session_OnInterceptPaste_HandlesClaimedAsyncApplyAndDeclinedFallback() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubEditorHost(markdown: "本文")
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 2))
    session.attachHost(host)
    var capturedAnchor: EditorInsertionAnchor?
    var capturedText: String?
    session.onInterceptPaste = { text, anchor in
      capturedText = text
      capturedAnchor = anchor
      return true
    }

    // Act
    host.simulatePaste("https://example.com")
    let markdownBeforeApply = host.underlyingModel.document.exportMarkdown()
    let defaultCountWhileClaimed = host.defaultPasteCount
    let applyOutcome = capturedAnchor.map {
      session.insertion.apply(.link(title: "Example", url: "https://example.com"), at: $0)
    }
    let markdownAfterApply = host.underlyingModel.document.exportMarkdown()
    session.onInterceptPaste = { _, _ in false }
    host.simulatePaste("追記")

    // Assert
    #expect(capturedText == "https://example.com")
    #expect(capturedAnchor?.documentID == Self.docOneID)
    #expect(defaultCountWhileClaimed == 0)
    #expect(markdownBeforeApply == "本文")
    #expect(applyOutcome == .applied)
    #expect(markdownAfterApply == "本文[Example](https://example.com)")
    #expect(host.defaultPasteCount == 1)
    #expect(host.underlyingModel.document.exportMarkdown() == "本文[Example](https://example.com)追記")
  }

  @Test func session_UpdatingReferenceDefinition_UpdatesSelectedLinkURLAcrossUndoAndRedo() {
    // Arrange
    let source = """
      [資料][a] を読む

      [a]: /old
      """
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubEditorHost(markdown: source)
    session.attachHost(host)

    // Act
    host.performEdit {
      let defLength = host.underlyingModel.document.paragraphs[2].content.length
      host.underlyingModel.select(
        anchor: TextPosition(paragraph: 2, offset: 0),
        head: TextPosition(paragraph: 2, offset: defLength))
      host.underlyingModel.insert("[a]: /new")
      host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 1))
    }
    let afterUpdate = session.selection?.selectedLinkURL

    let undoOutcome = session.formatting.undo()
    host.performEdit {
      host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 1))
    }
    let afterUndo = session.selection?.selectedLinkURL

    let redoOutcome = session.formatting.redo()
    host.performEdit {
      host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 1))
    }
    let afterRedo = session.selection?.selectedLinkURL

    // Assert
    #expect(afterUpdate == "/new")
    #expect(undoOutcome == .applied)
    #expect(afterUndo == "/old")
    #expect(redoOutcome == .applied)
    #expect(afterRedo == "/new")
  }

  @Test func session_CodeBlockSetLanguage_AppliesUndoesRedoesAndRejectsReadOnlyOrComposing()
    throws
  {
    // Arrange
    let source = """
      ```swift
      let x = 1
      ```
      """
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubEditorHost(markdown: source)
    session.attachHost(host)
    let info = try #require(session.codeBlocks.at(paragraph: 1))

    // Act
    let applied = session.codeBlocks.setLanguage("python", for: info.id)
    let languageAfterApply = session.codeBlocks.at(paragraph: 1)?.language
    let markdownAfterApply = host.underlyingModel.document.exportMarkdown()
    let undoOutcome = session.formatting.undo()
    let languageAfterUndo = session.codeBlocks.at(paragraph: 1)?.language
    let redoOutcome = session.formatting.redo()
    let languageAfterRedo = session.codeBlocks.at(paragraph: 1)?.language

    host.isReadOnly = true
    let performCountBeforeReadOnly = host.performEditCount
    let revisionBeforeReadOnly = host.underlyingModel.revision
    let readOnlyOutcome = session.codeBlocks.setLanguage("rust", for: info.id)
    let performCountAfterReadOnly = host.performEditCount
    let revisionAfterReadOnly = host.underlyingModel.revision

    host.isReadOnly = false
    host.underlyingModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    host.underlyingModel.setMarked("あ", selected: 1..<1)
    let performCountBeforeComposing = host.performEditCount
    let revisionBeforeComposing = host.underlyingModel.revision
    let composingOutcome = session.codeBlocks.setLanguage("go", for: info.id)
    let performCountAfterComposing = host.performEditCount
    let revisionAfterComposing = host.underlyingModel.revision
    let isStillComposing = host.underlyingModel.marked != nil

    // Assert
    #expect(applied == .applied)
    #expect(languageAfterApply == "python")
    #expect(markdownAfterApply == "```python\nlet x = 1\n```")
    #expect(undoOutcome == .applied)
    #expect(languageAfterUndo == "swift")
    #expect(redoOutcome == .applied)
    #expect(languageAfterRedo == "python")
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(performCountAfterReadOnly == performCountBeforeReadOnly)
    #expect(revisionAfterReadOnly == revisionBeforeReadOnly)
    #expect(composingOutcome == .rejected(.composing))
    #expect(performCountAfterComposing == performCountBeforeComposing)
    #expect(revisionAfterComposing == revisionBeforeComposing)
    #expect(isStillComposing)
    #expect(session.codeBlocks.at(paragraph: 1)?.language == "python")
  }

  @Test func session_RichPasteAndDropHooks_ConnectOnlyWhenHandlerIsSetAndClearOnDetach() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubEditorHost(markdown: "hello")
    session.attachHost(host)
    let pngData = Data([0x89, 0x50, 0x4E, 0x47])
    var capturedPaste: EditorPastePayload?
    var capturedDrop: EditorDropPayload?

    // Act
    let hasRichHookInitially = host.onBeforeRichPaste != nil
    let hasDropHookInitially = host.onDropItems != nil
    let hasPasteHookInitially = host.onBeforePaste != nil

    session.onInterceptPastePayload = { payload in
      capturedPaste = payload
      return true
    }
    session.onDrop = { payload in
      capturedDrop = payload
      return true
    }
    let hasRichHookWhenSet = host.onBeforeRichPaste != nil
    let hasDropHookWhenSet = host.onDropItems != nil
    let pasteHandled =
      host.onBeforeRichPaste?(
        EditorRawPasteContent(
          images: [EditorPastedImage(data: pngData, contentType: "public.png")]),
        TextPosition(paragraph: 0, offset: 5)
      ) ?? false
    let dropHandled =
      host.onDropItems?(
        [.text("dropped")],
        TextPosition(paragraph: 0, offset: 2)
      ) ?? false

    session.onInterceptPastePayload = nil
    session.onDrop = nil
    let hasRichHookAfterNil = host.onBeforeRichPaste != nil
    let hasDropHookAfterNil = host.onDropItems != nil

    session.onInterceptPastePayload = { _ in true }
    session.detachHost(host)
    let hasRichHookAfterDetach = host.onBeforeRichPaste != nil

    // Assert
    #expect(!hasRichHookInitially)
    #expect(!hasDropHookInitially)
    #expect(!hasPasteHookInitially)
    #expect(hasRichHookWhenSet)
    #expect(hasDropHookWhenSet)
    #expect(pasteHandled)
    #expect(dropHandled)
    #expect(capturedPaste?.images.first?.data == pngData)
    #expect(capturedDrop?.items == [.text("dropped")])
    #expect(capturedDrop?.anchor.offset == 2)
    #expect(!hasRichHookAfterNil)
    #expect(!hasDropHookAfterNil)
    #expect(!hasRichHookAfterDetach)
  }
}
