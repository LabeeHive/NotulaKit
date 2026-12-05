import AppKit
import NotulaKit
import NotulaKitAppKit
import NotulaMarkdownKit
import SwiftUI

struct NativeNoteEditor: NSViewRepresentable {
  final class Coordinator {
    var documentID: String
    var observer: NSObjectProtocol?

    init(documentID: String) { self.documentID = documentID }
  }

  private static var defaultAttachmentAdapters: [any AttachmentSyntaxAdapterProtocol] {
    [
      VideoEmbedAttachmentAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
      GFMAttachmentSyntaxAdapter(),
    ]
  }

  let markdown: String
  let fileID: NoteFile.ID
  let revision: Int
  let controller: NoteEditorController
  let onMarkdownChange: (String) -> Void
  private var hasCustomAttachmentProvider = false
  private var attachmentProvider: (any AttachmentProviderProtocol)?
  private var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] =
    NativeNoteEditor.defaultAttachmentAdapters
  private var codeHighlighter: (any CodeHighlighterProtocol)?
  private var mathRenderer: (any MathRendererProtocol)?
  private var theme: NoteTheme?
  private var attachmentActivateHandler: ((AttachmentReference) -> Void)?
  private var linkActivateHandler: ((LinkActivation) -> Bool)?
  private var footnoteActivateHandler: ((FootnoteActivation) -> Bool)?
  private var mathActivateHandler: ((EditorMathTarget) -> Bool)?

  private var documentID: String { "\(fileID)#\(revision)" }

  init(
    markdown: String,
    fileID: NoteFile.ID,
    revision: Int,
    controller: NoteEditorController,
    onMarkdownChange: @escaping (String) -> Void
  ) {
    self.markdown = markdown
    self.fileID = fileID
    self.revision = revision
    self.controller = controller
    self.onMarkdownChange = onMarkdownChange
  }

  func attachmentProvider(_ provider: (any AttachmentProviderProtocol)?) -> Self {
    var copy = self
    copy.hasCustomAttachmentProvider = true
    copy.attachmentProvider = provider
    return copy
  }

  func attachmentAdapters(_ adapters: [any AttachmentSyntaxAdapterProtocol]) -> Self {
    var copy = self
    copy.attachmentAdapters = adapters
    return copy
  }

  func codeHighlighter(_ highlighter: (any CodeHighlighterProtocol)?) -> Self {
    var copy = self
    copy.codeHighlighter = highlighter
    return copy
  }

  func mathRenderer(_ renderer: (any MathRendererProtocol)?) -> Self {
    var copy = self
    copy.mathRenderer = renderer
    return copy
  }

  func noteTheme(_ theme: NoteTheme?) -> Self {
    var copy = self
    copy.theme = theme
    return copy
  }

  func onAttachmentActivate(_ handler: @escaping (AttachmentReference) -> Void) -> Self {
    var copy = self
    copy.attachmentActivateHandler = handler
    return copy
  }

  func onLinkActivate(_ handler: @escaping (LinkActivation) -> Bool) -> Self {
    var copy = self
    copy.linkActivateHandler = handler
    return copy
  }

  func onFootnoteActivate(_ handler: @escaping (FootnoteActivation) -> Bool) -> Self {
    var copy = self
    copy.footnoteActivateHandler = handler
    return copy
  }

  func onMathActivate(_ handler: @escaping (EditorMathTarget) -> Bool) -> Self {
    var copy = self
    copy.mathActivateHandler = handler
    return copy
  }

  func makeCoordinator() -> Coordinator { Coordinator(documentID: documentID) }

  func makeNSView(context: Context) -> NSScrollView {
    let clock = ContinuousClock()
    let start = clock.now
    let textView = NoteTextView(markdown: markdown, attachmentAdapters: attachmentAdapters)
    textView.attachmentProvider =
      hasCustomAttachmentProvider ? attachmentProvider : PlaygroundAttachmentProvider()
    let scrollView = NSScrollView()
    scrollView.hasVerticalScroller = true
    scrollView.drawsBackground = false
    scrollView.documentView = textView
    scrollView.contentView.postsFrameChangedNotifications = true
    context.coordinator.observer = NotificationCenter.default.addObserver(
      forName: NSView.frameDidChangeNotification, object: scrollView.contentView, queue: .main
    ) { [weak scrollView] _ in
      MainActor.assumeIsolated {
        guard let scrollView, let textView = scrollView.documentView as? NoteTextView else {
          return
        }
        textView.widthDidChange(scrollView.contentView.bounds.width)
      }
    }
    wire(textView)
    controller.openMilliseconds = (clock.now - start).milliseconds
    controller.refresh()
    Task { @MainActor [weak textView] in
      do {
        try await Task.sleep(for: .milliseconds(500))
      } catch {
        return
      }
      guard let textView, let window = textView.window else { return }
      window.makeFirstResponder(textView)
    }
    return scrollView
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    guard let textView = scrollView.documentView as? NoteTextView else { return }
    if context.coordinator.documentID != documentID {
      textView.flushExport()
      wire(textView)
      context.coordinator.documentID = documentID
      let clock = ContinuousClock()
      let start = clock.now
      textView.load(markdown: markdown)
      textView.widthDidChange(scrollView.contentView.bounds.width)
      textView.displayIfNeeded()
      controller.openMilliseconds = (clock.now - start).milliseconds
      controller.resetMetrics()
      controller.refresh()
    } else {
      wire(textView)
      textView.applyExternal(markdown: markdown)
    }
  }

  static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
    let textView = scrollView.documentView as? NoteTextView
    textView?.flushExport()
    textView?.onChange = nil
    textView?.onAttachmentActivate = nil
    textView?.onLinkActivate = nil
    textView?.onFootnoteActivate = nil
    textView?.onMathActivate = nil
    if let observer = coordinator.observer { NotificationCenter.default.removeObserver(observer) }
  }

  private func wire(_ textView: NoteTextView) {
    textView.attachmentAdapters = attachmentAdapters
    if hasCustomAttachmentProvider {
      textView.attachmentProvider = attachmentProvider
    }
    textView.codeHighlighter = codeHighlighter
    textView.mathRenderer = mathRenderer
    textView.customTheme = theme
    textView.onAttachmentActivate = attachmentActivateHandler
    textView.onLinkActivate = linkActivateHandler
    textView.onFootnoteActivate = footnoteActivateHandler
    textView.onMathActivate = mathActivateHandler
    controller.view = textView
    let onMarkdownChange = onMarkdownChange
    let controller = controller
    textView.onChange = { markdown in
      onMarkdownChange(markdown)
      controller.exported(markdown)
    }
    textView.onMetrics = { controller.record($0) }
    textView.onSelectionChange = { controller.refresh() }
    textView.onRequestLink = { controller.requestLink() }
  }
}
