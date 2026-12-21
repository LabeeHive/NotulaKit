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
  private final class LinkActivationHostState {
    var markdown: String
    var isReadOnly: Bool
    var onLinkActivate: ((LinkActivation) -> Bool)?
    let session: NotulaEditorSession

    init(
      markdown: String,
      isReadOnly: Bool = false,
      documentID: UUID,
      onLinkActivate: ((LinkActivation) -> Bool)? = nil
    ) {
      self.markdown = markdown
      self.isReadOnly = isReadOnly
      self.onLinkActivate = onLinkActivate
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct LinkActivationHostView: View {
    @Bindable var state: LinkActivationHostState

    private var editorView: NotulaMarkdownEditor {
      var editor = NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Link Activation Editor"
      )
      .editorSession(state.session)
      .isReadOnly(state.isReadOnly)
      if let handler = state.onLinkActivate {
        editor = editor.onLinkActivate(handler)
      }
      return editor
    }

    var body: some View {
      editorView
    }
  }

  @MainActor
  struct NotulaMarkdownEditorLinkActivationTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x07, 0x01))
    private static let sampleMarkdown = "Watch [12:34](https://youtu.be/abc?t=754) now"

    @Test func linkActivation_CommandClickAndHandlerReturnsTrue_InvokesHandlerWithoutOpening()
      throws
    {
      // Arrange
      var received: [LinkActivation] = []
      var openedURLs: [URL] = []
      let state = LinkActivationHostState(
        markdown: Self.sampleMarkdown,
        documentID: Self.docID,
        onLinkActivate: { activation in
          received.append(activation)
          return true
        }
      )
      let host = mount(LinkActivationHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host, openedURLs: { openedURLs.append($0) })
      let clickPoint = try #require(
        linkWindowPoint(in: editorView, window: host.window, characterOffset: 7))

      // Act
      let event = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown,
          location: clickPoint,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1
        )
      )
      editorView.mouseDown(with: event)

      // Assert
      #expect(received == [try Self.expectedActivation()])
      #expect(openedURLs.isEmpty)
    }

    @Test func linkActivation_HandlerReturnsFalse_FallsBackToLinkOpenerOnce() throws {
      // Arrange
      var received: [LinkActivation] = []
      var openedURLs: [URL] = []
      let state = LinkActivationHostState(
        markdown: Self.sampleMarkdown,
        documentID: Self.docID,
        onLinkActivate: { activation in
          received.append(activation)
          return false
        }
      )
      let host = mount(LinkActivationHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host, openedURLs: { openedURLs.append($0) })
      moveCaret(in: editorView, to: 7)

      // Act
      editorView.perform(NSSelectorFromString("openLinkAction:"), with: nil)

      // Assert
      let expected = try Self.expectedActivation()
      #expect(received == [expected])
      #expect(openedURLs == [expected.url])
    }

    @Test func linkActivation_NoHandlerConfigured_CallsLinkOpenerOnce() throws {
      // Arrange
      var openedURLs: [URL] = []
      let state = LinkActivationHostState(
        markdown: Self.sampleMarkdown,
        documentID: Self.docID,
        onLinkActivate: nil
      )
      let host = mount(LinkActivationHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host, openedURLs: { openedURLs.append($0) })
      moveCaret(in: editorView, to: 7)

      // Act
      editorView.perform(NSSelectorFromString("openLinkAction:"), with: nil)

      // Assert
      #expect(openedURLs == [try Self.expectedActivation().url])
    }

    @Test func linkActivation_CommandReturnOnLink_InvokesHandlerAndDoesNotInsertNewline() throws {
      // Arrange
      var received: [LinkActivation] = []
      var openedURLs: [URL] = []
      let state = LinkActivationHostState(
        markdown: Self.sampleMarkdown,
        documentID: Self.docID,
        onLinkActivate: { activation in
          received.append(activation)
          return true
        }
      )
      let host = mount(LinkActivationHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host, openedURLs: { openedURLs.append($0) })
      moveCaret(in: editorView, to: 7)

      // Act
      let event = try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          characters: "\r",
          charactersIgnoringModifiers: "\r",
          isARepeat: false,
          keyCode: 36
        )
      )
      editorView.keyDown(with: event)

      // Assert
      #expect(received == [try Self.expectedActivation()])
      #expect(openedURLs.isEmpty)
      #expect(state.markdown == Self.sampleMarkdown)
    }

    @Test func linkActivation_DuringIMEComposition_DoesNotInvokeHandlerOrOpener() throws {
      // Arrange
      var received: [LinkActivation] = []
      var openedURLs: [URL] = []
      let state = LinkActivationHostState(
        markdown: Self.sampleMarkdown,
        documentID: Self.docID,
        onLinkActivate: { activation in
          received.append(activation)
          return false
        }
      )
      let host = mount(LinkActivationHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host, openedURLs: { openedURLs.append($0) })
      let textClient: NSTextInputClient = editorView
      moveCaret(in: editorView, to: 7)
      let clickPoint = try #require(
        linkWindowPoint(in: editorView, window: host.window, characterOffset: 7))
      textClient.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 0, length: 2),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )

      // Act
      editorView.perform(NSSelectorFromString("openLinkAction:"), with: nil)
      let keyEvent = try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          characters: "\r",
          charactersIgnoringModifiers: "\r",
          isARepeat: false,
          keyCode: 36
        )
      )
      editorView.keyDown(with: keyEvent)
      let mouseEvent = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown,
          location: clickPoint,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1
        )
      )
      editorView.mouseDown(with: mouseEvent)

      // Assert
      #expect(received.isEmpty)
      #expect(openedURLs.isEmpty)
    }

    @Test func linkActivation_EditingSelectionOverLink_SuppressesActivationAndContextMenuItem()
      throws
    {
      // Arrange
      var received: [LinkActivation] = []
      var openedURLs: [URL] = []
      let state = LinkActivationHostState(
        markdown: Self.sampleMarkdown,
        isReadOnly: false,
        documentID: Self.docID,
        onLinkActivate: { activation in
          received.append(activation)
          return false
        }
      )
      let host = mount(LinkActivationHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host, openedURLs: { openedURLs.append($0) })
      moveCaret(in: editorView, to: 6)
      for _ in 0..<3 {
        editorView.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
      }
      let clickPoint = try #require(
        linkWindowPoint(in: editorView, window: host.window, characterOffset: 7))

      // Act
      let rightClick = try #require(
        NSEvent.mouseEvent(
          with: .rightMouseDown,
          location: clickPoint,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1
        )
      )
      let menuActions = editorView.menu(for: rightClick)?.items.map(\.action) ?? []
      editorView.perform(NSSelectorFromString("openLinkAction:"), with: nil)
      let keyEvent = try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          characters: "\r",
          charactersIgnoringModifiers: "\r",
          isARepeat: false,
          keyCode: 36
        )
      )
      editorView.keyDown(with: keyEvent)
      let mouseEvent = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown,
          location: clickPoint,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1
        )
      )
      editorView.mouseDown(with: mouseEvent)

      // Assert
      #expect(!menuActions.contains(NSSelectorFromString("openLinkAction:")))
      #expect(received.isEmpty)
      #expect(openedURLs.isEmpty)
    }

    private func prepare(
      _ host: (window: NSWindow, hosting: NSHostingView<LinkActivationHostView>),
      openedURLs: @escaping (URL) -> Void
    ) throws -> NoteTextView {
      let view = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(view)
      view.linkOpener = openedURLs
      return view
    }

    private func moveCaret(in view: NSView?, to offset: Int) {
      view?.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      for _ in 0..<offset {
        view?.doCommand(by: #selector(NSResponder.moveRight(_:)))
      }
    }

    private func linkWindowPoint(
      in view: NSView?,
      window: NSWindow,
      characterOffset: Int
    ) -> NSPoint? {
      guard let client = view as? NSTextInputClient else { return nil }
      let screenRect = client.firstRect(
        forCharacterRange: NSRange(location: characterOffset, length: 1),
        actualRange: nil
      )
      return window.convertPoint(
        fromScreen: NSPoint(x: screenRect.midX, y: screenRect.midY)
      )
    }

    private func mount<V: View>(_ view: V) -> (window: NSWindow, hosting: NSHostingView<V>) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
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

    private static func expectedActivation() throws -> LinkActivation {
      LinkActivation(
        url: try #require(URL(string: "https://youtu.be/abc?t=754")),
        rawURL: "https://youtu.be/abc?t=754",
        displayText: "12:34",
        paragraphIndex: 0,
        range: 6..<11
      )
    }
  }
#endif
