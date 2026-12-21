import AppKit
import NotulaKit
import NotulaMarkdownKit
import NotulaMathKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
  private enum ThemePreset: String, CaseIterable {
    case standard = "Standard"
    case editorial = "Editorial"
    case monospaced = "Mono"
  }

  private struct VideoAttachmentItem: Identifiable {
    let reference: AttachmentReference

    var id: AttachmentReference { reference }
  }

  private static let fontSizes: [CGFloat] = [12, 14, 16, 18]

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.openURL) private var openURL
  @State private var library: NoteLibrary
  @State private var controller = NoteEditorController()
  @State private var bodyFontSize: CGFloat = 14
  @State private var themePreset: ThemePreset = .standard
  @State private var mathRenderer = NotulaMathRenderer()
  @State private var activeAttachment: AttachmentReference?
  @State private var activeVideoAttachment: VideoAttachmentItem?
  @State private var lastActivatedLink: LinkActivation?
  @State private var lastActivatedFootnote: FootnoteActivation?
  @State private var lastActivatedMath: EditorMathTarget?
  @FocusState private var isFindFocused: Bool

  private var currentIndex: Int { library.currentIndex ?? 0 }

  private var current: NoteFile { library.files[currentIndex] }

  private var currentMarkdown: Binding<String> {
    let fileID = current.id
    let expectedRevision = current.revision
    return Binding(
      get: { library.files.first { $0.id == fileID }?.current ?? "" },
      set: { library.updateMarkdown($0, for: fileID, expectedRevision: expectedRevision) })
  }

  private var isUnchanged: Bool { current.current == current.original }

  private var editorTheme: NoteTheme {
    let isDark = colorScheme == .dark
    switch themePreset {
    case .standard:
      return .standard(dark: isDark, bodySize: bodyFontSize)
    case .editorial:
      return .editorial(dark: isDark, bodySize: bodyFontSize)
    case .monospaced:
      return .monospaced(dark: isDark, bodySize: bodyFontSize)
    }
  }

  init() {
    _library = State(initialValue: NoteLibrary())
  }

  init(library: NoteLibrary) {
    _library = State(initialValue: library)
  }

  var body: some View {
    NavigationSplitView {
      List(library.files, selection: $library.selection) { file in
        Text(file.title)
      }
      .navigationSplitViewColumnWidth(min: 180, ideal: 220)
    } detail: {
      VStack(spacing: 0) {
        formatBar
        Divider()
        HSplitView {
          let file = current
          let fileID = file.id
          let expectedRevision = file.revision
          NativeNoteEditor(
            markdown: file.current,
            fileID: fileID,
            revision: expectedRevision,
            controller: controller,
            onMarkdownChange: {
              library.updateMarkdown($0, for: fileID, expectedRevision: expectedRevision)
            }
          )
          .noteTheme(editorTheme)
          .mathRenderer(mathRenderer)
          .onAttachmentActivate { didActivateAttachment($0) }
          .onLinkActivate { didActivateLink($0) }
          .onFootnoteActivate { didActivateFootnote($0) }
          .onMathActivate { didActivateMath($0) }
          .frame(minWidth: 320)
          markdownPane
            .frame(minWidth: 260)
        }
        if let activeAttachment {
          Divider()
          attachmentBanner(for: activeAttachment)
        }
        if let lastActivatedLink {
          Divider()
          linkBanner(for: lastActivatedLink)
        }
        if let lastActivatedFootnote {
          Divider()
          footnoteBanner(for: lastActivatedFootnote)
        }
        if let lastActivatedMath {
          Divider()
          mathBanner(for: lastActivatedMath)
        }
        Divider()
        statusBar
      }
    }
    .focusedSceneValue(\.noteController, controller)
    .focusedSceneValue(\.noteLibrary, library)
    .onChange(of: controller.findFocusToken) { isFindFocused = true }
    .onChange(of: library.selection) {
      activeAttachment = nil
      activeVideoAttachment = nil
      lastActivatedLink = nil
      lastActivatedFootnote = nil
      lastActivatedMath = nil
    }
    .sheet(item: $activeVideoAttachment) { item in
      VideoEmbedSheet(
        reference: item.reference,
        dismiss: { activeVideoAttachment = nil }
      )
    }
    .sheet(isPresented: $controller.isLinkSheetPresented) {
      LinkSheet(
        url: $controller.linkURL,
        apply: { controller.applyLink($0) },
        cancel: {
          controller.isLinkSheetPresented = false
          controller.focus()
        })
    }
  }

  private var formatBar: some View {
    HStack(spacing: 6) {
      styleButton("B", .bold, help: "Bold (⌘B)").fontWeight(.bold)
      styleButton("I", .italic, help: "Italic (⌘I)").italic()
      styleButton("S", .strike, help: "Strikethrough (⇧⌘X)").strikethrough()
      styleButton("</>", .code, help: "Code (⌘E)")
      iconButton("link", help: "Link (⌘K)") { controller.requestLink() }
      Divider().frame(height: 16)
      Button(String(localized: "playground.toolbar.heading1", defaultValue: "H1")) {
        controller.setHeading(1)
      }
      .help(String(localized: "playground.toolbar.heading1Help", defaultValue: "Heading 1 (⌥⌘1)"))
      Button(String(localized: "playground.toolbar.heading2", defaultValue: "H2")) {
        controller.setHeading(2)
      }
      .help(String(localized: "playground.toolbar.heading2Help", defaultValue: "Heading 2 (⌥⌘2)"))
      Button(String(localized: "playground.toolbar.heading3", defaultValue: "H3")) {
        controller.setHeading(3)
      }
      .help(String(localized: "playground.toolbar.heading3Help", defaultValue: "Heading 3 (⌥⌘3)"))
      Divider().frame(height: 16)
      iconButton("list.bullet", help: "Bulleted list") {
        controller.toggleList(ordered: false, task: false)
      }
      iconButton("list.number", help: "Numbered list") {
        controller.toggleList(ordered: true, task: false)
      }
      iconButton("checklist", help: "Task list") {
        controller.toggleList(ordered: false, task: true)
      }
      iconButton("text.quote", help: "Quote") { controller.toggleQuote() }
      iconButton("tablecells", help: "Insert table (⌥⌘T)") { controller.insertTable() }
      Menu {
        ForEach(AlertKind.allCases, id: \.rawValue) { kind in
          Button(kind.title) { controller.setAlert(kind) }
        }
      } label: {
        Image(systemName: "exclamationmark.bubble")
          .accessibilityLabel(
            String(localized: "playground.toolbar.alert", defaultValue: "Alert")
          )
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .help(
        String(
          localized: "playground.toolbar.alertHelp",
          defaultValue: "Alert (GitHub's > [!NOTE] and friends)"
        )
      )
      iconButton("decrease.indent", help: "Decrease indent (⇧Tab)") { controller.indent(-1) }
      iconButton("increase.indent", help: "Increase indent (Tab)") { controller.indent(1) }
      Divider().frame(height: 16)
      iconButton("arrow.uturn.backward", help: "Undo (⌘Z)") { controller.undo() }
        .disabled(!controller.canUndo)
      iconButton("arrow.uturn.forward", help: "Redo (⇧⌘Z)") { controller.redo() }
        .disabled(!controller.canRedo)
      Divider().frame(height: 16)
      Menu {
        ForEach(ThemePreset.allCases, id: \.rawValue) { preset in
          Button(preset.rawValue) { themePreset = preset }
        }
      } label: {
        Text(themePreset.rawValue)
          .font(.caption)
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .help(
        String(localized: "playground.toolbar.editorThemeHelp", defaultValue: "Editor theme")
      )
      Menu {
        ForEach(Self.fontSizes, id: \.bitPattern) { size in
          Button(
            String(localized: "playground.toolbar.fontSizeOption", defaultValue: "\(Int(size)) pt")
          ) { bodyFontSize = size }
        }
      } label: {
        Text(
          String(
            localized: "playground.toolbar.fontSizeValue",
            defaultValue: "\(Int(bodyFontSize)) pt"
          )
        )
        .font(.caption.monospacedDigit())
      }
      .menuStyle(.borderlessButton)
      .fixedSize()
      .help(
        String(localized: "playground.toolbar.bodyFontSizeHelp", defaultValue: "Body font size")
      )
      Spacer()
      findField
    }
    .buttonStyle(.borderless)
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
  }

  private var findField: some View {
    HStack(spacing: 4) {
      TextField(
        String(localized: "playground.find.placeholder", defaultValue: "Find"),
        text: $controller.findQuery
      )
      .textFieldStyle(.roundedBorder)
      .frame(width: 160)
      .focused($isFindFocused)
      .onSubmit { controller.find() }
      iconButton("chevron.left", help: "Find previous (⇧⌘G)") { controller.find(backwards: true) }
      iconButton("chevron.right", help: "Find next (⌘G)") { controller.find() }
      Text(controller.findStatus)
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .frame(minWidth: 60, alignment: .leading)
    }
  }

  private var markdownPane: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Text(
          String(
            localized: "playground.markdown.title",
            defaultValue: "Markdown (the exported text, editable)"
          )
        )
        .lineLimit(1)
        .font(.caption)
        .foregroundStyle(.secondary)
        Spacer()
        Text(isUnchanged ? "Matches loaded text" : "Modified")
          .font(.caption)
          .foregroundStyle(isUnchanged ? .green : .orange)
        Button(String(localized: "playground.markdown.revert", defaultValue: "Revert")) {
          library.revert()
        }
        .controlSize(.small)
        .disabled(isUnchanged)
      }
      .padding(8)
      TextEditor(text: currentMarkdown)
        .font(.system(size: 11, design: .monospaced))
        .scrollContentBackground(.hidden)
        .padding(.horizontal, 4)
    }
    .background(Color(nsColor: .textBackgroundColor).opacity(0.5))
  }

  private var statusBar: some View {
    HStack(spacing: 14) {
      Text(
        String(
          localized: "playground.status.open",
          defaultValue: "Open \(format(controller.openMilliseconds)) ms"
        )
      )
      Text(
        String(
          localized: "playground.status.edit",
          defaultValue:
            "Edit \(format(controller.metrics.modelMilliseconds + controller.metrics.layoutMilliseconds)) ms (model \(format(controller.metrics.modelMilliseconds)) / layout \(format(controller.metrics.layoutMilliseconds))) · export \(format(controller.metrics.exportMilliseconds)) ms"
        )
      )
      Text(
        String(
          localized: "playground.status.worst",
          defaultValue: "Worst \(format(controller.worstMilliseconds)) ms"
        )
      )
      Spacer()
      Text(controller.isRoundTripMatching ? "Round trip OK" : "Round trip differs")
        .foregroundStyle(controller.isRoundTripMatching ? Color.secondary : Color.red)
      Text(
        String(
          localized: "playground.status.editedLines",
          defaultValue:
            "Edited lines \(String(controller.editedLines)) / \(String(controller.paragraphCount)) · history \(String(controller.historyDepth))"
        )
      )
    }
    .font(.caption.monospacedDigit())
    .foregroundStyle(.secondary)
    .padding(.horizontal, 10)
    .padding(.vertical, 5)
  }

  private func didActivateAttachment(_ reference: AttachmentReference) {
    switch EmbedProvider.detect(urlString: reference.source) {
    case .youtube, .vimeo:
      activeAttachment = nil
      activeVideoAttachment = VideoAttachmentItem(reference: reference)
    case .image, .pdf, .videoFile, .audioFile, .generic:
      activeAttachment = reference
    }
  }

  private func didActivateLink(_ activation: LinkActivation) -> Bool {
    lastActivatedLink = activation
    let scheme = activation.url.scheme?.lowercased()
    return scheme != "http" && scheme != "https"
  }

  private func didActivateFootnote(_ activation: FootnoteActivation) -> Bool {
    lastActivatedFootnote = activation
    return false
  }

  private func didActivateMath(_ target: EditorMathTarget) -> Bool {
    lastActivatedMath = target
    return false
  }

  private func footnoteBanner(for activation: FootnoteActivation) -> some View {
    HStack(spacing: 10) {
      Text(String(localized: "playground.banner.footnote", defaultValue: "Footnote"))
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.accentColor.opacity(0.15), in: Capsule())
        .foregroundStyle(Color.accentColor)
      Text(
        String(
          localized: "playground.banner.footnoteLocation",
          defaultValue: "[^\(activation.identifier)] (line \(activation.paragraphIndex + 1))"
        )
      )
      .font(.caption.monospaced())
      .lineLimit(1)
      .truncationMode(.middle)
      .foregroundStyle(.primary)
      Spacer()
      Button {
        lastActivatedFootnote = nil
      } label: {
        Image(systemName: "xmark")
          .contentShape(Rectangle())
          .accessibilityLabel(
            String(localized: "playground.banner.close", defaultValue: "Close")
          )
      }
      .buttonStyle(.borderless)
      .help(String(localized: "playground.banner.close", defaultValue: "Close"))
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(Color(nsColor: .controlBackgroundColor))
  }

  private func mathBanner(for target: EditorMathTarget) -> some View {
    HStack(spacing: 10) {
      Text(target.isDisplay ? "Math block" : "Math")
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.accentColor.opacity(0.15), in: Capsule())
        .foregroundStyle(Color.accentColor)
      Text(target.latex)
        .font(.caption.monospaced())
        .lineLimit(1)
        .truncationMode(.middle)
        .foregroundStyle(.primary)
      Spacer()
      Button {
        lastActivatedMath = nil
      } label: {
        Image(systemName: "xmark")
          .contentShape(Rectangle())
          .accessibilityLabel(
            String(localized: "playground.banner.close", defaultValue: "Close")
          )
      }
      .buttonStyle(.borderless)
      .help(String(localized: "playground.banner.close", defaultValue: "Close"))
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(Color(nsColor: .controlBackgroundColor))
  }

  private func linkBanner(for activation: LinkActivation) -> some View {
    HStack(spacing: 10) {
      Text(String(localized: "playground.banner.link", defaultValue: "Link"))
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.accentColor.opacity(0.15), in: Capsule())
        .foregroundStyle(Color.accentColor)
      Text(verbatim: "\(activation.displayText) (\(activation.rawURL))")
        .font(.caption.monospaced())
        .lineLimit(1)
        .truncationMode(.middle)
        .foregroundStyle(.primary)
      Spacer()
      Button {
        lastActivatedLink = nil
      } label: {
        Image(systemName: "xmark")
          .contentShape(Rectangle())
          .accessibilityLabel(
            String(localized: "playground.banner.close", defaultValue: "Close")
          )
      }
      .buttonStyle(.borderless)
      .help(String(localized: "playground.banner.close", defaultValue: "Close"))
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(Color(nsColor: .controlBackgroundColor))
  }

  private func attachmentBanner(for reference: AttachmentReference) -> some View {
    let provider = EmbedProvider.detect(urlString: reference.source)
    return HStack(spacing: 10) {
      Text(providerLabel(for: provider))
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.accentColor.opacity(0.15), in: Capsule())
        .foregroundStyle(Color.accentColor)
      Text(reference.source)
        .font(.caption.monospaced())
        .lineLimit(1)
        .truncationMode(.middle)
        .foregroundStyle(.primary)
      Spacer()
      if let url = openableURL(for: reference, provider: provider) {
        Button(
          String(
            localized: "playground.banner.openInBrowser",
            defaultValue: "Open in Browser"
          )
        ) { openURL(url) }
        .controlSize(.small)
      }
      Button {
        activeAttachment = nil
      } label: {
        Image(systemName: "xmark")
          .contentShape(Rectangle())
          .accessibilityLabel(
            String(localized: "playground.banner.close", defaultValue: "Close")
          )
      }
      .buttonStyle(.borderless)
      .help(String(localized: "playground.banner.close", defaultValue: "Close"))
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(Color(nsColor: .controlBackgroundColor))
  }

  private func providerLabel(for provider: EmbedProvider) -> String {
    switch provider {
    case .youtube: "YouTube"
    case .vimeo: "Vimeo"
    case .image: "Image"
    case .pdf: "PDF"
    case .videoFile: "Video"
    case .audioFile: "Audio"
    case .generic: "Attachment"
    }
  }

  private func openableURL(for reference: AttachmentReference, provider: EmbedProvider) -> URL? {
    switch provider {
    case .youtube, .vimeo:
      guard let url = URL(string: reference.source),
        let scheme = url.scheme?.lowercased(),
        scheme == "http" || scheme == "https"
      else { return nil }
      return url
    case .image, .pdf, .videoFile, .audioFile, .generic:
      return nil
    }
  }

  private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Image(systemName: symbol)
        .accessibilityLabel(help)
    }
    .help(help)
  }

  private func styleButton(_ title: String, _ style: InlineStyle, help: String) -> some View {
    Button {
      controller.toggle(style)
    } label: {
      Text(title)
        .foregroundStyle(
          controller.activeStyles.contains(style) ? Color.accentColor : Color.primary
        )
        .frame(minWidth: 18)
    }
    .help(help)
  }

  private func format(_ value: Double) -> String { String(format: "%.2f", value) }
}

#Preview {
  ContentView()
}

private struct NoteControllerKey: FocusedValueKey {
  typealias Value = NoteEditorController
}

private struct NoteLibraryKey: FocusedValueKey {
  typealias Value = NoteLibrary
}

extension FocusedValues {
  var noteController: NoteEditorController? {
    get { self[NoteControllerKey.self] }
    set { self[NoteControllerKey.self] = newValue }
  }

  var noteLibrary: NoteLibrary? {
    get { self[NoteLibraryKey.self] }
    set { self[NoteLibraryKey.self] = newValue }
  }
}
