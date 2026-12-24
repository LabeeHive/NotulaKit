import Foundation
import NotulaKit
import Observation
import SwiftUI
import Testing

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit

  @testable import NotulaKitAppKit
#elseif os(iOS)
  import UIKit

  @testable import NotulaKitUIKit
#endif

private let placeholderDocumentID = UUID(
  uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0F, 0x02))

@MainActor
@Observable
private final class PlaceholderHostState {
  // MARK: - Properties

  var markdown: String
  var placeholder: String?
  let session: NotulaEditorSession

  // MARK: - Initialization

  init(markdown: String, placeholder: String?) {
    self.markdown = markdown
    self.placeholder = placeholder
    session = NotulaEditorSession(documentID: placeholderDocumentID)
  }
}

private struct PlaceholderHostView: View {
  // MARK: - Properties

  @Bindable var state: PlaceholderHostState

  var body: some View {
    NotulaMarkdownEditor(markdown: $state.markdown, accessibilityLabel: "Placeholder Editor")
      .editorSession(state.session)
      .placeholder(state.placeholder)
  }
}

@MainActor
struct PlaceholderEditorCoverageTests {
  // MARK: - Tests

  #if os(macOS)
    @Test func accessibilityPlaceholder_ConfiguredOnEmptyDocument_ReturnsText() {
      // Arrange
      let view = NoteTextView(markdown: "")

      // Act
      view.placeholder = "Write here"
      let value = view.accessibilityPlaceholderValue()

      // Assert
      #expect(view.placeholder == "Write here")
      #expect(value == "Write here")
    }

    @Test func accessibilityPlaceholder_EmptyStringOrNil_ReturnsNil() {
      // Arrange
      let view = NoteTextView(markdown: "")

      // Act
      let withoutPlaceholder = view.accessibilityPlaceholderValue()
      view.placeholder = ""
      let withEmptyString = view.accessibilityPlaceholderValue()

      // Assert
      #expect(withoutPlaceholder == nil)
      #expect(withEmptyString == nil)
    }

    @Test func accessibilityPlaceholder_NonEmptyDocument_ReturnsNil() {
      // Arrange
      let view = NoteTextView(markdown: "Hello")

      // Act
      view.placeholder = "Write here"
      let value = view.accessibilityPlaceholderValue()

      // Assert
      #expect(value == nil)
    }

    @Test func accessibilityPlaceholder_TypedThenUndone_FollowsDocumentEmptiness() {
      // Arrange
      let view = NoteTextView(markdown: "")
      view.placeholder = "Write here"

      // Act
      view.edit { view.model.insert("x") }
      let afterTyping = view.accessibilityPlaceholderValue()
      view.edit { view.model.undo() }
      let afterUndo = view.accessibilityPlaceholderValue()

      // Assert
      #expect(afterTyping == nil)
      #expect(afterUndo == "Write here")
    }

    @Test func placeholder_ReadOnlyEmptyDocument_StillShows() {
      // Arrange
      let view = NoteTextView(markdown: "")
      view.isReadOnly = true

      // Act
      view.placeholder = "Nothing here"

      // Assert
      #expect(view.layout.isShowingPlaceholder)
      #expect(view.accessibilityPlaceholderValue() == "Nothing here")
    }

    @Test func placeholder_SameValueAssignedTwice_KeepsValue() {
      // Arrange
      let view = NoteTextView(markdown: "")

      // Act
      view.placeholder = "Same"
      view.placeholder = "Same"

      // Assert
      #expect(view.placeholder == "Same")
      #expect(view.layout.placeholder == "Same")
    }

