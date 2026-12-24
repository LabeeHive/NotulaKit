import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Observation
import SwiftUI
import Testing

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit

  @testable import NotulaKitAppKit

  private typealias CoverageEditorView = NoteTextView
#elseif os(iOS)
  import UIKit

  @testable import NotulaKitUIKit

  private typealias CoverageEditorView = NoteEditorView
#endif

@MainActor
struct CompletionSessionEditorCoverageTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0C, 0x05))

  // MARK: - Tests

  @Test func anchorRect_RealView_ReturnsNonEmptyRectInsideViewWidth() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    let session = Self.session(attaching: mounted.view)
    let match = try #require(session.completion.match(for: [.mention]))

    // Act
    let rect = try #require(session.completion.anchorRect(for: match))

    // Assert
    #expect(rect.height > 0)
    #expect(rect.minX >= 0)
    #expect(rect.maxX <= 480)
  }

  @Test func anchorRect_RealViewWhileComposing_ReturnsNilThenRectAfterCancel() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    let session = Self.session(attaching: mounted.view)
    let match = try #require(session.completion.match(for: [.mention]))
    mounted.view.edit { mounted.view.model.setMarked("あ", selected: 1..<1) }
    let duringComposition = session.completion.anchorRect(for: match)
    mounted.view.edit { mounted.view.model.cancelComposition() }

    // Act
    let afterCancel = session.completion.anchorRect(for: match)

    // Assert
    #expect(duringComposition == nil)
    #expect(afterCancel != nil)
  }

  @Test func apply_RealViewReadOnly_RejectsWithoutMetricsOrDocumentChange() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    let session = Self.session(attaching: mounted.view)
    let match = try #require(session.completion.match(for: [.mention]))
    var metricsCount = 0
    session.onMetrics = { _ in metricsCount += 1 }
    mounted.view.isReadOnly = true

    // Act
    let outcome = session.completion.apply(.text("@alice"), replacing: match)

    // Assert
    #expect(outcome == .rejected(.readOnly))
    #expect(metricsCount == 0)
    #expect(mounted.view.model.document.exportMarkdown() == "Hello @ali")
  }

  @Test func apply_RealViewComposing_RejectsWithoutMetrics() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    let session = Self.session(attaching: mounted.view)
    let match = try #require(session.completion.match(for: [.mention]))
    var metricsCount = 0
    session.onMetrics = { _ in metricsCount += 1 }
    mounted.view.edit { mounted.view.model.setMarked("あ", selected: 1..<1) }
    metricsCount = 0

    // Act
    let outcome = session.completion.apply(.text("@alice"), replacing: match)

    // Assert
    #expect(outcome == .rejected(.composing))
    #expect(metricsCount == 0)
  }

  @Test func apply_RealViewValidMatch_ReportsMetricsExportsAndUndoesInOneStep() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    let session = Self.session(attaching: mounted.view)
    let match = try #require(session.completion.match(for: [.mention]))
    var metricsCount = 0
    session.onMetrics = { _ in metricsCount += 1 }

    // Act
    let outcome = session.completion.apply(.text("@alice"), replacing: match)
    let applied = mounted.view.model.document.exportMarkdown()
    let undo = session.formatting.undo()
    let undone = mounted.view.model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(metricsCount >= 1)
    #expect(applied == "Hello @alice")
    #expect(undo == .applied)
    #expect(undone == "Hello @ali")
  }

  @Test func apply_RealViewMatchAppliedTwice_SecondIsStaleWithoutNewMetrics() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    let session = Self.session(attaching: mounted.view)
    let match = try #require(session.completion.match(for: [.mention]))
    session.completion.apply(.text("@alice"), replacing: match)
    var metricsCount = 0
    session.onMetrics = { _ in metricsCount += 1 }

    // Act
    let second = session.completion.apply(.text("@alice"), replacing: match)

    // Assert
    #expect(second == .rejected(.staleRevision))
    #expect(metricsCount == 0)
  }

  @Test func documentStatistics_RealViewAfterEditAndDetach_FollowsViewLifecycle() throws {
    // Arrange
    let mounted = Self.mount(markdown: "one two")
    let session = Self.session(attaching: mounted.view)
    let before = try #require(session.documentStatistics())
    mounted.view.edit { mounted.view.model.insert(" three") }

    // Act
    let afterEdit = try #require(session.documentStatistics())
    session.detachView(mounted.view)
    let afterDetach = session.documentStatistics()

    // Assert
    #expect(before.wordCount == 2)
    #expect(afterEdit.wordCount == 3)
    #expect(afterDetach == nil)
  }

  @Test func completion_AfterAttachedViewIsDetached_MatchAndApplyAreRejected() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    let session = Self.session(attaching: mounted.view)
    let match = try #require(session.completion.match(for: [.mention]))
    session.detachView(mounted.view)

    // Act
    let newMatch = session.completion.match(for: [.mention])
    let rect = session.completion.anchorRect(for: match)
    let outcome = session.completion.apply(.text("x"), replacing: match)

    // Assert
    #expect(newMatch == nil)
    #expect(rect == nil)
    #expect(outcome == .rejected(.detached))
  }

  // MARK: - Private methods

  private static func session(attaching view: CoverageEditorView) -> NotulaEditorSession {
    let session = NotulaEditorSession(documentID: docID)
    session.attachView(view)
    let last = view.model.document.count - 1
    view.model.setCaret(
      TextPosition(paragraph: last, offset: view.model.document.paragraphs[last].length))
    return session
  }

  #if os(macOS)
    private static func mount(markdown: String) -> (view: CoverageEditorView, retained: NSWindow) {
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 360))
      let view = NoteTextView(markdown: markdown)
      view.isExportingImmediately = true
      scrollView.documentView = view
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
        styleMask: [.titled],
        backing: .buffered,
        defer: false)
      window.contentView = scrollView
      window.layoutIfNeeded()
      view.widthDidChange(scrollView.contentView.bounds.width)
      window.makeFirstResponder(view)
      return (view, window)
    }
  #elseif os(iOS)
    private static func mount(markdown: String) -> (view: CoverageEditorView, retained: UIView) {
      let view = NoteEditorView(markdown: markdown)
      view.frame = CGRect(x: 0, y: 0, width: 480, height: 360)
      view.layoutIfNeeded()
      return (view, view)
    }
  #endif
}

