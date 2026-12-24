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
      let trackingCountInHoverMode = textView.trackingAreas.count
      sendMouseEvent(.mouseMoved, at: headingPoint, in: textView, window: window)
      let rectDuringHover = textView.layout.headingFoldRect(forParagraph: 0)
      sendMouseEvent(.mouseExited, at: CGPoint(x: -10, y: -10), in: textView, window: window)
      let rectAfterExit = textView.layout.headingFoldRect(forParagraph: 0)
      textView.headingFoldControlVisibility = .always
      let trackingCountInAlwaysMode = textView.trackingAreas.count

      // Assert
      #expect(rectBeforeHover == nil)
      #expect(trackingCountInHoverMode > 0)
      #expect(rectDuringHover != nil)
      #expect(rectAfterExit == nil)
      #expect(trackingCountInAlwaysMode == 0)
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
      let blankSpanWhenUnfocused = textView.layout.top(of: 2) - textView.layout.top(of: 1)
      let closeFenceSpanWhenUnfocused = textView.layout.top(of: 5) - textView.layout.top(of: 4)
      let genBeforeFocusBlank = textView.layout.appearanceGeneration
      let totalHeightWhenUnfocused = textView.layout.totalHeight

      textView.model.setCaret(TextPosition(paragraph: 1, offset: 0))
      textView.selectionChanged()
      let blankSpanWhenFocused = textView.layout.top(of: 2) - textView.layout.top(of: 1)
      let genAfterFocusBlank = textView.layout.appearanceGeneration
      let totalHeightWhenFocusedBlank = textView.layout.totalHeight

      textView.model.setCaret(TextPosition(paragraph: 3, offset: 0))
      textView.selectionChanged()
      let closeFenceSpanWhenFocused = textView.layout.top(of: 5) - textView.layout.top(of: 4)
      let blankSpanAfterLeaving = textView.layout.top(of: 2) - textView.layout.top(of: 1)

      // Assert
      #expect(blankSpanWhenUnfocused == 8)
      #expect(closeFenceSpanWhenUnfocused == 6)
      #expect(genAfterFocusBlank > genBeforeFocusBlank)
      #expect(totalHeightWhenFocusedBlank > totalHeightWhenUnfocused)
      #expect(blankSpanWhenFocused > 12)
      #expect(closeFenceSpanWhenFocused > 6)
      #expect(blankSpanAfterLeaving == 8)
      #expect(textView.model.document.exportMarkdown() == source)
    }

    @Test func appKitHost_ThemeChangeAndHoverReset_InvalidatesAccessibilityCacheAndClearsHover()
      throws
    {
      // Arrange
      let source = "# Heading Title With Enough Words To Wrap At Larger Font Sizes\n\nBody text"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      textView.headingFoldControlVisibility = .onHoverOrCollapsed
      let headingCaret = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 0))
      let headingPoint = CGPoint(x: headingCaret.minX + 10, y: headingCaret.midY)
      let bodyLinearStart = textView.model.linearStart(of: 2)

      // Act
      let initialBodyLineNumber = textView.accessibilityLine(for: bodyLinearStart)
      let initialAttributed = try #require(
        textView.accessibilityAttributedString(for: NSRange(location: 0, length: 7)))
      let initialFontDict = try #require(
        initialAttributed.attribute(.accessibilityFont, at: 0, effectiveRange: nil)
          as? [NSAccessibility.FontAttributeKey: Any])
      let initialFontSize = try #require(initialFontDict[.fontSize] as? CGFloat)
      let initialGeneration = textView.layout.appearanceGeneration

      textView.customTheme = NoteTheme.standard(dark: false, bodySize: 15).with(
        headingStyles: [1: HeadingStyle(points: 42, weight: .light)])
      let updatedGeneration = textView.layout.appearanceGeneration
      let updatedBodyLineNumber = textView.accessibilityLine(for: bodyLinearStart)
      let updatedAttributed = try #require(
        textView.accessibilityAttributedString(for: NSRange(location: 0, length: 7)))
      let updatedFontDict = try #require(
        updatedAttributed.attribute(.accessibilityFont, at: 0, effectiveRange: nil)
          as? [NSAccessibility.FontAttributeKey: Any])
      let updatedFontSize = try #require(updatedFontDict[.fontSize] as? CGFloat)

      sendMouseEvent(.mouseMoved, at: headingPoint, in: textView, window: window)
      let hoveredBeforeSwitch = textView.layout.hoveredHeadingParagraphID
      textView.headingFoldControlVisibility = .always
      let hoveredAfterSwitch = textView.layout.hoveredHeadingParagraphID

      // Assert
      #expect(updatedGeneration > initialGeneration)
      #expect(updatedBodyLineNumber > initialBodyLineNumber)
      #expect(updatedFontSize == 42)
      #expect(initialFontSize != updatedFontSize)
      #expect(hoveredBeforeSwitch == 0)
      #expect(hoveredAfterSwitch == nil)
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