    @Test func swiftUIPlaceholder_SetThenCleared_ReachesNoteTextView() throws {
      // Arrange
      let state = PlaceholderHostState(markdown: "", placeholder: "From SwiftUI")
      let hosting = NSHostingView(rootView: PlaceholderHostView(state: state))
      hosting.frame = NSRect(x: 0, y: 0, width: 400, height: 360)
      let window = NSWindow(
        contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
      window.contentView = hosting
      defer { window.orderOut(nil) }
      pump(hosting)
      let view = try #require(findTextView(in: hosting))

      // Act
      let initial = view.placeholder
      state.placeholder = nil
      pump(hosting)
      let cleared = view.placeholder

      // Assert
      #expect(initial == "From SwiftUI")
      #expect(cleared == nil)
      #expect(!view.layout.isShowingPlaceholder)
    }

    @Test func sessionStatistics_DetachedAndReattached_ResetsAndRecomputes() {
      // Arrange
      let session = NotulaEditorSession(documentID: placeholderDocumentID)
      let first = NoteTextView(markdown: "one two")
      let second = NoteTextView(markdown: "alpha beta gamma")

      // Act
      let beforeAttach = session.documentStatistics()
      session.attachView(first)
      let attached = session.documentStatistics()
      session.detachView(first)
      let afterDetach = session.documentStatistics()
      session.attachView(second)
      let reattached = session.documentStatistics()
      session.detachView(second)

      // Assert
      #expect(beforeAttach == nil)
      #expect(attached?.wordCount == 2)
      #expect(afterDetach == nil)
      #expect(reattached?.wordCount == 3)
      #expect(!session.isAttached)
    }

    @Test func sessionStatistics_SecondViewWhileAttached_TakesOverAfterDetach() {
      // Arrange
      let session = NotulaEditorSession(documentID: placeholderDocumentID)
      let first = NoteTextView(markdown: "one two")
      let second = NoteTextView(markdown: "alpha beta gamma")
      session.attachView(first)

      // Act
      session.attachView(second)
      let whileFirstActive = session.documentStatistics()
      session.detachView(first)
      let afterFirstDetached = session.documentStatistics()
      session.detachView(second)

      // Assert
      #expect(whileFirstActive?.wordCount == 2)
      #expect(afterFirstDetached?.wordCount == 3)
    }

  #elseif os(iOS)
    @Test func accessibilityHint_PlaceholderConfiguredOnEmptyDocument_UsesPlaceholder() {
      // Arrange
      let view = NoteEditorView(markdown: "")
      let fallbackHint = view.accessibilityHint

      // Act
      view.placeholder = "Write here"
      let hintWithPlaceholder = view.accessibilityHint
      view.placeholder = nil
      let hintAfterClearing = view.accessibilityHint

      // Assert
      #expect(fallbackHint != nil)
      #expect(hintWithPlaceholder == "Write here")
      #expect(hintAfterClearing == fallbackHint)
    }

    @Test func accessibilityHint_EmptyStringPlaceholder_KeepsFallbackHint() {
      // Arrange
      let view = NoteEditorView(markdown: "")
      let fallbackHint = view.accessibilityHint

      // Act
      view.placeholder = ""
      let hint = view.accessibilityHint

      // Assert
      #expect(hint == fallbackHint)
    }

    @Test func accessibilityHint_NonEmptyDocument_KeepsFallbackHint() {
      // Arrange
      let view = NoteEditorView(markdown: "Hello")
      let fallbackHint = view.accessibilityHint

      // Act
      view.placeholder = "Write here"
      let hint = view.accessibilityHint

      // Assert
      #expect(hint == fallbackHint)
    }

    @Test func accessibilityHint_TypedThenUndone_FollowsDocumentEmptiness() {
      // Arrange
      let view = NoteEditorView(markdown: "")
      let fallbackHint = view.accessibilityHint
      view.placeholder = "Write here"

      // Act
      view.edit { view.model.insert("x") }
      let afterTyping = view.accessibilityHint
      view.edit { view.model.undo() }
      let afterUndo = view.accessibilityHint

      // Assert
      #expect(afterTyping == fallbackHint)
      #expect(afterUndo == "Write here")
    }

    @Test func accessibilityHint_ComposingOnEmptyDocument_ReturnsToFallback() {
      // Arrange
      let view = NoteEditorView(markdown: "")
      let fallbackHint = view.accessibilityHint
      view.placeholder = "Write here"

      // Act
      view.edit { view.model.setMarked("あ", selected: 1..<1) }
      let whileComposing = view.accessibilityHint
      view.edit { view.model.cancelComposition() }
      let afterCancel = view.accessibilityHint

      // Assert
      #expect(whileComposing == fallbackHint)
      #expect(afterCancel == "Write here")
    }

    @Test func accessibilityHint_HostCustomHint_IsPreservedAcrossPlaceholderChanges() {
      // Arrange
      let view = NoteEditorView(markdown: "")
      view.accessibilityHint = "Custom hint"

      // Act
      view.placeholder = "Write here"
      let withPlaceholder = view.accessibilityHint
      view.edit { view.model.insert("x") }
      let afterTyping = view.accessibilityHint

      // Assert
      #expect(withPlaceholder == "Custom hint")
      #expect(afterTyping == "Custom hint")
    }

    @Test func placeholder_SameValueAssignedTwice_KeepsValue() {
      // Arrange
      let view = NoteEditorView(markdown: "")

      // Act
      view.placeholder = "Same"
      view.placeholder = "Same"

      // Assert
      #expect(view.placeholder == "Same")
      #expect(view.layout.isShowingPlaceholder)
    }

    @Test func accessibilityHint_CustomLocalization_IsCachedAsFallbackAfterPlaceholderClears() {
      // Arrange
      let view = NoteEditorView(markdown: "")
      view.localization = .custom { key, _ in
        key == "editor.accessibility.hint" ? "Localized hint" : nil
      }

      // Act
      let initialHint = view.accessibilityHint
      view.placeholder = "Write here"
      let withPlaceholder = view.accessibilityHint
      view.placeholder = nil
      let afterClearing = view.accessibilityHint

      // Assert
      #expect(initialHint == "Localized hint")
      #expect(withPlaceholder == "Write here")
      #expect(afterClearing == "Localized hint")
    }

    @Test func swiftUIPlaceholder_SetThenCleared_ReachesNoteEditorView() throws {
      // Arrange
      let state = PlaceholderHostState(markdown: "", placeholder: "From SwiftUI")
      let controller = UIHostingController(rootView: PlaceholderHostView(state: state))
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
      window.rootViewController = controller
      window.makeKeyAndVisible()
      controller.view.frame = window.bounds
      defer {
        window.isHidden = true
        window.rootViewController = nil
      }
      pump(controller.view)
      let view = try #require(findEditorView(in: controller.view))
      let fallbackHint = "Editable text area"

      // Act
      let initial = view.placeholder
      let initialHint = view.accessibilityHint
      state.placeholder = nil
      pump(controller.view)
      let cleared = view.placeholder
      let clearedHint = view.accessibilityHint

      // Assert
      #expect(initial == "From SwiftUI")
      #expect(initialHint == "From SwiftUI")
      #expect(cleared == nil)
      #expect(!view.layout.isShowingPlaceholder)
      #expect(clearedHint == fallbackHint)
    }

    @Test func sessionStatistics_DetachedAndReattached_ResetsAndRecomputes() {
      // Arrange
      let session = NotulaEditorSession(documentID: placeholderDocumentID)
      let first = NoteEditorView(markdown: "one two")
      let second = NoteEditorView(markdown: "alpha beta gamma")

      // Act
      let beforeAttach = session.documentStatistics()
      session.attachView(first)
      let attached = session.documentStatistics()
      session.detachView(first)
      let afterDetach = session.documentStatistics()
      session.attachView(second)
      let reattached = session.documentStatistics()
      session.detachView(second)

      // Assert
      #expect(beforeAttach == nil)
      #expect(attached?.wordCount == 2)
      #expect(afterDetach == nil)
      #expect(reattached?.wordCount == 3)
      #expect(!session.isAttached)
    }

    @Test func sessionStatistics_SecondViewWhileAttached_TakesOverAfterDetach() {
      // Arrange
      let session = NotulaEditorSession(documentID: placeholderDocumentID)
      let first = NoteEditorView(markdown: "one two")
      let second = NoteEditorView(markdown: "alpha beta gamma")
      session.attachView(first)

      // Act
      session.attachView(second)
      let whileFirstActive = session.documentStatistics()
      session.detachView(first)
      let afterFirstDetached = session.documentStatistics()
      session.detachView(second)

      // Assert
      #expect(whileFirstActive?.wordCount == 2)
      #expect(afterFirstDetached?.wordCount == 3)
    }

  #endif

  // MARK: - Private methods

  #if os(macOS)
    private func pump(_ view: NSView) {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      view.layoutSubtreeIfNeeded()
    }

    private func findTextView(in root: NSView) -> NoteTextView? {
      if let view = root as? NoteTextView { return view }
      if let scrollView = root as? NSScrollView, let view = scrollView.documentView as? NoteTextView
      {
        return view
      }
      for subview in root.subviews {
        if let found = findTextView(in: subview) { return found }
      }
      return nil
    }
  #elseif os(iOS)
    private func pump(_ view: UIView) {
      view.setNeedsLayout()
      view.layoutIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      view.layoutIfNeeded()
    }

    private func findEditorView(in root: UIView) -> NoteEditorView? {
      if let editor = root as? NoteEditorView { return editor }
      for subview in root.subviews {
        if let found = findEditorView(in: subview) { return found }
      }
      return nil
    }
  #endif
}
