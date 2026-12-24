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
  private final class DisplayOptionsHostState {
    // MARK: - Properties

    var markdown: String
    var theme: NoteTheme
    var headingFoldVisibility: HeadingFoldControlVisibility
    var codeFenceMode: CodeFenceDisplayMode
    let session: NotulaEditorSession

    // MARK: - Initialization

    init(
      markdown: String,
      theme: NoteTheme,
      headingFoldVisibility: HeadingFoldControlVisibility,
      codeFenceMode: CodeFenceDisplayMode,
      documentID: UUID
    ) {
      self.markdown = markdown
      self.theme = theme
      self.headingFoldVisibility = headingFoldVisibility
      self.codeFenceMode = codeFenceMode
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct DisplayOptionsHostView: View {
    // MARK: - Properties

    @Bindable var state: DisplayOptionsHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Display Options Editor"
      )
      .editorSession(state.session)
      .noteTheme(state.theme)
      .headingFoldControlVisibility(state.headingFoldVisibility)
      .codeFenceDisplayMode(state.codeFenceMode)
    }
  }
#endif

@MainActor
struct NotulaMarkdownEditorDisplayOptionsTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0B, 0x01))

  // MARK: - Tests

  #if os(macOS)
    @Test func swiftUIModifiers_WhenConfigured_PropagateDisplayOptionsAndTheme() throws {
      // Arrange
      let source = "# Heading\n\n```swift\nlet value = 1\n```\n\nBody"
      let initialTheme = NoteTheme.standard(dark: false, bodySize: 15).with(
        showsLinkUnderline: false,
        headingStyles: [1: HeadingStyle(points: 20, weight: .semibold)],
        blankLineDisplayMode: .fixed(10))
      let state = DisplayOptionsHostState(
        markdown: source,
        theme: initialTheme,
        headingFoldVisibility: .hidden,
        codeFenceMode: .hideWhenInactive,
        documentID: Self.docID)
      let host = mount(DisplayOptionsHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)

      // Act
      let initialFoldVisibility = editorView.headingFoldControlVisibility
      let initialFenceMode = editorView.codeFenceDisplayMode
      let initialBlankHeight = editorView.layout.layout(1).height
      let initialHeadingFoldRect = editorView.layout.headingFoldRect(forParagraph: 0)

      state.headingFoldVisibility = .always
      state.codeFenceMode = .alwaysVisible
      pump(host.hosting)
      let updatedFoldVisibility = editorView.headingFoldControlVisibility
      let updatedFenceMode = editorView.codeFenceDisplayMode
      let updatedHeadingFoldRect = editorView.layout.headingFoldRect(forParagraph: 0)

      // Assert
      #expect(initialFoldVisibility == .hidden)
      #expect(initialFenceMode == .hideWhenInactive)
      #expect(initialBlankHeight == 10)
      #expect(initialHeadingFoldRect == nil)
      #expect(updatedFoldVisibility == .always)
      #expect(updatedFenceMode == .alwaysVisible)
      #expect(updatedHeadingFoldRect != nil)
    }

    @Test func appKitHost_HiddenFoldVisibility_StillAllowsToggleAndCollapsedIndicatorClick() throws
    {
      // Arrange
      let source = "# Section\n\nContent line"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      textView.headingFoldControlVisibility = .hidden

      // Act
      let chevronBeforeFold = textView.layout.headingFoldRect(forParagraph: 0)
      let didFold = textView.toggleHeadingFold(at: 0)
      let isCollapsedAfterToggle = textView.layout.isHeadingCollapsed(
        at: 0, in: textView.model.document)
      let indicatorRect = try #require(
        textView.layout.headingCollapsedIndicatorRect(forParagraph: 0))
      let clickPoint = CGPoint(x: indicatorRect.midX, y: indicatorRect.midY)
      sendMouseEvent(.leftMouseDown, at: clickPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: clickPoint, in: textView, window: window)
      let isCollapsedAfterIndicatorClick = textView.layout.isHeadingCollapsed(
        at: 0, in: textView.model.document)

      // Assert
      #expect(chevronBeforeFold == nil)
      #expect(didFold)
      #expect(isCollapsedAfterToggle)
      #expect(!isCollapsedAfterIndicatorClick)
    }

    @Test func appKitHost_HoverFoldVisibility_ShowsChevronOnlyOnHoveredHeading() {
      // Arrange
      let source = "# Section\n\nContent line"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      textView.headingFoldControlVisibility = .onHoverOrCollapsed
      let headingCaret = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 0))
      let headingPoint = CGPoint(x: headingCaret.minX + 10, y: headingCaret.midY)

      // Act
      let rectBeforeHover = textView.layout.headingFoldRect(forParagraph: 0)
      sendMouseEvent(.mouseMoved, at: headingPoint, in: textView, window: window)
      let rectDuringHover = textView.layout.headingFoldRect(forParagraph: 0)
      sendMouseEvent(.mouseExited, at: CGPoint(x: -10, y: -10), in: textView, window: window)
      let rectAfterExit = textView.layout.headingFoldRect(forParagraph: 0)

      // Assert
      #expect(rectBeforeHover == nil)
      #expect(rectDuringHover != nil)
      #expect(rectAfterExit == nil)
    }

    @Test func appKitHost_SelectionChange_SyncsCompactBlankLinesAndHiddenCodeFences() {
      // Arrange
      let source = "Intro\n\n```swift\nlet n = 1\n```\n\nEnd"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      textView.customTheme = NoteTheme.standard(dark: false, bodySize: 15).with(
        blankLineDisplayMode: .compactBetweenBlocks(8))
      textView.codeFenceDisplayMode = .hideWhenInactive
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      textView.selectionChanged()

      // Act
      let blankHeightWhenUnfocused = textView.layout.layout(1).height
      let closeFenceWhenUnfocused = textView.layout.layout(4).height

      textView.model.setCaret(TextPosition(paragraph: 1, offset: 0))
      textView.selectionChanged()
      let blankHeightWhenFocused = textView.layout.layout(1).height

      textView.model.setCaret(TextPosition(paragraph: 3, offset: 0))
      textView.selectionChanged()
      let closeFenceWhenFocused = textView.layout.layout(4).height
      let blankHeightAfterLeaving = textView.layout.layout(1).height

      // Assert
      #expect(blankHeightWhenUnfocused == 8)
      #expect(closeFenceWhenUnfocused == 6)
      #expect(blankHeightWhenFocused > 12)
      #expect(closeFenceWhenFocused > 6)
      #expect(blankHeightAfterLeaving == 8)
      #expect(textView.model.document.exportMarkdown() == source)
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

    private func sendMouseEvent(
      _ type: NSEvent.EventType,
      at viewPoint: CGPoint,
      in textView: NoteTextView,
      window: NSWindow
    ) {
      let windowPoint = textView.convert(viewPoint, to: nil)
      if type == .mouseExited {
        guard
          let event = NSEvent.enterExitEvent(
            with: .mouseExited,
            location: windowPoint,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            trackingNumber: 0,
            userData: nil)
        else {
          Issue.record("Failed to construct mouseExited NSEvent")
          return
        }
        textView.mouseExited(with: event)
        return
      }
      guard
        let event = NSEvent.mouseEvent(
          with: type,
          location: windowPoint,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1)
      else {
        Issue.record("Failed to construct NSEvent for \(type)")
        return
      }
      switch type {
      case .leftMouseDown:
        textView.mouseDown(with: event)
      case .leftMouseUp:
        textView.mouseUp(with: event)
      case .mouseMoved:
        textView.mouseMoved(with: event)
      default:
        break
      }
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
