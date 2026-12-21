#if os(macOS)
  import AppKit
  import Foundation
  import NotulaKit
  import NotulaKitEditor
  import Observation
  import SwiftUI
  import Testing

  @testable import NotulaKitAppKit

  @MainActor
  @Observable
  private final class LocalizationHostState {
    var markdown: String
    var localization: EditorLocalization?
    let session: NotulaEditorSession

    init(markdown: String, documentID: UUID, localization: EditorLocalization? = nil) {
      self.markdown = markdown
      self.localization = localization
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct LocalizationHostView: View {
    @Bindable var state: LocalizationHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Localization Editor"
      )
      .editorSession(state.session)
      .editorLocalization(state.localization)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorLocalizationTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x01))

    @Test func editorLocalization_CustomResolver_OverridesSpecifiedKeysAndFallsBackForNil() throws {
      // Arrange
      let localization = EditorLocalization.custom { key, _ in
        switch key {
        case "editor.menu.bold":
          return "Custom Bold"
        case "editor.menu.openLink":
          return "Visit: %@"
        case "editor.accessibility.collapseSection":
          return "Fold Custom"
        default:
          return nil
        }
      }
      let state = LocalizationHostState(
        markdown: "# Heading\n\nSee [site](https://example.com) now",
        documentID: Self.docID,
        localization: localization
      )
      let host = mount(LocalizationHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      let linkRect = editorView.layout.caretRect(TextPosition(paragraph: 2, offset: 5))
      let event = try makeRightClickEvent(
        at: NSPoint(x: linkRect.midX, y: linkRect.midY), in: editorView, window: host.window)

      // Act
      editorView.model.setCaret(TextPosition(paragraph: 2, offset: 5))
      let menu = try #require(editorView.menu(for: event))
      let titles = menu.items.map(\.title)
      editorView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let actions = try #require(editorView.accessibilityCustomActions())
      let foldAction = try #require(actions.first)

      // Assert
      #expect(titles.contains("Custom Bold"))
      #expect(titles.contains("Visit: https://example.com"))
      #expect(titles.contains("Italic") || titles.contains("斜体"))
      #expect(foldAction.name == "Fold Custom")
    }

    @Test func editorLocalization_BundleAndTable_OverridesKeysAndFallsBackToModule() throws {
      // Arrange
      let fileManager = FileManager()
      let bundleURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent(
          "NotulaLocalizationTest-\(Self.docID.uuidString).bundle", isDirectory: true)
      let lprojURL = bundleURL.appendingPathComponent("en.lproj", isDirectory: true)
      try fileManager.createDirectory(at: lprojURL, withIntermediateDirectories: true)
      defer { removeTemporaryItem(at: bundleURL) }
      let stringsContent = """
        "editor.menu.bold" = "Host Bold";
        "editor.menu.pasteAsPlainText" = "Host Plain Paste";
        """
      try stringsContent.write(
        to: lprojURL.appendingPathComponent("HostEditor.strings"),
        atomically: true,
        encoding: .utf8
      )
      let customBundle = try #require(Bundle(url: bundleURL))
      let state = LocalizationHostState(
        markdown: "Hello world",
        documentID: Self.docID,
        localization: .bundle(customBundle, tableName: "HostEditor")
      )
      let host = mount(LocalizationHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      let event = try makeRightClickEvent(
        at: NSPoint(x: 10, y: 10), in: editorView, window: host.window)

      // Act
      let menu = try #require(editorView.menu(for: event))
      let titles = menu.items.map(\.title)

      // Assert
      #expect(titles.contains("Host Bold"))
      #expect(titles.contains("Host Plain Paste"))
      #expect(titles.contains("Italic") || titles.contains("斜体"))
    }

    @Test func editorLocalization_BundleFallback_ResolvesDefaultWhenKeyMissing() throws {
      // Arrange
      let fileManager = FileManager()
      let bundleURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent(
          "NotulaLocalizationEmpty-\(Self.docID.uuidString).bundle", isDirectory: true)
      try fileManager.createDirectory(at: bundleURL, withIntermediateDirectories: true)
      defer { removeTemporaryItem(at: bundleURL) }
      let emptyBundle = try #require(Bundle(url: bundleURL))
      let localization = EditorLocalization.bundle(emptyBundle, tableName: "MissingTable")

      // Act
      let resolved = localization.resolve(
        key: "editor.menu.bold",
        defaultValue: "Bold",
        fallback: "Module Bold"
      )

      // Assert
      #expect(resolved == "Module Bold")
    }

    private func prepare(_ host: (window: NSWindow, hosting: NSHostingView<LocalizationHostView>))
      throws -> NoteTextView
    {
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      editorView.widthDidChange(600)
      host.window.makeFirstResponder(editorView)
      pump(host.hosting)
      return editorView
    }

    private func makeRightClickEvent(
      at localPoint: NSPoint, in view: NoteTextView, window: NSWindow
    ) throws -> NSEvent {
      let point = view.convert(localPoint, to: nil)
      return try #require(
        NSEvent.mouseEvent(
          with: .rightMouseDown,
          location: point,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          eventNumber: 1,
          clickCount: 1,
          pressure: 1
        )
      )
    }

    private func mount(_ view: LocalizationHostView) -> (
      window: NSWindow, hosting: NSHostingView<LocalizationHostView>
    ) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 640, height: 360)
      let window = NSWindow(
        contentRect: hosting.frame,
        styleMask: [.titled, .resizable],
        backing: .buffered,
        defer: false
      )
      window.contentView = hosting
      window.layoutIfNeeded()
      pump(hosting)
      return (window, hosting)
    }

    private func pump(_ view: NSView) {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      view.layoutSubtreeIfNeeded()
    }

    private func findEditorView(in root: NSView) -> NSView? {
      if let scrollView = root as? NSScrollView, let doc = scrollView.documentView {
        return doc
      }
      for subview in root.subviews {
        if let found = findEditorView(in: subview) {
          return found
        }
      }
      return nil
    }

    private func removeTemporaryItem(at url: URL) {
      let fileManager = FileManager()
      do {
        try fileManager.removeItem(at: url)
      } catch {
        Issue.record("Failed to clean up temporary bundle: \(error)")
      }
    }
  }
#endif
