import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Observation
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit

  @testable import NotulaKitAppKit

  @MainActor
  private final class AuditStubMenuItem: NSObject, NSValidatedUserInterfaceItem {
    var action: Selector?
    var tag = 0

    init(action: Selector) {
      self.action = action
      super.init()
    }
  }

  @MainActor
  private final class AuditStubDraggingInfo: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation: NSPoint
    var draggedImageLocation: NSPoint = .zero
    nonisolated var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard
    var draggingSource: Any?
    var draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight = .none

    init(pasteboard: NSPasteboard, location: NSPoint, window: NSWindow) {
      draggingPasteboard = pasteboard
      draggingLocation = location
      draggingDestinationWindow = window
      super.init()
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}

    func enumerateDraggingItems(
      options enumOpts: NSDraggingItemEnumerationOptions,
      for view: NSView?,
      classes classArray: [AnyClass],
      searchOptions: [NSPasteboard.ReadingOptionKey: Any],
      using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}

    func resetSpringLoading() {}
  }
#elseif os(iOS)
  import UIKit

  @testable import NotulaKitUIKit

  private final class AuditStubUIDropSession: NSObject, UIDropSession {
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

  private final class AuditOffsetPanGestureRecognizer: UIPanGestureRecognizer {
    var stubLocation: CGPoint = .zero
    var stubTranslation: CGPoint = .zero
    var stubVelocity = CGPoint(x: 160, y: 0)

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
private final class AuditStubHost: EditorHostProtocol {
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

@MainActor
@Observable
private final class AuditHostViewState {
  var markdown: String
  var placeholder: String?
  var allowsTableColumnResize: Bool
  var onDrop: ((EditorDropPayload) -> Bool)?
  var onInterceptPastePayload: ((EditorPastePayload) -> Bool)?
  var theme: NoteTheme?
  let session: NotulaEditorSession

  init(markdown: String, documentID: UUID) {
    self.markdown = markdown
    allowsTableColumnResize = false
    session = NotulaEditorSession(documentID: documentID)
  }
}

private struct AuditHostView: View {
  @Bindable var state: AuditHostViewState

  var body: some View {
    NotulaMarkdownEditor(markdown: $state.markdown, accessibilityLabel: "Audit Regression Editor")
      .editorSession(state.session)
      .noteTheme(state.theme)
      .placeholder(state.placeholder)
      .allowsTableColumnResize(state.allowsTableColumnResize)
      .onDrop(state.onDrop)
      .onInterceptPastePayload(state.onInterceptPastePayload)
  }
}

@MainActor
struct AuditSessionAndPlatformRegressionTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x20, 0x02))
  private static let samplePNGBytes = Data([0x89, 0x50, 0x4E, 0x47])

  // MARK: - Tests

  @Test func session_ActiveHostDeallocatedWithPendingHost_PromotesOnFirstCall() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let firstHost = AuditStubHost(markdown: "First host")
    let secondHost = AuditStubHost(markdown: "Second host text")
    session.attachHost(firstHost)
    session.attachHost(secondHost)
    firstHost.isAlive = false

    // Act
    let stats = session.documentStatistics()

    // Assert
    let resolved = try #require(stats)
    #expect(resolved.wordCount == 3)
    #expect(session.isAttached)
  }

  @Test func insertionProxy_RejectedPayloads_DoNotTriggerPerformEditOrMetrics() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = AuditStubHost(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    host.attachmentAdapters = [GFMAttachmentSyntaxAdapter()]
    session.attachHost(host)
    var metricsCount = 0
    session.onMetrics = { _ in metricsCount += 1 }
    let tableAnchor = try #require(
      session.insertion.capture(at: TextPosition(paragraph: 2, offset: 0)))

    // Act
    let emptyOutcome = session.insertion.apply(.text(""), at: tableAnchor)
    let invalidLinkOutcome = session.insertion.apply(.link(title: "x", url: ""), at: tableAnchor)
    let mixedAttachmentOutcome = session.insertion.apply(
      .items([.text("lead"), .attachment(source: "![photo](https://example.com/a.png)")]),
      at: tableAnchor)
    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    host.underlyingModel.insert("x")
    let staleOutcome = session.insertion.apply(.text("stale"), at: tableAnchor)

    // Assert
    #expect(emptyOutcome == .rejected(.noChange))
    #expect(invalidLinkOutcome == .rejected(.invalidRange))
    #expect(mixedAttachmentOutcome == .rejected(.unsupportedContext))
    #expect(staleOutcome == .rejected(.staleRevision))
    #expect(host.performEditCount == 0)
    #expect(metricsCount == 0)
  }

  #if os(macOS)
    @Test func appKitPlaceholder_UnderFixedBlankLineMode_UpdatesLayoutHeightOnToggle() throws {
      // Arrange
      var fixedTheme = NoteTheme.standard(dark: false)
      fixedTheme.blankLineDisplayMode = .fixed(8)
      let state = AuditHostViewState(markdown: "", documentID: Self.docID)
      state.theme = fixedTheme
      let host = mountMac(AuditHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))

      // Act
      let heightWithoutPlaceholder = textView.layout.totalHeight
      state.placeholder = "Write something..."
      pumpMac(host.hosting)
      let heightWithPlaceholder = textView.layout.totalHeight
      state.placeholder = nil
      pumpMac(host.hosting)
      let heightAfterClearing = textView.layout.totalHeight

      // Assert
      #expect(heightWithPlaceholder > heightWithoutPlaceholder)
      #expect(heightAfterClearing == heightWithoutPlaceholder)
    }

    @Test func appKitPaste_WithSelectedTableCellAwayFromCaret_InsertsAtSelectedCellWithSingleUndo()
      throws
    {
      // Arrange
      let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
      let state = AuditHostViewState(markdown: source, documentID: Self.docID)
      let host = mountMac(AuditHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 1, headRow: 1, headColumn: 1)

      // Act
      pasteboard.clearContents()
      pasteboard.setString("hello", forType: .string)
      textView.paste(nil)
      let afterPaste = textView.model.document.exportMarkdown()
      textView.undo(nil)
      let afterUndo = textView.model.document.exportMarkdown()

      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 1, headRow: 1, headColumn: 1)
      pasteboard.clearContents()
      pasteboard.setString("plain", forType: .string)
      textView.pasteAsPlainText(nil)
      let afterPlainPaste = textView.model.document.exportMarkdown()

      textView.load(markdown: source)
      textView.tabularPasteMode = .disabled
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0)
      pasteboard.clearContents()
      pasteboard.setString("line1\nline2", forType: .string)
      textView.paste(nil)
      let afterMultilineCol0Paste = textView.model.document.exportMarkdown()

      textView.load(markdown: source)
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0)
      pasteboard.clearContents()
      pasteboard.setString("- item", forType: .string)
      textView.paste(nil)
      let afterBulletCol0Paste = textView.model.document.exportMarkdown()

      textView.load(markdown: source)
      textView.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0)
      pasteboard.clearContents()
      pasteboard.setString(
        "| X | Y |\n| --- | --- |\n| 9 | 8 |", forType: NoteTextView.markdownPasteboardType)
      pasteboard.setString("X\tY\n9\t8", forType: .string)
      textView.paste(nil)
      let afterDisabledPipeTablePaste = textView.model.document.exportMarkdown()

      // Assert
      #expect(afterPaste == "| A | B |\n| --- | --- |\n| 1 | hello |")
      #expect(afterUndo == source)
      #expect(afterPlainPaste == "| A | B |\n| --- | --- |\n| 1 | plain |")
      #expect(afterMultilineCol0Paste == "| A | B |\n| --- | --- |\n| line1 line2 | 2 |")
      #expect(afterBulletCol0Paste == "| A | B |\n| --- | --- |\n| item | 2 |")
      #expect(afterDisabledPipeTablePaste == "| A | B |\n| --- | --- |\n| X Y 9 8 | 2 |")
    }

    @Test func appKitScheduleExport_DebouncedNoOpEdit_DoesNotSchedulePendingExport() throws {
      // Arrange
      let state = AuditHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountMac(AuditHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      textView.exportStrategy = .debounced(.milliseconds(200))
      textView.flushExport()

      // Act
      textView.edit {}
      let hasPendingAfterNoOp = textView.hasPendingExport

      // Assert
      #expect(!hasPendingAfterNoOp)
    }

    @Test func appKitValidateMenu_EmptyStringAndDirectPayloadHook_ValidatesAccurately() throws {
      // Arrange
      let state = AuditHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountMac(AuditHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      let pasteItem = AuditStubMenuItem(action: #selector(NoteTextView.paste(_:)))
      let pastePlainItem = AuditStubMenuItem(action: #selector(NoteTextView.pasteAsPlainText(_:)))

      // Act
      pasteboard.clearContents()
      pasteboard.setString("", forType: .string)
      let emptyPasteValid = textView.validateUserInterfaceItem(pasteItem)
      let emptyPlainValid = textView.validateUserInterfaceItem(pastePlainItem)

      pasteboard.clearContents()
      pasteboard.setData(Self.samplePNGBytes, forType: .png)
      let imageWithoutHookValid = textView.validateUserInterfaceItem(pasteItem)
      state.onInterceptPastePayload = { _ in true }
      pumpMac(host.hosting)
      let imageWithDirectHookValid = textView.validateUserInterfaceItem(pasteItem)

      // Assert
      #expect(!emptyPasteValid)
      #expect(!emptyPlainValid)
      #expect(!imageWithoutHookValid)
      #expect(imageWithDirectHookValid)
    }

    @Test func appKitHooks_SessionPriorityAndDirectModifierReset_FollowPrecedence() throws {
      // Arrange
      let state = AuditHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountMac(AuditHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      let caretRect = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 4))
      let windowPoint = textView.convert(CGPoint(x: caretRect.minX, y: caretRect.midY), to: nil)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      pasteboard.clearContents()
      pasteboard.setData(Self.samplePNGBytes, forType: .png)
      let imageDrag = AuditStubDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)

      // Act
      var callOrder: [String] = []
      state.session.onDrop = { _ in
        callOrder.append("session")
        return true
      }
      state.onDrop = { _ in
        callOrder.append("direct")
        return true
      }
      pumpMac(host.hosting)
      let firstPerformed = textView.performDragOperation(imageDrag)

      state.session.onDrop = { _ in
        callOrder.append("session-declined")
        return false
      }
      pumpMac(host.hosting)
      let secondPerformed = textView.performDragOperation(imageDrag)

      state.session.onDrop = nil
      state.onDrop = nil
      pumpMac(host.hosting)
      let enteredAfterClearingHandlers = textView.draggingEntered(imageDrag)

      // Assert
      #expect(firstPerformed)
      #expect(secondPerformed)
      #expect(callOrder == ["session", "session-declined", "direct"])
      #expect(enteredAfterClearingHandlers == [])
    }

    @Test func appKitColumnResize_DisabledMidDrag_CancelsActivePreview() throws {
      // Arrange
      let state = AuditHostViewState(
        markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |", documentID: Self.docID)
      state.allowsTableColumnResize = true
      let host = mountMac(AuditHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findMacEditorView(in: host.hosting))
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let geometry = try #require(textView.layout.tableControlGeometry(forTableAt: 0))
      let boundary = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)
      let dragged = CGPoint(x: boundary.x + 40, y: boundary.y)

      // Act
      sendMacMouse(.leftMouseDown, at: boundary, in: textView, window: host.window)
      sendMacMouse(.leftMouseDragged, at: dragged, in: textView, window: host.window)
      let previewDuringDrag = textView.tableColumnResizer.hasActivePreview
      state.allowsTableColumnResize = false
      pumpMac(host.hosting)
      let previewAfterDisabling = textView.tableColumnResizer.hasActivePreview

      // Assert
      #expect(previewDuringDrag)
      #expect(!previewAfterDisabling)
    }
  #elseif os(iOS)
    @Test func uiKitPlaceholder_UnderFixedBlankLineMode_UpdatesLayoutHeightOnToggle() throws {
      // Arrange
      var fixedTheme = NoteTheme.standard(dark: false)
      fixedTheme.blankLineDisplayMode = .fixed(8)
      let state = AuditHostViewState(markdown: "", documentID: Self.docID)
      state.theme = fixedTheme
      let host = mountIOS(AuditHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))

      // Act
      let heightWithoutPlaceholder = editor.layout.totalHeight
      state.placeholder = "Write something..."
      pumpIOS(host.controller.view)
      let heightWithPlaceholder = editor.layout.totalHeight
      state.placeholder = nil
      pumpIOS(host.controller.view)
      let heightAfterClearing = editor.layout.totalHeight

      // Assert
      #expect(heightWithPlaceholder > heightWithoutPlaceholder)
      #expect(heightAfterClearing == heightWithoutPlaceholder)
    }

    @Test func uiKitDrop_PerformDropWithDataRepresentationURLAndText_InsertsViaFallback()
      async throws
    {
      // Arrange
      let state = AuditHostViewState(markdown: "Start", documentID: Self.docID)
      let host = mountIOS(AuditHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let interaction = UIDropInteraction(delegate: editor)
      let caretRect = editor.layout.caretRect(TextPosition(paragraph: 0, offset: 5))
      let dropPoint = CGPoint(x: caretRect.minX, y: caretRect.midY)

      let urlProvider = NSItemProvider()
      urlProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.url.identifier, visibility: .all
      ) { completion in
        completion(Data("https://example.com/docs".utf8), nil)
        return nil
      }
      let textProvider = NSItemProvider()
      textProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.plainText.identifier, visibility: .all
      ) { completion in
        completion(Data(" note".utf8), nil)
        return nil
      }
      let session = AuditStubUIDropSession(
        items: [
          UIDragItem(itemProvider: urlProvider),
          UIDragItem(itemProvider: textProvider),
        ],
        location: dropPoint)

      // Act
      let canHandle = editor.dropInteraction(interaction, canHandle: session)
      await withCheckedContinuation { continuation in
        var hasResumed = false
        editor.onEdit = {
          guard !hasResumed else { return }
          hasResumed = true
          continuation.resume()
        }
        editor.dropInteraction(interaction, performDrop: session)
      }
      let markdownAfterDrop = editor.model.document.exportMarkdown()

      // Assert
      #expect(canHandle)
      #expect(markdownAfterDrop.contains("https://example.com/docs"))
      #expect(markdownAfterDrop.contains("note"))
    }

    @Test func uiKitColumnResize_WithPanTranslationOffset_HitsBoundaryFromTouchStartPoint() throws {
      // Arrange
      let state = AuditHostViewState(
        markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |", documentID: Self.docID)
      state.allowsTableColumnResize = true
      let host = mountIOS(AuditHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let geometry = try #require(editor.layout.tableControlGeometry(forTableAt: 0))
      let boundary = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)
      let pan = AuditOffsetPanGestureRecognizer()
      pan.stubTranslation = CGPoint(x: 14, y: 0)
      pan.stubLocation = CGPoint(x: boundary.x + 14, y: boundary.y)
      pan.stubVelocity = CGPoint(x: 180, y: 0)

      // Act
      let shouldBeginWithOffset = editor.shouldBeginTableInteractionPan(for: pan)

      // Assert
      #expect(shouldBeginWithOffset)
    }

    @Test func uiKitPaste_WithSelectedTableCellAwayFromCaret_InsertsAtSelectedCellWithSingleUndo()
      throws
    {
      // Arrange
      let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
      let state = AuditHostViewState(markdown: source, documentID: Self.docID)
      let host = mountIOS(AuditHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let pasteboard = UIPasteboard.withUniqueName()
      defer {
        editor.pasteboard = .general
        UIPasteboard.remove(withName: pasteboard.name)
      }
      editor.pasteboard = pasteboard
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      editor.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 1, headRow: 1, headColumn: 1)

      // Act
      pasteboard.string = "hello"
      editor.paste(nil)
      let afterPaste = editor.model.document.exportMarkdown()
      editor.undoCommand()
      let afterUndo = editor.model.document.exportMarkdown()

      editor.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      editor.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 1, headRow: 1, headColumn: 1)
      pasteboard.string = "plain"
      editor.pasteAsPlainText(nil)
      let afterPlainPaste = editor.model.document.exportMarkdown()

      editor.load(markdown: source)
      editor.tabularPasteMode = .disabled
      editor.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0)
      pasteboard.string = "line1\nline2"
      editor.paste(nil)
      let afterMultilineCol0Paste = editor.model.document.exportMarkdown()

      editor.load(markdown: source)
      editor.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0)
      pasteboard.string = "- item"
      editor.paste(nil)
      let afterBulletCol0Paste = editor.model.document.exportMarkdown()

      editor.load(markdown: source)
      editor.tableCellSelection = EditorTableCellSelection(
        tableStartParagraph: 0, anchorRow: 1, anchorColumn: 0, headRow: 1, headColumn: 0)
      pasteboard.setItems([
        [
          NoteEditorView.markdownPasteboardType: "| X | Y |\n| --- | --- |\n| 9 | 8 |",
          UTType.utf8PlainText.identifier: "X\tY\n9\t8",
        ]
      ])
      editor.paste(nil)
      let afterDisabledPipeTablePaste = editor.model.document.exportMarkdown()

      // Assert
      #expect(afterPaste == "| A | B |\n| --- | --- |\n| 1 | hello |")
      #expect(afterUndo == source)
      #expect(afterPlainPaste == "| A | B |\n| --- | --- |\n| 1 | plain |")
      #expect(afterMultilineCol0Paste == "| A | B |\n| --- | --- |\n| line1 line2 | 2 |")
      #expect(afterBulletCol0Paste == "| A | B |\n| --- | --- |\n| item | 2 |")
      #expect(afterDisabledPipeTablePaste == "| A | B |\n| --- | --- |\n| X Y 9 8 | 2 |")
    }

    @Test func uiKitScheduleExport_DebouncedNoOpEdit_DoesNotSchedulePendingExport() throws {
      // Arrange
      let state = AuditHostViewState(markdown: "Body", documentID: Self.docID)
      let host = mountIOS(AuditHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.exportStrategy = .debounced(.milliseconds(200))
      editor.flushExport()

      // Act
      editor.edit {}
      let hasPendingAfterNoOp = editor.hasPendingExport

      // Assert
      #expect(!hasPendingAfterNoOp)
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
  #endif
}
