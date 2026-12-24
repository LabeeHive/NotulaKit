#if os(macOS)
  import AppKit
  import Foundation
  import NotulaKit
  import Observation
  import SwiftUI
  import Testing

  @testable import NotulaKitAppKit
  @testable import NotulaKitEditor

  @MainActor
  @Observable
  private final class SessionSwitchState {
    var activeIndex = 0
    var markdownA: String
    var markdownB: String
    var sessionA: NotulaEditorSession
    var sessionB: NotulaEditorSession
    var usesSession = true
    var revision = 0

    var activeSession: NotulaEditorSession? {
      guard usesSession else { return nil }
      return activeIndex == 0 ? sessionA : sessionB
    }

    init(markdownA: String, markdownB: String, idA: UUID, idB: UUID) {
      self.markdownA = markdownA
      self.markdownB = markdownB
      sessionA = NotulaEditorSession(documentID: idA)
      sessionB = NotulaEditorSession(documentID: idB)
    }
  }

  private struct SessionSwitchHostView: View {
    @Bindable var state: SessionSwitchState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: state.activeIndex == 0 ? $state.markdownA : $state.markdownB,
        accessibilityLabel: "Editor"
      )
      .editorSession(state.activeSession)
      .attachmentRevision(state.revision)
    }
  }

  private struct DualEditorHostView: View {
    @Bindable var state: SessionSwitchState

    var body: some View {
      HStack {
        NotulaMarkdownEditor(markdown: $state.markdownA, accessibilityLabel: "Editor A")
          .editorSession(state.sessionA)
        NotulaMarkdownEditor(markdown: $state.markdownB, accessibilityLabel: "Editor B")
          .editorSession(state.sessionB)
      }
    }
  }

  @MainActor
  struct NotulaMarkdownEditorSessionSwitchingTests {
    private static let idA = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x03, 0x01))
    private static let idB = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x03, 0x02))

    @Test func editor_SwitchingDocumentsABA_IsolatesSearchEditAndStaleInsertion() {
      // Arrange
      let state = SessionSwitchState(
        markdownA: "Alpha", markdownB: "Bravo", idA: Self.idA, idB: Self.idB)
      let host = mount(SessionSwitchHostView(state: state))
      defer { host.window.orderOut(nil) }

      // Act
      let initiallyAttachedA = state.sessionA.isAttached
      let initiallyAttachedB = state.sessionB.isAttached
      let anchorA = state.sessionA.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))

      state.activeIndex = 1
      pump(host.hosting)

      let attachedAAfterB = state.sessionA.isAttached
      let attachedBAfterB = state.sessionB.isAttached
      let searchBravoViaA = state.sessionA.search.search("Bravo").count
      let searchBravoViaB = state.sessionB.search.search("Bravo").count
      let staleApplyOutcome = anchorA.map {
        state.sessionA.insertion.apply(.text("OLD-"), at: $0)
      }
      let markdownBAfterStaleApply = state.markdownB

      let anchorB = state.sessionB.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
      let applyOnBOutcome = anchorB.map {
        state.sessionB.insertion.apply(.text("NEW-"), at: $0)
      }
      let markdownAAfterBEdit = state.markdownA
      let markdownBAfterBEdit = state.markdownB

      state.activeIndex = 0
      pump(host.hosting)

      let attachedAAfterReturn = state.sessionA.isAttached
      let attachedBAfterReturn = state.sessionB.isAttached
      let searchAlphaViaA = state.sessionA.search.search("Alpha").count
      let searchAlphaViaB = state.sessionB.search.search("Alpha").count
      let staleBOutcome = anchorB.map {
        state.sessionB.insertion.apply(.text("STALE-"), at: $0)
      }
      let anchorAReturn = state.sessionA.insertion.capture(
        at: TextPosition(paragraph: 0, offset: 0))
      let applyOnAReturnOutcome = anchorAReturn.map {
        state.sessionA.insertion.apply(.text("BACK-"), at: $0)
      }

      // Assert
      #expect(initiallyAttachedA)
      #expect(!initiallyAttachedB)
      #expect(!attachedAAfterB)
      #expect(attachedBAfterB)
      #expect(searchBravoViaA == 0)
      #expect(searchBravoViaB == 1)
      #expect(staleApplyOutcome == .rejected(.detached))
      #expect(markdownBAfterStaleApply == "Bravo")
      #expect(applyOnBOutcome == .applied)
      #expect(markdownAAfterBEdit == "Alpha")
      #expect(markdownBAfterBEdit == "NEW-Bravo")
      #expect(attachedAAfterReturn)
      #expect(!attachedBAfterReturn)
      #expect(searchAlphaViaA == 1)
      #expect(searchAlphaViaB == 0)
      #expect(staleBOutcome == .rejected(.detached))
      #expect(applyOnAReturnOutcome == .applied)
      #expect(state.markdownA == "BACK-Alpha")
      #expect(state.markdownB == "NEW-Bravo")
    }

    @Test func editor_SwitchingDocumentsWithIdenticalContent_IsolatesBindingsAndHistory() {
      // Arrange
      let state = SessionSwitchState(
        markdownA: "Same text", markdownB: "Same text", idA: Self.idA, idB: Self.idB)
      let host = mount(SessionSwitchHostView(state: state))
      defer { host.window.orderOut(nil) }

      // Act
      let anchorA = state.sessionA.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
      let editAOutcome = anchorA.map { state.sessionA.insertion.apply(.text("A:"), at: $0) }
      state.activeIndex = 1
      pump(host.hosting)
      let undoOnB = state.sessionB.formatting.undo()
      let anchorB = state.sessionB.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
      let editBOutcome = anchorB.map { state.sessionB.insertion.apply(.text("B:"), at: $0) }

      // Assert
      #expect(editAOutcome == .applied)
      #expect(!state.sessionA.isAttached)
      #expect(state.sessionB.isAttached)
      #expect(undoOnB == .rejected(.noChange))
      #expect(editBOutcome == .applied)
      #expect(state.markdownA == "A:Same text")
      #expect(state.markdownB == "B:Same text")
    }

    @Test func editor_TwoSimultaneousEditors_TargetIndependentDocuments() {
      // Arrange
      let state = SessionSwitchState(
        markdownA: "Alpha", markdownB: "Bravo", idA: Self.idA, idB: Self.idB)
      let host = mount(DualEditorHostView(state: state))
      defer { host.window.orderOut(nil) }

      // Act
      let alphaMatchesInA = state.sessionA.search.search("Alpha").count
      let bravoMatchesInA = state.sessionA.search.search("Bravo").count
      let bravoMatchesInB = state.sessionB.search.search("Bravo").count
      let anchorA = state.sessionA.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
      let anchorB = state.sessionB.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
      let editA = anchorA.map { state.sessionA.insertion.apply(.text("1-"), at: $0) }
      let editB = anchorB.map { state.sessionB.insertion.apply(.text("2-"), at: $0) }

      // Assert
      #expect(state.sessionA.isAttached)
      #expect(state.sessionB.isAttached)
      #expect(alphaMatchesInA == 1)
      #expect(bravoMatchesInA == 0)
      #expect(bravoMatchesInB == 1)
      #expect(editA == .applied)
      #expect(editB == .applied)
      #expect(state.markdownA == "1-Alpha")
      #expect(state.markdownB == "2-Bravo")
    }

    @Test func editor_NormalRedrawWithSameSession_PreservesViewAndHistory() {
      // Arrange
      let state = SessionSwitchState(
        markdownA: "Alpha", markdownB: "Bravo", idA: Self.idA, idB: Self.idB)
      let host = mount(SessionSwitchHostView(state: state))
      defer { host.window.orderOut(nil) }
      let viewBefore = findDocumentView(in: host.hosting).map(ObjectIdentifier.init)

      // Act
      let anchor = state.sessionA.insertion.capture(at: TextPosition(paragraph: 0, offset: 0))
      _ = anchor.map { state.sessionA.insertion.apply(.text("X"), at: $0) }
      state.revision += 1
      pump(host.hosting)
      let viewAfter = findDocumentView(in: host.hosting).map(ObjectIdentifier.init)
      let undoOutcome = state.sessionA.formatting.undo()

      // Assert
      #expect(viewBefore != nil)
      #expect(viewBefore == viewAfter)
      #expect(state.sessionA.isAttached)
      #expect(undoOutcome == .applied)
      #expect(state.markdownA == "Alpha")
    }

    @Test func editor_TogglingSessionPresence_DetachesAndReattachesCleanly() {
      // Arrange
      let state = SessionSwitchState(
        markdownA: "Alpha", markdownB: "Bravo", idA: Self.idA, idB: Self.idB)
      let host = mount(SessionSwitchHostView(state: state))
      defer { host.window.orderOut(nil) }

      // Act
      let initiallyAttached = state.sessionA.isAttached
      state.usesSession = false
      pump(host.hosting)
      let attachedWhenNil = state.sessionA.isAttached
      let searchWhenNil = state.sessionA.search.search("Alpha").count
      state.usesSession = true
      pump(host.hosting)
      let attachedAfterRestore = state.sessionA.isAttached
      let searchAfterRestore = state.sessionA.search.search("Alpha").count

      // Assert
      #expect(initiallyAttached)
      #expect(!attachedWhenNil)
      #expect(searchWhenNil == 0)
      #expect(attachedAfterRestore)
      #expect(searchAfterRestore == 1)
    }

    @Test
    func session_AttachingNewViewBeforeDetachingOldView_StaysAttachedAndRoutesCommandsToNewView() {
      // Arrange
      let session = NotulaEditorSession(documentID: Self.idA)
      let oldView = NoteTextView(markdown: "Old")
      let newView = NoteTextView(markdown: "New")
      session.attachView(oldView)

      // Act
      session.attachView(newView)
      session.detachView(oldView)
      let isAttachedAfterOldDetach = session.isAttached
      newView.model.selectAll()
      let toggleOutcome = session.formatting.toggle(.bold)
      let isNewViewBold = newView.model.document.paragraphs[0].content.isCovered(0..<3, by: .bold)
      let isOldViewUnchanged = oldView.model.document.paragraphs[0].content.spans.isEmpty

      // Assert
      #expect(isAttachedAfterOldDetach)
      #expect(toggleOutcome == .applied)
      #expect(isNewViewBold)
      #expect(isOldViewUnchanged)
    }

    @Test
    func session_PendingHostsLifoPromotionEarlyDetachAndDedup_RoutesToExpectedView() {
      // Arrange
      let session = NotulaEditorSession(documentID: Self.idA)
      let viewA = NoteTextView(markdown: "AAA")
      let viewB = NoteTextView(markdown: "BBB")
      let viewC = NoteTextView(markdown: "CCC")

      // Act
      session.attachView(viewA)
      session.attachView(viewB)
      session.attachView(viewC)
      session.detachView(viewA)
      let isAttachedOnC = session.isAttached
      viewC.model.selectAll()
      let boldOnC = session.formatting.toggle(.bold)
      session.detachView(viewC)
      let isAttachedOnB = session.isAttached
      viewB.model.selectAll()
      let boldOnB = session.formatting.toggle(.bold)
      session.detachView(viewB)
      let isAttachedAfterAllDetached = session.isAttached

      session.attachView(viewA)
      session.attachView(viewB)
      session.detachView(viewB)
      let isAttachedWhileAStillActive = session.isAttached
      session.detachView(viewA)
      let isAttachedAfterEarlyPendingDetach = session.isAttached

      session.attachView(viewA)
      session.attachView(viewA)
      session.attachView(viewB)
      session.attachView(viewB)
      session.detachView(viewA)
      let isAttachedAfterDedupPromote = session.isAttached
      session.detachView(viewB)
      let isAttachedAfterDedupDetach = session.isAttached

      // Assert
      #expect(isAttachedOnC)
      #expect(boldOnC == .applied)
      #expect(viewC.model.document.paragraphs[0].content.isCovered(0..<3, by: .bold))
      #expect(isAttachedOnB)
      #expect(boldOnB == .applied)
      #expect(viewB.model.document.paragraphs[0].content.isCovered(0..<3, by: .bold))
      #expect(viewA.model.document.paragraphs[0].content.spans.isEmpty)
      #expect(!isAttachedAfterAllDetached)
      #expect(isAttachedWhileAStillActive)
      #expect(!isAttachedAfterEarlyPendingDetach)
      #expect(isAttachedAfterDedupPromote)
      #expect(!isAttachedAfterDedupDetach)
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

    private func findDocumentView(in root: NSView) -> NSView? {
      if let scrollView = root as? NSScrollView, let doc = scrollView.documentView {
        return doc
      }
      for subview in root.subviews {
        if let found = findDocumentView(in: subview) {
          return found
        }
      }
      return nil
    }
  }
#endif
