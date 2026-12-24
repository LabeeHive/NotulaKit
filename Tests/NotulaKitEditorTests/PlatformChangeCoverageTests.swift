import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Observation
import SwiftUI
import Testing
import UniformTypeIdentifiers
import os

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit

  @testable import NotulaKitAppKit

  @MainActor
  private final class CoverageStubMenuItem: NSObject, NSValidatedUserInterfaceItem {
    var action: Selector?
    var tag = 0

    init(action: Selector) {
      self.action = action
      super.init()
    }
  }
#elseif os(iOS)
  import UIKit

  @testable import NotulaKitUIKit

  private final class CoverageStubUIDropSession: NSObject, UIDropSession {
    var localDragSession: (any UIDragSession)?
    var progressIndicatorStyle: UIDropSessionProgressIndicatorStyle = .default
    var items: [UIDragItem]
    var allowsMoveOperation = false
    var isRestrictedToDraggingApplication = false
    nonisolated let progress = Progress(totalUnitCount: 1)
    private let dropLocation: CGPoint

    init(items: [UIDragItem], location: CGPoint) {
      self.items = items
      dropLocation = location
      super.init()
    }

    func canLoadObjects(ofClass aClass: any NSItemProviderReading.Type) -> Bool {
      items.contains { $0.itemProvider.canLoadObject(ofClass: aClass) }
    }

    func hasItemsConforming(toTypeIdentifiers typeIdentifiers: [String]) -> Bool {
      items.contains { item in
        typeIdentifiers.contains { item.itemProvider.hasItemConformingToTypeIdentifier($0) }
      }
    }

    func loadObjects(
      ofClass aClass: any NSItemProviderReading.Type,
      completion: @escaping ([any NSItemProviderReading]) -> Void
    ) -> Progress {
      completion([])
      return progress
    }

    func location(in view: UIView) -> CGPoint {
      dropLocation
    }
  }

  private final class CoveragePanGestureRecognizer: UIPanGestureRecognizer {
    var stubLocation: CGPoint = .zero
    var stubTranslation: CGPoint = .zero
    var stubVelocity = CGPoint(x: 160, y: 0)
    var stubState: UIGestureRecognizer.State = .possible

    override var state: UIGestureRecognizer.State {
      get { stubState }
      set { stubState = newValue }
    }

    override func location(in view: UIView?) -> CGPoint {
      stubLocation
    }

    override func translation(in view: UIView?) -> CGPoint {
      stubTranslation
    }

    override func velocity(in view: UIView?) -> CGPoint {
      stubVelocity
    }
  }
#endif

@MainActor
private final class CoverageStubHost: EditorHostProtocol {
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
  var onMetrics: ((EditMetrics) -> Void)?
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
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 320, height: 400))
  }

  func performEdit(_ action: () -> Void) {
    performEditCount += 1
    action()
    underlyingLayout.update(underlyingModel)
    onStateChange?()
    onMetrics?(EditMetrics())
  }

  func flushExport() {}
  func refreshAfterAttachmentPreview() {}
  func notifySelectionChange() {}
  func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {}
  func focus() {}
  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {}
  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {}
  func viewRect(forDocumentRect rect: CGRect) -> CGRect { rect }
}

private final class LoaderCallCounter: Sendable {
  private let storage = OSAllocatedUnfairLock(initialState: 0)

  var count: Int { storage.withLock { $0 } }

  func increment() {
    storage.withLock { $0 += 1 }
  }
}

@MainActor
@Observable
private final class CoverageHostViewState {
  var markdown: String
  var placeholder: String?
  var allowsTableColumnResize = false
  var onDrop: ((EditorDropPayload) -> Bool)?
  var theme: NoteTheme?
  let session: NotulaEditorSession

  init(markdown: String, documentID: UUID) {
    self.markdown = markdown
    session = NotulaEditorSession(documentID: documentID)
  }
}

private struct CoverageHostView: View {
  @Bindable var state: CoverageHostViewState

