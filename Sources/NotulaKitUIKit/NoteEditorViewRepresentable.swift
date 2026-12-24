#if canImport(UIKit)
  import NotulaKit
  import NotulaMarkdownKit
  import SwiftUI
  import UIKit

  package struct NoteEditorViewRepresentable: UIViewRepresentable {
    package final class Coordinator {
      var onViewDetach: ((NoteEditorView) -> Void)?
    }

    @Binding private var markdown: String
    private let accessibilityLabel: String
    private var documentID: UUID?
    private var isReadOnly = false
    private var attachmentProvider: (any AttachmentProviderProtocol)?
    private var attachmentRevision = 0
    private var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
    private var codeHighlighter: (any CodeHighlighterProtocol)?
    private var mathRenderer: (any MathRendererProtocol)?
    private var theme: NoteTheme?
    private var localization: EditorLocalization = .default
    private var inputTraits: EditorInputTraits = .default
    private var exportStrategy: EditorExportStrategy = .immediate
    private var tableOverflowMode: TableOverflowMode = .wrap
    private var tabularPasteMode: EditorTabularPasteMode = .automatic
    private var allowsTableColumnResize = false
    private var headingFoldControlVisibility: HeadingFoldControlVisibility = .always
    private var codeFenceDisplayMode: CodeFenceDisplayMode = .alwaysVisible
    private var placeholderText: String?
    private var metricsHandler: ((EditMetrics) -> Void)?
    private var dropHandler: ((EditorDropPayload) -> Bool)?
    private var interceptPastePayloadHandler: ((EditorPastePayload) -> Bool)?
    private var interceptPasteHandler: ((String?, EditorInsertionAnchor) -> Bool)?
    private var attachmentActivateHandler: ((AttachmentReference) -> Void)?
    private var linkActivateHandler: ((LinkActivation) -> Bool)?
    private var footnoteActivateHandler: ((FootnoteActivation) -> Bool)?
    private var mathActivateHandler: ((EditorMathTarget) -> Bool)?
    private var onRequestLinkHandler: (() -> Void)?
    private var onViewAttach: ((NoteEditorView) -> Void)?
    private var onViewDetach: ((NoteEditorView) -> Void)?

    package init(markdown: Binding<String>, accessibilityLabel: String) {
      _markdown = markdown
      self.accessibilityLabel = accessibilityLabel
    }

    package func attachmentProvider(_ provider: (any AttachmentProviderProtocol)?) -> Self {
      var copy = self
      copy.attachmentProvider = provider
      return copy
    }

    package func attachmentRevision(_ revision: Int) -> Self {
      var copy = self
      copy.attachmentRevision = revision
      return copy
    }

    package func attachmentAdapters(_ adapters: [any AttachmentSyntaxAdapterProtocol]) -> Self {
      var copy = self
      copy.attachmentAdapters = adapters
      return copy
    }

    package func codeHighlighter(_ highlighter: (any CodeHighlighterProtocol)?) -> Self {
      var copy = self
      copy.codeHighlighter = highlighter
      return copy
    }

    package func mathRenderer(_ renderer: (any MathRendererProtocol)?) -> Self {
      var copy = self
      copy.mathRenderer = renderer
      return copy
    }

    package func noteTheme(_ theme: NoteTheme?) -> Self {
      var copy = self
      copy.theme = theme
      return copy
    }

    package func editorLocalization(_ localization: EditorLocalization) -> Self {
      var copy = self
      copy.localization = localization
      return copy
    }

    package func inputTraits(_ traits: EditorInputTraits) -> Self {
      var copy = self
      copy.inputTraits = traits
      return copy
    }

    package func exportStrategy(_ strategy: EditorExportStrategy) -> Self {
      var copy = self
      copy.exportStrategy = strategy
      return copy
    }

    package func tableOverflowMode(_ mode: TableOverflowMode) -> Self {
      var copy = self
      copy.tableOverflowMode = mode
      return copy
    }

    package func tabularPasteMode(_ mode: EditorTabularPasteMode) -> Self {
      var copy = self
      copy.tabularPasteMode = mode
      return copy
    }

    package func allowsTableColumnResize(_ isEnabled: Bool) -> Self {
      var copy = self
      copy.allowsTableColumnResize = isEnabled
      return copy
    }

    package func onDrop(_ handler: ((EditorDropPayload) -> Bool)?) -> Self {
      var copy = self
      copy.dropHandler = handler
      return copy
    }

    package func onInterceptPastePayload(_ handler: ((EditorPastePayload) -> Bool)?) -> Self {
      var copy = self
      copy.interceptPastePayloadHandler = handler
      return copy
    }

    package func onInterceptPaste(_ handler: ((String?, EditorInsertionAnchor) -> Bool)?) -> Self {
      var copy = self
      copy.interceptPasteHandler = handler
      return copy
    }

    package func headingFoldControlVisibility(_ visibility: HeadingFoldControlVisibility) -> Self {
      var copy = self
      copy.headingFoldControlVisibility = visibility
      return copy
    }

    package func codeFenceDisplayMode(_ mode: CodeFenceDisplayMode) -> Self {
      var copy = self
      copy.codeFenceDisplayMode = mode
      return copy
    }

    package func placeholder(_ text: String?) -> Self {
      var copy = self
      copy.placeholderText = text
      return copy
    }

    package func onMetrics(_ handler: ((EditMetrics) -> Void)?) -> Self {
      var copy = self
      copy.metricsHandler = handler
      return copy
    }

    package func onAttachmentActivate(_ handler: @escaping (AttachmentReference) -> Void) -> Self {
      var copy = self
      copy.attachmentActivateHandler = handler
      return copy
    }

    package func onLinkActivate(_ handler: @escaping (LinkActivation) -> Bool) -> Self {
      var copy = self
      copy.linkActivateHandler = handler
      return copy
    }

    package func onFootnoteActivate(_ handler: @escaping (FootnoteActivation) -> Bool) -> Self {
      var copy = self
      copy.footnoteActivateHandler = handler
      return copy
    }

    package func onMathActivate(_ handler: @escaping (EditorMathTarget) -> Bool) -> Self {
      var copy = self
      copy.mathActivateHandler = handler
      return copy
    }

    package func onRequestLink(_ action: (() -> Void)?) -> Self {
      var copy = self
      copy.onRequestLinkHandler = action
      return copy
    }

    package func documentID(_ id: UUID?) -> Self {
      var copy = self
      copy.documentID = id
      return copy
    }

    package func isReadOnly(_ value: Bool) -> Self {
      var copy = self
      copy.isReadOnly = value
      return copy
    }

    package func onViewAttach(_ handler: ((NoteEditorView) -> Void)?) -> Self {
      var copy = self
      copy.onViewAttach = handler
      return copy
    }

    package func onViewDetach(_ handler: ((NoteEditorView) -> Void)?) -> Self {
      var copy = self
      copy.onViewDetach = handler
      return copy
    }

    package func makeCoordinator() -> Coordinator {
      Coordinator()
    }

    package func makeUIView(context: Context) -> UIScrollView {
      let editor = NoteEditorView(markdown: markdown, attachmentAdapters: attachmentAdapters)
      editor.isAccessibilityElement = true
      editor.accessibilityValueBlock = { [weak editor] in editor?.model.plainText() }
      if let documentID {
        editor.bridgeDocumentID = documentID
      }
      configure(editor)
      context.coordinator.onViewDetach = onViewDetach
      onViewAttach?(editor)
      return editor
    }

    package func updateUIView(_ scrollView: UIScrollView, context: Context) {
      guard let editor = scrollView as? NoteEditorView else { return }
      let isDocumentChanged = documentID != nil && editor.bridgeDocumentID != documentID
      if let documentID, editor.bridgeDocumentID != documentID {
        editor.bridgeDocumentID = documentID
      }
      configure(editor)
      context.coordinator.onViewDetach = onViewDetach
      if isDocumentChanged {
        editor.load(markdown: markdown)
      } else {
        editor.applyExternal(markdown: markdown)
      }
    }

    package static func dismantleUIView(_ scrollView: UIScrollView, coordinator: Coordinator) {
      if let editor = scrollView as? NoteEditorView {
        coordinator.onViewDetach?(editor)
        editor.onBridgeStateChange = nil
        editor.onBridgeMetrics = nil
        editor.stopWritingToolsIfActive()
        editor.cancelTableInteractions()
        editor.onBeforePaste = nil
        editor.onBeforeRichPaste = nil
        editor.onDropItems = nil
        editor.onDirectBeforePaste = nil
        editor.onDirectBeforeRichPaste = nil
        editor.onDirectDrop = nil
        editor.dropIndicatorPosition = nil
        editor.onInterceptKey = nil
        editor.onMarkdownChange = nil
        editor.onMetrics = nil
        editor.onAttachmentActivate = nil
        editor.onLinkActivate = nil
        editor.onFootnoteActivate = nil
        editor.onMathActivate = nil
        editor.onRequestLink = nil
      }
      coordinator.onViewDetach = nil
    }

    private func configure(_ editor: NoteEditorView) {
      editor.accessibilityLabel = accessibilityLabel
      editor.isReadOnly = isReadOnly
      editor.attachmentAdapters = attachmentAdapters
      editor.attachmentProvider = attachmentProvider
      editor.attachmentRevision = attachmentRevision
      editor.codeHighlighter = codeHighlighter
      editor.mathRenderer = mathRenderer
      editor.customTheme = theme
      editor.localization = localization
      editor.inputTraits = inputTraits
      editor.exportStrategy = exportStrategy
      editor.tableOverflowMode = tableOverflowMode
      editor.tabularPasteMode = tabularPasteMode
      editor.allowsTableColumnResize = allowsTableColumnResize
      editor.headingFoldControlVisibility = headingFoldControlVisibility
      editor.codeFenceDisplayMode = codeFenceDisplayMode
      editor.placeholder = placeholderText
      editor.onMetrics = metricsHandler
      editor.onDirectDrop = dropHandler
      editor.onDirectBeforeRichPaste = interceptPastePayloadHandler
      editor.onDirectBeforePaste = interceptPasteHandler
      editor.onAttachmentActivate = attachmentActivateHandler
      editor.onLinkActivate = linkActivateHandler
      editor.onFootnoteActivate = footnoteActivateHandler
      editor.onMathActivate = mathActivateHandler
      editor.onRequestLink = onRequestLinkHandler
      editor.onMarkdownChange = { [binding = $markdown] in binding.wrappedValue = $0 }
    }
  }
#endif
