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
  private final class ReadOnlyHostState {
    var markdown: String
    var isReadOnly: Bool
    let session: NotulaEditorSession

    init(markdown: String, isReadOnly: Bool, documentID: UUID) {
      self.markdown = markdown
      self.isReadOnly = isReadOnly
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct ReadOnlyHostView: View {
    @Bindable var state: ReadOnlyHostState

    var body: some View {
      NotulaMarkdownEditor(markdown: $state.markdown, accessibilityLabel: "ReadOnly Editor")
        .editorSession(state.session)
        .isReadOnly(state.isReadOnly)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorReadOnlyTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x01))

    @Test
    func editor_ReadOnlyMode_BlocksAllInputMethodsWhileAllowingSelectionCopyAndExternalUpdates()
      throws
    {
      // Arrange
      let initial = "- [ ] Task item\nHello world"
      let state = ReadOnlyHostState(markdown: initial, isReadOnly: true, documentID: Self.docID)
      let host = mount(ReadOnlyHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting))
      let textClient = try #require(editorView as? NSTextInputClient)
      let validator = try #require(editorView as? NSUserInterfaceValidations)
      host.window.makeFirstResponder(editorView)

      // Act
      let initialReadOnlyFlag = state.session.selection?.isReadOnly
      let duplicateOutcome = state.session.blocks.duplicate()
      let keyEvent = try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          characters: "a",
          charactersIgnoringModifiers: "a",
          isARepeat: false,
          keyCode: 0
        )
      )
      editorView.keyDown(with: keyEvent)
      textClient.insertText("XYZ", replacementRange: NSRange(location: NSNotFound, length: 0))
      textClient.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 0, length: 2),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      textClient.unmarkText()
      editorView.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
      editorView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      editorView.doCommand(by: #selector(NSResponder.insertTab(_:)))
      editorView.selectAll(nil)
      let selectionAfterSelectAll = state.session.selection?.hasSelection ?? false
      let selectedPlainText = editorView.accessibilitySelectedText()
      let canCopy = validator.validateUserInterfaceItem(
        NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
      let canCut = validator.validateUserInterfaceItem(
        NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
      let canPaste = validator.validateUserInterfaceItem(
        NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
      let boldEvent = try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: .command,
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          characters: "b",
          charactersIgnoringModifiers: "b",
          isARepeat: false,
          keyCode: 11
        )
      )
      _ = editorView.performKeyEquivalent(with: boldEvent)
      editorView.perform(#selector(NSText.cut(_:)), with: nil)
      editorView.perform(#selector(NSText.paste(_:)), with: nil)
      editorView.perform(#selector(NSText.copy(_:)), with: nil)
      editorView.setAccessibilitySelectedText("HACK")
      let markdownAfterBlockedEdits = state.markdown

      let mouseEvent = try #require(
        NSEvent.mouseEvent(
          with: .rightMouseDown,
          location: NSPoint(x: 20, y: 20),
          modifierFlags: [],
          timestamp: 0,
          windowNumber: host.window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1
        )
      )
      let menuItems = editorView.menu(for: mouseEvent)?.items.map(\.action) ?? []

      state.markdown = "Updated externally"
      pump(host.hosting)
      let externalMatches = state.session.search.search("Updated externally").count

      // Assert
      #expect(initialReadOnlyFlag == true)
      #expect(duplicateOutcome == .rejected(.readOnly))
      #expect(selectionAfterSelectAll)
      #expect(selectedPlainText == "Task item\nHello world")
      #expect(canCopy == true)
      #expect(canCut == false)
      #expect(canPaste == false)
      #expect(markdownAfterBlockedEdits == initial)
      #expect(menuItems.contains(#selector(NSText.copy(_:))))
      #expect(!menuItems.contains(#selector(NSText.cut(_:))))
      #expect(!menuItems.contains(#selector(NSText.paste(_:))))
      #expect(externalMatches == 1)
    }

    @Test func editor_TogglingReadOnly_UpdatesSnapshotMenuAndEditabilityImmediately() throws {
      // Arrange
      let state = ReadOnlyHostState(markdown: "Alpha", isReadOnly: true, documentID: Self.docID)
      let host = mount(ReadOnlyHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting))
      let textClient = try #require(editorView as? NSTextInputClient)
      let validator = try #require(editorView as? NSUserInterfaceValidations)
      host.window.makeFirstResponder(editorView)

      // Act
      textClient.insertText("BLOCKED", replacementRange: NSRange(location: NSNotFound, length: 0))
      let markdownWhileReadOnly = state.markdown
      let snapshotWhileReadOnly = state.session.selection?.isReadOnly

      state.isReadOnly = false
      pump(host.hosting)
      let snapshotAfterUnlock = state.session.selection?.isReadOnly
      textClient.insertText("OK-", replacementRange: NSRange(location: NSNotFound, length: 0))
      let markdownAfterUnlock = state.markdown
      let canUndoWhileEditable = validator.validateUserInterfaceItem(
        NSMenuItem(title: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z"))

      state.isReadOnly = true
      pump(host.hosting)
      let snapshotAfterRelock = state.session.selection?.isReadOnly
      let canUndoAfterRelock = validator.validateUserInterfaceItem(
        NSMenuItem(title: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z"))
      textClient.insertText("BLOCKED2", replacementRange: NSRange(location: NSNotFound, length: 0))
      let markdownAfterRelock = state.markdown

      // Assert
      #expect(markdownWhileReadOnly == "Alpha")
      #expect(snapshotWhileReadOnly == true)
      #expect(snapshotAfterUnlock == false)
      #expect(markdownAfterUnlock == "OK-Alpha")
      #expect(canUndoWhileEditable == true)
      #expect(snapshotAfterRelock == true)
      #expect(canUndoAfterRelock == false)
      #expect(markdownAfterRelock == "OK-Alpha")
    }

    @Test func session_RejectedCommandsWhileReadOnly_AvoidsEditSideEffects() throws {
      // Arrange
      let initial = "Alpha\n\n| A | B |\n| - | - |\n| 1 | 2 |"
      let state = ReadOnlyHostState(markdown: initial, isReadOnly: true, documentID: Self.docID)
      let host = mount(ReadOnlyHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      let anchor = try #require(
        state.session.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
      )
      var selectionChangeCount = 0
      var metricsCount = 0
      editorView.onSelectionChange = { selectionChangeCount += 1 }
      editorView.onMetrics = { _ in metricsCount += 1 }

      // Act
      let formattingOutcome = state.session.formatting.toggle(.bold)
      let blockOutcome = state.session.blocks.convert(to: .heading(level: 1))
      editorView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      let tableOutcome = state.session.table.insertRowBelow()
      let insertionOutcome = state.session.insertion.apply(.text("X"), at: anchor)

      // Assert
      #expect(formattingOutcome == .rejected(.readOnly))
      #expect(blockOutcome == .rejected(.readOnly))
      #expect(tableOutcome == .rejected(.readOnly))
      #expect(insertionOutcome == .rejected(.readOnly))
      #expect(selectionChangeCount == 0)
      #expect(metricsCount == 0)
      #expect(state.markdown == initial)
    }

    @Test func session_RejectedCommandsWhileComposing_AvoidsEditSideEffects() throws {
      // Arrange
      let initial = "Alpha\n\n| A | B |\n| - | - |\n| 1 | 2 |"
      let state = ReadOnlyHostState(markdown: initial, isReadOnly: false, documentID: Self.docID)
      let host = mount(ReadOnlyHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      let anchor = try #require(
        state.session.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
      )
      editorView.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 2, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      var selectionChangeCount = 0
      var metricsCount = 0
      editorView.onSelectionChange = { selectionChangeCount += 1 }
      editorView.onMetrics = { _ in metricsCount += 1 }

      // Act
      let formattingOutcome = state.session.formatting.toggle(.bold)
      let blockOutcome = state.session.blocks.convert(to: .heading(level: 1))
      let tableOutcome = state.session.table.insertRowBelow()
      let insertionOutcome = state.session.insertion.apply(.text("X"), at: anchor)

      // Assert
      #expect(formattingOutcome == .rejected(.composing))
      #expect(blockOutcome == .rejected(.composing))
      #expect(tableOutcome == .rejected(.composing))
      #expect(insertionOutcome == .rejected(.composing))
      #expect(selectionChangeCount == 0)
      #expect(metricsCount == 0)
      #expect(editorView.hasMarkedText())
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
