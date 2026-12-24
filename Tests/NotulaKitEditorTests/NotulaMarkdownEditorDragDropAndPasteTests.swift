#if os(macOS)
  import AppKit
  import Foundation
  import NotulaKit
  import NotulaMarkdownKit
  import Testing
  import UniformTypeIdentifiers

  @testable import NotulaKitAppKit
  @testable import NotulaKitEditor

  @MainActor
  private final class StubValidatedMenuItem: NSObject, NSValidatedUserInterfaceItem {
    var action: Selector?
    var tag = 0

    init(action: Selector) {
      self.action = action
      super.init()
    }
  }

  @MainActor
  private final class StubDraggingInfo: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation: NSPoint
    var draggedImageLocation: NSPoint = .zero
    nonisolated var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard
    var draggingSource: Any?
    var draggingSequenceNumber = 0
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    init(pasteboard: NSPasteboard, location: NSPoint, window: NSWindow?) {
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
      using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}

    func resetSpringLoading() {}
  }

  @MainActor
  struct NotulaMarkdownEditorDragDropAndPasteTests {
    private static let documentID = UUID(
      uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0B, 0x01))

    @Test func editor_PasteImage_InvokesRichHookAndAppliesAttachmentAtAnchor() throws {
      // Arrange
      let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
      let (window, textView) = makeMountedTextView(markdown: "Intro", attachmentAdapters: adapters)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 5))
      textView.selectionChanged()

      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
      pasteboard.clearContents()
      pasteboard.setData(pngBytes, forType: .png)
      textView.pasteboard = pasteboard

      var capturedPayload: EditorPastePayload?
      session.onInterceptPastePayload = { payload in
        capturedPayload = payload
        return true
      }
      let pasteMenuItem = StubValidatedMenuItem(action: #selector(NSText.paste(_:)))

      // Act
      let canValidatePaste = textView.validateUserInterfaceItem(pasteMenuItem)
      textView.perform(#selector(NSText.paste(_:)), with: nil)
      let payload = try #require(capturedPayload)
      let applyOutcome = session.insertion.apply(
        .attachment(source: "![clip](clip.png)"),
        at: payload.anchor
      )
      let markdownAfterApply = textView.model.document.exportMarkdown()
      let undoOutcome = session.formatting.undo()
      let markdownAfterUndo = textView.model.document.exportMarkdown()

      // Assert
      #expect(canValidatePaste)
      #expect(payload.hasRichPayload)
      #expect(payload.plainText == nil)
      #expect(
        payload.images == [EditorPastedImage(data: pngBytes, contentType: UTType.png.identifier)]
      )
      #expect(payload.anchor.documentID == Self.documentID)
      #expect(applyOutcome == .applied)
      #expect(markdownAfterApply == "Intro\n![clip](clip.png)")
      #expect(undoOutcome == .applied)
      #expect(markdownAfterUndo == "Intro")
    }

    @Test func editor_LegacyOnInterceptPaste_RemainsBackwardCompatibleWhenRichHookUnset() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "Body")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 4))
      textView.selectionChanged()

      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      pasteboard.clearContents()
      pasteboard.setString("https://legacy.example", forType: .string)
      textView.pasteboard = pasteboard

      var legacyTexts: [String?] = []
      var legacyAnchors: [EditorInsertionAnchor] = []
      session.onInterceptPaste = { text, anchor in
        legacyTexts.append(text)
        legacyAnchors.append(anchor)
        return true
      }

      // Act
      textView.perform(#selector(NSText.paste(_:)), with: nil)
      let markdownWhileClaimed = textView.model.document.exportMarkdown()
      session.onInterceptPaste = { _, _ in false }
      pasteboard.clearContents()
      pasteboard.setString(" tail", forType: .string)
      textView.perform(#selector(NSText.paste(_:)), with: nil)
      let markdownAfterDeclined = textView.model.document.exportMarkdown()

      // Assert
      #expect(legacyTexts == ["https://legacy.example"])
      #expect(legacyAnchors.count == 1)
      #expect(legacyAnchors.first?.documentID == Self.documentID)
      #expect(markdownWhileClaimed == "Body")
      #expect(markdownAfterDeclined == "Body tail")
    }

    @Test func editor_DropFileAndImage_DelegatesToOnDropAndClearsIndicator() throws {
      // Arrange
      let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]
      let (window, textView) = makeMountedTextView(markdown: "Hello", attachmentAdapters: adapters)
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)

      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      let fileURL = URL(fileURLWithPath: "/tmp/example-photo.png").standardizedFileURL
      let iconBytes = Data([0x49, 0x49, 0x2A, 0x00])
      let pngBytes = Data([0x89, 0x50, 0x4E, 0x47])

      let fileItem = NSPasteboardItem()
      fileItem.setString(fileURL.absoluteString, forType: .fileURL)
      fileItem.setData(iconBytes, forType: .tiff)
      let imageItem = NSPasteboardItem()
      imageItem.setData(pngBytes, forType: .png)
      imageItem.setString("diagram.png", forType: NSPasteboard.PasteboardType("public.url-name"))
      pasteboard.clearContents()
      pasteboard.writeObjects([fileItem, imageItem])

      let targetCaretRect = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 5))
      let windowPoint = textView.convert(
        CGPoint(x: targetCaretRect.minX, y: targetCaretRect.midY),
        to: nil
      )
      let draggingInfo = StubDraggingInfo(
        pasteboard: pasteboard,
        location: windowPoint,
        window: window
      )

      var capturedPayload: EditorDropPayload?
      session.onDrop = { payload in
        capturedPayload = payload
        return true
      }

      // Act
      let enteredOperation = textView.draggingEntered(draggingInfo)
      let indicatorAfterEnter = textView.dropIndicatorPosition
      textView.draggingExited(draggingInfo)
      let indicatorAfterExit = textView.dropIndicatorPosition
      let updatedOperation = textView.draggingUpdated(draggingInfo)
      let isPrepared = textView.prepareForDragOperation(draggingInfo)
      let isPerformed = textView.performDragOperation(draggingInfo)
      let indicatorAfterDrop = textView.dropIndicatorPosition
      let payload = try #require(capturedPayload)
      let insertOutcome = session.insertion.apply(
        .items([
          .attachment(source: "![photo](example-photo.png)"),
          .attachment(source: "![diagram](diagram.png)"),
        ]),
        at: payload.anchor
      )
      let markdownAfterInsert = textView.model.document.exportMarkdown()

      // Assert
      #expect(enteredOperation == .copy)
      #expect(indicatorAfterEnter != nil)
      #expect(indicatorAfterExit == nil)
      #expect(updatedOperation == .copy)
      #expect(isPrepared)
      #expect(isPerformed)
      #expect(indicatorAfterDrop == nil)
      #expect(
        payload.items == [
          .fileURL(fileURL),
          .image(
            data: pngBytes, contentType: UTType.png.identifier, suggestedFilename: "diagram.png"),
        ]
      )
      #expect(payload.anchor.documentID == Self.documentID)
      #expect(insertOutcome == .applied)
      #expect(markdownAfterInsert == "Hello\n![photo](example-photo.png)\n![diagram](diagram.png)")
    }

    @Test func editor_DropURLAndTextWhenOnDropDeclines_FallsBackToSingleUndoInsertion() throws {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "Prefix ")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)

      let webURL = try #require(URL(string: "https://example.org/docs"))
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      let urlItem = NSPasteboardItem()
      urlItem.setString(webURL.absoluteString, forType: .URL)
      let textItem = NSPasteboardItem()
      textItem.setString("Summary", forType: .string)
      pasteboard.clearContents()
      pasteboard.writeObjects([urlItem, textItem])

      let endRect = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 7))
      let windowPoint = textView.convert(CGPoint(x: endRect.minX, y: endRect.midY), to: nil)
      let draggingInfo = StubDraggingInfo(
        pasteboard: pasteboard,
        location: windowPoint,
        window: window
      )

      var declinedPayloads: [EditorDropPayload] = []
      session.onDrop = { payload in
        declinedPayloads.append(payload)
        return false
      }

      // Act
      let isPerformed = textView.performDragOperation(draggingInfo)
      let linkSpans = textView.model.document.paragraphs[0].content.spans
      let markdownAfterDrop = textView.model.document.exportMarkdown()
      let undoOutcome = session.formatting.undo()
      let markdownAfterUndo = textView.model.document.exportMarkdown()

      // Assert
      #expect(isPerformed)
      #expect(declinedPayloads.count == 1)
      #expect(
        linkSpans.contains { span in
          if case .link(let url, _) = span.style {
            return url == "https://example.org/docs"
          }
          return false
        }
      )
      #expect(markdownAfterDrop == "Prefix https://example.org/docs\nSummary")
      #expect(undoOutcome == .applied)
      #expect(markdownAfterUndo == "Prefix ")
    }

    @Test func editor_DropImageOnlyWhenOnDropDeclines_LeavesDocumentUnchanged() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "Unchanged")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)
      let initialRevision = textView.model.revision

      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      pasteboard.clearContents()
      pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)

      let windowPoint = textView.convert(CGPoint(x: 10, y: 10), to: nil)
      let draggingInfo = StubDraggingInfo(
        pasteboard: pasteboard,
        location: windowPoint,
        window: window
      )

      // Act
      let isPerformed = textView.performDragOperation(draggingInfo)
      let revisionAfterDrop = textView.model.revision
      let markdownAfterDrop = textView.model.document.exportMarkdown()

      // Assert
      #expect(!isPerformed)
      #expect(revisionAfterDrop == initialRevision)
      #expect(markdownAfterDrop == "Unchanged")
    }

    @Test func editor_ReadOnlyAndComposing_RejectsDropAndRichPaste() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "Locked")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.documentID)
      session.attachView(textView)

      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      pasteboard.clearContents()
      pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
      textView.pasteboard = pasteboard

      let windowPoint = textView.convert(CGPoint(x: 10, y: 10), to: nil)
      let draggingInfo = StubDraggingInfo(
        pasteboard: pasteboard,
        location: windowPoint,
        window: window
      )

      var dropPayloads: [EditorDropPayload] = []
      var pastePayloads: [EditorPastePayload] = []
      session.onDrop = { payload in
        dropPayloads.append(payload)
        return true
      }
      session.onInterceptPastePayload = { payload in
        pastePayloads.append(payload)
        return true
      }
      let pasteMenuItem = StubValidatedMenuItem(action: #selector(NSText.paste(_:)))

      // Act
      textView.isReadOnly = true
      let readOnlyEnter = textView.draggingEntered(draggingInfo)
      let isReadOnlyPrepared = textView.prepareForDragOperation(draggingInfo)
      let isReadOnlyPerformed = textView.performDragOperation(draggingInfo)
      let isReadOnlyPasteValid = textView.validateUserInterfaceItem(pasteMenuItem)
      textView.perform(#selector(NSText.paste(_:)), with: nil)

      textView.isReadOnly = false
      textView.setMarkedText(
        "あ",
        selectedRange: NSRange(location: 0, length: 1),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let composingEnter = textView.draggingEntered(draggingInfo)
      let isComposingPerformed = textView.performDragOperation(draggingInfo)
      let isComposingPasteValid = textView.validateUserInterfaceItem(pasteMenuItem)
      textView.perform(#selector(NSText.paste(_:)), with: nil)

      // Assert
      #expect(readOnlyEnter == [])
      #expect(!isReadOnlyPrepared)
      #expect(!isReadOnlyPerformed)
      #expect(!isReadOnlyPasteValid)
      #expect(composingEnter == [])
      #expect(!isComposingPerformed)
      #expect(!isComposingPasteValid)
      #expect(textView.dropIndicatorPosition == nil)
      #expect(dropPayloads.isEmpty)
      #expect(pastePayloads.isEmpty)
    }

    private func makeMountedTextView(
      markdown: String,
      attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
    ) -> (NSWindow, NoteTextView) {
      let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
      let textView = NoteTextView(markdown: markdown, attachmentAdapters: attachmentAdapters)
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
  }
#endif
