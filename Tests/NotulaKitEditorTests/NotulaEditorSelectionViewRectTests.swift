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
private final class StubSelectionViewRectHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var scrollOffset = CGPoint.zero
  var viewportSize = CGSize(width: 320, height: 240)
  var zoomScale: CGFloat = 1
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
  var highlightedBlockRange: ClosedRange<Int>?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect {
    CGRect(origin: scrollOffset, size: viewportSize)
  }

  init(markdown: String) {
    let document = NoteDocument(source: markdown, codec: GFMMarkdownCodec())
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
    )
    underlyingLayout = NoteLayout(width: viewportSize.width, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: viewportSize.width, height: 2000))
  }

  func performEdit(_ action: () -> Void) {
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
    scrollOffset.y = max(0, y)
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
    CGRect(
      x: (rect.minX - scrollOffset.x) * zoomScale,
      y: (rect.minY - scrollOffset.y) * zoomScale,
      width: rect.width * zoomScale,
      height: rect.height * zoomScale
    )
  }

  func simulateScroll(to offset: CGPoint) {
    scrollOffset = offset
    onStateChange?()
  }

  func simulateResize(to size: CGSize) {
    viewportSize = size
    underlyingLayout.setWidth(size.width)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: size.width, height: 2000))
    onStateChange?()
  }

  func simulateZoom(_ scale: CGFloat) {
    zoomScale = scale
    onStateChange?()
  }
}

