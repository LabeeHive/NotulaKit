import Foundation
import NotulaKit
import SwiftUI

#if os(macOS)
  import NotulaKitAppKit
#elseif os(iOS)
  import NotulaKitUIKit
#endif

public struct NotulaMarkdownEditor: View {
  private struct SessionIdentity: Hashable {
    let objectID: ObjectIdentifier
    let documentID: UUID
  }

  @Binding private var markdown: String
  private let accessibilityLabel: String
  private var session: NotulaEditorSession?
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

  private var sessionIdentity: SessionIdentity? {
    session.map { SessionIdentity(objectID: ObjectIdentifier($0), documentID: $0.documentID) }
  }

  #if os(macOS)
    private var platformEditor: NoteTextViewRepresentable {
      var editor = NoteTextViewRepresentable(
        markdown: $markdown, accessibilityLabel: accessibilityLabel
      )
      .documentID(session?.documentID)
      .isReadOnly(isReadOnly)
      .onViewAttach(session.map { target in { target.attachView($0) } })
      .onViewDetach(session.map { target in { target.detachView($0) } })
      .attachmentProvider(attachmentProvider)
      .attachmentRevision(attachmentRevision)
      .attachmentAdapters(attachmentAdapters)
      .codeHighlighter(codeHighlighter)
      .mathRenderer(mathRenderer)
      .noteTheme(theme)
      .editorLocalization(localization)
      .inputTraits(inputTraits)
      .exportStrategy(exportStrategy)
      .tableOverflowMode(tableOverflowMode)
      .tabularPasteMode(tabularPasteMode)
      .allowsTableColumnResize(allowsTableColumnResize)
      .headingFoldControlVisibility(headingFoldControlVisibility)
      .codeFenceDisplayMode(codeFenceDisplayMode)
      .placeholder(placeholderText)
      .onMetrics(metricsHandler)
      .onDrop(dropHandler)
      .onInterceptPastePayload(interceptPastePayloadHandler)
      .onInterceptPaste(interceptPasteHandler)
      if let attachmentActivateHandler {
        editor = editor.onAttachmentActivate(attachmentActivateHandler)
      }
      if let linkActivateHandler {
        editor = editor.onLinkActivate(linkActivateHandler)
      }
      if let footnoteActivateHandler {
        editor = editor.onFootnoteActivate(footnoteActivateHandler)
      }
      if let mathActivateHandler {
        editor = editor.onMathActivate(mathActivateHandler)
      }
      if let onRequestLinkHandler {
        editor = editor.onRequestLink(onRequestLinkHandler)
      }
      return editor
    }
  #elseif os(iOS)
    private var platformEditor: NoteEditorViewRepresentable {
      var editor = NoteEditorViewRepresentable(
        markdown: $markdown, accessibilityLabel: accessibilityLabel
      )
      .documentID(session?.documentID)
      .isReadOnly(isReadOnly)
      .onViewAttach(session.map { target in { target.attachView($0) } })
      .onViewDetach(session.map { target in { target.detachView($0) } })
      .attachmentProvider(attachmentProvider)
      .attachmentRevision(attachmentRevision)
      .attachmentAdapters(attachmentAdapters)
      .codeHighlighter(codeHighlighter)
      .mathRenderer(mathRenderer)
      .noteTheme(theme)
      .editorLocalization(localization)
      .inputTraits(inputTraits)
      .exportStrategy(exportStrategy)
      .tableOverflowMode(tableOverflowMode)
      .tabularPasteMode(tabularPasteMode)
      .allowsTableColumnResize(allowsTableColumnResize)
      .headingFoldControlVisibility(headingFoldControlVisibility)
      .codeFenceDisplayMode(codeFenceDisplayMode)
      .placeholder(placeholderText)
      .onMetrics(metricsHandler)
      .onDrop(dropHandler)
      .onInterceptPastePayload(interceptPastePayloadHandler)
      .onInterceptPaste(interceptPasteHandler)
      if let attachmentActivateHandler {
        editor = editor.onAttachmentActivate(attachmentActivateHandler)
      }
      if let linkActivateHandler {
        editor = editor.onLinkActivate(linkActivateHandler)
      }
      if let footnoteActivateHandler {
        editor = editor.onFootnoteActivate(footnoteActivateHandler)
      }
      if let mathActivateHandler {
        editor = editor.onMathActivate(mathActivateHandler)
      }
      if let onRequestLinkHandler {
        editor = editor.onRequestLink(onRequestLinkHandler)
      }
      return editor
    }
  #endif

  public init(markdown: Binding<String>, accessibilityLabel: String) {
    _markdown = markdown
    self.accessibilityLabel = accessibilityLabel
  }

