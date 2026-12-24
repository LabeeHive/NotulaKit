import CoreGraphics
import Foundation
import NotulaKit
import Testing

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit
  import Observation
  import SwiftUI

  @testable import NotulaKitAppKit

  @MainActor
  @Observable
  private final class ErgonomicsHostState {
    // MARK: - Properties

    var markdown: String
    var placeholder: String?
    let session: NotulaEditorSession

    // MARK: - Initialization

    init(markdown: String, placeholder: String?, documentID: UUID) {
      self.markdown = markdown
      self.placeholder = placeholder
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct ErgonomicsHostView: View {
    // MARK: - Properties

    @Bindable var state: ErgonomicsHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Ergonomics Editor"
      )
      .editorSession(state.session)
      .placeholder(state.placeholder)
    }
  }
#endif

@MainActor
struct NotulaMarkdownEditorErgonomicsTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0F, 0x01))

  // MARK: - Tests

  #if os(macOS)
    @Test func swiftUIPlaceholder_WhenConfiguredAndUpdated_PropagatesToAppKitAndVoiceOver() throws {
      // Arrange
      let state = ErgonomicsHostState(
        markdown: "", placeholder: "Type something...", documentID: Self.docID)
      let host = mount(ErgonomicsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)

      // Act
      let initialPlaceholder = editorView.placeholder
      let initialAccessibilityPlaceholder = editorView.accessibilityPlaceholderValue()
      let initialShowing = editorView.layout.isShowingPlaceholder

      editorView.model.setMarked("あ", selected: 1..<1)
      let showingDuringIME = editorView.layout.isShowingPlaceholder
      let accessibilityDuringIME = editorView.accessibilityPlaceholderValue()
      editorView.model.cancelComposition()

      editorView.edit { editorView.model.setBlock { _ in BlockStyle(kind: .heading(level: 1)) } }
      let accessibilityOnEmptyHeading = editorView.accessibilityPlaceholderValue()
      editorView.edit { editorView.model.setBlock { _ in BlockStyle(kind: .paragraph) } }

      state.placeholder = "Updated placeholder"
      pump(host.hosting)
      let updatedPlaceholder = editorView.placeholder
      let updatedAccessibilityPlaceholder = editorView.accessibilityPlaceholderValue()

      state.placeholder = nil
      pump(host.hosting)
      let clearedShowing = editorView.layout.isShowingPlaceholder
      let clearedAccessibilityPlaceholder = editorView.accessibilityPlaceholderValue()

      // Assert
      #expect(initialPlaceholder == "Type something...")
      #expect(initialAccessibilityPlaceholder == "Type something...")
      #expect(initialShowing)
      #expect(!showingDuringIME)
      #expect(accessibilityDuringIME == nil)
      #expect(accessibilityOnEmptyHeading == nil)
      #expect(updatedPlaceholder == "Updated placeholder")
      #expect(updatedAccessibilityPlaceholder == "Updated placeholder")
      #expect(!clearedShowing)
      #expect(clearedAccessibilityPlaceholder == nil)
    }

    @Test func sessionStatisticsAndCompletion_AttachedEditedAndDetached_WorkWithUndoAndGuards()
      throws
    {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "Hello @ali")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      let detachedStats = session.documentStatistics()
      let detachedMatch = session.completion.match(for: [.mention])
      session.attachView(textView)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 10))

      // Act
      let initialStats = try #require(session.documentStatistics())
      let match = try #require(session.completion.match(for: [.mention]))
      let anchorRect = try #require(session.completion.anchorRect(for: match))

      textView.isReadOnly = true
      let readOnlyApply = session.completion.apply(.text("@alice"), replacing: match)
      textView.isReadOnly = false

      textView.model.setMarked("あ", selected: 1..<1)
      let rectDuringIME = session.completion.anchorRect(for: match)
      let composingApply = session.completion.apply(.text("@alice"), replacing: match)
      textView.model.cancelComposition()

      let applied = session.completion.apply(.text("@alice"), replacing: match)
      let staleRect = session.completion.anchorRect(for: match)
      var staleMetricsCount = 0
      session.onMetrics = { _ in staleMetricsCount += 1 }
      let staleApply = session.completion.apply(.text("stale"), replacing: match)
      session.onMetrics = nil
      let statsAfterApply = try #require(session.documentStatistics())
      let markdownAfterApply = textView.model.document.exportMarkdown()

      let undoOutcome = session.formatting.undo()
      let markdownAfterUndo = textView.model.document.exportMarkdown()

      session.detachView(textView)
      let detachedApply = session.completion.apply(.text("x"), replacing: match)

      // Assert
      #expect(detachedStats == nil)
      #expect(detachedMatch == nil)
      #expect(initialStats.characterCount == 10)
      #expect(initialStats.wordCount == 2)
      #expect(match.query == "ali")
      #expect(anchorRect.height > 0)
      #expect(rectDuringIME == nil)
      #expect(readOnlyApply == .rejected(.readOnly))
      #expect(composingApply == .rejected(.composing))
      #expect(applied == .applied)
      #expect(staleRect == nil)
      #expect(staleApply == .rejected(.staleRevision))
      #expect(staleMetricsCount == 0)
      #expect(statsAfterApply.characterCount == 12)
      #expect(markdownAfterApply == "Hello @alice")
      #expect(undoOutcome == .applied)
      #expect(markdownAfterUndo == "Hello @ali")
      #expect(detachedApply == .rejected(.detached))
    }

    // MARK: - Private methods

    private func makeMountedTextView(markdown: String) -> (window: NSWindow, textView: NoteTextView)
    {
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 360))
      let textView = NoteTextView(markdown: markdown)
      textView.isExportingImmediately = true
      scrollView.documentView = textView
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
        styleMask: [.titled],
        backing: .buffered,
        defer: false)
      window.contentView = scrollView
      window.layoutIfNeeded()
      textView.widthDidChange(scrollView.contentView.bounds.width)
      window.makeFirstResponder(textView)
      return (window, textView)
    }

    private func mount<V: View>(_ view: V) -> (window: NSWindow, hosting: NSHostingView<V>) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 400, height: 360)
      let window = NSWindow(
        contentRect: hosting.frame,
        styleMask: [.titled, .resizable],
        backing: .buffered,
        defer: false)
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
  #endif
}
