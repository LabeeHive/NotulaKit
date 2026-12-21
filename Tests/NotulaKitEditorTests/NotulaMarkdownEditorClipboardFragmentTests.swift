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
  private final class FragmentHostState {
    var markdown: String
    let session: NotulaEditorSession

    init(markdown: String) {
      self.markdown = markdown
      session = NotulaEditorSession(
        documentID: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x06, 0x01)))
    }
  }

  private struct FragmentHostView: View {
    @Bindable var state: FragmentHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Fragment Editor"
      )
      .editorSession(state.session)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorClipboardFragmentTests {
    private static let markdownType = NSPasteboard.PasteboardType("jp.labee.NotulaKit.markdown")
    private static let fragmentType = NSPasteboard.PasteboardType("jp.labee.NotulaKit.fragment")

    @Test func paste_FragmentFromAnotherEditor_KeepsBoldIncludingPunctuation() throws {
      // Arrange
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      let source = FragmentHostState(markdown: "abc!x")
      let sourceHost = mount(FragmentHostView(state: source))
      defer { sourceHost.window.orderOut(nil) }
      let sourceView = try prepare(sourceHost, pasteboard: pasteboard)
      selectFirstCharacters(4, in: sourceView)
      _ = source.session.formatting.toggle(.bold)
      sourceView.selectAll(nil)

      // Act
      sourceView.perform(#selector(NSText.copy(_:)), with: nil)
      let copiedMarkdown = pasteboard.string(forType: Self.markdownType)
      let hasFragment = pasteboard.data(forType: Self.fragmentType) != nil
      let withFragment = try pastedBoldCoverage(from: pasteboard)
      pasteboard.setData(nil, forType: Self.fragmentType)
      let markdownOnly = try pastedBoldCoverage(from: pasteboard)

      // Assert
      #expect(copiedMarkdown == "**abc**!x")
      #expect(hasFragment)
      #expect(withFragment == [.bold])
      #expect(markdownOnly == [])
    }

    private func pastedBoldCoverage(from pasteboard: NSPasteboard) throws -> Set<InlineStyle>? {
      let state = FragmentHostState(markdown: "")
      let host = mount(FragmentHostView(state: state))
      defer { host.window.orderOut(nil) }
      let view = try prepare(host, pasteboard: pasteboard)
      view.perform(#selector(NSText.paste(_:)), with: nil)
      selectFirstCharacters(4, in: view)
      return state.session.selection?.activeStyles
    }

    private func prepare(
      _ host: (window: NSWindow, hosting: NSHostingView<FragmentHostView>),
      pasteboard: NSPasteboard
    ) throws -> NoteTextView {
      let view = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(view)
      view.pasteboard = pasteboard
      return view
    }

    private func selectFirstCharacters(_ count: Int, in view: NSView) {
      view.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      for _ in 0..<count {
        view.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
      }
    }

    private func mount(_ view: FragmentHostView) -> (
      window: NSWindow, hosting: NSHostingView<FragmentHostView>
    ) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
      let window = NSWindow(
        contentRect: hosting.frame, styleMask: [.titled, .resizable], backing: .buffered,
        defer: false)
      window.contentView = hosting
      window.layoutIfNeeded()
      hosting.needsLayout = true
      hosting.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      return (window, hosting)
    }

    private func findEditorView(in root: NSView) -> NSView? {
      if let scrollView = root as? NSScrollView, let doc = scrollView.documentView {
        return doc
      }
      for subview in root.subviews {
        if let found = findEditorView(in: subview) { return found }
      }
      return nil
    }
  }
#endif
