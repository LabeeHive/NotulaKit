import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit
  import Observation
  import SwiftUI

  @testable import NotulaKitAppKit
#endif

@MainActor
private final class StubTableInteractionHost: EditorHostProtocol {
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
  var performEditCount = 0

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
    performEditCount += 1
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

#if os(macOS)
  @MainActor
  @Observable
  private final class TableOverflowHostState {
    // MARK: - Properties

    var markdown: String
    var tableOverflowMode: TableOverflowMode
    let session: NotulaEditorSession

    // MARK: - Initialization

    init(
      markdown: String,
      documentID: UUID,
      tableOverflowMode: TableOverflowMode = .wrap
    ) {
      self.markdown = markdown
      self.tableOverflowMode = tableOverflowMode
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct TableOverflowHostView: View {
    // MARK: - Properties

    @Bindable var state: TableOverflowHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Table Overflow Editor"
      )
      .editorSession(state.session)
      .tableOverflowMode(state.tableOverflowMode)
    }
  }
#endif

@MainActor
struct NotulaEditorTableInteractionTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0A, 0x01))

  // MARK: - Tests

  @Test func tableProxy_CellSelectionClipboardAndClear_SyncsSessionAndSupportsUndoRedo() throws {
    // Arrange
    let source = "| Name | Score |\n| :--- | ---: |\n| Alice | 10 |\n| Bob | 20 |"
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = StubTableInteractionHost(markdown: source)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let clearWhenEmpty = session.table.clearSelectedCells()
    session.table.selectRow(1)
    let selectedRow = session.table.cellSelection
    let sessionRowSelection = session.tableCellSelection
    let rowClipboard = try #require(session.table.selectedClipboardData())

    session.table.selectColumn(1)
    let selectedColumn = session.table.cellSelection
    let columnClipboard = try #require(session.table.selectedClipboardData())

    let rectSelection = EditorTableCellSelection(
      tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 2, headColumn: 1)
    session.table.selectCells(rectSelection)
    let clearOutcome = session.table.clearSelectedCells()
    let selectionAfterClear = session.table.cellSelection
    let markdownAfterClear = host.underlyingModel.document.exportMarkdown()
    let undoOutcome = session.formatting.undo()
    let markdownAfterUndo = host.underlyingModel.document.exportMarkdown()
    let redoOutcome = session.formatting.redo()
    let markdownAfterRedo = host.underlyingModel.document.exportMarkdown()

    session.table.selectRow(1)
    session.detachHost(host)
    let selectionAfterDetach = session.tableCellSelection

    // Assert
    #expect(clearWhenEmpty == .rejected(.emptySelection))
    #expect(selectedRow == EditorTableCellSelection.row(1, columnCount: 2, tableStartParagraph: 0))
    #expect(sessionRowSelection == selectedRow)
    #expect(rowClipboard.plainTextTSV == "Alice\t10")
    #expect(!rowClipboard.html.contains("<thead>"))
    #expect(
      selectedColumn == EditorTableCellSelection.column(1, rowCount: 3, tableStartParagraph: 0))
    #expect(columnClipboard.plainTextTSV == "Score\n10\n20")
    #expect(columnClipboard.html.contains("<thead>"))
    #expect(columnClipboard.html.contains("text-align:right"))
    #expect(clearOutcome == .applied)
    #expect(selectionAfterClear == nil)
    #expect(markdownAfterClear == "| Name | Score |\n| :--- | ---: |\n|  |  |\n|  |  |")
    #expect(undoOutcome == .applied)
    #expect(markdownAfterUndo == source)
    #expect(redoOutcome == .applied)
    #expect(markdownAfterRedo == markdownAfterClear)
    #expect(selectionAfterDetach == nil)
  }

  @Test func tableProxy_ColumnWidthsAppendMoveAndGeometry_WorkWithUndoAndGuards() throws {
    // Arrange
    let source = "Intro\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = StubTableInteractionHost(markdown: source)
    session.attachHost(host)

    // Act
    let outsideGeometry = session.table.controlGeometry(at: TextPosition(paragraph: 0, offset: 0))
    let tableGeometry = try #require(
      session.table.controlGeometry(at: TextPosition(paragraph: 2, offset: 0)))
    let initialWidths = session.table.columnWidths(at: TextPosition(paragraph: 2, offset: 0))

    let setWidthOutcome = session.table.setColumnWidth(140, at: 0, inTableAt: 2)
    let widthsAfterSet = session.table.columnWidths(at: TextPosition(paragraph: 2, offset: 0))
    let undoWidthOutcome = session.formatting.undo()
    let widthsAfterUndo = session.table.columnWidths(at: TextPosition(paragraph: 2, offset: 0))

    let appendRowOutcome = session.table.appendRow(inTableAt: 2)
    let rowCountAfterAppend = session.table.cellCoordinate(
      at: TextPosition(paragraph: 2, offset: 0))?.rowCount
    _ = session.formatting.undo()

    let appendColumnOutcome = session.table.appendColumn(inTableAt: 2)
    let colCountAfterAppend = session.table.cellCoordinate(
      at: TextPosition(paragraph: 2, offset: 0))?.columnCount
    _ = session.formatting.undo()

    let moveHeaderOutcome = session.table.moveRow(from: 0, to: 1, inTableAt: 2)
    let moveRowOutcome = session.table.moveRow(from: 1, to: 2, inTableAt: 2)
    let markdownAfterMoveRow = host.underlyingModel.document.exportMarkdown()
    _ = session.formatting.undo()

    let moveColumnOutcome = session.table.moveColumn(from: 0, to: 1, inTableAt: 2)
    let markdownAfterMoveColumn = host.underlyingModel.document.exportMarkdown()
    _ = session.formatting.undo()

    host.isReadOnly = true
    let readOnlyAppend = session.table.appendRow(inTableAt: 2)
    let readOnlyWidth = session.table.setColumnWidth(120, at: 0, inTableAt: 2)
    let readOnlyMoveRow = session.table.moveRow(from: 1, to: 2, inTableAt: 2)
    let readOnlyMoveCol = session.table.moveColumn(from: 0, to: 1, inTableAt: 2)
    host.isReadOnly = false

    host.underlyingModel.setCaret(TextPosition(paragraph: 4, offset: 0))
    host.underlyingModel.setMarked("あ", selected: 1..<1)
    let composingAppend = session.table.appendColumn(inTableAt: 2)
    host.underlyingModel.cancelComposition()

    host.isAlive = false
    let detachedGeometry = session.table.controlGeometry(at: TextPosition(paragraph: 2, offset: 0))
    let detachedAppend = session.table.appendRow(inTableAt: 2)

    // Assert
    #expect(outsideGeometry == nil)
    #expect(tableGeometry.tableStartParagraph == 2)
    #expect(tableGeometry.rowCount == 3)
    #expect(tableGeometry.columnCount == 2)
    #expect(initialWidths == [nil, nil])
    #expect(setWidthOutcome == .applied)
    #expect(widthsAfterSet == [140, nil])
    #expect(undoWidthOutcome == .applied)
    #expect(widthsAfterUndo == [nil, nil])
    #expect(appendRowOutcome == .applied)
    #expect(rowCountAfterAppend == 4)
    #expect(appendColumnOutcome == .applied)
    #expect(colCountAfterAppend == 3)
    #expect(moveHeaderOutcome == .rejected(.unsupportedContext))
    #expect(moveRowOutcome == .applied)
    #expect(markdownAfterMoveRow == "Intro\n\n| A | B |\n| --- | --- |\n| 3 | 4 |\n| 1 | 2 |")
    #expect(moveColumnOutcome == .applied)
    #expect(markdownAfterMoveColumn == "Intro\n\n| B | A |\n| --- | --- |\n| 2 | 1 |\n| 4 | 3 |")
    #expect(readOnlyAppend == .rejected(.readOnly))
    #expect(readOnlyWidth == .rejected(.readOnly))
    #expect(readOnlyMoveRow == .rejected(.readOnly))
    #expect(readOnlyMoveCol == .rejected(.readOnly))
    #expect(composingAppend == .rejected(.composing))
    #expect(detachedGeometry == nil)
    #expect(detachedAppend == .rejected(.detached))
  }

  #if os(macOS)
    @Test func appKitHost_AutoPasteTSVAndCSV_CreatesAndFillsTablesWithUndoAndFallback() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "メモ")
      defer { window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 2))

      // Act
      pasteboard.clearContents()
      pasteboard.setString("Col1\tCol2\nV1\tV2", forType: .string)
      textView.paste(nil)
      let markdownAfterTSVNewTable = textView.model.document.exportMarkdown()
      textView.undo(nil)
      let markdownAfterTSVUndo = textView.model.document.exportMarkdown()

      pasteboard.clearContents()
      pasteboard.setString("H1,H2\n10,20", forType: .string)
      textView.paste(nil)
      let markdownAfterCSVNewTable = textView.model.document.exportMarkdown()

      textView.model.setCaret(TextPosition(paragraph: 4, offset: 0))
      pasteboard.clearContents()
      pasteboard.setString("X1\tX2\tX3\nY1\tY2\tY3", forType: .string)
      textView.paste(nil)
      let markdownAfterInTablePaste = textView.model.document.exportMarkdown()
      textView.undo(nil)
      let markdownAfterInTableUndo = textView.model.document.exportMarkdown()

      textView.load(markdown: "通常")
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 2))
      pasteboard.clearContents()
      pasteboard.setString("hello, world", forType: .string)
      textView.paste(nil)
      let markdownAfterPlainFallback = textView.model.document.exportMarkdown()

      textView.isReadOnly = true
      pasteboard.clearContents()
      pasteboard.setString("A\tB\n1\t2", forType: .string)
      textView.paste(nil)
      let markdownAfterReadOnlyPaste = textView.model.document.exportMarkdown()

      // Assert
      #expect(markdownAfterTSVNewTable == "メモ\n\n| Col1 | Col2 |\n| --- | --- |\n| V1 | V2 |")
      #expect(markdownAfterTSVUndo == "メモ")
      #expect(markdownAfterCSVNewTable == "メモ\n\n| H1 | H2 |\n| --- | --- |\n| 10 | 20 |")
      #expect(
        markdownAfterInTablePaste
          == "メモ\n\n| H1 | H2 |  |\n| --- | --- | --- |\n| X1 | X2 | X3 |\n| Y1 | Y2 | Y3 |")
      #expect(markdownAfterInTableUndo == markdownAfterCSVNewTable)
      #expect(markdownAfterPlainFallback == "通常hello, world")
      #expect(markdownAfterReadOnlyPaste == markdownAfterPlainFallback)
    }

    @Test func appKitHost_OnInterceptPaste_TakesPrecedenceOverTSVAutoPasteAndUsesSelectionTopLeft()
    {
      // Arrange
      let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      session.table.selectCells(
        EditorTableCellSelection(
          tableStartParagraph: 0, anchorRow: 1, anchorColumn: 1, headRow: 2, headColumn: 1))
      var interceptedText: String?
      var interceptedParagraphID: Int?
      session.onInterceptPaste = { text, anchor in
        interceptedText = text
        interceptedParagraphID = anchor.paragraphID
        return true
      }

      // Act
      pasteboard.clearContents()
      pasteboard.setString("X\tY\nZ\tW", forType: .string)
      textView.paste(nil)
      let markdownAfterIntercept = textView.model.document.exportMarkdown()

      // Assert
      #expect(interceptedText == "X\tY\nZ\tW")
      #expect(interceptedParagraphID == textView.model.document.paragraphs[2].id)
      #expect(markdownAfterIntercept == source)
    }

    @Test func appKitHost_OnInterceptPastePayload_TakesPrecedenceOverTSVAutoPaste() {
      // Arrange
      let source = "Body"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      var interceptedPlainText: String?
      session.onInterceptPastePayload = { payload in
        interceptedPlainText = payload.plainText
        return true
      }

      // Act
      pasteboard.clearContents()
      pasteboard.setString("H1\tH2\nV1\tV2", forType: .string)
      textView.paste(nil)
      let markdownAfterIntercept = textView.model.document.exportMarkdown()

      // Assert
      #expect(interceptedPlainText == "H1\tH2\nV1\tV2")
      #expect(markdownAfterIntercept == source)
    }

    @Test func appKitHost_HTMLAndTSVSimultaneousPasteInsideTable_PreservesCellMatrix() {
      // Arrange
      let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))

      // Act
      pasteboard.clearContents()
      pasteboard.setString("P1\tP2\nQ1\tQ2", forType: .string)
      pasteboard.setString(
        "<table><tbody><tr><td>P1</td><td>P2</td></tr><tr><td>Q1</td><td>Q2</td></tr></tbody></table>",
        forType: .html)
      textView.paste(nil)
      let markdownAfterPaste = textView.model.document.exportMarkdown()

      // Assert
      #expect(markdownAfterPaste == "| A | B |\n| --- | --- |\n| P1 | P2 |\n| Q1 | Q2 |")
    }

    @Test func appKitHost_SelfCopyAndPasteInsideTable_RoundTripsRectColumnAndSingleCell() {
      // Arrange
      let source = "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard

      // Act
      session.table.selectCells(
        EditorTableCellSelection(
          tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 2, headColumn: 1))
      textView.copy(nil)
      session.table.selectCells(
        EditorTableCellSelection(
          tableStartParagraph: 0, anchorRow: 1, anchorColumn: 1, headRow: 1, headColumn: 1))
      textView.paste(nil)
      let afterRectPaste = textView.model.document.exportMarkdown()

      textView.load(markdown: source)
      session.table.selectColumn(0, inTableAt: 0)
      textView.copy(nil)
      session.table.selectCells(
        EditorTableCellSelection(
          tableStartParagraph: 0, anchorRow: 0, anchorColumn: 2, headRow: 0, headColumn: 2))
      textView.paste(nil)
      let afterColumnPaste = textView.model.document.exportMarkdown()

      textView.load(markdown: source)
      session.table.selectCells(
        EditorTableCellSelection(
          tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0))
      textView.copy(nil)
      session.table.selectCells(
        EditorTableCellSelection(
          tableStartParagraph: 0, anchorRow: 2, anchorColumn: 2, headRow: 2, headColumn: 2))
      textView.paste(nil)
      let afterSingleCellPaste = textView.model.document.exportMarkdown()

      // Assert
      #expect(afterRectPaste == "| A | B | C |\n| --- | --- | --- |\n| 1 | 1 | 2 |\n| 4 | 4 | 5 |")
      #expect(
        afterColumnPaste == "| A | B | A |\n| --- | --- | --- |\n| 1 | 2 | 1 |\n| 4 | 5 | 4 |")
      #expect(
        afterSingleCellPaste == "| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |\n| 4 | 5 | 1 |"
      )
    }

    @Test func appKitHost_PasteIdenticalCellContentInPlace_DoesNotDuplicateCellText() {
      // Arrange
      let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard

      // Act
      session.table.selectRow(1, inTableAt: 0)
      textView.copy(nil)
      textView.paste(nil)
      let markdownAfterRowInPlacePaste = textView.model.document.exportMarkdown()

      session.table.selectCells(
        EditorTableCellSelection(
          tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0))
      textView.copy(nil)
      textView.paste(nil)
      let markdownAfterSingleCellInPlacePaste = textView.model.document.exportMarkdown()

      // Assert
      #expect(markdownAfterRowInPlacePaste == source)
      #expect(markdownAfterSingleCellInPlacePaste == source)
    }

    @Test func appKitHost_TripleClickInCell_SelectsOnlyTargetCellText() throws {
      // Arrange
      let source = "| Alpha | Beta |\n| :--- | ---: |\n| one two | three |\n| four | five |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let geometry = try #require(textView.layout.tableControlGeometry(forTableAt: 0))
      let cell10Center = CGPoint(x: geometry.cellRects[1][0].midX, y: geometry.cellRects[1][0].midY)

      // Act
      sendMouseEvent(.leftMouseDown, at: cell10Center, clickCount: 3, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: cell10Center, clickCount: 3, in: textView, window: window)
      let tripleClickedText = textView.model.selectedPlainText()

      // Assert
      #expect(tripleClickedText == "one two")
    }

    @Test func appKitHost_DragSelectCellsCopyAndCut_WritesAllFormatsAndSupportsUndo() throws {
      // Arrange
      let source = "| Alpha | Beta |\n| :--- | ---: |\n| one two | three |\n| four | five |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      let geometry = try #require(textView.layout.tableControlGeometry(forTableAt: 0))
      let cell10Center = CGPoint(x: geometry.cellRects[1][0].midX, y: geometry.cellRects[1][0].midY)
      let cell21Center = CGPoint(x: geometry.cellRects[2][1].midX, y: geometry.cellRects[2][1].midY)

      // Act
      sendMouseEvent(.leftMouseDown, at: cell10Center, in: textView, window: window)
      sendMouseEvent(.leftMouseDragged, at: cell21Center, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: cell21Center, in: textView, window: window)
      let dragSelection = textView.tableCellSelection
      let sessionDragSelection = session.tableCellSelection

      let copyItem = NSMenuItem(
        title: "Copy", action: #selector(NoteTextView.copy(_:)), keyEquivalent: "")
      let cutItem = NSMenuItem(
        title: "Cut", action: #selector(NoteTextView.cut(_:)), keyEquivalent: "")
      let isCopyEnabled = textView.validateUserInterfaceItem(copyItem)
      let isCutEnabled = textView.validateUserInterfaceItem(cutItem)

      textView.copy(nil)
      let copiedTSV = pasteboard.string(forType: .string)
      let copiedHTML = pasteboard.string(forType: .html)
      let copiedMarkdown = pasteboard.string(forType: NoteTextView.markdownPasteboardType)

      textView.cut(nil)
      let markdownAfterCut = textView.model.document.exportMarkdown()
      let selectionAfterCut = textView.tableCellSelection
      textView.undo(nil)
      let markdownAfterCutUndo = textView.model.document.exportMarkdown()

      // Assert
      #expect(
        dragSelection
          == EditorTableCellSelection(
            tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 2, headColumn: 1))
      #expect(sessionDragSelection == dragSelection)
      #expect(isCopyEnabled)
      #expect(isCutEnabled)
      #expect(copiedTSV == "one two\tthree\nfour\tfive")
      #expect(copiedHTML?.contains("<td style=\"text-align:left\">one two</td>") == true)
      #expect(copiedMarkdown?.contains("| one two | three |") == true)
      #expect(markdownAfterCut == "| Alpha | Beta |\n| :--- | ---: |\n|  |  |\n|  |  |")
      #expect(selectionAfterCut == nil)
      #expect(markdownAfterCutUndo == source)
    }

    @Test func appKitHost_ShiftClickDeleteAndReadOnlyEscapeGuards_HandleCellSelection() throws {
      // Arrange
      let source = "| Alpha | Beta |\n| :--- | ---: |\n| one two | three |\n| four | five |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      let geometry = try #require(textView.layout.tableControlGeometry(forTableAt: 0))
      let cell00Center = CGPoint(x: geometry.cellRects[0][0].midX, y: geometry.cellRects[0][0].midY)
      let cell11Center = CGPoint(x: geometry.cellRects[1][1].midX, y: geometry.cellRects[1][1].midY)
      let copyItem = NSMenuItem(
        title: "Copy", action: #selector(NoteTextView.copy(_:)), keyEquivalent: "")
      let cutItem = NSMenuItem(
        title: "Cut", action: #selector(NoteTextView.cut(_:)), keyEquivalent: "")

      // Act
      sendMouseEvent(.leftMouseDown, at: cell00Center, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: cell00Center, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDown, at: cell11Center, modifierFlags: [.shift], in: textView, window: window)
      sendMouseEvent(
        .leftMouseUp, at: cell11Center, modifierFlags: [.shift], in: textView, window: window)
      let shiftClickSelection = textView.tableCellSelection

      textView.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
      let markdownAfterDelete = textView.model.document.exportMarkdown()
      textView.undo(nil)
      let markdownAfterDeleteUndo = textView.model.document.exportMarkdown()

      session.table.selectRow(1)
      textView.isReadOnly = true
      let isCopyEnabledReadOnly = textView.validateUserInterfaceItem(copyItem)
      let isCutEnabledReadOnly = textView.validateUserInterfaceItem(cutItem)
      textView.doCommand(by: #selector(NSResponder.deleteForward(_:)))
      let markdownAfterReadOnlyDelete = textView.model.document.exportMarkdown()
      textView.isReadOnly = false
      textView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
      let selectionAfterEscape = textView.tableCellSelection

      // Assert
      #expect(
        shiftClickSelection
          == EditorTableCellSelection(
            tableStartParagraph: 0, anchorRow: 0, anchorColumn: 0, headRow: 1, headColumn: 1))
      #expect(markdownAfterDelete == "|  |  |\n| :--- | ---: |\n|  |  |\n| four | five |")
      #expect(markdownAfterDeleteUndo == source)
      #expect(isCopyEnabledReadOnly)
      #expect(!isCutEnabledReadOnly)
      #expect(markdownAfterReadOnlyDelete == source)
      #expect(selectionAfterEscape == nil)
    }

    @Test func appKitHost_TableAddRowAndColumnButtons_AppendWithUndoAndReadOnlyGuard() throws {
      // Arrange
      let source = "Intro\n\n| A | B |\n| :--- | ---: |\n| 1 | 2 |\n| 3 | 4 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      let initialGeometry = try #require(textView.layout.tableControlGeometry(forTableAt: 2))

      // Act
      let renderedSnapshot = textView.snapshot(of: textView.bounds, scale: 1)
      let addRowPoint = CGPoint(
        x: initialGeometry.addRowButtonRect.midX, y: initialGeometry.addRowButtonRect.midY)
      sendMouseEvent(.leftMouseDown, at: addRowPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: addRowPoint, in: textView, window: window)
      let rowCountAfterAddRow = session.table.cellCoordinate(
        at: TextPosition(paragraph: 2, offset: 0))?.rowCount
      textView.undo(nil)
      let markdownAfterAddRowUndo = textView.model.document.exportMarkdown()

      let addColGeometry = try #require(textView.layout.tableControlGeometry(forTableAt: 2))
      let addColPoint = CGPoint(
        x: addColGeometry.addColumnButtonRect.midX, y: addColGeometry.addColumnButtonRect.midY)
      sendMouseEvent(.leftMouseDown, at: addColPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: addColPoint, in: textView, window: window)
      let colCountAfterAddCol = session.table.cellCoordinate(
        at: TextPosition(paragraph: 2, offset: 0))?.columnCount
      textView.undo(nil)
      let markdownAfterAddColUndo = textView.model.document.exportMarkdown()

      textView.isReadOnly = true
      sendMouseEvent(.leftMouseDown, at: addRowPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: addRowPoint, in: textView, window: window)
      let markdownAfterReadOnlyAdd = textView.model.document.exportMarkdown()

      // Assert
      #expect(renderedSnapshot != nil)
      #expect(rowCountAfterAddRow == 4)
      #expect(markdownAfterAddRowUndo == source)
      #expect(colCountAfterAddCol == 3)
      #expect(markdownAfterAddColUndo == source)
      #expect(markdownAfterReadOnlyAdd == source)
    }

    @Test func appKitHost_TableRowAndColumnHandles_ReorderBodyRowsAndColumnsWithHeaderProtection()
      throws
    {
      // Arrange
      let source = "Intro\n\n| A | B |\n| :--- | ---: |\n| 1 | 2 |\n| 3 | 4 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      let handleGeometry = try #require(textView.layout.tableControlGeometry(forTableAt: 2))
      let headerHandlePoint = CGPoint(
        x: handleGeometry.rowHandleRects[0].midX, y: handleGeometry.rowHandleRects[0].midY)
      let rowTwoCenterY = handleGeometry.cellRects[2][0].midY

      // Act
      sendMouseEvent(.leftMouseDown, at: headerHandlePoint, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDragged, at: CGPoint(x: headerHandlePoint.x, y: rowTwoCenterY), in: textView,
        window: window)
      sendMouseEvent(
        .leftMouseUp, at: CGPoint(x: headerHandlePoint.x, y: rowTwoCenterY), in: textView,
        window: window)
      let selectionAfterHeaderHandle = textView.tableCellSelection
      let markdownAfterHeaderHandleDrag = textView.model.document.exportMarkdown()

      let rowOneHandlePoint = CGPoint(
        x: handleGeometry.rowHandleRects[1].midX, y: handleGeometry.rowHandleRects[1].midY)
      sendMouseEvent(.leftMouseDown, at: rowOneHandlePoint, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDragged, at: CGPoint(x: rowOneHandlePoint.x, y: rowTwoCenterY), in: textView,
        window: window)
      sendMouseEvent(
        .leftMouseUp, at: CGPoint(x: rowOneHandlePoint.x, y: rowTwoCenterY), in: textView,
        window: window)
      let markdownAfterRowReorder = textView.model.document.exportMarkdown()
      textView.undo(nil)
      let markdownAfterRowReorderUndo = textView.model.document.exportMarkdown()

      let colHandleGeometry = try #require(textView.layout.tableControlGeometry(forTableAt: 2))
      let colZeroHandlePoint = CGPoint(
        x: colHandleGeometry.columnHandleRects[0].midX,
        y: colHandleGeometry.columnHandleRects[0].midY)
      let colOneCenterX = colHandleGeometry.cellRects[0][1].midX
      sendMouseEvent(.leftMouseDown, at: colZeroHandlePoint, in: textView, window: window)
      sendMouseEvent(
        .leftMouseDragged, at: CGPoint(x: colOneCenterX, y: colZeroHandlePoint.y), in: textView,
        window: window)
      sendMouseEvent(
        .leftMouseUp, at: CGPoint(x: colOneCenterX, y: colZeroHandlePoint.y), in: textView,
        window: window)
      let markdownAfterColReorder = textView.model.document.exportMarkdown()
      textView.undo(nil)
      let markdownAfterColReorderUndo = textView.model.document.exportMarkdown()

      // Assert
      #expect(
        selectionAfterHeaderHandle
          == EditorTableCellSelection.row(0, columnCount: 2, tableStartParagraph: 2))
      #expect(markdownAfterHeaderHandleDrag == source)
      #expect(
        markdownAfterRowReorder == "Intro\n\n| A | B |\n| :--- | ---: |\n| 3 | 4 |\n| 1 | 2 |")
      #expect(markdownAfterRowReorderUndo == source)
      #expect(
        markdownAfterColReorder == "Intro\n\n| B | A |\n| --: | :-- |\n| 2 | 1 |\n| 4 | 3 |")
      #expect(markdownAfterColReorderUndo == source)
    }

    @Test func appKitHost_TableColumnResizeDrag_SupportsPreviewCancelCommitUndoAndReadOnlyGuard()
      throws
    {
      // Arrange
      let source = "Intro\n\n| A | B |\n| :--- | ---: |\n| 1 | 2 |\n| 3 | 4 |"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }
      textView.allowsTableColumnResize = true
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      let resizeGeometry = try #require(textView.layout.tableControlGeometry(forTableAt: 2))
      let boundaryPoint = CGPoint(
        x: resizeGeometry.columnBoundaryRects[0].midX,
        y: resizeGeometry.columnBoundaryRects[0].midY)
      let resizedPoint = CGPoint(x: boundaryPoint.x + 50, y: boundaryPoint.y)
      let revisionBeforeResize = textView.model.revision

      // Act
      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseDragged, at: resizedPoint, in: textView, window: window)
      let hasPreviewDuringDrag = textView.tableColumnResizer.hasActivePreview
      let revisionDuringResizeDrag = textView.model.revision
      let canUndoDuringResizeDrag = textView.model.history.canUndo
      textView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
      let hasPreviewAfterCancel = textView.tableColumnResizer.hasActivePreview
      let widthsAfterCancel = session.table.columnWidths(at: TextPosition(paragraph: 2, offset: 0))

      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseDragged, at: resizedPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: resizedPoint, in: textView, window: window)
      let hasPreviewAfterCommit = textView.tableColumnResizer.hasActivePreview
      let committedWidths = try #require(
        session.table.columnWidths(at: TextPosition(paragraph: 2, offset: 0)))
      textView.undo(nil)
      let widthsAfterResizeUndo = session.table.columnWidths(
        at: TextPosition(paragraph: 2, offset: 0))

      textView.isReadOnly = true
      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseDragged, at: resizedPoint, in: textView, window: window)
      sendMouseEvent(.leftMouseUp, at: resizedPoint, in: textView, window: window)
      let widthsAfterReadOnlyResize = session.table.columnWidths(
        at: TextPosition(paragraph: 2, offset: 0))

      // Assert
      #expect(hasPreviewDuringDrag)
      #expect(revisionDuringResizeDrag == revisionBeforeResize)
      #expect(!canUndoDuringResizeDrag)
      #expect(!hasPreviewAfterCancel)
      #expect(widthsAfterCancel == [nil, nil])
      #expect(!hasPreviewAfterCommit)
      #expect(committedWidths.count == 2)
      #expect(committedWidths[0] != nil)
      #expect(widthsAfterResizeUndo == [nil, nil])
      #expect(widthsAfterReadOnlyResize == [nil, nil])
    }

    @Test func swiftUIModifier_TableOverflowModeAndHorizontalScroll_AppliesAndScrollsWideTable()
      throws
    {
      // Arrange
      let wideTable = """
        | ColumnAlphaOne | ColumnBetaTwo | ColumnGammaThree | ColumnDeltaFour | ColumnEpsilonFive |
        | --- | --- | --- | --- | --- |
        | ValueAlphaOne | ValueBetaTwo | ValueGammaThree | ValueDeltaFour | ValueEpsilonFive |
        """
      let state = TableOverflowHostState(
        markdown: wideTable,
        documentID: Self.docID,
        tableOverflowMode: .wrap)
      let host = mount(TableOverflowHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      editorView.widthDidChange(280)
      pump(host.hosting)

      // Act
      let initialMode = editorView.tableOverflowMode
      let headerID = editorView.model.document.paragraphs[0].id
      let wrapGeometry = try #require(editorView.layout.tableControlGeometry(forTableAt: 0))
      let wrapCenter = CGPoint(
        x: wrapGeometry.tableFrame.midX, y: wrapGeometry.tableFrame.midY)
      let didScrollInWrap = editorView.scrollTableHorizontally(by: -60, at: wrapCenter)

      state.tableOverflowMode = .scroll
      pump(host.hosting)
      editorView.widthDidChange(280)
      let scrollMode = editorView.tableOverflowMode
      let maxOffset = editorView.layout.maxTableHorizontalOffset(forTableAt: 0)
      let scrollGeometry = try #require(editorView.layout.tableControlGeometry(forTableAt: 0))
      let scrollCenter = CGPoint(
        x: scrollGeometry.tableFrame.midX, y: scrollGeometry.tableFrame.midY)
      let didScrollForward = editorView.scrollTableHorizontally(by: -60, at: scrollCenter)
      let offsetAfterForward = editorView.layout.tableHorizontalOffset(
        forHeaderParagraphID: headerID)
      let didScrollBack = editorView.scrollTableHorizontally(by: 60, at: scrollCenter)
      let offsetAfterBack = editorView.layout.tableHorizontalOffset(forHeaderParagraphID: headerID)

      // Assert
      #expect(initialMode == .wrap)
      #expect(!didScrollInWrap)
      #expect(scrollMode == .scroll)
      #expect(maxOffset > 0)
      #expect(didScrollForward)
      #expect(offsetAfterForward > 0)
      #expect(offsetAfterForward <= maxOffset)
      #expect(didScrollBack)
      #expect(offsetAfterBack == 0)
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
      clickCount: Int = 1,
      modifierFlags: NSEvent.ModifierFlags = [],
      in textView: NoteTextView,
      window: NSWindow
    ) {
      let windowPoint = textView.convert(viewPoint, to: nil)
      guard
        let event = NSEvent.mouseEvent(
          with: type,
          location: windowPoint,
          modifierFlags: modifierFlags,
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: clickCount,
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

    private func mount<V: View>(_ view: V) -> (window: NSWindow, hosting: NSHostingView<V>) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 320)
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