  var body: some View {
    NotulaMarkdownEditor(markdown: $state.markdown, accessibilityLabel: "Coverage Editor")
      .editorSession(state.session)
      .noteTheme(state.theme)
      .placeholder(state.placeholder)
      .allowsTableColumnResize(state.allowsTableColumnResize)
      .onDrop(state.onDrop)
  }
}

@MainActor
struct PlatformChangeCoverageTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x20, 0x03))
  private static let twoByTwoTable =
    "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"

  // MARK: - Tests

  @Test func session_OnlyHostDeallocated_ReturnsNilStatisticsAndDetaches() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = CoverageStubHost(markdown: "Only host")
    session.attachHost(host)
    host.isAlive = false

    // Act
    let stats = session.documentStatistics()

    // Assert
    #expect(stats == nil)
    #expect(!session.isAttached)
  }

  @Test func insertionProxy_AnchorParagraphMissing_RejectsInvalidRangeWithoutEdit() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = CoverageStubHost(markdown: "Body")
    session.attachHost(host)
    let captured = try #require(
      session.insertion.capture(at: TextPosition(paragraph: 0, offset: 0)))
    var anchor = captured
    anchor.paragraphID = 987_654

    // Act
    let outcome = session.insertion.apply(.text("x"), at: anchor)

    // Assert
    #expect(outcome == .rejected(.invalidRange))
    #expect(host.performEditCount == 0)
  }

  @Test func insertionProxy_MissingParagraphAndStaleRevision_PrefersInvalidRange() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = CoverageStubHost(markdown: "Body")
    session.attachHost(host)
    let captured = try #require(
      session.insertion.capture(at: TextPosition(paragraph: 0, offset: 0)))
    var anchor = captured
    anchor.paragraphID = 987_654
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    host.underlyingModel.insert("x")

    // Act
    let outcome = session.insertion.apply(.text("y"), at: anchor)

    // Assert
    #expect(outcome == .rejected(.invalidRange))
    #expect(host.performEditCount == 0)
  }

  @Test func insertionProxy_SelectionEndParagraphMissing_RejectsInvalidRangeWithoutEdit() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = CoverageStubHost(markdown: "Body")
    session.attachHost(host)
    let captured = try #require(
      session.insertion.capture(at: TextPosition(paragraph: 0, offset: 0)))
    var anchor = captured
    anchor.selectionEndParagraphID = 987_654
    anchor.selectionEndOffset = 1

    // Act
    let outcome = session.insertion.apply(.text("x"), at: anchor)

    // Assert
    #expect(outcome == .rejected(.invalidRange))
    #expect(host.performEditCount == 0)
  }

  @Test func insertionProxy_ComposingAtCapture_RejectsComposingBeforeParagraphChecks() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = CoverageStubHost(markdown: "Body")
    session.attachHost(host)
    let captured = try #require(
      session.insertion.capture(at: TextPosition(paragraph: 0, offset: 0)))
    var anchor = captured
    anchor.isComposingAtCapture = true
    anchor.paragraphID = 987_654

    // Act
    let outcome = session.insertion.apply(.text("x"), at: anchor)

    // Assert
    #expect(outcome == .rejected(.composing))
    #expect(host.performEditCount == 0)
  }

  @Test func insertionProxy_ValidPayload_AppliesThroughHostOnce() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = CoverageStubHost(markdown: "Body")
    session.attachHost(host)
    let anchor = try #require(session.insertion.capture(at: TextPosition(paragraph: 0, offset: 4)))

    // Act
    let outcome = session.insertion.apply(.text("!"), at: anchor)

    // Assert
    #expect(outcome == .applied)
    #expect(host.performEditCount == 1)
    #expect(host.underlyingModel.document.exportMarkdown() == "Body!")
  }

  #if os(macOS)
    @Test func appKitPlaceholder_NonEmptyDocumentUnderFixedBlankLine_KeepsLayoutHeight() throws {
      // Arrange
      var fixedTheme = NoteTheme.standard(dark: false)
      fixedTheme.blankLineDisplayMode = .fixed(8)
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      state.theme = fixedTheme
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))

      // Act
      let heightBefore = textView.layout.totalHeight
      state.placeholder = "Write something..."
      pumpMac(host.hosting)
      let heightAfter = textView.layout.totalHeight

      // Assert
      #expect(heightAfter == heightBefore)
    }

    @Test func appKitPaste_MultiCellSelection_ClearsRectAndInsertsAtTopLeftWithSingleUndo() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 2, headColumn: 1)
      pasteboard.clearContents()
      pasteboard.setString("hi", forType: .string)

      // Act
      textView.paste(nil)
      let afterPaste = textView.model.document.exportMarkdown()
      textView.undo(nil)
      let afterUndo = textView.model.document.exportMarkdown()

      // Assert
      #expect(afterPaste.contains("hi"))
      #expect(!afterPaste.contains("1"))
      #expect(!afterPaste.contains("2"))
      #expect(!afterPaste.contains("3"))
      #expect(!afterPaste.contains("4"))
      #expect(afterUndo == Self.twoByTwoTable)
    }

    @Test func appKitPaste_ReadOnlyWithCellSelection_LeavesDocumentUnchanged() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0)
      textView.isReadOnly = true
      pasteboard.clearContents()
      pasteboard.setString("hi", forType: .string)

      // Act
      textView.paste(nil)
      textView.pasteAsPlainText(nil)
      let markdown = textView.model.document.exportMarkdown()

      // Assert
      #expect(markdown == Self.twoByTwoTable)
    }

    @Test func appKitPasteAsPlainText_WithoutCellSelection_InsertsAtCaret() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.clearContents()
      pasteboard.setString("!", forType: .string)

      // Act
      textView.pasteAsPlainText(nil)
      let markdown = textView.model.document.exportMarkdown()

      // Assert
      #expect(markdown == "Body!")
    }

    @Test(arguments: [" ", "\n", "text"])
    func appKitValidateMenu_NonEmptyString_EnablesPasteAndPlainPaste(_ text: String) throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      let pasteItem = CoverageStubMenuItem(action: #selector(NoteTextView.paste(_:)))
      let plainItem = CoverageStubMenuItem(action: #selector(NoteTextView.pasteAsPlainText(_:)))
      pasteboard.clearContents()
      pasteboard.setString(text, forType: .string)

      // Act
      let pasteValid = textView.validateUserInterfaceItem(pasteItem)
      let plainValid = textView.validateUserInterfaceItem(plainItem)

      // Assert
      #expect(pasteValid)
      #expect(plainValid)
    }

    @Test func appKitValidateMenu_ReadOnlyWithString_DisablesPasteItems() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.isReadOnly = true
      let pasteItem = CoverageStubMenuItem(action: #selector(NoteTextView.paste(_:)))
      let plainItem = CoverageStubMenuItem(action: #selector(NoteTextView.pasteAsPlainText(_:)))
      pasteboard.clearContents()
      pasteboard.setString("text", forType: .string)

      // Act
      let pasteValid = textView.validateUserInterfaceItem(pasteItem)
      let plainValid = textView.validateUserInterfaceItem(plainItem)

      // Assert
      #expect(!pasteValid)
      #expect(!plainValid)
    }

    @Test func appKitScheduleExport_DebouncedRealEdit_SchedulesPendingExport() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      textView.exportStrategy = .debounced(.seconds(5))
      textView.flushExport()
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))

      // Act
      textView.edit { textView.model.insert("!") }
      let hasPending = textView.hasPendingExport
      textView.flushExport()

      // Assert
      #expect(hasPending)
      #expect(!textView.hasPendingExport)
    }

    @Test func appKitScheduleExport_ImmediateStrategyAfterPending_CancelsPendingExport() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      textView.exportStrategy = .debounced(.seconds(5))
      textView.flushExport()
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      textView.edit { textView.model.insert("!") }
      let hadPending = textView.hasPendingExport

      // Act
      textView.exportStrategy = .immediate
      textView.edit { textView.model.insert("?") }

      // Assert
      #expect(hadPending)
      #expect(!textView.hasPendingExport)
    }

    @Test func appKitColumnResize_AppliedCommit_ClearsCellSelection() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      state.allowsTableColumnResize = true
      let host = mountMac(CoverageHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let geometry = try #require(textView.layout.tableControlGeometry(forTableAt: 0))
      let boundary = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 1, headRow: 1, headColumn: 1)
      let dragged = CGPoint(x: boundary.x + 30, y: boundary.y)

      // Act
      sendMacMouse(.leftMouseDown, at: boundary, in: textView, window: host.window)
      sendMacMouse(.leftMouseDragged, at: dragged, in: textView, window: host.window)
      let hasPreviewDuringDrag = textView.tableColumnResizer.hasActivePreview
      sendMacMouse(.leftMouseUp, at: dragged, in: textView, window: host.window)
      let widths = EditorTableOperations.columnWidths(
        in: textView.model, at: TextPosition(paragraph: 0, offset: 0))

      // Assert
      #expect(hasPreviewDuringDrag)
      #expect(widths?.first != nil)
      #expect(textView.tableCellSelection == nil)
    }

  #elseif os(iOS)
    @Test func uiKitPlaceholder_NonEmptyDocumentUnderFixedBlankLine_KeepsLayoutHeight() throws {
      // Arrange
      var fixedTheme = NoteTheme.standard(dark: false)
      fixedTheme.blankLineDisplayMode = .fixed(8)
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      state.theme = fixedTheme
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))

      // Act
      let heightBefore = editor.layout.totalHeight
      state.placeholder = "Write something..."
      pumpIOS(host.controller.view)
      let heightAfter = editor.layout.totalHeight

      // Assert
      #expect(heightAfter == heightBefore)
    }

    @Test func uiKitPaste_MultiCellSelection_ClearsRectAndInsertsAtTopLeftWithSingleUndo() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let pasteboard = UIPasteboard.withUniqueName()
      defer {
        editor.pasteboard = .general
        UIPasteboard.remove(withName: pasteboard.name)
      }
      editor.pasteboard = pasteboard
      editor.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 2, headColumn: 1)
      pasteboard.string = "hi"

      // Act
      editor.paste(nil)
      let afterPaste = editor.model.document.exportMarkdown()
      editor.undoCommand()
      let afterUndo = editor.model.document.exportMarkdown()

      // Assert
      #expect(afterPaste.contains("hi"))
      #expect(!afterPaste.contains("1"))
      #expect(!afterPaste.contains("2"))
      #expect(!afterPaste.contains("3"))
      #expect(!afterPaste.contains("4"))
      #expect(afterUndo == Self.twoByTwoTable)
    }

    @Test func uiKitPaste_ReadOnlyWithCellSelection_LeavesDocumentUnchanged() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let pasteboard = UIPasteboard.withUniqueName()
      defer {
        editor.pasteboard = .general
        UIPasteboard.remove(withName: pasteboard.name)
      }
      editor.pasteboard = pasteboard
      editor.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0)
      editor.isReadOnly = true
      pasteboard.string = "hi"

      // Act
      editor.paste(nil)
      editor.pasteAsPlainText(nil)
      let markdown = editor.model.document.exportMarkdown()

      // Assert
      #expect(markdown == Self.twoByTwoTable)
    }

    @Test func uiKitPasteAsPlainText_WithoutCellSelection_InsertsAtCaret() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let pasteboard = UIPasteboard.withUniqueName()
      defer {
        editor.pasteboard = .general
        UIPasteboard.remove(withName: pasteboard.name)
      }
      editor.pasteboard = pasteboard
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.string = "!"

      // Act
      editor.pasteAsPlainText(nil)
      let markdown = editor.model.document.exportMarkdown()

      // Assert
      #expect(markdown == "Body!")
    }

    @Test func uiKitColumnResize_PanLocationOffBoundaryAfterTranslation_DoesNotBegin() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      state.allowsTableColumnResize = true
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let geometry = try #require(editor.layout.tableControlGeometry(forTableAt: 0))
      let boundary = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)
      let pan = CoveragePanGestureRecognizer()
      pan.stubTranslation = CGPoint(x: 120, y: 0)
      pan.stubLocation = boundary
      pan.stubVelocity = CGPoint(x: 180, y: 0)

      // Act
      let shouldBegin = editor.shouldBeginTableInteractionPan(for: pan)

      // Assert
      #expect(!shouldBegin)
    }

    @Test func uiKitColumnResize_PanWithoutTranslationOnBoundary_Begins() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      state.allowsTableColumnResize = true
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let geometry = try #require(editor.layout.tableControlGeometry(forTableAt: 0))
      let boundary = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)
      let pan = CoveragePanGestureRecognizer()
      pan.stubLocation = boundary
      pan.stubVelocity = CGPoint(x: 180, y: 0)

      // Act
      let shouldBegin = editor.shouldBeginTableInteractionPan(for: pan)

      // Assert
      #expect(shouldBegin)
    }

    @Test func uiKitScheduleExport_DebouncedRealEdit_SchedulesPendingExport() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.exportStrategy = .debounced(.seconds(5))
      editor.flushExport()
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))

      // Act
      editor.edit { editor.model.insert("!") }
      let hasPending = editor.hasPendingExport
      editor.flushExport()

      // Assert
      #expect(hasPending)
      #expect(!editor.hasPendingExport)
    }

    @Test func uiKitScheduleExport_ImmediateStrategyAfterPending_CancelsPendingExport() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.exportStrategy = .debounced(.seconds(5))
      editor.flushExport()
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      editor.edit { editor.model.insert("!") }
      let hadPending = editor.hasPendingExport

      // Act
      editor.exportStrategy = .immediate
      editor.edit { editor.model.insert("?") }

      // Assert
      #expect(hadPending)
      #expect(!editor.hasPendingExport)
    }

    @Test func uiKitScheduleExport_ZeroDurationDebouncedAfterPending_CancelsPendingExport() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.exportStrategy = .debounced(.seconds(5))
      editor.flushExport()
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      editor.edit { editor.model.insert("!") }
      let hadPending = editor.hasPendingExport

      // Act
      editor.exportStrategy = .debounced(.zero)
      editor.edit { editor.model.insert("?") }

      // Assert
      #expect(hadPending)
      #expect(!editor.hasPendingExport)
    }

    @Test func uiKitDrop_URLProviderWithDataOnly_DeliversURLItem() async throws {
      // Arrange
      let provider = NSItemProvider()
      provider.registerDataRepresentation(
        forTypeIdentifier: UTType.url.identifier, visibility: .all
      ) { completion in
        completion(Data("https://example.com/a".utf8), nil)
        return nil
      }

      // Act
      let items = try await droppedItems(from: [provider])

      // Assert
      #expect(items == [.url(try #require(URL(string: "https://example.com/a")))])
    }

    @Test func uiKitDrop_FileURLProviderWithDataOnly_DeliversFileURLItem() async throws {
      // Arrange
      let provider = NSItemProvider()
      provider.registerDataRepresentation(
        forTypeIdentifier: UTType.fileURL.identifier, visibility: .all
      ) { completion in
        completion(Data("file:///tmp/coverage-note.txt".utf8), nil)
        return nil
      }

      // Act
      let items = try await droppedItems(from: [provider])

      // Assert
      #expect(items == [.fileURL(URL(fileURLWithPath: "/tmp/coverage-note.txt"))])
    }

    @Test func uiKitDrop_EmptyTextProviderBeforeTextProvider_KeepsOnlyNonEmptyText() async throws {
      // Arrange
      let emptyProvider = NSItemProvider()
      emptyProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.plainText.identifier, visibility: .all
      ) { completion in
        completion(Data(), nil)
        return nil
      }
      let textProvider = NSItemProvider()
      textProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.plainText.identifier, visibility: .all
      ) { completion in
        completion(Data("kept".utf8), nil)
        return nil
      }

      // Act
      let items = try await droppedItems(from: [emptyProvider, textProvider])

      // Assert
      #expect(items == [.text("kept")])
    }

    @Test func uiKitDrop_SchemelessURLData_IsDroppedFromItems() async throws {
      // Arrange
      let badProvider = NSItemProvider()
      badProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.url.identifier, visibility: .all
      ) { completion in
        completion(Data("not a url".utf8), nil)
        return nil
      }
      let textProvider = NSItemProvider()
      textProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.plainText.identifier, visibility: .all
      ) { completion in
        completion(Data("after".utf8), nil)
        return nil
      }

      // Act
      let items = try await droppedItems(from: [badProvider, textProvider])

      // Assert
      #expect(items == [.text("after")])
    }

    @Test func uiKitDrop_ProviderFailingBothLoaders_KeepsOtherItems() async throws {
      // Arrange
      let failing = failingProvider(for: UTType.url.identifier)
      let textProvider = NSItemProvider()
      textProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.plainText.identifier, visibility: .all
      ) { completion in
        completion(Data("ok".utf8), nil)
        return nil
      }

      // Act
      let result = try await dropOutcome(providers: [failing, textProvider])

      // Assert
      #expect(result.items == [.text("ok")])
      #expect(result.markdown == "Start")
    }

    @Test
    func uiKitDrop_AllProvidersFailingBothLoaders_SkipsHookAndKeepsDocumentThenAcceptsNextDrop()
      async throws
    {
      // Arrange
      let urlCounter = LoaderCallCounter()
      let textCounter = LoaderCallCounter()
      let state = CoverageHostViewState(markdown: "Start", documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let interaction = UIDropInteraction(delegate: editor)
      let caretRect = editor.layout.caretRect(TextPosition(paragraph: 0, offset: 5))
      let location = CGPoint(x: caretRect.minX, y: caretRect.midY)
      let failingSession = CoverageStubUIDropSession(
        items: [
          UIDragItem(
            itemProvider: failingProvider(for: UTType.url.identifier, counter: urlCounter)),
          UIDragItem(
            itemProvider: failingProvider(for: UTType.plainText.identifier, counter: textCounter)),
        ],
        location: location)
      let sentinelSession = CoverageStubUIDropSession(
        items: [UIDragItem(itemProvider: NSItemProvider(object: "sentinel" as NSString))],
        location: location)
      let hookCounter = LoaderCallCounter()
      state.onDrop = { _ in
        hookCounter.increment()
        return true
      }
      pumpIOS(host.controller.view)

      // Act
      editor.dropInteraction(interaction, performDrop: failingSession)
      pumpIOS(
        host.controller.view, iterations: 50,
        until: { urlCounter.count > 0 && textCounter.count > 0 })
      let handlersCalled = urlCounter.count > 0 && textCounter.count > 0
      pumpIOS(host.controller.view, iterations: 50)
      let hookCallsAfterFailure = hookCounter.count
      let markdownAfterFailure = editor.model.document.exportMarkdown()
      let items = await withCheckedContinuation { continuation in
        var hasResumed = false
        state.onDrop = { payload in
          if !hasResumed {
            hasResumed = true
            continuation.resume(returning: payload.items)
          }
          return true
        }
        editor.dropInteraction(interaction, performDrop: sentinelSession)
      }

      // Assert
      #expect(handlersCalled)
      #expect(hookCallsAfterFailure == 0)
      #expect(markdownAfterFailure == "Start")
      #expect(items == [.text("sentinel")])
    }

    @Test func uiKitDrop_ProviderOfferingObjectAndData_PrefersLoadObjectResult() async throws {
      // Arrange
      let provider = NSItemProvider(object: "from-object" as NSString)
      provider.registerDataRepresentation(
        forTypeIdentifier: UTType.plainText.identifier, visibility: .all
      ) { completion in
        completion(Data("from-data".utf8), nil)
        return nil
      }

      // Act
      let items = try await droppedItems(from: [provider])

      // Assert
      #expect(items == [.text("from-object")])
    }

    @Test func uiKitColumnResize_ExplicitWidthDiffersFromMeasured_StartsFromExplicitWidth() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      state.allowsTableColumnResize = true
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let geometry = try #require(editor.layout.tableControlGeometry(forTableAt: 0))
      let boundary = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)
      let setOutcome = EditorTableOperations.setColumnWidth(
        180, at: 0, inTableAt: 0, in: editor.model)

      // Act
      let hasPreviewDuringDrag = panColumnBoundary(on: editor, from: boundary, by: 30)
      let widths = EditorTableOperations.columnWidths(
        in: editor.model, at: TextPosition(paragraph: 0, offset: 0))

      // Assert
      #expect(setOutcome.isApplied)
      #expect(hasPreviewDuringDrag)
      #expect(widths?.first == 210)
    }

    @Test func uiKitColumnResize_AppliedCommit_ClearsStoredCellSelection() throws {
      // Arrange
      let state = CoverageHostViewState(markdown: Self.twoByTwoTable, documentID: Self.docID)
      state.allowsTableColumnResize = true
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let geometry = try #require(editor.layout.tableControlGeometry(forTableAt: 0))
      let boundary = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)
      editor.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 1, headRow: 1, headColumn: 1)

      // Act
      let hasPreviewDuringDrag = panColumnBoundary(on: editor, from: boundary, by: 30)
      let widths = EditorTableOperations.columnWidths(
        in: editor.model, at: TextPosition(paragraph: 0, offset: 0))

      // Assert
      #expect(hasPreviewDuringDrag)
      #expect(widths?.first != nil)
      #expect(editor.tableCellSelection == nil)
    }
  #endif

  // MARK: - Private methods

  #if os(macOS)
    private func mountMac<V: View>(_ view: V) -> (window: NSWindow, hosting: NSHostingView<V>) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 420, height: 360)
      let window = NSWindow(
        contentRect: hosting.frame,
        styleMask: [.titled, .resizable],
        backing: .buffered,
        defer: false)
      window.contentView = hosting
      window.layoutIfNeeded()
      pumpMac(hosting)
      return (window, hosting)
    }

    private func sendMacMouse(
      _ type: NSEvent.EventType,
      at point: CGPoint,
      in textView: NoteTextView,
      window: NSWindow
    ) {
      let windowPoint = textView.convert(point, to: nil)
      guard
        let event = NSEvent.mouseEvent(
          with: type,
          location: windowPoint,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: window.windowNumber,
          context: nil,
          eventNumber: 1,
          clickCount: 1,
          pressure: type == .leftMouseUp ? 0 : 1)
      else { return }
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

    private func pumpMac(_ view: NSView) {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      view.layoutSubtreeIfNeeded()
    }

    private func findMacEditorView(in root: NSView) -> NoteTextView? {
      if let scrollView = root as? NSScrollView, let doc = scrollView.documentView as? NoteTextView
      {
        return doc
      }
      for subview in root.subviews {
        if let found = findMacEditorView(in: subview) {
          return found
        }
      }
      return nil
    }
  #elseif os(iOS)
    private func mountIOS<V: View>(_ view: V) -> (
      window: UIWindow, controller: UIHostingController<V>
    ) {
      let controller = UIHostingController(rootView: view)
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
      window.rootViewController = controller
      window.makeKeyAndVisible()
      controller.view.frame = window.bounds
      pumpIOS(controller.view)
      return (window, controller)
    }

    private func teardownIOS(_ window: UIWindow) {
      window.isHidden = true
      window.rootViewController = nil
    }

    private func pumpIOS(_ view: UIView) {
      view.setNeedsLayout()
      view.layoutIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      view.layoutIfNeeded()
    }

    private func findIOSEditorView(in root: UIView) -> NoteEditorView? {
      if let editor = root as? NoteEditorView {
        return editor
      }
      for subview in root.subviews {
        if let found = findIOSEditorView(in: subview) {
          return found
        }
      }
      return nil
    }

    private func droppedItems(from providers: [NSItemProvider]) async throws -> [EditorDropItem] {
      let state = CoverageHostViewState(markdown: "Start", documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let interaction = UIDropInteraction(delegate: editor)
      let caretRect = editor.layout.caretRect(TextPosition(paragraph: 0, offset: 5))
      let session = CoverageStubUIDropSession(
        items: providers.map { UIDragItem(itemProvider: $0) },
        location: CGPoint(x: caretRect.minX, y: caretRect.midY))
      return await withCheckedContinuation { continuation in
        var hasResumed = false
        state.onDrop = { payload in
          if !hasResumed {
            hasResumed = true
            continuation.resume(returning: payload.items)
          }
          return true
        }
        pumpIOS(host.controller.view)
        editor.dropInteraction(interaction, performDrop: session)
      }
    }

    private func dropOutcome(
      providers: [NSItemProvider]
    ) async throws -> (items: [EditorDropItem], markdown: String) {
      let state = CoverageHostViewState(markdown: "Start", documentID: Self.docID)
      let host = mountIOS(CoverageHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let interaction = UIDropInteraction(delegate: editor)
      let caretRect = editor.layout.caretRect(TextPosition(paragraph: 0, offset: 5))
      let location = CGPoint(x: caretRect.minX, y: caretRect.midY)
      let session = CoverageStubUIDropSession(
        items: providers.map { UIDragItem(itemProvider: $0) }, location: location)
      let items = await withCheckedContinuation { continuation in
        var hasResumed = false
        state.onDrop = { payload in
          if !hasResumed {
            hasResumed = true
            continuation.resume(returning: payload.items)
          }
          return true
        }
        pumpIOS(host.controller.view)
        editor.dropInteraction(interaction, performDrop: session)
      }
      return (items, editor.model.document.exportMarkdown())
    }

    private func failingProvider(
      for typeIdentifier: String,
      counter: LoaderCallCounter = LoaderCallCounter()
    ) -> NSItemProvider {
      let provider = NSItemProvider()
      provider.registerDataRepresentation(
        forTypeIdentifier: typeIdentifier, visibility: .all
      ) { completion in
        counter.increment()
        completion(nil, CocoaError(.fileReadUnknown))
        return nil
      }
      return provider
    }

    private func pumpIOS(_ view: UIView, iterations: Int, until condition: () -> Bool = { false }) {
      guard iterations > 0, !condition() else { return }
      pumpIOS(view)
      pumpIOS(view, iterations: iterations - 1, until: condition)
    }

    private func panColumnBoundary(
      on editor: NoteEditorView,
      from start: CGPoint,
      by delta: CGFloat,
      beforeEnd: () -> Void = {}
    ) -> Bool {
      let pan = CoveragePanGestureRecognizer()
      let selector = NSSelectorFromString("didPanTableInteraction:")
      pan.stubState = .began
      pan.stubLocation = start
      pan.stubTranslation = .zero
      editor.perform(selector, with: pan)
      pan.stubState = .changed
      pan.stubLocation = CGPoint(x: start.x + delta, y: start.y)
      pan.stubTranslation = CGPoint(x: delta, y: 0)
      editor.perform(selector, with: pan)
      let hasPreviewDuringDrag = editor.tableColumnResizer.hasActivePreview
      beforeEnd()
      pan.stubState = .ended
      editor.perform(selector, with: pan)
      return hasPreviewDuringDrag
    }
  #endif
}