  public var body: some View {
    platformEditor
      .id(sessionIdentity)
  }

  public func editorSession(_ session: NotulaEditorSession?) -> Self {
    var copy = self
    copy.session = session
    return copy
  }

  public func isReadOnly(_ value: Bool) -> Self {
    var copy = self
    copy.isReadOnly = value
    return copy
  }

  public func attachmentProvider(_ provider: (any AttachmentProviderProtocol)?) -> Self {
    var copy = self
    copy.attachmentProvider = provider
    return copy
  }

  public func attachmentRevision(_ revision: Int) -> Self {
    var copy = self
    copy.attachmentRevision = revision
    return copy
  }

  public func attachmentAdapters(_ adapters: [any AttachmentSyntaxAdapterProtocol]) -> Self {
    var copy = self
    copy.attachmentAdapters = adapters
    return copy
  }

  public func codeHighlighter(_ highlighter: (any CodeHighlighterProtocol)?) -> Self {
    var copy = self
    copy.codeHighlighter = highlighter
    return copy
  }

  public func mathRenderer(_ renderer: (any MathRendererProtocol)?) -> Self {
    var copy = self
    copy.mathRenderer = renderer
    return copy
  }

  public func noteTheme(_ theme: NoteTheme?) -> Self {
    var copy = self
    copy.theme = theme
    return copy
  }

  public func editorLocalization(_ localization: EditorLocalization?) -> Self {
    var copy = self
    copy.localization = localization ?? .default
    return copy
  }

  public func editorInputTraits(_ traits: EditorInputTraits) -> Self {
    var copy = self
    copy.inputTraits = traits
    return copy
  }

  public func exportStrategy(_ strategy: EditorExportStrategy) -> Self {
    var copy = self
    copy.exportStrategy = strategy
    return copy
  }

  public func tableOverflowMode(_ mode: TableOverflowMode) -> Self {
    var copy = self
    copy.tableOverflowMode = mode
    return copy
  }

  public func tabularPasteMode(_ mode: EditorTabularPasteMode) -> Self {
    var copy = self
    copy.tabularPasteMode = mode
    return copy
  }

  public func allowsTableColumnResize(_ isEnabled: Bool) -> Self {
    var copy = self
    copy.allowsTableColumnResize = isEnabled
    return copy
  }

  public func onDrop(_ handler: ((EditorDropPayload) -> Bool)?) -> Self {
    var copy = self
    copy.dropHandler = handler
    return copy
  }

  public func onInterceptPastePayload(_ handler: ((EditorPastePayload) -> Bool)?) -> Self {
    var copy = self
    copy.interceptPastePayloadHandler = handler
    return copy
  }

  public func onInterceptPaste(_ handler: ((String?, EditorInsertionAnchor) -> Bool)?) -> Self {
    var copy = self
    copy.interceptPasteHandler = handler
    return copy
  }

  public func headingFoldControlVisibility(_ visibility: HeadingFoldControlVisibility) -> Self {
    var copy = self
    copy.headingFoldControlVisibility = visibility
    return copy
  }

  public func codeFenceDisplayMode(_ mode: CodeFenceDisplayMode) -> Self {
    var copy = self
    copy.codeFenceDisplayMode = mode
    return copy
  }

  public func placeholder(_ text: String?) -> Self {
    var copy = self
    copy.placeholderText = text
    return copy
  }

  public func onMetrics(_ handler: ((EditMetrics) -> Void)?) -> Self {
    var copy = self
    copy.metricsHandler = handler
    return copy
  }

  public func onAttachmentActivate(_ handler: @escaping (AttachmentReference) -> Void) -> Self {
    var copy = self
    copy.attachmentActivateHandler = handler
    return copy
  }

  public func onLinkActivate(_ handler: @escaping (LinkActivation) -> Bool) -> Self {
    var copy = self
    copy.linkActivateHandler = handler
    return copy
  }

  public func onFootnoteActivate(_ handler: @escaping (FootnoteActivation) -> Bool) -> Self {
    var copy = self
    copy.footnoteActivateHandler = handler
    return copy
  }

  public func onMathActivate(_ handler: @escaping (EditorMathTarget) -> Bool) -> Self {
    var copy = self
    copy.mathActivateHandler = handler
    return copy
  }

  public func onRequestLink(_ action: (() -> Void)?) -> Self {
    var copy = self
    copy.onRequestLinkHandler = action
    return copy
  }
}

#Preview {
  NotulaMarkdownEditor(
    markdown: .constant("# NotulaKit\n\nPreview content."),
    accessibilityLabel: "Preview"
  )
}
