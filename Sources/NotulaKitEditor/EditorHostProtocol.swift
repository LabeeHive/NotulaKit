import CoreGraphics
import Foundation
import NotulaKit

@MainActor
protocol EditorHostProtocol: AnyObject {
  var isAlive: Bool { get }
  var model: EditorModel? { get }
  var layout: NoteLayout? { get }
  var headingOutline: EditorHeadingOutline? { get }
  var attachmentResizer: EditorAttachmentResizer? { get }
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] { get }
  var isReadOnly: Bool { get }
  var isFocused: Bool { get }
  var isUpstream: Bool { get }
  var hasPendingExport: Bool { get }
  var visibleRect: CGRect { get }
  var highlightedBlockRange: ClosedRange<Int>? { get }
  var tableCellSelection: EditorTableCellSelection? { get set }
  var onStateChange: (() -> Void)? { get set }
  var onMetrics: ((EditMetrics) -> Void)? { get set }
  var onBeforePaste: ((String?, TextPosition) -> Bool)? { get set }
  var onBeforeRichPaste: ((EditorRawPasteContent, TextPosition) -> Bool)? { get set }
  var onDropItems: (([EditorDropItem], TextPosition) -> Bool)? { get set }
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)? { get set }

  func performEdit(_ action: () -> Void)
  func flushExport()
  func refreshAfterAttachmentPreview()
  func notifySelectionChange()
  func scrollToViewportY(_ y: CGFloat, movesCaret: Bool)
  func focus()
  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?)
  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?)
  func viewRect(forDocumentRect rect: CGRect) -> CGRect
}

extension EditorHostProtocol {
  var headingOutline: EditorHeadingOutline? { nil }
  var tableCellSelection: EditorTableCellSelection? {
    get { nil }
    set {}
  }
  var onMetrics: ((EditMetrics) -> Void)? {
    get { nil }
    set {}
  }
  var onBeforeRichPaste: ((EditorRawPasteContent, TextPosition) -> Bool)? {
    get { nil }
    set {}
  }
  var onDropItems: (([EditorDropItem], TextPosition) -> Bool)? {
    get { nil }
    set {}
  }
}
