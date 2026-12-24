import CoreGraphics
import Foundation
import NotulaKit

#if os(macOS)
  import NotulaKitAppKit

  @MainActor
  final class PlatformEditorHost: EditorHostProtocol {
    weak var view: NoteTextView?

    var isAlive: Bool { view != nil }
    var model: EditorModel? { view?.model }
    var layout: NoteLayout? { view?.layout }
    var headingOutline: EditorHeadingOutline? { view?.headingOutline }
    var attachmentResizer: EditorAttachmentResizer? { view?.attachmentResizer }
    var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] { view?.attachmentAdapters ?? [] }
    var isReadOnly: Bool { view?.isReadOnly ?? true }
    var isFocused: Bool { view?.isEditorFocused ?? false }
    var isUpstream: Bool { view?.isUpstream ?? false }
    var hasPendingExport: Bool { view?.hasPendingExport ?? false }
    var visibleRect: CGRect { view?.viewportVisibleRect ?? .zero }
    var highlightedBlockRange: ClosedRange<Int>? { view?.highlightedBlockRange }
    var tableCellSelection: EditorTableCellSelection? {
      get { view?.tableCellSelection }
      set { view?.tableCellSelection = newValue }
    }
    var onStateChange: (() -> Void)? {
      get { view?.onBridgeStateChange }
      set { view?.onBridgeStateChange = newValue }
    }
    var onMetrics: ((EditMetrics) -> Void)? {
      get { view?.onBridgeMetrics }
      set { view?.onBridgeMetrics = newValue }
    }
    var onBeforePaste: ((String?, TextPosition) -> Bool)? {
      get { view?.onBeforePaste }
      set { view?.onBeforePaste = newValue }
    }
    var onBeforeRichPaste: ((EditorRawPasteContent, TextPosition) -> Bool)? {
      get { view?.onBeforeRichPaste }
      set { view?.onBeforeRichPaste = newValue }
    }
    var onDropItems: (([EditorDropItem], TextPosition) -> Bool)? {
      get { view?.onDropItems }
      set { view?.onDropItems = newValue }
    }
    var onInterceptKey: ((EditorInterceptedKey) -> Bool)? {
      get { view?.onInterceptKey }
      set { view?.onInterceptKey = newValue }
    }

    init(view: NoteTextView) {
      self.view = view
    }

    func performEdit(_ action: () -> Void) {
      view?.edit(action)
    }

    func flushExport() {
      view?.flushExport()
    }

    func refreshAfterAttachmentPreview() {
      view?.refreshAfterAttachmentPreview()
    }

    func notifySelectionChange() {
      view?.selectionChanged()
    }

    func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {
      view?.scrollToViewportY(y, movesCaret: movesCaret)
    }

    func focus() {
      view?.focusEditor()
    }

    func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {
      view?.updateSearchHighlights(matches, activeIndex: activeIndex)
    }

    func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
      view?.updateHighlightedBlockRange(range)
    }

    func viewRect(forDocumentRect rect: CGRect) -> CGRect {
      view?.viewRect(forDocumentRect: rect) ?? .zero
    }

    func discardMarkedTextIfNeeded() {
      view?.discardMarkedTextIfNeeded()
    }

    func finishMarkedTextIfNeeded() {
      view?.finishMarkedTextIfNeeded()
    }
  }
#elseif os(iOS)
  import NotulaKitUIKit

  @MainActor
  final class PlatformEditorHost: EditorHostProtocol {
    weak var view: NoteEditorView?

    var isAlive: Bool { view != nil }
    var model: EditorModel? { view?.model }
    var layout: NoteLayout? { view?.layout }
    var headingOutline: EditorHeadingOutline? { view?.headingOutline }
    var attachmentResizer: EditorAttachmentResizer? { view?.attachmentResizer }
    var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] { view?.attachmentAdapters ?? [] }
    var isReadOnly: Bool { view?.isReadOnly ?? true }
    var isFocused: Bool { view?.isEditorFocused ?? false }
    var isUpstream: Bool { false }
    var hasPendingExport: Bool { view?.hasPendingExport ?? false }
    var visibleRect: CGRect { view?.viewportVisibleRect ?? .zero }
    var highlightedBlockRange: ClosedRange<Int>? { view?.highlightedBlockRange }
    var tableCellSelection: EditorTableCellSelection? {
      get { view?.tableCellSelection }
      set { view?.tableCellSelection = newValue }
    }
    var onStateChange: (() -> Void)? {
      get { view?.onBridgeStateChange }
      set { view?.onBridgeStateChange = newValue }
    }
    var onMetrics: ((EditMetrics) -> Void)? {
      get { view?.onBridgeMetrics }
      set { view?.onBridgeMetrics = newValue }
    }
    var onBeforePaste: ((String?, TextPosition) -> Bool)? {
      get { view?.onBeforePaste }
      set { view?.onBeforePaste = newValue }
    }
    var onBeforeRichPaste: ((EditorRawPasteContent, TextPosition) -> Bool)? {
      get { view?.onBeforeRichPaste }
      set { view?.onBeforeRichPaste = newValue }
    }
    var onDropItems: (([EditorDropItem], TextPosition) -> Bool)? {
      get { view?.onDropItems }
      set { view?.onDropItems = newValue }
    }
    var onInterceptKey: ((EditorInterceptedKey) -> Bool)? {
      get { view?.onInterceptKey }
      set { view?.onInterceptKey = newValue }
    }

    init(view: NoteEditorView) {
      self.view = view
    }

    func performEdit(_ action: () -> Void) {
      view?.edit(action)
    }

    func flushExport() {
      view?.flushExport()
    }

    func refreshAfterAttachmentPreview() {
      view?.refreshAfterAttachmentPreview()
    }

    func notifySelectionChange() {
      view?.notifySelectionChange()
    }

    func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {
      view?.scrollToViewportY(y, movesCaret: movesCaret)
    }

    func focus() {
      view?.focusEditor()
    }

    func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {
      view?.updateSearchHighlights(matches, activeIndex: activeIndex)
    }

    func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
      view?.updateHighlightedBlockRange(range)
    }

    func viewRect(forDocumentRect rect: CGRect) -> CGRect {
      view?.viewRect(forDocumentRect: rect) ?? .zero
    }

    func discardMarkedTextIfNeeded() {
      view?.discardMarkedTextIfNeeded()
    }

    func finishMarkedTextIfNeeded() {
      view?.finishMarkedTextIfNeeded()
    }
  }
#endif
