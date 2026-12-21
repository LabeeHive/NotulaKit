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
  private final class ShortcutsHostState {
    var markdown: String
    var isReadOnly: Bool
    var onRequestLink: (() -> Void)?
    let session: NotulaEditorSession

    init(
      markdown: String,
      isReadOnly: Bool = false,
      documentID: UUID,
      onRequestLink: (() -> Void)? = nil
    ) {
      self.markdown = markdown
      self.isReadOnly = isReadOnly
      self.onRequestLink = onRequestLink
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct ShortcutsHostView: View {
    @Bindable var state: ShortcutsHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Shortcuts Editor"
      )
      .editorSession(state.session)
      .isReadOnly(state.isReadOnly)
      .onRequestLink(state.onRequestLink)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorShortcutsTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x07, 0x09))

    @Test func onRequestLink_CommandKWhenEditable_InvokesHandler() throws {
      // Arrange
      var callCount = 0
      let state = ShortcutsHostState(
        markdown: "Hello world",
        documentID: Self.docID,
        onRequestLink: { callCount += 1 }
      )
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      let event = try makeKeyEvent(
        window: host.window, characters: "k", modifiers: .command)

      // Act
      let isHandled = editorView.performKeyEquivalent(with: event)

      // Assert
      #expect(isHandled)
      #expect(callCount == 1)
    }

    @Test func onRequestLink_ContextMenuLinkItem_InvokesHandler() throws {
      // Arrange
      var callCount = 0
      let state = ShortcutsHostState(
        markdown: "Hello world",
        documentID: Self.docID,
        onRequestLink: { callCount += 1 }
      )
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      selectAll(editorView)
      let menu = try makeContextMenu(for: editorView, window: host.window)
      let linkItem = try #require(
        menu.items.first { $0.action == #selector(NoteTextView.editLinkAction(_:)) })

      // Act
      let isEnabled = editorView.validateUserInterfaceItem(linkItem)
      let action = try #require(linkItem.action)
      _ = editorView.perform(action, with: linkItem)

      // Assert
      #expect(isEnabled)
      #expect(linkItem.keyEquivalent == "k")
      #expect(linkItem.keyEquivalentModifierMask == .command)
      #expect(callCount == 1)
    }

    @Test func onRequestLink_WhenReadOnly_DoesNotInvokeHandlerOrShowMenuItem() throws {
      // Arrange
      var callCount = 0
      let state = ShortcutsHostState(
        markdown: "Hello world",
        isReadOnly: true,
        documentID: Self.docID,
        onRequestLink: { callCount += 1 }
      )
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      let event = try makeKeyEvent(
        window: host.window, characters: "k", modifiers: .command)
      let menu = try makeContextMenu(for: editorView, window: host.window)
      let linkItem = NSMenuItem(
        title: "Link…", action: #selector(NoteTextView.editLinkAction(_:)), keyEquivalent: "k")

      // Act
      let isHandled = editorView.performKeyEquivalent(with: event)
      let isEnabled = editorView.validateUserInterfaceItem(linkItem)
      editorView.editLinkAction(nil)

      // Assert
      #expect(!isHandled)
      #expect(!isEnabled)
      #expect(!menu.items.contains { $0.action == #selector(NoteTextView.editLinkAction(_:)) })
      #expect(callCount == 0)
    }

    @Test func onRequestLink_DuringIMEComposition_DoesNotInvokeHandler() throws {
      // Arrange
      var callCount = 0
      let state = ShortcutsHostState(
        markdown: "Hello world",
        documentID: Self.docID,
        onRequestLink: { callCount += 1 }
      )
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      editorView.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 0, length: 2),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let event = try makeKeyEvent(
        window: host.window, characters: "k", modifiers: .command)
      let linkItem = NSMenuItem(
        title: "Link…", action: #selector(NoteTextView.editLinkAction(_:)), keyEquivalent: "k")

      // Act
      let isHandled = editorView.performKeyEquivalent(with: event)
      let isEnabled = editorView.validateUserInterfaceItem(linkItem)
      editorView.editLinkAction(nil)

      // Assert
      #expect(!isHandled)
      #expect(!isEnabled)
      #expect(callCount == 0)
    }

    @Test func onRequestLink_WhenUnset_DoesNotHandleCommandK() throws {
      // Arrange
      let state = ShortcutsHostState(
        markdown: "Hello world",
        documentID: Self.docID,
        onRequestLink: nil
      )
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      let event = try makeKeyEvent(
        window: host.window, characters: "k", modifiers: .command)
      let menu = try makeContextMenu(for: editorView, window: host.window)

      // Act
      let isHandled = editorView.performKeyEquivalent(with: event)

      // Assert
      #expect(!isHandled)
      #expect(!menu.items.contains { $0.action == #selector(NoteTextView.editLinkAction(_:)) })
    }

    @Test func commandShiftX_OnSelectedText_TogglesStrikethrough() throws {
      // Arrange
      let state = ShortcutsHostState(markdown: "Hello", documentID: Self.docID)
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      selectAll(editorView)
      let applyEvent = try makeKeyEvent(
        window: host.window, characters: "X", modifiers: [.command, .shift])
      let removeEvent = try makeKeyEvent(
        window: host.window, characters: "x", modifiers: [.command, .shift])

      // Act
      let didApply = editorView.performKeyEquivalent(with: applyEvent)
      let stylesAfterApply = editorView.model.activeStyles
      let didRemove = editorView.performKeyEquivalent(with: removeEvent)
      let stylesAfterRemove = editorView.model.activeStyles

      // Assert
      #expect(didApply)
      #expect(stylesAfterApply.contains(.strike))
      #expect(didRemove)
      #expect(!stylesAfterRemove.contains(.strike))
    }

    @Test func commandU_OnSelectedText_DoesNotToggleStrikethrough() throws {
      // Arrange
      let state = ShortcutsHostState(markdown: "Hello", documentID: Self.docID)
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      selectAll(editorView)
      let event = try makeKeyEvent(
        window: host.window, characters: "u", modifiers: .command)

      // Act
      let isHandled = editorView.performKeyEquivalent(with: event)

      // Assert
      #expect(!isHandled)
      #expect(!editorView.model.activeStyles.contains(.strike))
    }

    @Test func commandShiftH_OnSelectedText_TogglesHighlight() throws {
      // Arrange
      let state = ShortcutsHostState(markdown: "Hello", documentID: Self.docID)
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      selectAll(editorView)
      let applyEvent = try makeKeyEvent(
        window: host.window, characters: "H", modifiers: [.command, .shift])
      let removeEvent = try makeKeyEvent(
        window: host.window, characters: "h", modifiers: [.command, .shift])

      // Act
      let didApply = editorView.performKeyEquivalent(with: applyEvent)
      let stylesAfterApply = editorView.model.activeStyles
      let didRemove = editorView.performKeyEquivalent(with: removeEvent)
      let stylesAfterRemove = editorView.model.activeStyles

      // Assert
      #expect(didApply)
      #expect(stylesAfterApply.contains(.highlight))
      #expect(didRemove)
      #expect(!stylesAfterRemove.contains(.highlight))
    }

    @Test func contextMenuHighlight_ExecuteAndUndo_UpdatesStyleAndMarkdown() throws {
      // Arrange
      let state = ShortcutsHostState(markdown: "Hello", documentID: Self.docID)
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      selectAll(editorView)
      let menu = try makeContextMenu(for: editorView, window: host.window)
      let highlightItem = try #require(
        menu.items.first { $0.action == #selector(NoteTextView.toggleHighlightAction(_:)) })
      let strikeItem = try #require(
        menu.items.first { $0.action == #selector(NoteTextView.toggleStrikeAction(_:)) })

      // Act
      let isEnabledBefore = editorView.validateUserInterfaceItem(highlightItem)
      let stateBefore = highlightItem.state
      let action = try #require(highlightItem.action)
      _ = editorView.perform(action, with: highlightItem)
      let isEnabledAfter = editorView.validateUserInterfaceItem(highlightItem)
      let stateAfter = highlightItem.state
      editorView.undo(nil)
      let stylesAfterUndo = editorView.model.activeStyles

      // Assert
      #expect(isEnabledBefore)
      #expect(stateBefore == .off)
      #expect(highlightItem.keyEquivalent == "h")
      #expect(highlightItem.keyEquivalentModifierMask == [.command, .shift])
      #expect(strikeItem.keyEquivalent == "x")
      #expect(strikeItem.keyEquivalentModifierMask == [.command, .shift])
      #expect(isEnabledAfter)
      #expect(stateAfter == .on)
      #expect(!stylesAfterUndo.contains(.highlight))
      #expect(state.markdown == "Hello")
    }

    @Test func validateUserInterfaceItem_PartialHighlightSelection_ReportsMixedState() throws {
      // Arrange
      let state = ShortcutsHostState(markdown: "==He==llo", documentID: Self.docID)
      let host = mount(ShortcutsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      selectAll(editorView)
      let highlightItem = NSMenuItem(
        title: "Highlight",
        action: #selector(NoteTextView.toggleHighlightAction(_:)),
        keyEquivalent: "h"
      )

      // Act
      let isEnabled = editorView.validateUserInterfaceItem(highlightItem)
      let mixedState = highlightItem.state
      editorView.isReadOnly = true
      let isEnabledWhenReadOnly = editorView.validateUserInterfaceItem(highlightItem)
      let stateWhenReadOnly = highlightItem.state

      // Assert
      #expect(isEnabled)
      #expect(mixedState == .mixed)
      #expect(!isEnabledWhenReadOnly)
      #expect(stateWhenReadOnly == .off)
    }

    private func prepare(
      _ host: (window: NSWindow, hosting: NSHostingView<ShortcutsHostView>)
    ) throws -> NoteTextView {
      let view = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(view)
      return view
    }

    private func selectAll(_ view: NoteTextView) {
      view.selectAll(nil)
    }

    private func makeKeyEvent(
      window: NSWindow,
      characters: String,
      modifiers: NSEvent.ModifierFlags
    ) throws -> NSEvent {
      try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: modifiers,
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          characters: characters,
          charactersIgnoringModifiers: characters,
          isARepeat: false,
          keyCode: 0
        ))
    }

    private func makeContextMenu(for view: NoteTextView, window: NSWindow) throws -> NSMenu {
      let point = view.convert(NSPoint(x: 10, y: 10), to: nil)
      let event = try #require(
        NSEvent.mouseEvent(
          with: .rightMouseDown,
          location: point,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1
        ))
      return try #require(view.menu(for: event))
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
  }
#endif