@MainActor
struct NotulaEditorSelectionViewRectTests {
  private static let documentID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x55))

  @Test func session_MixedSelection_ExposesPartialStylesActiveStylesAndViewRects() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubSelectionViewRectHost(markdown: "*__bold__ plain*")
    session.attachHost(host)

    // Act
    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: host.underlyingModel.document.paragraphs[0].length)
    )
    host.notifySelectionChange()
    let snapshot = session.selection

    // Assert
    #expect(snapshot?.activeStyles == [.italic])
    #expect(snapshot?.partialStyles == [.bold])
    #expect(snapshot?.selectionRect != nil)
    #expect(snapshot?.selectionViewRect == snapshot?.selectionRect)
    #expect(snapshot?.caretViewRect == snapshot?.caretRect)
  }

  @Test func session_ViewRectForDocumentRect_ConvertsSelectionCodeBlockAndMathRects() throws {
    // Arrange
    let markdown = """
      数式 $x^2 + y^2$ のテスト

      ```swift
      let value = 42
      ```
      """
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubSelectionViewRectHost(markdown: markdown)
    session.attachHost(host)
    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 5)
    )
    host.notifySelectionChange()
    host.simulateScroll(to: CGPoint(x: 10, y: 40))
    host.simulateZoom(1.5)

    // Act
    let selectionDocRect = session.selection?.selectionRect
    let selectionViewViaSession = selectionDocRect.flatMap {
      session.viewRect(forDocumentRect: $0)
    }
    let selectionViewViaViewport = selectionDocRect.flatMap {
      session.viewport.viewRect(forDocumentRect: $0)
    }
    let codeBlock = session.codeBlocks.visible().first
    let codeBlockViewRect = codeBlock.flatMap { session.viewRect(forDocumentRect: $0.rect) }
    let mathTarget = session.math.target(at: TextPosition(paragraph: 0, offset: 4))
    let mathViewRect = mathTarget.flatMap { session.viewRect(forDocumentRect: $0.rect) }

    // Assert
    #expect(selectionDocRect != nil)
    #expect(selectionViewViaSession == session.selection?.selectionViewRect)
    #expect(selectionViewViaViewport == session.selection?.selectionViewRect)
    let requiredCodeBlock = try #require(codeBlock)
    let requiredCodeBlockViewRect = try #require(codeBlockViewRect)
    #expect(
      abs(requiredCodeBlockViewRect.minY - (requiredCodeBlock.rect.minY - 40) * 1.5) < 0.01
    )
    #expect(abs(requiredCodeBlockViewRect.height - requiredCodeBlock.rect.height * 1.5) < 0.01)
    let requiredMathTarget = try #require(mathTarget)
    let requiredMathViewRect = try #require(mathViewRect)
    #expect(abs(requiredMathViewRect.minX - (requiredMathTarget.rect.minX - 10) * 1.5) < 0.01)
    #expect(abs(requiredMathViewRect.minY - (requiredMathTarget.rect.minY - 40) * 1.5) < 0.01)
  }

  @Test func session_ScrollAndResize_UpdatesSelectionViewRectAccurately() throws {
    // Arrange
    let longLine = String(repeating: "あいうえおかきくけこ", count: 8)
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubSelectionViewRectHost(markdown: "\(longLine)\n**選択対象**テキスト")
    session.attachHost(host)
    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 1, offset: 0),
      head: TextPosition(paragraph: 1, offset: 6)
    )
    host.notifySelectionChange()
    let initialViewRect = session.selection?.selectionViewRect

    // Act
    host.simulateScroll(to: CGPoint(x: 0, y: 50))
    let scrolledViewRect = session.selection?.selectionViewRect
    let scrolledCaretViewRect = session.selection?.caretViewRect

    host.simulateResize(to: CGSize(width: 180, height: 240))
    let resizedDocRect = session.selection?.selectionRect
    let resizedViewRect = session.selection?.selectionViewRect

    // Assert
    let requiredInitialViewRect = try #require(initialViewRect)
    let requiredScrolledViewRect = try #require(scrolledViewRect)
    let requiredScrolledCaretViewRect = try #require(scrolledCaretViewRect)
    let initialDocRect = try #require(
      host.layout?.selectionRects(
        from: TextPosition(paragraph: 1, offset: 0),
        to: TextPosition(paragraph: 1, offset: 6),
        model: host.underlyingModel
      ).reduce(CGRect.null) { $0.union($1) }
    )
    #expect(abs(requiredScrolledViewRect.minY - (requiredInitialViewRect.minY - 50)) < 0.01)
    #expect(requiredScrolledCaretViewRect.minY < (session.selection?.caretRect.minY ?? 0))
    let requiredResizedDocRect = try #require(resizedDocRect)
    let requiredResizedViewRect = try #require(resizedViewRect)
    #expect(abs(requiredResizedViewRect.minY - (requiredResizedDocRect.minY - 50)) < 0.01)
    #expect(requiredResizedDocRect.minY > requiredInitialViewRect.minY)
    #expect(abs(initialDocRect.minY - requiredResizedDocRect.minY) < 0.01)
  }

  @Test func session_IMEComposingAndClearingSelection_ResetsViewRectAndPartialStyles() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubSelectionViewRectHost(markdown: "**bold** plain")
    session.attachHost(host)
    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 10)
    )
    host.notifySelectionChange()
    let beforeComposition = session.selection

    // Act
    host.performEdit {
      host.underlyingModel.setMarked("へんかん", selected: 0..<4)
    }
    let duringComposition = session.selection

    host.performEdit {
      host.underlyingModel.cancelComposition()
    }
    let afterCancelComposition = session.selection

    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    host.notifySelectionChange()
    let afterClearSelection = session.selection

    host.isAlive = false
    let detachedViewRect = session.viewRect(
      forDocumentRect: CGRect(x: 0, y: 0, width: 10, height: 10)
    )

    // Assert
    #expect(beforeComposition?.partialStyles == [.bold])
    #expect(beforeComposition?.selectionViewRect != nil)
    #expect(duringComposition?.isComposing == true)
    #expect(duringComposition?.partialStyles.isEmpty == true)
    #expect(duringComposition?.selectionRect == nil)
    #expect(duringComposition?.selectionViewRect == nil)
    #expect(afterCancelComposition?.partialStyles == [.bold])
    #expect(afterCancelComposition?.selectionViewRect != nil)
    #expect(afterClearSelection?.partialStyles.isEmpty == true)
    #expect(afterClearSelection?.selectionRect == nil)
    #expect(afterClearSelection?.selectionViewRect == nil)
    #expect(detachedViewRect == nil)
  }

  #if os(macOS)
    @Test func appKitHost_ScrollMagnificationAndResize_UpdatesSessionViewRects() throws {
      // Arrange
      let lines = (0..<24).map { "行\($0): **太字**と通常テキストのサンプル文章" }.joined(separator: "\n")
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 360, height: 180))
      scrollView.allowsMagnification = true
      scrollView.maxMagnification = 4
      scrollView.minMagnification = 0.5
      let textView = NoteTextView(markdown: lines)
      scrollView.documentView = textView
      textView.widthDidChange(scrollView.contentView.bounds.width)

      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)

      textView.model.select(
        anchor: TextPosition(paragraph: 6, offset: 0),
        head: TextPosition(paragraph: 6, offset: 8)
      )
      textView.selectionChanged()
      let initialDocRect = session.selection?.selectionRect
      let initialViewRect = session.selection?.selectionViewRect

      // Act
      scrollView.contentView.scroll(to: NSPoint(x: 0, y: 80))
      scrollView.reflectScrolledClipView(scrollView.contentView)
      let scrolledViewRect = session.selection?.selectionViewRect

      scrollView.magnification = 1.5
      scrollView.layoutSubtreeIfNeeded()
      session.refresh()
      let magnifiedViewRect = session.selection?.selectionViewRect

      scrollView.magnification = 1.0
      scrollView.frame = NSRect(x: 0, y: 0, width: 220, height: 180)
      scrollView.layoutSubtreeIfNeeded()
      textView.widthDidChange(scrollView.contentView.bounds.width)
      let resizedDocRect = session.selection?.selectionRect
      let resizedViewRect = session.selection?.selectionViewRect

      // Assert
      #expect(session.selection?.partialStyles == [.bold])
      let requiredInitialDocRect = try #require(initialDocRect)
      let requiredInitialViewRect = try #require(initialViewRect)
      let requiredScrolledViewRect = try #require(scrolledViewRect)
      let requiredMagnifiedViewRect = try #require(magnifiedViewRect)
      let requiredResizedDocRect = try #require(resizedDocRect)
      let requiredResizedViewRect = try #require(resizedViewRect)
      #expect(requiredScrolledViewRect.minY < requiredInitialViewRect.minY)
      #expect(abs(requiredMagnifiedViewRect.width - requiredInitialDocRect.width * 1.5) < 1.0)
      #expect(requiredResizedViewRect == session.viewRect(forDocumentRect: requiredResizedDocRect))
    }
  #endif
}