@MainActor
@Observable
private final class SwiftUIHostState {
  // MARK: - Properties

  var markdown: String
  var adapters: [any AttachmentSyntaxAdapterProtocol]
  @ObservationIgnored var writeCount = 0
  let session: NotulaEditorSession

  // MARK: - Initialization

  init(
    markdown: String, adapters: [any AttachmentSyntaxAdapterProtocol] = [], documentID: UUID
  ) {
    self.markdown = markdown
    self.adapters = adapters
    session = NotulaEditorSession(documentID: documentID)
  }
}

private struct SwiftUIHostView: View {
  // MARK: - Properties

  let state: SwiftUIHostState

  var body: some View {
    NotulaMarkdownEditor(
      markdown: Binding(
        get: { state.markdown },
        set: {
          state.markdown = $0
          state.writeCount += 1
        }),
      accessibilityLabel: "Coverage Editor"
    )
    .editorSession(state.session)
    .attachmentAdapters(state.adapters)
  }
}

#if os(macOS)
  @MainActor
  private struct Mounted {
    let state: SwiftUIHostState
    let window: NSWindow
    let hosting: NSHostingView<SwiftUIHostView>
    let view: NoteTextView

    func tearDown() { window.orderOut(nil) }
  }
#elseif os(iOS)
  @MainActor
  private struct Mounted {
    let state: SwiftUIHostState
    let window: UIWindow
    let controller: UIHostingController<SwiftUIHostView>
    let view: NoteEditorView

    func tearDown() {
      window.isHidden = true
      window.rootViewController = nil
    }
  }
#endif

