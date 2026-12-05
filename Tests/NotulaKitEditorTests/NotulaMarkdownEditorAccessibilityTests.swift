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
  private final class AccessibilityHostState {
    var markdown: String
    let session: NotulaEditorSession

    init(markdown: String, documentID: UUID) {
      self.markdown = markdown
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct AccessibilityHostView: View {
    @Bindable var state: AccessibilityHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: Binding(
          get: { state.markdown },
          set: { state.markdown = $0 }
        ),
        accessibilityLabel: "Accessibility Editor"
      )
      .editorSession(state.session)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorAccessibilityTests {
    private static let docID = UUID(uuidString: "00000000-0000-0000-0000-000000000901")!

    @Test func editor_EditingUnwrappedParagraphs_UpdatesAccessibilityLinesAndRanges() {
      // Arrange
      let state = AccessibilityHostState(markdown: "alpha\nbeta\ngamma", documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = findEditorView(in: host.hosting)
      let textClient = editorView as? NSTextInputClient
      if let editorView {
        host.window.makeFirstResponder(editorView)
      }

      // Act
      let initialLine0 = editorView?.accessibilityRange(forLine: 0)
      let initialLine1 = editorView?.accessibilityRange(forLine: 1)
      let initialLine2 = editorView?.accessibilityRange(forLine: 2)
      let initialLineOfGamma = editorView?.accessibilityLine(for: 11)
      editorView?.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      textClient?.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
      let afterInsertLine0 = editorView?.accessibilityRange(forLine: 0)
      let afterInsertLine2 = editorView?.accessibilityRange(forLine: 2)
      let insertionLineAfterTyping = editorView?.accessibilityInsertionPointLineNumber()
      editorView?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      let insertionLineAfterNewline = editorView?.accessibilityInsertionPointLineNumber()
      let lineCountAfterNewline = editorView?.accessibilityLine(for: 17)
      editorView?.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
      let insertionLineAfterDelete = editorView?.accessibilityInsertionPointLineNumber()
      let finalLine2 = editorView?.accessibilityRange(forLine: 2)

      // Assert
      #expect(editorView != nil)
      #expect(initialLine0 == NSRange(location: 0, length: 6))
      #expect(initialLine1 == NSRange(location: 6, length: 5))
      #expect(initialLine2 == NSRange(location: 11, length: 5))
      #expect(initialLineOfGamma == 2)
      #expect(afterInsertLine0 == NSRange(location: 0, length: 7))
      #expect(afterInsertLine2 == NSRange(location: 12, length: 5))
      #expect(insertionLineAfterTyping == 0)
      #expect(insertionLineAfterNewline == 1)
      #expect(lineCountAfterNewline == 3)
      #expect(insertionLineAfterDelete == 0)
      #expect(finalLine2 == NSRange(location: 12, length: 5))
    }

    @Test func editor_WrappingParagraphAndChangingWidth_UpdatesAccessibilityLineNumbers() {
      // Arrange
      let longParagraph = String(repeating: "word ", count: 24).trimmingCharacters(in: .whitespaces)
      let markdown = "\(longParagraph)\ntail"
      let state = AccessibilityHostState(markdown: markdown, documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 180)
      defer { host.window.orderOut(nil) }
      let editorView = findEditorView(in: host.hosting)
      let tailStart = (longParagraph as NSString).length + 1

      // Act
      let narrowTailLine = editorView?.accessibilityLine(for: tailStart) ?? -1
      let narrowFirstRange = editorView?.accessibilityRange(forLine: 0)
      let narrowSecondRange = editorView?.accessibilityRange(forLine: 1)
      host.window.setContentSize(NSSize(width: 960, height: 320))
      host.hosting.frame = NSRect(x: 0, y: 0, width: 960, height: 320)
      pump(host.hosting)
      let wideTailLine = editorView?.accessibilityLine(for: tailStart) ?? -1
      let wideFirstRange = editorView?.accessibilityRange(forLine: 0)
      let wideTailRange = editorView?.accessibilityRange(forLine: wideTailLine)

      // Assert
      #expect(editorView != nil)
      #expect(narrowTailLine >= 2)
      #expect(narrowFirstRange?.location == 0)
      #expect((narrowFirstRange?.length ?? 0) > 0)
      #expect(narrowSecondRange?.location == narrowFirstRange?.length)
      #expect(wideTailLine < narrowTailLine)
      #expect(wideFirstRange == NSRange(location: 0, length: tailStart))
      #expect(wideTailRange == NSRange(location: tailStart, length: 4))
    }

    @Test func editor_ComposingMarkedText_UpdatesAccessibilityLineRangesAndInsertionLine() {
      // Arrange
      let state = AccessibilityHostState(markdown: "abc\ndef", documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = findEditorView(in: host.hosting)
      let textClient = editorView as? NSTextInputClient
      if let editorView {
        host.window.makeFirstResponder(editorView)
      }
      editorView?.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))

      // Act
      let line1BeforeMarked = editorView?.accessibilityRange(forLine: 1)
      textClient?.setMarkedText(
        "へんかん",
        selectedRange: NSRange(location: 4, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let line0DuringMarked = editorView?.accessibilityRange(forLine: 0)
      let line1DuringMarked = editorView?.accessibilityRange(forLine: 1)
      let caretLineDuringMarked = editorView?.accessibilityInsertionPointLineNumber()
      textClient?.insertText("変換", replacementRange: NSRange(location: NSNotFound, length: 0))
      let line0AfterCommit = editorView?.accessibilityRange(forLine: 0)
      let line1AfterCommit = editorView?.accessibilityRange(forLine: 1)

      // Assert
      #expect(editorView != nil)
      #expect(line1BeforeMarked == NSRange(location: 4, length: 3))
      #expect(line0DuringMarked == NSRange(location: 0, length: 8))
      #expect(line1DuringMarked == NSRange(location: 8, length: 3))
      #expect(caretLineDuringMarked == 0)
      #expect(line0AfterCommit == NSRange(location: 0, length: 6))
      #expect(line1AfterCommit == NSRange(location: 6, length: 3))
    }

    @Test func editor_TypingInLargeDocument_ReusesCachedParagraphLineStarts() {
      // Arrange
      let paragraphCount = 600
      let lines = (0..<paragraphCount).map { String(format: "line-%04d", $0) }
      let markdown = lines.joined(separator: "\n")
      let state = AccessibilityHostState(markdown: markdown, documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = findEditorView(in: host.hosting)
      let textClient = editorView as? NSTextInputClient
      let layout = editorView.flatMap(extractLayout(from:))
      if let editorView {
        host.window.makeFirstResponder(editorView)
      }
      let lastLineStartBeforeEdit = (paragraphCount - 1) * 10
      let initialLastLine = editorView?.accessibilityLine(for: lastLineStartBeforeEdit)

      // Act
      editorView?.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      textClient?.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
      let rebuiltBeforeAX = layout?.lastRebuilt ?? -1
      let lastLineAfterEdit = editorView?.accessibilityLine(for: lastLineStartBeforeEdit + 1)
      let lastRangeAfterEdit = editorView?.accessibilityRange(forLine: paragraphCount - 1)
      let rebuiltAfterAX = layout?.lastRebuilt ?? -1
      let liveCountAfterAX = layout?.liveLayoutCount ?? -1

      // Assert
      #expect(editorView != nil)
      #expect(layout != nil)
      #expect(initialLastLine == paragraphCount - 1)
      #expect(lastLineAfterEdit == paragraphCount - 1)
      #expect(lastRangeAfterEdit == NSRange(location: lastLineStartBeforeEdit + 1, length: 9))
      #expect(rebuiltAfterAX - rebuiltBeforeAX <= 2)
      #expect(liveCountAfterAX <= NoteLayout.liveLimit)
    }

    @Test
    func editor_MultiParagraphMarkedTextWithTrailingLink_ReturnsValidAccessibilityAttributedString()
      throws
    {
      // Arrange
      let state = AccessibilityHostState(
        markdown: "Hello\nWorld\na https://example.com",
        documentID: Self.docID
      )
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      editorView.model.select(
        anchor: TextPosition(paragraph: 0, offset: 3),
        head: TextPosition(paragraph: 1, offset: 0)
      )
      editorView.setMarkedText(
        "あ",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )

      // Act
      let attributed = try #require(
        editorView.accessibilityAttributedString(
          for: NSRange(location: 0, length: editorView.model.linearLength)
        )
      )
      var linkRange = NSRange(location: NSNotFound, length: 0)
      let link =
        attributed.length > 12
        ? attributed.attribute(.link, at: 12, effectiveRange: &linkRange) as? URL
        : nil

      // Assert
      #expect(attributed.string == "HelあWorld\na https://example.com")
      #expect(link == URL(string: "https://example.com"))
      #expect(linkRange == NSRange(location: 12, length: 19))
    }

    private func mount<V: View>(_ view: V, width: CGFloat) -> (
      window: NSWindow, hosting: NSHostingView<V>
    ) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: width, height: 320)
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

    private func extractLayout(from editorView: NSView) -> NoteLayout? {
      for child in Mirror(reflecting: editorView).children where child.label == "layout" {
        if let layout = child.value as? NoteLayout {
          return layout
        }
      }
      return nil
    }
  }
#endif
