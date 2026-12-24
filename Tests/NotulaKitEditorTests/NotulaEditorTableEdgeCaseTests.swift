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
private final class StubWave2TableHost: EditorHostProtocol {
  // MARK: - Properties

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
  var tableCellSelection: EditorTableCellSelection?
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: 0, width: underlyingLayout.width, height: 600) }

  // MARK: - Initialization

  init(markdown: String, width: CGFloat = 480) {
    let document = NoteDocument(source: markdown, codec: GFMMarkdownCodec())
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    underlyingLayout = NoteLayout(width: width, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: width, height: 600))
  }

  // MARK: - Public methods

  func performEdit(_ action: () -> Void) {
    action()
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: visibleRect)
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
struct NotulaEditorTableEdgeCaseTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0C, 0x02))

  // MARK: - Tests

  @Test func tableProxy_SelectionBoundsTextClearAndNoChangePreservation_EnforceGuards() {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n|  |  |"
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = StubWave2TableHost(markdown: source)
    session.attachHost(host)
    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))

    // Act
    let outOfBounds = EditorTableCellSelection(
      tableStartParagraph: 0, anchorRow: 0, anchorColumn: 0, headRow: 5, headColumn: 0)
    session.table.selectCells(outOfBounds)
    let selectionAfterOutOfBounds = session.table.cellSelection

    session.table.selectRow(1, inTableAt: 0)
    let textSelectionAfterRowSelect = host.underlyingModel.selection
    let clearEmptyRowOutcome = session.table.clearSelectedCells()
    let selectionAfterNoChangeClear = session.table.cellSelection

    session.table.selectCells(nil)
    let selectionAfterClearNil = session.table.cellSelection

    session.table.selectColumn(0, inTableAt: 0)
    host.isReadOnly = true
    let readOnlyClear = session.table.clearSelectedCells()
    host.isReadOnly = false
    host.underlyingModel.setMarked("あ", selected: 1..<1)
    let composingClear = session.table.clearSelectedCells()
    host.underlyingModel.cancelComposition()
    host.isAlive = false
    let detachedClear = session.table.clearSelectedCells()
    let detachedClipboard = session.table.selectedClipboardData()

    // Assert
    #expect(selectionAfterOutOfBounds == nil)
    #expect(textSelectionAfterRowSelect == nil)
    #expect(clearEmptyRowOutcome == .rejected(.noChange))
    #expect(selectionAfterNoChangeClear != nil)
    #expect(selectionAfterClearNil == nil)
    #expect(readOnlyClear == .rejected(.readOnly))
    #expect(composingClear == .rejected(.composing))
    #expect(detachedClear == .rejected(.detached))
    #expect(detachedClipboard == nil)
  }

  #if os(macOS)
    @Test func appKitHost_PasteTSVInCodeBlockAndPlainTextPaste_FallbackWithoutTableExpansion() {
      // Arrange
      let codeSource = "```swift\nlet x = 1\n```"
      let (window, textView) = makeMountedTextView(markdown: codeSource)
      defer { window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 1, offset: 9))

      // Act
      pasteboard.clearContents()
      pasteboard.setString("A\tB\n1\t2", forType: .string)
      textView.paste(nil)
      let afterCodePaste = textView.model.document.exportMarkdown()

      textView.load(markdown: "Body")
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.clearContents()
      pasteboard.setString("Col1\tCol2\nV1\tV2", forType: .string)
      textView.pasteAsPlainText(nil)
      let afterPlainTextPaste = textView.model.document.exportMarkdown()

      // Assert
      #expect(afterCodePaste.contains("```swift"))
      #expect(!afterCodePaste.contains("| A | B |"))
      #expect(afterCodePaste.contains("A\tB"))
      #expect(!afterPlainTextPaste.contains("| Col1 | Col2 |"))
      #expect(afterPlainTextPaste.contains("Col1\tCol2"))
    }

    @Test func appKitHost_HTMLOnlyVsMixedHTMLPasteInsideTable_HandlesMatrixAndFallback() {
      // Arrange
      let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))

      // Act
      pasteboard.clearContents()
      pasteboard.setString(
        "<table><thead><tr><th>X</th><th>Y</th></tr></thead><tbody><tr><td>3</td><td>4</td></tr></tbody></table>",
        forType: .html)
      textView.paste(nil)
      let afterHTMLOnlyTable = textView.model.document.exportMarkdown()

      textView.load(markdown: source)
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      pasteboard.clearContents()
      pasteboard.setString(
        "<p><strong>Intro</strong></p><table><thead><tr><th>X</th></tr></thead><tbody><tr><td>3</td></tr></tbody></table>",
        forType: .html)
      textView.paste(nil)
      let afterMixedHTML = textView.model.document.exportMarkdown()

      // Assert
      #expect(afterHTMLOnlyTable == "| A | B |\n| --- | --- |\n| X | Y |\n| 3 | 4 |")
      #expect(afterMixedHTML.contains("**Intro**"))
      #expect(afterMixedHTML.contains("| A | B |"))
      #expect(afterMixedHTML.contains("| 2 |"))
    }

    @Test func appKitHost_HeadingFoldStaleSelectionAndExternalCaretPaste_RemainSafe() {
      // Arrange
      let source = "# Heading\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 2, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 1)

      // Act
      let didFold = textView.toggleHeadingFold(at: 0)
      let selectionAfterFold = textView.tableCellSelection

      _ = textView.toggleHeadingFold(at: 0)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 2, anchorRow: 1, anchorColumn: 1, headRow: 1, headColumn: 1)
      pasteboard.clearContents()
      pasteboard.setString("P1\tP2", forType: .string)
      textView.paste(nil)
      let afterExternalCaretPaste = textView.model.document.exportMarkdown()

      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 99, anchorRow: 5, anchorColumn: 5, headRow: 6, headColumn: 6)
      pasteboard.clearContents()
      textView.copy(nil)
      let copiedAfterStaleSelection = pasteboard.string(forType: .string)
      pasteboard.setString("safe", forType: .string)
      textView.paste(nil)
      let afterStaleSelection = textView.model.document.exportMarkdown()

      // Assert
      #expect(didFold)
      #expect(selectionAfterFold == nil)
      #expect(afterExternalCaretPaste.contains("| 1 | P1 | P2 |"))
      #expect(copiedAfterStaleSelection == nil)
      #expect(afterStaleSelection.contains("| 1 | safeP1 | P2 |"))
    }

    @Test func appKitHost_DragCancellationThresholdAndInactiveTableControls_CancelCleanly() throws {
      // Arrange
      let source = "Intro\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      textView.allowsTableColumnResize = true
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let inactiveGeometry = try #require(textView.layout.tableControlGeometry(forTableAt: 2))
      let inactiveAddRowPoint = CGPoint(
        x: inactiveGeometry.addRowButtonRect.midX, y: inactiveGeometry.addRowButtonRect.midY)

      // Act
      sendMouseEvent(.leftMouseDown, at: inactiveAddRowPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: inactiveAddRowPoint, in: textView, window: window)
      let afterInactiveClick = textView.model.document.exportMarkdown()

      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      let geometry = try #require(textView.layout.tableControlGeometry(forTableAt: 2))
      let boundaryPoint = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)

      let rowHandlePoint = CGPoint(
        x: geometry.rowHandleRects[1].midX, y: geometry.rowHandleRects[1].midY)
      sendMouseEvent(.leftMouseDown, at: rowHandlePoint, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDragged, at: CGPoint(x: rowHandlePoint.x, y: rowHandlePoint.y + 2), in: textView,
        window: window)
      sendMouseEvent(
        .leftMouseUp, at: CGPoint(x: rowHandlePoint.x, y: rowHandlePoint.y + 2), in: textView,
        window: window)
      let markdownAfterTinyRowDrag = textView.model.document.exportMarkdown()
      let selectionAfterTinyRowDrag = textView.tableCellSelection

      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDragged, at: CGPoint(x: boundaryPoint.x + 40, y: boundaryPoint.y), in: textView,
        window: window)
      let previewBeforeResign = textView.tableColumnResizer.hasActivePreview
      _ = textView.resignFirstResponder()
      let previewAfterResign = textView.tableColumnResizer.hasActivePreview

      window.makeFirstResponder(textView)
      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDragged, at: CGPoint(x: boundaryPoint.x + 40, y: boundaryPoint.y), in: textView,
        window: window)
      let previewBeforeReadOnly = textView.tableColumnResizer.hasActivePreview
      textView.isReadOnly = true
      let previewAfterReadOnly = textView.tableColumnResizer.hasActivePreview
      textView.isReadOnly = false

      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDragged, at: CGPoint(x: boundaryPoint.x + 40, y: boundaryPoint.y), in: textView,
        window: window)
      let previewBeforeReload = textView.tableColumnResizer.hasActivePreview
      textView.load(markdown: source)
      let previewAfterReload = textView.tableColumnResizer.hasActivePreview

      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      textView.model.setMarked("あ", selected: 1..<1)
      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDragged, at: CGPoint(x: boundaryPoint.x + 40, y: boundaryPoint.y), in: textView,
        window: window)
      let previewDuringIME = textView.tableColumnResizer.hasActivePreview
      textView.model.cancelComposition()

      // Assert
      #expect(afterInactiveClick == source)
      #expect(markdownAfterTinyRowDrag == source)
      #expect(
        selectionAfterTinyRowDrag
          == EditorTableCellSelection.row(1, columnCount: 2, tableStartParagraph: 2))
      #expect(previewBeforeResign)
      #expect(!previewAfterResign)
      #expect(previewBeforeReadOnly)
      #expect(!previewAfterReadOnly)
      #expect(previewBeforeReload)
      #expect(!previewAfterReload)
      #expect(!previewDuringIME)
    }

    @Test func appKitHost_ScrollModeOffscreenCaretAndCellSelection_HidesCaretLayer() throws {
      // Arrange
      let wideTable = """
        | ColumnAlphaOne | ColumnBetaTwo | ColumnGammaThree | ColumnDeltaFour | ColumnEpsilonFive |
        | --- | --- | --- | --- | --- |
        | ValueAlphaOne | ValueBetaTwo | ValueGammaThree | ValueDeltaFour | ValueEpsilonFive |
        """
      let (window, textView) = makeMountedTextView(markdown: wideTable, width: 260)
      defer { window.orderOut(nil) }
      textView.tableOverflowMode = .scroll
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      let maxOffset = textView.layout.maxTableHorizontalOffset(forTableAt: 0)

      // Act
      let visibleBeforeScroll = textView.shouldDisplayCaret(isFocused: true)
      _ = textView.layout.setTableHorizontalOffset(maxOffset, forTableAt: 0)
      textView.selectionChanged()
      let geometry = try #require(textView.layout.tableControlGeometry(forTableAt: 0))
      let offscreenCaret = textView.layout.caretRect(TextPosition(paragraph: 2, offset: 0))
      let visibleWhenOffscreen = textView.shouldDisplayCaret(isFocused: true)

      _ = textView.layout.setTableHorizontalOffset(0, forTableAt: 0)
      let visibleAfterScrollBack = textView.shouldDisplayCaret(isFocused: true)
      textView.tableCellSelection = EditorTableCellSelection.row(
        1, columnCount: 5, tableStartParagraph: 0)
      let visibleWithCellSelection = textView.shouldDisplayCaret(isFocused: true)

      // Assert
      #expect(maxOffset > 0)
      #expect(visibleBeforeScroll)
      #expect(offscreenCaret.maxX < geometry.tableFrame.minX)
      #expect(!visibleWhenOffscreen)
      #expect(visibleAfterScrollBack)
      #expect(!visibleWithCellSelection)
    }

    // MARK: - Private methods

    private func makeMountedTextView(
      markdown: String,
      width: CGFloat = 480
    ) -> (window: NSWindow, textView: NoteTextView) {
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: 360))
      let textView = NoteTextView(markdown: markdown)
      textView.isExportingImmediately = true
      scrollView.documentView = textView
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: width, height: 360),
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
      case .leftMouseDragged:
        textView.mouseDragged(with: event)
      case .leftMouseUp:
        textView.mouseUp(with: event)
      default:
        break
      }
    }
  #endif
}
