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
private final class StubTablePasteHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
  var highlightedBlockRange: ClosedRange<Int>?
  var performEditCount = 0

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
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    underlyingLayout = NoteLayout(width: 320, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 320, height: 600))
  }

  func performEdit(_ action: () -> Void) {
    performEditCount += 1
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

  func simulatePaste(_ text: String?) -> Bool {
    onBeforePaste?(text, underlyingModel.caret) ?? false
  }
}

@MainActor
struct NotulaEditorTablePasteTests {
  // MARK: - Properties

  private static let docOneID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x01))
  private static let docTwoID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x02))

  // MARK: - Tests

  @Test func proxy_InterceptPasteReadCellsAndPasteAtAnchor_CompletesHostWorkflowWithUndoRedo()
    throws
  {
    // Arrange
    let source = "概要\n\n| A | B |\n| --- | --- |\n| old1 | old2 |\n| old3 | old4 |"
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubTablePasteHost(markdown: source)
    session.attachHost(host)
    let rowText = host.underlyingModel.document.paragraphs[4].content.text
    let colOneOffset = TableSyntax.cellRanges(rowText)[1].lowerBound
    host.underlyingModel.setCaret(TextPosition(paragraph: 4, offset: colOneOffset))
    var capturedAnchor: EditorInsertionAnchor?
    session.onInterceptPaste = { _, anchor in
      capturedAnchor = anchor
      return true
    }

    // Act
    let isClaimed = host.simulatePaste("x\ty\nz\tw")
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    let anchor = try #require(capturedAnchor)
    let coord = session.table.cellCoordinate(at: anchor)
    let existing = session.table.readCells(at: anchor, rowCount: 2, columnCount: 2)
    let grid = [["line1\nline2", "new2"], ["new3", "new4"]]
    let plan = session.table.planPaste(grid, at: anchor, newlineMode: .htmlBreak)
    let outcome = session.table.paste(grid, at: anchor, newlineMode: .htmlBreak)
    let afterPaste = host.underlyingModel.document.exportMarkdown()
    let undoOutcome = session.formatting.undo()
    let afterUndo = host.underlyingModel.document.exportMarkdown()
    let redoOutcome = session.formatting.redo()
    let afterRedo = host.underlyingModel.document.exportMarkdown()

    // Assert
    #expect(isClaimed == true)
    #expect(coord?.rowIndex == 1)
    #expect(coord?.columnIndex == 1)
    #expect(existing == [["old2", ""], ["old4", ""]])
    #expect(plan?.canApply == true)
    #expect(plan?.requiredAdditionalColumns == 1)
    #expect(outcome == .applied)
    #expect(
      afterPaste
        == "概要\n\n| A | B |  |\n| --- | --- | --- |\n| old1 | line1<br>line2 | new2 |\n| old3 | new3 | new4 |"
    )
    #expect(undoOutcome == .applied)
    #expect(afterUndo == source)
    #expect(redoOutcome == .applied)
    #expect(afterRedo == afterPaste)
  }

  @Test func proxy_PasteNewTableWithoutHeaderAfterParagraph_SeparatesWithBlankLine() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubTablePasteHost(markdown: "メモ本文")
    session.attachHost(host)
    let anchor = try #require(session.insertion.capture(at: TextPosition(paragraph: 0, offset: 4)))

    // Act
    let existingOutside = session.table.readCells(at: anchor, rowCount: 2, columnCount: 2)
    let outcome = session.table.paste(
      [["100", "200"], ["300", "400"]],
      at: anchor,
      hasHeaderRow: false,
      newlineMode: .htmlBreak)
    let exported = host.underlyingModel.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(existingOutside == nil)
    #expect(outcome == .applied)
    #expect(exported == "メモ本文\n\n|  |  |\n| --- | --- |\n| 100 | 200 |\n| 300 | 400 |")
    #expect(reloaded.paragraphs[2].content.block.kind == .tableHeader)
    #expect(reloaded.paragraphs[4].content.block.kind == .tableRow)
  }

  @Test func proxy_WhenReadOnlyComposingWrongDocumentOrDetached_RejectsSafely() throws {
    // Arrange
    let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let sessionOne = NotulaEditorSession(documentID: Self.docOneID)
    let sessionTwo = NotulaEditorSession(documentID: Self.docTwoID)
    let hostOne = StubTablePasteHost(markdown: source)
    let hostTwo = StubTablePasteHost(markdown: source)
    sessionOne.attachHost(hostOne)
    sessionTwo.attachHost(hostTwo)
    let anchorOne = try #require(
      sessionOne.insertion.capture(at: TextPosition(paragraph: 2, offset: 0)))
    let anchorTwo = try #require(
      sessionTwo.insertion.capture(at: TextPosition(paragraph: 2, offset: 0)))

    // Act
    let wrongDocRead = sessionOne.table.readCells(at: anchorTwo, rowCount: 1, columnCount: 1)
    let wrongDocPaste = sessionOne.table.paste([["x"]], at: anchorTwo)
    hostOne.isReadOnly = true
    let readOnlyPaste = sessionOne.table.paste([["x"]], at: anchorOne)
    hostOne.isReadOnly = false
    hostOne.underlyingModel.setMarked("い", selected: 1..<1)
    let composingPaste = sessionOne.table.paste([["x"]], at: anchorOne)
    hostOne.underlyingModel.cancelComposition()
    hostOne.isAlive = false
    let detachedRead = sessionOne.table.readCells(at: anchorOne, rowCount: 1, columnCount: 1)
    let detachedPlan = sessionOne.table.planPaste([["x"]], at: anchorOne)
    let detachedPaste = sessionOne.table.paste([["x"]], at: anchorOne)

    // Assert
    #expect(wrongDocRead == nil)
    #expect(wrongDocPaste == .rejected(.inactiveDocument))
    #expect(readOnlyPaste == .rejected(.readOnly))
    #expect(composingPaste == .rejected(.composing))
    #expect(detachedRead == nil)
    #expect(detachedPlan == nil)
    #expect(detachedPaste == .rejected(.detached))
    #expect(hostOne.underlyingModel.document.exportMarkdown() == source)
  }

  @Test func proxy_DeleteTable_RemovesTableSupportsUndoAndGuardsRejectedStates() {
    // Arrange
    let source = "導入\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
    let session = NotulaEditorSession(documentID: Self.docOneID)
    let host = StubTablePasteHost(markdown: source)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 4, offset: 0))

    // Act
    host.isReadOnly = true
    let readOnlyOutcome = session.table.deleteTable()
    let countAfterReadOnly = host.performEditCount
    host.isReadOnly = false
    host.underlyingModel.setMarked("あ", selected: 1..<1)
    let composingOutcome = session.table.deleteTable()
    let countAfterComposing = host.performEditCount
    host.underlyingModel.cancelComposition()
    let deleteOutcome = session.table.deleteTable()
    let countAfterDelete = host.performEditCount
    let markdownAfterDelete = host.underlyingModel.document.exportMarkdown()
    let undoOutcome = session.formatting.undo()
    let markdownAfterUndo = host.underlyingModel.document.exportMarkdown()

    // Assert
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(countAfterReadOnly == 0)
    #expect(composingOutcome == .rejected(.composing))
    #expect(countAfterComposing == 0)
    #expect(deleteOutcome == .applied)
    #expect(countAfterDelete == 1)
    #expect(markdownAfterDelete == "導入\n")
    #expect(undoOutcome == .applied)
    #expect(markdownAfterUndo == source)
  }

  #if os(macOS)
    @Test func contextMenu_InsideTable_ExposesTableSubmenuAndExecutesActionsWithUndo() throws {
      // Arrange
      let source = "冒頭\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |\n\n結び"
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
        styleMask: [.titled],
        backing: .buffered,
        defer: false)
      defer { window.orderOut(nil) }
      let textView = NoteTextView(markdown: source)
      textView.frame = NSRect(x: 0, y: 0, width: 480, height: 360)
      textView.isExportingImmediately = true
      window.contentView = textView
      textView.widthDidChange(480)

      // Act
      let headerMenu = try #require(
        contextMenu(in: textView, window: window, paragraph: 2, offset: 0))
      let headerTableSubmenu = try #require(tableSubmenu(in: headerMenu))
      let headerInsertAboveEnabled = menuItem(
        in: headerTableSubmenu, action: #selector(NoteTextView.tableInsertRowAboveAction(_:)))?
        .isEnabled
      let headerDeleteRowEnabled = menuItem(
        in: headerTableSubmenu, action: #selector(NoteTextView.tableDeleteRowAction(_:)))?
        .isEnabled
      let headerInsertBelowEnabled = menuItem(
        in: headerTableSubmenu, action: #selector(NoteTextView.tableInsertRowBelowAction(_:)))?
        .isEnabled
      let hasTopLevelInsertTableInTable = headerMenu.items.contains {
        $0.action == #selector(NoteTextView.insertTableAction(_:))
      }

      let bodyMenu = try #require(
        contextMenu(in: textView, window: window, paragraph: 4, offset: 0))
      let bodyTableSubmenu = try #require(tableSubmenu(in: bodyMenu))
      let bodyInsertAboveEnabled = menuItem(
        in: bodyTableSubmenu, action: #selector(NoteTextView.tableInsertRowAboveAction(_:)))?
        .isEnabled

      let insertRowItem = try #require(
        menuItem(
          in: bodyTableSubmenu, action: #selector(NoteTextView.tableInsertRowBelowAction(_:))))
      invokeMenuItem(insertRowItem)
      let rowCountAfterInsertRow = EditorTableOperations.cellCoordinate(in: textView.model)?
        .rowCount
      textView.undo(nil)
      let markdownAfterInsertRowUndo = textView.model.document.exportMarkdown()

      let insertColumnItem = try #require(
        menuItem(
          in: bodyTableSubmenu, action: #selector(NoteTextView.tableInsertColumnRightAction(_:))))
      invokeMenuItem(insertColumnItem)
      let columnCountAfterInsertColumn = EditorTableOperations.cellCoordinate(in: textView.model)?
        .columnCount
      textView.undo(nil)
      let markdownAfterInsertColumnUndo = textView.model.document.exportMarkdown()

      let deleteColumnItem = try #require(
        menuItem(
          in: bodyTableSubmenu, action: #selector(NoteTextView.tableDeleteColumnAction(_:))))
      invokeMenuItem(deleteColumnItem)
      let columnCountAfterDeleteColumn = EditorTableOperations.cellCoordinate(in: textView.model)?
        .columnCount
      let singleColumnMenu = try #require(
        contextMenu(in: textView, window: window, paragraph: 4, offset: 0))
      let singleColumnSubmenu = try #require(tableSubmenu(in: singleColumnMenu))
      let singleColumnDeleteEnabled = menuItem(
        in: singleColumnSubmenu, action: #selector(NoteTextView.tableDeleteColumnAction(_:)))?
        .isEnabled
      textView.undo(nil)
      let markdownAfterDeleteColumnUndo = textView.model.document.exportMarkdown()

      let alignRightItem = try #require(
        menuItem(
          in: bodyTableSubmenu, action: #selector(NoteTextView.tableAlignRightAction(_:))))
      invokeMenuItem(alignRightItem)
      let alignedDelimiter = textView.model.document.paragraphs[3].content.block.kind
      textView.undo(nil)
      let markdownAfterAlignUndo = textView.model.document.exportMarkdown()

      let deleteRowItem = try #require(
        menuItem(in: bodyTableSubmenu, action: #selector(NoteTextView.tableDeleteRowAction(_:))))
      invokeMenuItem(deleteRowItem)
      let rowCountAfterDeleteRow = EditorTableOperations.cellCoordinate(in: textView.model)?
        .rowCount
      textView.undo(nil)
      let markdownAfterDeleteRowUndo = textView.model.document.exportMarkdown()

      let deleteTableItem = try #require(
        menuItem(
          in: bodyTableSubmenu, action: #selector(NoteTextView.tableDeleteTableAction(_:))))
      invokeMenuItem(deleteTableItem)
      let isInTableAfterDelete = textView.model.isInTable
      let markdownAfterDeleteTable = textView.model.document.exportMarkdown()
      textView.undo(nil)
      let markdownAfterDeleteTableUndo = textView.model.document.exportMarkdown()

      let outsideMenu = try #require(
        contextMenu(in: textView, window: window, paragraph: 0, offset: 0))
      let hasTableSubmenuOutside = tableSubmenu(in: outsideMenu) != nil
      let hasInsertTableOutside = outsideMenu.items.contains {
        $0.action == #selector(NoteTextView.insertTableAction(_:))
      }

      textView.isReadOnly = true
      let readOnlyMenu = try #require(
        contextMenu(in: textView, window: window, paragraph: 4, offset: 0))
      let hasTableSubmenuInReadOnly = tableSubmenu(in: readOnlyMenu) != nil

      // Assert
      #expect(headerInsertAboveEnabled == false)
      #expect(headerDeleteRowEnabled == false)
      #expect(headerInsertBelowEnabled == true)
      #expect(!hasTopLevelInsertTableInTable)
      #expect(bodyInsertAboveEnabled == true)
      #expect(rowCountAfterInsertRow == 4)
      #expect(markdownAfterInsertRowUndo == source)
      #expect(columnCountAfterInsertColumn == 3)
      #expect(markdownAfterInsertColumnUndo == source)
      #expect(columnCountAfterDeleteColumn == 1)
      #expect(singleColumnDeleteEnabled == false)
      #expect(markdownAfterDeleteColumnUndo == source)
      #expect(alignedDelimiter == .tableDelimiter(alignments: [.right, .none]))
      #expect(markdownAfterAlignUndo == source)
      #expect(rowCountAfterDeleteRow == 2)
      #expect(markdownAfterDeleteRowUndo == source)
      #expect(!isInTableAfterDelete)
      #expect(markdownAfterDeleteTable == "冒頭\n\n\n結び")
      #expect(markdownAfterDeleteTableUndo == source)
      #expect(!hasTableSubmenuOutside)
      #expect(hasInsertTableOutside)
      #expect(!hasTableSubmenuInReadOnly)
    }

    // MARK: - Private methods

    private func contextMenu(
      in textView: NoteTextView,
      window: NSWindow,
      paragraph: Int,
      offset: Int
    ) -> NSMenu? {
      let caretRect = textView.layout.caretRect(TextPosition(paragraph: paragraph, offset: offset))
      let windowPoint = textView.convert(CGPoint(x: caretRect.minX + 2, y: caretRect.midY), to: nil)
      guard
        let event = NSEvent.mouseEvent(
          with: .rightMouseDown,
          location: windowPoint,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: 1,
          pressure: 1)
      else {
        return nil
      }
      return textView.menu(for: event)
    }

    private func tableSubmenu(in menu: NSMenu) -> NSMenu? {
      menu.items.first {
        $0.submenu?.items.contains {
          $0.action == #selector(NoteTextView.tableDeleteTableAction(_:))
        } == true
      }?.submenu
    }

    private func menuItem(in menu: NSMenu, action: Selector) -> NSMenuItem? {
      menu.items.first { $0.action == action }
    }

    private func invokeMenuItem(_ item: NSMenuItem) {
      guard let action = item.action, let target = item.target as? NSObject else { return }
      target.perform(action, with: item)
    }
  #endif
}
