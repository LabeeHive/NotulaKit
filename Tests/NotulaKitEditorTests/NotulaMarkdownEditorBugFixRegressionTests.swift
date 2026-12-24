import CoreGraphics
import Foundation
import NotulaKit
import Observation
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotulaKitEditor

#if os(macOS)
  import AppKit

  @testable import NotulaKitAppKit

  @MainActor
  private final class StubBugFixDraggingInfo: NSObject, NSDraggingInfo {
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

  private final class StubBugFixUIDropSession: NSObject, UIDropSession {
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

  private final class StubHorizontalPanGestureRecognizer: UIPanGestureRecognizer {
    var stubLocation: CGPoint = .zero
    var stubVelocity = CGPoint(x: 120, y: 0)

    override func location(in view: UIView?) -> CGPoint {
      stubLocation
    }

    override func velocity(in view: UIView?) -> CGPoint {
      stubVelocity
    }
  }
#endif

@MainActor
@Observable
private final class BugFixHostState {
  var markdown: String
  var isReadOnly: Bool
  var tableOverflowMode: TableOverflowMode
  var tabularPasteMode: EditorTabularPasteMode
  var allowsTableColumnResize: Bool
  var onDrop: ((EditorDropPayload) -> Bool)?
  var onInterceptPastePayload: ((EditorPastePayload) -> Bool)?
  var onInterceptPaste: ((String?, EditorInsertionAnchor) -> Bool)?
  let session: NotulaEditorSession

  init(
    markdown: String,
    isReadOnly: Bool = false,
    tableOverflowMode: TableOverflowMode = .wrap,
    tabularPasteMode: EditorTabularPasteMode = .automatic,
    allowsTableColumnResize: Bool = false,
    documentID: UUID
  ) {
    self.markdown = markdown
    self.isReadOnly = isReadOnly
    self.tableOverflowMode = tableOverflowMode
    self.tabularPasteMode = tabularPasteMode
    self.allowsTableColumnResize = allowsTableColumnResize
    session = NotulaEditorSession(documentID: documentID)
  }
}

private struct DefaultBugFixHostView: View {
  @Bindable var state: BugFixHostState

  var body: some View {
    NotulaMarkdownEditor(
      markdown: $state.markdown, accessibilityLabel: "Default Bug Fix Regression Editor"
    )
    .editorSession(state.session)
  }
}

private struct BugFixHostView: View {
  @Bindable var state: BugFixHostState

  var body: some View {
    NotulaMarkdownEditor(
      markdown: $state.markdown, accessibilityLabel: "Bug Fix Regression Editor"
    )
    .editorSession(state.session)
    .isReadOnly(state.isReadOnly)
    .tableOverflowMode(state.tableOverflowMode)
    .tabularPasteMode(state.tabularPasteMode)
    .allowsTableColumnResize(state.allowsTableColumnResize)
    .onDrop(state.onDrop)
    .onInterceptPastePayload(state.onInterceptPastePayload)
    .onInterceptPaste(state.onInterceptPaste)
  }
}

@MainActor
struct NotulaMarkdownEditorBugFixRegressionTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10, 0x01))
  private static let samplePNGBytes = Data([0x89, 0x50, 0x4E, 0x47])

  // MARK: - Tests

  #if os(macOS)
    @Test
    func appKitDrag_WithoutHostDropHandler_RejectsImagesFilesAndMixedSingleItemAcrossLifecycle()
      throws
    {
      // Arrange
      let state = BugFixHostState(markdown: "Body", documentID: Self.docID)
      let host = mount(BugFixHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      let caretRect = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 4))
      let windowPoint = textView.convert(CGPoint(x: caretRect.minX, y: caretRect.midY), to: nil)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }

      // Act
      pasteboard.clearContents()
      pasteboard.setData(Self.samplePNGBytes, forType: .png)
      let imageDragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)
      let imageEntered = textView.draggingEntered(imageDragInfo)
      let imageUpdated = textView.draggingUpdated(imageDragInfo)
      let imagePrepared = textView.prepareForDragOperation(imageDragInfo)
      let indicatorAfterImage = textView.dropIndicatorPosition

      pasteboard.clearContents()
      pasteboard.setString("file:///tmp/sample.pdf", forType: .fileURL)
      let fileDragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)
      let fileEntered = textView.draggingEntered(fileDragInfo)
      let fileUpdated = textView.draggingUpdated(fileDragInfo)
      let filePrepared = textView.prepareForDragOperation(fileDragInfo)
      let indicatorAfterFile = textView.dropIndicatorPosition

      pasteboard.clearContents()
      let singleMixedItem = NSPasteboardItem()
      singleMixedItem.setData(Self.samplePNGBytes, forType: .png)
      singleMixedItem.setString("photo.png", forType: .string)
      pasteboard.writeObjects([singleMixedItem])
      let singleMixedDragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)
      let singleMixedEntered = textView.draggingEntered(singleMixedDragInfo)
      let singleMixedUpdated = textView.draggingUpdated(singleMixedDragInfo)
      let singleMixedPrepared = textView.prepareForDragOperation(singleMixedDragInfo)

      pasteboard.clearContents()
      pasteboard.setString("Dropped plain text", forType: .string)
      let textDragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)
      let textEntered = textView.draggingEntered(textDragInfo)
      let textUpdated = textView.draggingUpdated(textDragInfo)
      let textPrepared = textView.prepareForDragOperation(textDragInfo)
      let indicatorForText = textView.dropIndicatorPosition
      textView.draggingExited(textDragInfo)

      pasteboard.clearContents()
      pasteboard.setString("https://example.com", forType: .URL)
      let webURLDragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)
      let webURLEntered = textView.draggingEntered(webURLDragInfo)
      let webURLUpdated = textView.draggingUpdated(webURLDragInfo)
      let webURLPrepared = textView.prepareForDragOperation(webURLDragInfo)
      let indicatorForWebURL = textView.dropIndicatorPosition
      textView.draggingExited(webURLDragInfo)

      pasteboard.clearContents()
      let imageItem = NSPasteboardItem()
      imageItem.setData(Self.samplePNGBytes, forType: .png)
      let textItem = NSPasteboardItem()
      textItem.setString(" fallback", forType: .string)
      pasteboard.writeObjects([imageItem, textItem])
      let multiMixedDragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)
      let multiMixedEntered = textView.draggingEntered(multiMixedDragInfo)
      let multiMixedUpdated = textView.draggingUpdated(multiMixedDragInfo)
      let multiMixedPrepared = textView.prepareForDragOperation(multiMixedDragInfo)
      let multiMixedPerformed = textView.performDragOperation(multiMixedDragInfo)
      let markdownAfterMultiMixedDrop = textView.model.document.exportMarkdown()

      // Assert
      #expect(imageEntered == [])
      #expect(imageUpdated == [])
      #expect(!imagePrepared)
      #expect(indicatorAfterImage == nil)
      #expect(fileEntered == [])
      #expect(fileUpdated == [])
      #expect(!filePrepared)
      #expect(indicatorAfterFile == nil)
      #expect(singleMixedEntered == [])
      #expect(singleMixedUpdated == [])
      #expect(!singleMixedPrepared)
      #expect(textEntered == .copy)
      #expect(textUpdated == .copy)
      #expect(textPrepared)
      #expect(indicatorForText != nil)
      #expect(webURLEntered == .copy)
      #expect(webURLUpdated == .copy)
      #expect(webURLPrepared)
      #expect(indicatorForWebURL != nil)
      #expect(multiMixedEntered == .copy)
      #expect(multiMixedUpdated == .copy)
      #expect(multiMixedPrepared)
      #expect(multiMixedPerformed)
      #expect(markdownAfterMultiMixedDrop == "Body fallback")
    }

    @Test func appKitDrag_ReadOnlyAndComposing_RejectsDropAcrossLifecycle() throws {
      // Arrange
      let state = BugFixHostState(markdown: "Body", documentID: Self.docID)
      state.onDrop = { _ in true }
      let host = mount(BugFixHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      let caretRect = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 4))
      let windowPoint = textView.convert(CGPoint(x: caretRect.minX, y: caretRect.midY), to: nil)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      pasteboard.clearContents()
      pasteboard.setString("Dropped", forType: .string)
      let dragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)

      // Act
      state.isReadOnly = true
      pump(host.hosting)
      let readOnlyEntered = textView.draggingEntered(dragInfo)
      let readOnlyUpdated = textView.draggingUpdated(dragInfo)
      let readOnlyPrepared = textView.prepareForDragOperation(dragInfo)
      let readOnlyPerformed = textView.performDragOperation(dragInfo)
      let readOnlyIndicator = textView.dropIndicatorPosition

      state.isReadOnly = false
      pump(host.hosting)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      textView.model.setMarked("あ", selected: 1..<1)
      let composingEntered = textView.draggingEntered(dragInfo)
      let composingUpdated = textView.draggingUpdated(dragInfo)
      let composingPrepared = textView.prepareForDragOperation(dragInfo)
      let composingPerformed = textView.performDragOperation(dragInfo)
      let composingIndicator = textView.dropIndicatorPosition
      textView.model.cancelComposition()

      // Assert
      #expect(readOnlyEntered == [])
      #expect(readOnlyUpdated == [])
      #expect(!readOnlyPrepared)
      #expect(!readOnlyPerformed)
      #expect(readOnlyIndicator == nil)
      #expect(composingEntered == [])
      #expect(composingUpdated == [])
      #expect(!composingPrepared)
      #expect(!composingPerformed)
      #expect(composingIndicator == nil)
    }

    @Test func appKitDrop_DirectOnDropModifier_HandlesTrueAndFallsBackOnFalse() throws {
      // Arrange
      let state = BugFixHostState(markdown: "Body", documentID: Self.docID)
      let host = mount(BugFixHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      let caretRect = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 4))
      let windowPoint = textView.convert(CGPoint(x: caretRect.minX, y: caretRect.midY), to: nil)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }

      // Act
      var handledImageCount = 0
      state.onDrop = { payload in
        handledImageCount += payload.items.count
        return true
      }
      pump(host.hosting)
      pasteboard.clearContents()
      pasteboard.setData(Self.samplePNGBytes, forType: .png)
      let imageDragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)
      let imageEnteredWithHandler = textView.draggingEntered(imageDragInfo)
      let imageUpdatedWithHandler = textView.draggingUpdated(imageDragInfo)
      let imagePreparedWithHandler = textView.prepareForDragOperation(imageDragInfo)
      let imagePerformedWithHandler = textView.performDragOperation(imageDragInfo)

      var declinedCallCount = 0
      state.onDrop = { _ in
        declinedCallCount += 1
        return false
      }
      pump(host.hosting)
      pasteboard.clearContents()
      pasteboard.setString(" appended", forType: .string)
      let textDragInfo = StubBugFixDraggingInfo(
        pasteboard: pasteboard, location: windowPoint, window: host.window)
      let textPerformedAfterDecline = textView.performDragOperation(textDragInfo)
      let markdownAfterTextFallback = textView.model.document.exportMarkdown()

      pasteboard.clearContents()
      pasteboard.setData(Self.samplePNGBytes, forType: .png)
      let imagePerformedAfterDecline = textView.performDragOperation(imageDragInfo)
      let markdownAfterImageDecline = textView.model.document.exportMarkdown()

      // Assert
      #expect(imageEnteredWithHandler == .copy)
      #expect(imageUpdatedWithHandler == .copy)
      #expect(imagePreparedWithHandler)
      #expect(imagePerformedWithHandler)
      #expect(handledImageCount == 1)
      #expect(declinedCallCount == 2)
      #expect(textPerformedAfterDecline)
      #expect(markdownAfterTextFallback == "Body appended")
      #expect(!imagePerformedAfterDecline)
      #expect(markdownAfterImageDecline == "Body appended")
    }

    @Test func swiftUIEditor_ColumnResize_DefaultsDisabledAndRespondsToModifier() throws {
      // Arrange
      let tableSource = "| A | B |\n| --- | --- |\n| 1 | 2 |"
      let defaultState = BugFixHostState(markdown: tableSource, documentID: Self.docID)
      let defaultHost = mount(DefaultBugFixHostView(state: defaultState))
      defer { defaultHost.window.orderOut(nil) }
      let defaultTextView = try #require(findEditorView(in: defaultHost.hosting) as? NoteTextView)

      let state = BugFixHostState(markdown: tableSource, documentID: Self.docID)
      let host = mount(BugFixHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 0))

      let geometry = try #require(textView.layout.tableControlGeometry(forTableAt: 0))
      let boundaryPoint = CGPoint(
        x: geometry.columnBoundaryRects[0].midX, y: geometry.columnBoundaryRects[0].midY)
      let draggedPoint = CGPoint(x: boundaryPoint.x + 50, y: boundaryPoint.y)

      // Act
      let defaultResizeAllowed = defaultTextView.allowsTableColumnResize
      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: host.window)
      sendMouseEvent(.leftMouseDragged, at: draggedPoint, in: textView, window: host.window)
      sendMouseEvent(.leftMouseUp, at: draggedPoint, in: textView, window: host.window)
      let widthsWhileDisabled = EditorTableOperations.columnWidths(
        in: textView.model, at: TextPosition(paragraph: 0, offset: 0))

      state.allowsTableColumnResize = true
      pump(host.hosting)
      sendMouseEvent(.leftMouseDown, at: boundaryPoint, in: textView, window: host.window)
      sendMouseEvent(.leftMouseDragged, at: draggedPoint, in: textView, window: host.window)
      sendMouseEvent(.leftMouseUp, at: draggedPoint, in: textView, window: host.window)
      let widthsWhenEnabled = EditorTableOperations.columnWidths(
        in: textView.model, at: TextPosition(paragraph: 0, offset: 0))

      // Assert
      #expect(!defaultResizeAllowed)
      #expect(widthsWhileDisabled == [nil, nil])
      let enabledWidths = try #require(widthsWhenEnabled)
      #expect(enabledWidths[0] != nil)
    }

    @Test func swiftUIEditor_TabularPasteModeModifier_ControlsTSVAndCSVExpansion() throws {
      // Arrange
      let state = BugFixHostState(markdown: "Note", documentID: Self.docID)
      let host = mount(BugFixHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard

      // Act
      state.tabularPasteMode = .disabled
      pump(host.hosting)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.clearContents()
      pasteboard.setString("Col1\tCol2\nV1\tV2", forType: .string)
      textView.paste(nil)
      let markdownWithDisabled = textView.model.document.exportMarkdown()

      state.markdown = "Note"
      state.tabularPasteMode = .insideTableOnly
      pump(host.hosting)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.clearContents()
      pasteboard.setString("name,qty\nmilk,2", forType: .string)
      textView.paste(nil)
      let markdownWithInsideOnlyOutside = textView.model.document.exportMarkdown()

      state.markdown = "Note"
      state.tabularPasteMode = .automatic
      pump(host.hosting)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.clearContents()
      pasteboard.setString("name,qty\nmilk,2", forType: .string)
      textView.paste(nil)
      let markdownWithAutomatic = textView.model.document.exportMarkdown()

      // Assert
      #expect(!markdownWithDisabled.contains("| Col1 | Col2 |"))
      #expect(markdownWithDisabled.contains("Col1\tCol2"))
      #expect(!markdownWithInsideOnlyOutside.contains("| name | qty |"))
      #expect(markdownWithInsideOnlyOutside.contains("name,qty"))
      #expect(markdownWithAutomatic.contains("| name | qty |"))
    }

    @Test func swiftUIEditor_DirectPasteInterceptors_HandleInterceptAndFallthrough() throws {
      // Arrange
      let state = BugFixHostState(markdown: "Note", documentID: Self.docID)
      let host = mount(BugFixHostView(state: state))
      defer { host.window.orderOut(nil) }
      let textView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))

      // Act
      var capturedPayloadImageCount = 0
      var capturedPayloadText: String?
      state.onInterceptPastePayload = { payload in
        capturedPayloadImageCount = payload.images.count
        capturedPayloadText = payload.plainText
        return true
      }
      pump(host.hosting)
      pasteboard.clearContents()
      let richItem = NSPasteboardItem()
      richItem.setData(Self.samplePNGBytes, forType: .png)
      richItem.setString("RichPaste", forType: .string)
      pasteboard.writeObjects([richItem])
      textView.paste(nil)
      let markdownAfterPayloadIntercept = textView.model.document.exportMarkdown()

      var legacyInterceptedText: String?
      state.onInterceptPastePayload = { _ in false }
      state.onInterceptPaste = { text, _ in
        legacyInterceptedText = text
        return true
      }
      pump(host.hosting)
      pasteboard.clearContents()
      pasteboard.setString("LegacyIntercepted", forType: .string)
      textView.paste(nil)
      let markdownAfterLegacyIntercept = textView.model.document.exportMarkdown()

      state.onInterceptPaste = { _, _ in false }
      pump(host.hosting)
      pasteboard.clearContents()
      pasteboard.setString(" Inserted", forType: .string)
      textView.paste(nil)
      let markdownAfterFallthrough = textView.model.document.exportMarkdown()

      // Assert
      #expect(capturedPayloadImageCount == 1)
      #expect(capturedPayloadText == "RichPaste")
      #expect(markdownAfterPayloadIntercept == "Note")
      #expect(legacyInterceptedText == "LegacyIntercepted")
      #expect(markdownAfterLegacyIntercept == "Note")
      #expect(markdownAfterFallthrough == "Note Inserted")
    }
  #elseif os(iOS)
    @Test func uiKitDrag_WithoutHostDropHandler_RejectsImagesAndFilesAndAcceptsTextAndWebURLs()
      throws
    {
      // Arrange
      let state = BugFixHostState(markdown: "Body", documentID: Self.docID)
      let host = mountIOS(BugFixHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let interaction = UIDropInteraction(delegate: editor)
      let caretRect = editor.layout.caretRect(TextPosition(paragraph: 0, offset: 4))
      let dropPoint = CGPoint(x: caretRect.minX, y: caretRect.midY)

      let imageProvider = NSItemProvider()
      imageProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.png.identifier, visibility: .all
      ) { completion in
        completion(Self.samplePNGBytes, nil)
        return nil
      }
      let imageSession = StubBugFixUIDropSession(
        items: [UIDragItem(itemProvider: imageProvider)], location: dropPoint)

      let fileProvider = NSItemProvider()
      fileProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.fileURL.identifier, visibility: .all
      ) { completion in
        completion(Data("file:///tmp/sample.pdf".utf8), nil)
        return nil
      }
      let fileSession = StubBugFixUIDropSession(
        items: [UIDragItem(itemProvider: fileProvider)], location: dropPoint)

      let singleMixedProvider = NSItemProvider(object: "photo.png" as NSString)
      singleMixedProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.png.identifier, visibility: .all
      ) { completion in
        completion(Self.samplePNGBytes, nil)
        return nil
      }
      let singleMixedSession = StubBugFixUIDropSession(
        items: [UIDragItem(itemProvider: singleMixedProvider)], location: dropPoint)

      let textSession = StubBugFixUIDropSession(
        items: [UIDragItem(itemProvider: NSItemProvider(object: "Dropped text" as NSString))],
        location: dropPoint)

      let multiMixedSession = StubBugFixUIDropSession(
        items: [
          UIDragItem(itemProvider: imageProvider),
          UIDragItem(itemProvider: NSItemProvider(object: "fallback" as NSString)),
        ],
        location: dropPoint)

      let urlProvider = NSItemProvider()
      urlProvider.registerDataRepresentation(
        forTypeIdentifier: UTType.url.identifier, visibility: .all
      ) { completion in
        completion(Data("https://example.com".utf8), nil)
        return nil
      }
      let webURLSession = StubBugFixUIDropSession(
        items: [UIDragItem(itemProvider: urlProvider)], location: dropPoint)

      // Act
      let imageCanHandle = editor.dropInteraction(interaction, canHandle: imageSession)
      let imageProposal = editor.dropInteraction(interaction, sessionDidUpdate: imageSession)
      let indicatorAfterImage = editor.dropIndicatorPosition

      let fileCanHandle = editor.dropInteraction(interaction, canHandle: fileSession)
      let fileProposal = editor.dropInteraction(interaction, sessionDidUpdate: fileSession)
      let indicatorAfterFile = editor.dropIndicatorPosition

      let singleMixedCanHandle = editor.dropInteraction(interaction, canHandle: singleMixedSession)
      let singleMixedProposal = editor.dropInteraction(
        interaction, sessionDidUpdate: singleMixedSession)

      let textCanHandle = editor.dropInteraction(interaction, canHandle: textSession)
      let textProposal = editor.dropInteraction(interaction, sessionDidUpdate: textSession)
      let indicatorForText = editor.dropIndicatorPosition

      let multiMixedCanHandle = editor.dropInteraction(interaction, canHandle: multiMixedSession)
      let multiMixedProposal = editor.dropInteraction(
        interaction, sessionDidUpdate: multiMixedSession)

      let urlCanHandle = editor.dropInteraction(interaction, canHandle: webURLSession)
      let urlProposal = editor.dropInteraction(interaction, sessionDidUpdate: webURLSession)

      var handledDropItemCount = 0
      state.onDrop = { payload in
        handledDropItemCount += payload.items.count
        return true
      }
      pumpIOS(host.controller.view)
      let imageCanHandleWithHandler = editor.dropInteraction(interaction, canHandle: imageSession)
      let imageProposalWithHandler = editor.dropInteraction(
        interaction, sessionDidUpdate: imageSession)
      let performedHandledImageDrop = editor.performDropItems(
        [
          .image(
            data: Self.samplePNGBytes, contentType: UTType.png.identifier, suggestedFilename: nil)
        ],
        at: TextPosition(paragraph: 0, offset: 4))

      state.onDrop = { _ in false }
      pumpIOS(host.controller.view)
      let performedDeclinedTextDrop = editor.performDropItems(
        [.text(" appended")], at: TextPosition(paragraph: 0, offset: 4))
      let markdownAfterDeclinedTextDrop = editor.model.document.exportMarkdown()
      let performedDeclinedImageDrop = editor.performDropItems(
        [
          .image(
            data: Self.samplePNGBytes, contentType: UTType.png.identifier, suggestedFilename: nil)
        ],
        at: TextPosition(paragraph: 0, offset: 4))
      let markdownAfterDeclinedImageDrop = editor.model.document.exportMarkdown()

      state.isReadOnly = true
      pumpIOS(host.controller.view)
      let readOnlyCanHandle = editor.dropInteraction(interaction, canHandle: textSession)
      let readOnlyProposal = editor.dropInteraction(interaction, sessionDidUpdate: textSession)

      state.isReadOnly = false
      pumpIOS(host.controller.view)
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      editor.model.setMarked("あ", selected: 1..<1)
      let composingCanHandle = editor.dropInteraction(interaction, canHandle: textSession)
      let composingProposal = editor.dropInteraction(interaction, sessionDidUpdate: textSession)
      editor.model.cancelComposition()

      // Assert
      #expect(!imageCanHandle)
      #expect(imageProposal.operation == .forbidden)
      #expect(indicatorAfterImage == nil)
      #expect(!fileCanHandle)
      #expect(fileProposal.operation == .forbidden)
      #expect(indicatorAfterFile == nil)
      #expect(!singleMixedCanHandle)
      #expect(singleMixedProposal.operation == .forbidden)
      #expect(textCanHandle)
      #expect(textProposal.operation == .copy)
      #expect(indicatorForText != nil)
      #expect(multiMixedCanHandle)
      #expect(multiMixedProposal.operation == .copy)
      #expect(urlCanHandle)
      #expect(urlProposal.operation == .copy)
      #expect(imageCanHandleWithHandler)
      #expect(imageProposalWithHandler.operation == .copy)
      #expect(performedHandledImageDrop)
      #expect(handledDropItemCount == 1)
      #expect(performedDeclinedTextDrop)
      #expect(markdownAfterDeclinedTextDrop == "Body appended")
      #expect(!performedDeclinedImageDrop)
      #expect(markdownAfterDeclinedImageDrop == "Body appended")
      #expect(!readOnlyCanHandle)
      #expect(readOnlyProposal.operation == .forbidden)
      #expect(!composingCanHandle)
      #expect(composingProposal.operation == .forbidden)
    }

    @Test func uiKitColumnResize_WhenDisabledAndEnabled_GuardsResizeAndPreservesScroll() throws {
      // Arrange
      let wideTable = """
        | ColumnAlphaOne | ColumnBetaTwo | ColumnGammaThree | ColumnDeltaFour | ColumnEpsilonFive |
        | --- | --- | --- | --- | --- |
        | ValueOneLong | ValueTwoLong | ValueThreeLong | ValueFourLong | ValueFiveLong |
        """
      let defaultState = BugFixHostState(markdown: wideTable, documentID: Self.docID)
      let defaultHost = mountIOS(DefaultBugFixHostView(state: defaultState))
      defer { teardownIOS(defaultHost.window) }
      let defaultEditor = try #require(findIOSEditorView(in: defaultHost.controller.view))

      let state = BugFixHostState(markdown: wideTable, documentID: Self.docID)
      let host = mountIOS(BugFixHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let wrapGeometry = try #require(editor.layout.tableControlGeometry(forTableAt: 0))
      let wrapBoundaryPoint = CGPoint(
        x: wrapGeometry.columnBoundaryRects[0].midX,
        y: wrapGeometry.columnBoundaryRects[0].midY)
      let pan = StubHorizontalPanGestureRecognizer()
      pan.stubLocation = wrapBoundaryPoint
      pan.stubVelocity = CGPoint(x: 160, y: 0)

      // Act
      let defaultResizeAllowed = defaultEditor.allowsTableColumnResize
      let shouldBeginResizeWhenDisabled = editor.shouldBeginTableInteractionPan(for: pan)

      state.allowsTableColumnResize = true
      pumpIOS(host.controller.view)
      let shouldBeginResizeWhenEnabled = editor.shouldBeginTableInteractionPan(for: pan)

      state.allowsTableColumnResize = false
      state.tableOverflowMode = .scroll
      pumpIOS(host.controller.view)
      let scrollGeometry = try #require(editor.layout.tableControlGeometry(forTableAt: 0))
      pan.stubLocation = CGPoint(
        x: scrollGeometry.columnBoundaryRects[0].midX,
        y: scrollGeometry.columnBoundaryRects[0].midY)
      let shouldBeginScrollNearBoundary = editor.shouldBeginTableInteractionPan(for: pan)

      // Assert
      #expect(!defaultResizeAllowed)
      #expect(!shouldBeginResizeWhenDisabled)
      #expect(shouldBeginResizeWhenEnabled)
      #expect(shouldBeginScrollNearBoundary)
    }

    @Test func uiKitPaste_TabularPasteModeAndDirectInterceptors_ControlBehavior() throws {
      // Arrange
      let state = BugFixHostState(markdown: "Note", documentID: Self.docID)
      let host = mountIOS(BugFixHostView(state: state))
      defer { teardownIOS(host.window) }
      let editor = try #require(findIOSEditorView(in: host.controller.view))
      let pasteboard = UIPasteboard.withUniqueName()
      defer {
        editor.pasteboard = .general
        UIPasteboard.remove(withName: pasteboard.name)
      }
      editor.pasteboard = pasteboard

      // Act
      state.tabularPasteMode = .disabled
      pumpIOS(host.controller.view)
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.string = "Col1\tCol2\nV1\tV2"
      editor.paste(nil)
      let markdownWithDisabled = editor.model.document.exportMarkdown()

      state.markdown = "Note"
      state.tabularPasteMode = .insideTableOnly
      pumpIOS(host.controller.view)
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.string = "name,qty\nmilk,2"
      editor.paste(nil)
      let markdownWithInsideOnlyOutside = editor.model.document.exportMarkdown()

      state.markdown = "Note"
      state.tabularPasteMode = .automatic
      pumpIOS(host.controller.view)
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.string = "name,qty\nmilk,2"
      editor.paste(nil)
      let markdownWithAutomatic = editor.model.document.exportMarkdown()

      var payloadImageCount = 0
      var payloadPlainText: String?
      state.markdown = "Note"
      state.onInterceptPastePayload = { payload in
        payloadImageCount = payload.images.count
        payloadPlainText = payload.plainText
        return true
      }
      pumpIOS(host.controller.view)
      editor.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      pasteboard.setItems([
        [
          UTType.png.identifier: Self.samplePNGBytes,
          UTType.utf8PlainText.identifier: "InterceptedPayload",
        ]
      ])
      editor.paste(nil)
      let markdownAfterPayloadIntercept = editor.model.document.exportMarkdown()

      var directInterceptText: String?
      state.onInterceptPastePayload = { _ in false }
      state.onInterceptPaste = { text, _ in
        directInterceptText = text
        return true
      }
      pumpIOS(host.controller.view)
      pasteboard.string = "InterceptedLegacy"
      editor.paste(nil)
      let markdownAfterLegacyIntercept = editor.model.document.exportMarkdown()

      state.onInterceptPaste = { _, _ in false }
      pumpIOS(host.controller.view)
      pasteboard.string = " Inserted"
      editor.paste(nil)
      let markdownAfterFallthrough = editor.model.document.exportMarkdown()

      // Assert
      #expect(!markdownWithDisabled.contains("| Col1 | Col2 |"))
      #expect(markdownWithDisabled.contains("Col1\tCol2"))
      #expect(!markdownWithInsideOnlyOutside.contains("| name | qty |"))
      #expect(markdownWithInsideOnlyOutside.contains("name,qty"))
      #expect(markdownWithAutomatic.contains("| name | qty |"))
      #expect(payloadImageCount == 1)
      #expect(payloadPlainText == "InterceptedPayload")
      #expect(markdownAfterPayloadIntercept == "Note")
      #expect(directInterceptText == "InterceptedLegacy")
      #expect(markdownAfterLegacyIntercept == "Note")
      #expect(markdownAfterFallthrough == "Note Inserted")
    }
  #endif

  // MARK: - Private methods

  #if os(macOS)
    private func mount<V: View>(_ view: V) -> (window: NSWindow, hosting: NSHostingView<V>) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 420, height: 360)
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

    private func sendMouseEvent(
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
