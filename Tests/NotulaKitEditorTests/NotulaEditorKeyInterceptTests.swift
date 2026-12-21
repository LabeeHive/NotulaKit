import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit
  @testable import NotulaKitAppKit
#endif

@MainActor
private final class StubKeyInterceptHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var highlightedBlockRange: ClosedRange<Int>?
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: 0, width: underlyingLayout.width, height: 240) }

  init(markdown: String) {
    let document = NoteDocument(source: markdown, codec: GFMMarkdownCodec())
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
    )
    underlyingLayout = NoteLayout(width: 320, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 320, height: 600))
  }

  func performEdit(_ action: () -> Void) {
    action()
    underlyingLayout.update(underlyingModel)
    onStateChange?()
  }

  func flushExport() {
    hasPendingExport = false
  }

  func refreshAfterAttachmentPreview() {
    onStateChange?()
  }

  func notifySelectionChange() {
    onStateChange?()
  }

  func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {}

  func focus() {
    isFocused = true
    onStateChange?()
  }

  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {}

  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    highlightedBlockRange = range
  }

  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect
  }
}

@MainActor
struct NotulaEditorKeyInterceptTests {
  private static let documentID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x01))
  private static let baselineDocumentID = UUID(
    uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x02))

  @Test func session_TypingSlashOnEmptyParagraph_UpdatesContextAndFiresCallbackOnlyOnChange() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubKeyInterceptHost(markdown: "")
    var recordedContexts: [EditorCaretParagraphContext] = []
    session.onCaretParagraphChange = { recordedContexts.append($0) }

    // Act
    session.attachHost(host)
    let countAfterAttach = recordedContexts.count
    session.refresh()
    let countAfterNoOpRefresh = recordedContexts.count
    host.performEdit {
      host.underlyingModel.insert("/")
    }
    let contextAfterSlash = session.caretParagraphContext
    let countAfterSlash = recordedContexts.count
    session.detachHost(host)
    let contextAfterDetach = session.caretParagraphContext

    // Assert
    #expect(countAfterAttach == 1)
    #expect(countAfterNoOpRefresh == 1)
    #expect(countAfterSlash == 2)
    #expect(contextAfterSlash?.text == "/")
    #expect(contextAfterSlash?.caretOffset == 1)
    #expect(contextAfterSlash?.isComposing == false)
    #expect(contextAfterSlash?.isInCodeContext == false)
    #expect(contextAfterSlash?.isInMathContext == false)
    #expect(contextAfterSlash?.isInTableCell == false)
    #expect(contextAfterSlash?.quoteDepth == 0)
    #expect(recordedContexts.last == contextAfterSlash)
    #expect(contextAfterDetach == nil)
    #expect(host.onInterceptKey == nil)
  }

  @Test func session_CaretInSpecialContexts_ExposesCodeMathTableAndQuoteFlags() throws {
    // Arrange
    let markdown = """
      ```swift
      let x = 1
      ```

      inline $a + b$ math

      $$
      x^2
      $$

      | A | B |
      | - | - |
      | 1 | 2 |

      > > nested quote
      """
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubKeyInterceptHost(markdown: markdown)
    session.attachHost(host)

    let codeIndex = try #require(
      host.underlyingModel.document.paragraphs.firstIndex {
        $0.content.block.kind.isVerbatim && $0.content.string == "let x = 1"
      })
    let inlineMathIndex = try #require(
      host.underlyingModel.document.paragraphs.firstIndex {
        $0.content.string.contains("$a + b$")
      })
    let displayMathIndex = try #require(
      host.underlyingModel.document.paragraphs.firstIndex {
        $0.content.string == "x^2"
      })
    let tableIndex = try #require(
      host.underlyingModel.document.paragraphs.firstIndex {
        $0.content.block.kind.isTableCells
      })
    let quoteIndex = try #require(
      host.underlyingModel.document.paragraphs.firstIndex {
        $0.content.block.quote == 2
      })

    // Act
    host.underlyingModel.setCaret(TextPosition(paragraph: codeIndex, offset: 0))
    host.notifySelectionChange()
    let codeContext = session.caretParagraphContext

    host.underlyingModel.setCaret(TextPosition(paragraph: inlineMathIndex, offset: 9))
    host.notifySelectionChange()
    let inlineMathContext = session.caretParagraphContext

    host.underlyingModel.setCaret(TextPosition(paragraph: displayMathIndex, offset: 1))
    host.notifySelectionChange()
    let displayMathContext = session.caretParagraphContext

    host.underlyingModel.setCaret(TextPosition(paragraph: tableIndex, offset: 0))
    host.notifySelectionChange()
    let tableContext = session.caretParagraphContext

    host.underlyingModel.setCaret(TextPosition(paragraph: quoteIndex, offset: 0))
    host.notifySelectionChange()
    let quoteContext = session.caretParagraphContext

    // Assert
    #expect(codeContext?.isInCodeContext == true)
    #expect(codeContext?.isInMathContext == false)
    #expect(codeContext?.isInTableCell == false)

    #expect(inlineMathContext?.isInMathContext == true)
    #expect(inlineMathContext?.isInCodeContext == false)

    #expect(displayMathContext?.isInMathContext == true)

    #expect(tableContext?.isInTableCell == true)

    #expect(quoteContext?.quoteDepth == 2)
  }

  #if os(macOS)
    @Test func appKitHost_AllInterceptedKeysWhenConsumed_LeavesDocumentCaretAndUndoUnchanged()
      throws
    {
      // Arrange
      let source = "first line\nsecond line\nthird line"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      textView.model.setCaret(TextPosition(paragraph: 1, offset: 3))
      textView.selectionChanged()
      let initialCaret = textView.model.caret
      let initialPlainText = textView.model.plainText()
      let initialDepth = textView.model.history.depth

      var intercepted: [EditorInterceptedKey] = []
      session.onInterceptKey = { key in
        intercepted.append(key)
        return true
      }

      // Act
      let allCases: [NSEvent] = [
        try #require(makeKeyEvent(key: .upArrow, window: window)),
        try #require(makeKeyEvent(key: .downArrow, window: window)),
        try #require(makeKeyEvent(key: .leftArrow, window: window)),
        try #require(makeKeyEvent(key: .rightArrow, window: window)),
        try #require(makeKeyEvent(key: .returnKey, window: window)),
        try #require(makeKeyEvent(key: .escape, window: window)),
        try #require(makeKeyEvent(key: .tab, window: window)),
        try #require(makeKeyEvent(key: .shiftTab, window: window)),
      ]
      for event in allCases {
        textView.keyDown(with: event)
      }
      let caretAfterIntercepted = textView.model.caret
      let plainTextAfterIntercepted = textView.model.plainText()
      let depthAfterIntercepted = textView.model.history.depth

      let shiftRight = try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: [.shift, .numericPad, .function],
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          characters: "\u{F703}",
          charactersIgnoringModifiers: "\u{F703}",
          isARepeat: false,
          keyCode: 124)
      )
      textView.keyDown(with: shiftRight)
      let hasSelectionAfterShiftRight = textView.model.selection != nil

      // Assert
      #expect(
        intercepted == [
          .upArrow, .downArrow, .leftArrow, .rightArrow,
          .returnKey, .escape, .tab, .shiftTab,
        ]
      )
      #expect(caretAfterIntercepted == initialCaret)
      #expect(plainTextAfterIntercepted == initialPlainText)
      #expect(depthAfterIntercepted == initialDepth)
      #expect(!textView.model.history.canUndo)
      #expect(hasSelectionAfterShiftRight)
    }

    @Test func appKitHost_DeclinedAndClearedIntercept_PreservesNormalEditingAndUndoGrouping() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "- item\nsecond")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)

      var declined: [EditorInterceptedKey] = []
      session.onInterceptKey = { key in
        declined.append(key)
        return false
      }

      // Act
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      textView.selectionChanged()
      sendKey(.leftArrow, to: textView, window: window)
      let caretAfterLeft = textView.model.caret
      sendKey(.rightArrow, to: textView, window: window)
      let caretAfterRight = textView.model.caret
      sendKey(.downArrow, to: textView, window: window)
      let paragraphAfterDown = textView.model.caret.paragraph
      sendKey(.upArrow, to: textView, window: window)
      let paragraphAfterUp = textView.model.caret.paragraph
      sendKey(.tab, to: textView, window: window)
      let indentAfterTab = textView.model.document.paragraphs[0].content.block.depth
      sendKey(.shiftTab, to: textView, window: window)
      let indentAfterShiftTab = textView.model.document.paragraphs[0].content.block.depth
      sendKey(.escape, to: textView, window: window)
      sendKey(.returnKey, to: textView, window: window)
      let paragraphCountAfterReturn = textView.model.document.count

      let (clearedWindow, clearedView) = makeMountedTextView(markdown: "")
      defer { clearedWindow.orderOut(nil) }
      let clearedSession = NotulaEditorSession(documentID: Self.documentID)
      clearedSession.attachView(clearedView)
      clearedSession.onInterceptKey = { _ in true }
      clearedSession.onInterceptKey = nil

      let (baselineWindow, baselineView) = makeMountedTextView(markdown: "")
      defer { baselineWindow.orderOut(nil) }
      let baselineSession = NotulaEditorSession(documentID: Self.baselineDocumentID)
      baselineSession.attachView(baselineView)

      for (view, targetWindow) in [(clearedView, clearedWindow), (baselineView, baselineWindow)] {
        view.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
        sendKey(.returnKey, to: view, window: targetWindow)
        view.insertText("c", replacementRange: NSRange(location: NSNotFound, length: 0))
      }
      let clearedDepthBeforeUndo = clearedView.model.history.depth
      let baselineDepthBeforeUndo = baselineView.model.history.depth
      let clearedTextBeforeUndo = clearedView.model.plainText()
      let baselineTextBeforeUndo = baselineView.model.plainText()

      clearedView.undo(nil)
      baselineView.undo(nil)
      let clearedTextAfterUndo = clearedView.model.plainText()
      let baselineTextAfterUndo = baselineView.model.plainText()

      // Assert
      #expect(
        declined == [
          .leftArrow, .rightArrow, .downArrow, .upArrow,
          .tab, .shiftTab, .escape, .returnKey,
        ]
      )
      #expect(caretAfterLeft == TextPosition(paragraph: 0, offset: 3))
      #expect(caretAfterRight == TextPosition(paragraph: 0, offset: 4))
      #expect(paragraphAfterDown == 1)
      #expect(paragraphAfterUp == 0)
      #expect(indentAfterTab == 1)
      #expect(indentAfterShiftTab == 0)
      #expect(paragraphCountAfterReturn == 3)
      #expect(clearedDepthBeforeUndo == baselineDepthBeforeUndo)
      #expect(clearedTextBeforeUndo == baselineTextBeforeUndo)
      #expect(clearedTextAfterUndo == baselineTextAfterUndo)
    }

    @Test func appKitHost_DuringIMEComposition_NeverInterceptsKeysAndResumesAfterCommit() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "前")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 1))
      textView.selectionChanged()

      var intercepted: [EditorInterceptedKey] = []
      session.onInterceptKey = { key in
        intercepted.append(key)
        return true
      }

      // Act
      textView.setMarkedText(
        "かんじ",
        selectedRange: NSRange(location: 0, length: 3),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let contextDuringComposition = session.caretParagraphContext

      let guardedKeys: [EditorInterceptedKey] = [
        .returnKey, .escape, .upArrow, .downArrow, .leftArrow, .rightArrow, .tab, .shiftTab,
      ]
      for key in guardedKeys {
        if textView.model.marked == nil {
          textView.setMarkedText(
            "かんじ",
            selectedRange: NSRange(location: 0, length: 3),
            replacementRange: NSRange(location: NSNotFound, length: 0)
          )
        }
        sendKey(key, to: textView, window: window)
      }
      let interceptedDuringComposition = intercepted

      textView.load(markdown: "前")
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 1))
      textView.selectionChanged()
      textView.setMarkedText(
        "かんじ",
        selectedRange: NSRange(location: 0, length: 3),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      textView.insertText("漢字", replacementRange: NSRange(location: NSNotFound, length: 0))
      let contextAfterCommit = session.caretParagraphContext

      textView.setMarkedText(
        "あ",
        selectedRange: NSRange(location: 0, length: 1),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let isComposingBeforeUnmark = session.caretParagraphContext?.isComposing
      textView.unmarkText()
      let contextAfterUnmark = session.caretParagraphContext

      sendKey(.downArrow, to: textView, window: window)
      sendKey(.returnKey, to: textView, window: window)
      let interceptedAfterCommit = intercepted

      // Assert
      #expect(contextDuringComposition?.isComposing == true)
      #expect(contextDuringComposition?.markedText == "かんじ")
      #expect(contextDuringComposition?.text == "前")
      #expect(interceptedDuringComposition.isEmpty)
      #expect(contextAfterCommit?.isComposing == false)
      #expect(contextAfterCommit?.markedText == nil)
      #expect(contextAfterCommit?.text == "前漢字")
      #expect(isComposingBeforeUnmark == true)
      #expect(contextAfterUnmark?.isComposing == false)
      #expect(contextAfterUnmark?.markedText == nil)
      #expect(contextAfterUnmark?.text == "前漢字あ")
      #expect(interceptedAfterCommit == [.downArrow, .returnKey])
    }

    @Test func appKitHost_SlashMenuWorkflow_ConvertsHeadingAndSupportsUndo() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)

      var isMenuOpen = false
      var selectedItemIndex = 0
      var convertOutcome: EditorCommandOutcome?

      session.onCaretParagraphChange = { context in
        if !context.isComposing, context.text == "/", context.caretOffset == 1 {
          isMenuOpen = true
          session.onInterceptKey = { key in
            switch key {
            case .downArrow:
              selectedItemIndex += 1
              return true
            case .returnKey:
              convertOutcome = session.blocks.convert(to: .heading(level: 2), consuming: 0..<1)
              isMenuOpen = false
              session.onInterceptKey = nil
              return true
            case .escape:
              isMenuOpen = false
              session.onInterceptKey = nil
              return true
            default:
              return false
            }
          }
        }
      }

      // Act
      textView.insertText("/", replacementRange: NSRange(location: NSNotFound, length: 0))
      let contextAfterSlash = session.caretParagraphContext
      let isMenuOpenAfterSlash = isMenuOpen

      sendKey(.downArrow, to: textView, window: window)
      sendKey(.returnKey, to: textView, window: window)
      let contextAfterConvert = session.caretParagraphContext
      let isMenuOpenAfterConvert = isMenuOpen

      let undoOutcome = session.formatting.undo()
      let contextAfterUndo = session.caretParagraphContext

      // Assert
      #expect(contextAfterSlash?.text == "/")
      #expect(contextAfterSlash?.caretOffset == 1)
      #expect(contextAfterSlash?.isComposing == false)
      #expect(isMenuOpenAfterSlash)
      #expect(selectedItemIndex == 1)
      #expect(convertOutcome == .applied)
      #expect(!isMenuOpenAfterConvert)
      #expect(contextAfterConvert?.blockKind == .heading(level: 2))
      #expect(contextAfterConvert?.text == "")
      #expect(undoOutcome == .applied)
      #expect(contextAfterUndo?.blockKind == .paragraph)
      #expect(contextAfterUndo?.text == "/")
    }

    private func makeMountedTextView(markdown: String) -> (NSWindow, NoteTextView) {
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
      let textView = NoteTextView(markdown: markdown)
      textView.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
      textView.isExportingImmediately = false
      scrollView.documentView = textView
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
      )
      window.contentView = scrollView
      window.makeFirstResponder(textView)
      window.layoutIfNeeded()
      textView.widthDidChange(scrollView.contentView.bounds.width)
      return (window, textView)
    }

    private func sendKey(
      _ key: EditorInterceptedKey,
      to textView: NoteTextView,
      window: NSWindow
    ) {
      guard let event = makeKeyEvent(key: key, window: window) else {
        Issue.record("Failed to construct NSEvent for \(key)")
        return
      }
      textView.keyDown(with: event)
    }

    private func makeKeyEvent(key: EditorInterceptedKey, window: NSWindow) -> NSEvent? {
      let spec: (String, NSEvent.ModifierFlags, UInt16)
      switch key {
      case .upArrow:
        spec = ("\u{F700}", [.numericPad, .function], 126)
      case .downArrow:
        spec = ("\u{F701}", [.numericPad, .function], 125)
      case .leftArrow:
        spec = ("\u{F702}", [.numericPad, .function], 123)
      case .rightArrow:
        spec = ("\u{F703}", [.numericPad, .function], 124)
      case .returnKey:
        spec = ("\r", [], 36)
      case .escape:
        spec = ("\u{1B}", [], 53)
      case .tab:
        spec = ("\t", [], 48)
      case .shiftTab:
        spec = ("\u{19}", [.shift], 48)
      }
      return NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: spec.1,
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        characters: spec.0,
        charactersIgnoringModifiers: spec.0,
        isARepeat: false,
        keyCode: spec.2
      )
    }
  #endif
}