@MainActor
private struct CompletionSessionSwiftUICoverageTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0C, 0x06))
  private static let adapters: [any AttachmentSyntaxAdapterProtocol] = [
    GFMAttachmentSyntaxAdapter(),
    ObsidianAttachmentSyntaxAdapter(),
  ]
  private static let longMarkdown =
    (1...60).map { "line \($0)" }.joined(separator: "\n\n") + "\n\n@ali"

  // MARK: - Tests

  @Test func anchorRect_SwiftUIHostedEditor_MatchesCaretRectOfTriggerStart() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    defer { mounted.tearDown() }
    let match = try #require(mounted.state.session.completion.match(for: [.mention]))
    let caret = mounted.view.layout.caretRect(TextPosition(paragraph: 0, offset: 6))

    // Act
    let rect = try #require(mounted.state.session.completion.anchorRect(for: match))

    // Assert
    #expect(rect == mounted.view.viewRect(forDocumentRect: caret))
    #expect(rect.height > 0)
  }

  @Test func anchorRect_AfterScrollingDown_MovesByTheScrollDistance() throws {
    // Arrange
    let mounted = Self.mount(markdown: Self.longMarkdown)
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let last = mounted.view.model.document.count - 1
    mounted.view.model.setCaret(
      TextPosition(paragraph: last, offset: mounted.view.model.document.paragraphs[last].length))
    let match = try #require(session.completion.match(for: [.mention]))
    let before = try #require(session.completion.anchorRect(for: match))

    // Act
    let scrolled = Self.scroll(mounted, by: 300)
    let after = try #require(session.completion.anchorRect(for: match))

    // Assert
    #expect(scrolled)
    #expect(abs(abs(before.minY - after.minY) - 300) < 1)
    #expect(before.minX == after.minX)
    #expect(before.size == after.size)
  }

  @Test func anchorRect_HeadingSectionFolded_ReturnsNilAndRestoresAfterExpanding() throws {
    // Arrange
    let mounted = Self.mount(markdown: "# Title\n\nbody\n\n@ali")
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let last = mounted.view.model.document.count - 1
    mounted.view.model.setCaret(
      TextPosition(paragraph: last, offset: mounted.view.model.document.paragraphs[last].length))
    let match = try #require(session.completion.match(for: [.mention]))
    let beforeFold = session.completion.anchorRect(for: match)
    session.outline.setCollapsed(true, atParagraphIndex: 0)
    let folded = session.completion.anchorRect(for: match)
    session.outline.setCollapsed(false, atParagraphIndex: 0)

    // Act
    let afterExpand = session.completion.anchorRect(for: match)

    // Assert
    #expect(beforeFold != nil)
    #expect(folded == nil)
    #expect(afterExpand != nil)
  }

  @Test func apply_CancelledPayload_DoesNotExportOrReportMetricsOrChangeMarkdown() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let match = try #require(session.completion.match(for: [.mention]))
    var metricsCount = 0
    session.onMetrics = { _ in metricsCount += 1 }
    let writesBefore = mounted.state.writeCount

    // Act
    let outcome = session.completion.apply(.cancelled, replacing: match)

    // Assert
    #expect(outcome == .rejected(.noChange))
    #expect(metricsCount == 0)
    #expect(mounted.state.writeCount == writesBefore)
    #expect(mounted.state.markdown == "Hello @ali")
    #expect(!session.hasPendingExport)
  }

  @Test(arguments: [
    (EditorInsertionPayload.text(""), EditorCommandRejection.noChange),
    (.markdown(""), .noChange),
    (.declined(fallbackPlainText: nil), .noChange),
    (.declined(fallbackPlainText: ""), .noChange),
    (.link(title: "A", url: ""), .invalidRange),
  ])
  func apply_EmptyPayloadRejectedByOperations_DoesNotReportMetricsOrExport(
    payload: EditorInsertionPayload, rejection: EditorCommandRejection
  ) throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let match = try #require(session.completion.match(for: [.mention]))
    var metricsCount = 0
    session.onMetrics = { _ in metricsCount += 1 }
    let writesBefore = mounted.state.writeCount

    // Act
    let outcome = session.completion.apply(payload, replacing: match)

    // Assert
    #expect(outcome == .rejected(rejection))
    #expect(mounted.state.writeCount == writesBefore)
    #expect(mounted.state.markdown == "Hello @ali")
    #expect(metricsCount == 0)
  }

  @Test func apply_ReadOnlyOrComposing_DoesNotExportOrReportMetrics() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let match = try #require(session.completion.match(for: [.mention]))
    var metricsCount = 0
    session.onMetrics = { _ in metricsCount += 1 }
    let writesBefore = mounted.state.writeCount
    mounted.view.isReadOnly = true
    let readOnly = session.completion.apply(.text("@alice"), replacing: match)
    mounted.view.isReadOnly = false
    mounted.view.edit { mounted.view.model.setMarked("あ", selected: 1..<1) }
    metricsCount = 0

    // Act
    let composing = session.completion.apply(.text("@alice"), replacing: match)

    // Assert
    #expect(readOnly == .rejected(.readOnly))
    #expect(composing == .rejected(.composing))
    #expect(metricsCount == 0)
    #expect(mounted.state.writeCount == writesBefore)
    #expect(mounted.state.markdown == "Hello @ali")
  }

  @Test func apply_ValidMatch_ExportsExactlyOnceWithReplacedMarkdown() throws {
    // Arrange
    let mounted = Self.mount(markdown: "Hello @ali")
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let match = try #require(session.completion.match(for: [.mention]))
    let writesBefore = mounted.state.writeCount

    // Act
    let outcome = session.completion.apply(.text("@alice"), replacing: match)

    // Assert
    #expect(outcome == .applied)
    #expect(mounted.state.writeCount == writesBefore + 1)
    #expect(mounted.state.markdown == "Hello @alice")
    #expect(!session.hasPendingExport)
  }

  @Test func apply_AttachmentWithAdapters_ExportsOnceAndAddsAttachmentBlock() throws {
    // Arrange
    let mounted = Self.mount(markdown: "/im", adapters: Self.adapters)
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let match = try #require(session.completion.match(for: [.slashCommand]))
    let writesBefore = mounted.state.writeCount

    // Act
    let outcome = session.completion.apply(.attachment(source: "![[photo.png]]"), replacing: match)
    let hasAttachment = mounted.view.model.document.paragraphs.contains {
      $0.content.block.kind.isAttachment
    }

    // Assert
    #expect(outcome == .applied)
    #expect(hasAttachment)
    #expect(mounted.state.writeCount == writesBefore + 1)
    #expect(mounted.state.markdown.contains("photo.png"))
  }

  @Test func apply_AttachmentWithoutAdapters_RejectsWithoutExport() throws {
    // Arrange
    let mounted = Self.mount(markdown: "/im")
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let match = try #require(session.completion.match(for: [.slashCommand]))
    let writesBefore = mounted.state.writeCount

    // Act
    let outcome = session.completion.apply(.attachment(source: "![[photo.png]]"), replacing: match)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(mounted.state.writeCount == writesBefore)
    #expect(mounted.state.markdown == "/im")
  }

  @Test func apply_ItemsWithUnparsableAttachment_RejectsWithoutExportOrPartialInsertion() throws {
    // Arrange
    let mounted = Self.mount(markdown: "/im", adapters: Self.adapters)
    defer { mounted.tearDown() }
    let session = mounted.state.session
    let match = try #require(session.completion.match(for: [.slashCommand]))
    let writesBefore = mounted.state.writeCount

    // Act
    let outcome = session.completion.apply(
      .items([.text("lead"), .attachment(source: "broken")]), replacing: match)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(mounted.state.writeCount == writesBefore)
    #expect(mounted.state.markdown == "/im")
  }

  // MARK: - Private methods

  #if os(macOS)
    private static func mount(
      markdown: String, adapters: [any AttachmentSyntaxAdapterProtocol] = []
    ) -> Mounted {
      let state = SwiftUIHostState(markdown: markdown, adapters: adapters, documentID: docID)
      let hosting = NSHostingView(rootView: SwiftUIHostView(state: state))
      hosting.frame = NSRect(x: 0, y: 0, width: 400, height: 360)
      let window = NSWindow(
        contentRect: hosting.frame, styleMask: [.titled, .resizable], backing: .buffered,
        defer: false)
      window.contentView = hosting
      window.layoutIfNeeded()
      pump(hosting)
      guard let view = findEditorView(in: hosting) else {
        preconditionFailure("NoteTextView was not created by NotulaMarkdownEditor")
      }
      let last = view.model.document.count - 1
      view.model.setCaret(
        TextPosition(paragraph: last, offset: view.model.document.paragraphs[last].length))
      pump(hosting)
      return Mounted(state: state, window: window, hosting: hosting, view: view)
    }

    private static func scroll(_ mounted: Mounted, by distance: CGFloat) -> Bool {
      guard let scrollView = mounted.view.enclosingScrollView else { return false }
      let clip = scrollView.contentView
      clip.scroll(to: NSPoint(x: 0, y: clip.bounds.origin.y + distance))
      scrollView.reflectScrolledClipView(clip)
      pump(mounted.hosting)
      return true
    }

    private static func pump(_ view: NSView) {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      view.layoutSubtreeIfNeeded()
    }

    private static func findEditorView(in root: NSView) -> NoteTextView? {
      if let view = root as? NoteTextView { return view }
      if let scrollView = root as? NSScrollView, let view = scrollView.documentView as? NoteTextView
      {
        return view
      }
      for subview in root.subviews {
        if let found = findEditorView(in: subview) { return found }
      }
      return nil
    }
  #elseif os(iOS)
    private static func mount(
      markdown: String, adapters: [any AttachmentSyntaxAdapterProtocol] = []
    ) -> Mounted {
      let state = SwiftUIHostState(markdown: markdown, adapters: adapters, documentID: docID)
      let controller = UIHostingController(rootView: SwiftUIHostView(state: state))
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
      window.rootViewController = controller
      window.makeKeyAndVisible()
      controller.view.frame = window.bounds
      pump(controller.view)
      guard let view = findEditorView(in: controller.view) else {
        preconditionFailure("NoteEditorView was not created by NotulaMarkdownEditor")
      }
      let last = view.model.document.count - 1
      view.model.setCaret(
        TextPosition(paragraph: last, offset: view.model.document.paragraphs[last].length))
      pump(controller.view)
      return Mounted(state: state, window: window, controller: controller, view: view)
    }

    private static func scroll(_ mounted: Mounted, by distance: CGFloat) -> Bool {
      mounted.view.setContentOffset(
        CGPoint(x: 0, y: mounted.view.contentOffset.y + distance), animated: false)
      pump(mounted.controller.view)
      return true
    }

    private static func pump(_ view: UIView) {
      view.setNeedsLayout()
      view.layoutIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      view.layoutIfNeeded()
    }

    private static func findEditorView(in root: UIView) -> NoteEditorView? {
      if let editor = root as? NoteEditorView { return editor }
      for subview in root.subviews {
        if let found = findEditorView(in: subview) { return found }
      }
      return nil
    }
  #endif
}
