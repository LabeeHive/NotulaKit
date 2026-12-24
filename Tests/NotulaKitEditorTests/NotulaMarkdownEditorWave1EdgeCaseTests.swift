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
struct NotulaMarkdownEditorWave1EdgeCaseTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0C, 0x01))

  // MARK: - Tests

  #if os(macOS)
    @Test func appKitAccessibility_SurrogatePairsEmptyDocAndInvalidRanges_ClampSafely() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "a😀b\n\nSecond")
      defer { window.orderOut(nil) }

      // Act
      let surrogateRange = textView.accessibilityRange(for: 2)
      let newlineRange = textView.accessibilityRange(for: 4)
      let negativeAttributed = textView.accessibilityAttributedString(
        for: NSRange(location: -1, length: 2))
      let overshootAttributed = textView.accessibilityAttributedString(
        for: NSRange(location: 999, length: 2))
      let outOfBoundsLine = textView.accessibilityRange(forLine: 999)
      let negativeLine = textView.accessibilityRange(forLine: -1)

      textView.load(markdown: "")
      let emptyDocLine = textView.accessibilityLine(for: 0)
      let emptyDocRange = textView.accessibilityRange(for: 0)

      // Assert
      #expect(surrogateRange == NSRange(location: 1, length: 2))
      #expect(newlineRange == NSRange(location: 4, length: 1))
      #expect(negativeAttributed == nil)
      #expect(overshootAttributed == nil)
      #expect(outOfBoundsLine.location == NSNotFound)
      #expect(negativeLine.location == NSNotFound)
      #expect(emptyDocLine == 0)
      #expect(emptyDocRange == NSRange(location: 0, length: 0))
    }

    @Test func appKitAccessibility_HeadingFoldCustomAction_WorksOnHeadingAndBodyEvenWhenReadOnly() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "# Parent\n\nBody\n\n# EmptyEnd")
      defer { window.orderOut(nil) }

      // Act
      textView.model.setCaret(TextPosition(paragraph: 2, offset: 0))
      let bodyActions = textView.accessibilityCustomActions() ?? []
      let bodyAction = bodyActions.first
      _ = (bodyAction?.target as? NSObject)?.perform(bodyAction?.selector)
      let isCollapsedAfterBodyAction = textView.layout.isHeadingCollapsed(
        at: 0, in: textView.model.document)

      textView.isReadOnly = true
      let readOnlyActions = textView.accessibilityCustomActions() ?? []
      let readOnlyAction = readOnlyActions.first
      _ = (readOnlyAction?.target as? NSObject)?.perform(readOnlyAction?.selector)
      let isCollapsedAfterReadOnlyExpand = textView.layout.isHeadingCollapsed(
        at: 0, in: textView.model.document)

      textView.model.setCaret(TextPosition(paragraph: 4, offset: 0))
      let emptyHeadingActions = textView.accessibilityCustomActions() ?? []

      // Assert
      #expect(bodyAction != nil)
      #expect(isCollapsedAfterBodyAction)
      #expect(readOnlyAction != nil)
      #expect(!isCollapsedAfterReadOnlyExpand)
      #expect(emptyHeadingActions.isEmpty)
    }

    @Test func appKitPasteHooks_PriorityChainAndValidationMatrix_FollowExpectedPrecedence() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "Base ")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard
      textView.model.setCaret(TextPosition(paragraph: 0, offset: 5))

      var richCalled = 0
      var textCalled = 0
      var shouldRichClaim = true
      var shouldTextClaim = true
      session.onInterceptPastePayload = { _ in
        richCalled += 1
        return shouldRichClaim
      }
      session.onInterceptPaste = { _, _ in
        textCalled += 1
        return shouldTextClaim
      }

      // Act
      pasteboard.clearContents()
      pasteboard.setString("First", forType: .string)
      textView.paste(nil)
      let afterRichClaim = textView.model.document.exportMarkdown()

      shouldRichClaim = false
      textView.paste(nil)
      let afterTextClaim = textView.model.document.exportMarkdown()

      shouldTextClaim = false
      textView.paste(nil)
      let afterBothDeclined = textView.model.document.exportMarkdown()

      let pasteItem = NSMenuItem(
        title: "Paste", action: #selector(NoteTextView.paste(_:)), keyEquivalent: "")
      let plainPasteItem = NSMenuItem(
        title: "Paste Plain", action: #selector(NoteTextView.pasteAsPlainText(_:)),
        keyEquivalent: ""
      )
      pasteboard.clearContents()
      let validWhenEmpty = textView.validateUserInterfaceItem(pasteItem)

      pasteboard.clearContents()
      pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
      let validImageWithRichHook = textView.validateUserInterfaceItem(pasteItem)
      let validPlainPasteImage = textView.validateUserInterfaceItem(plainPasteItem)
      session.onInterceptPastePayload = nil
      session.onInterceptPaste = nil
      let validImageWithoutHooks = textView.validateUserInterfaceItem(pasteItem)

      // Assert
      #expect(richCalled == 3)
      #expect(textCalled == 2)
      #expect(afterRichClaim == "Base ")
      #expect(afterTextClaim == "Base ")
      #expect(afterBothDeclined == "Base First")
      #expect(!validWhenEmpty)
      #expect(validImageWithRichHook)
      #expect(!validPlainPasteImage)
      #expect(!validImageWithoutHooks)
    }

    @Test func appKitPasteAndDrop_StaleRevisionReadOnlyComposingDetached_RejectsSafely() throws {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "Hello world")
      defer { window.orderOut(nil) }
      let session = NotulaEditorSession(documentID: Self.docID)
      session.attachView(textView)
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      textView.pasteboard = pasteboard

      var capturedAnchor: EditorInsertionAnchor?
      session.onInterceptPastePayload = { payload in
        capturedAnchor = payload.anchor
        return true
      }

      // Act
      textView.model.select(
        anchor: TextPosition(paragraph: 0, offset: 6),
        head: TextPosition(paragraph: 0, offset: 11))
      pasteboard.clearContents()
      pasteboard.setString("swift", forType: .string)
      textView.paste(nil)
      let anchor = try #require(capturedAnchor)

      textView.isReadOnly = true
      let readOnlyOutcome = session.insertion.apply(.text("X"), at: anchor)
      textView.isReadOnly = false

      textView.model.setMarked("あ", selected: 0..<1)
      let composingOutcome = session.insertion.apply(.text("X"), at: anchor)
      textView.model.cancelComposition()

      textView.edit { textView.model.insert("!") }
      let staleOutcome = session.insertion.apply(.text("X"), at: anchor)

      session.detachView(textView)
      let detachedOutcome = session.insertion.apply(.text("X"), at: anchor)

      // Assert
      #expect(anchor.selectionEndOffset == 11)
      #expect(readOnlyOutcome == .rejected(.readOnly))
      #expect(composingOutcome == .rejected(.composing))
      #expect(staleOutcome == .rejected(.staleRevision))
      #expect(detachedOutcome == .rejected(.detached))
    }

    @Test
    func appKitPasteboardExtraction_ZeroByteImageCorruptBytesAndURLNormalization_HandlesSafely() {
      // Arrange
      let (window, textView) = makeMountedTextView(markdown: "Body")
      defer { window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }

      // Act
      pasteboard.clearContents()
      pasteboard.setData(Data(), forType: .png)
      let zeroByteContent = textView.extractRawPasteContent(from: pasteboard)

      pasteboard.clearContents()
      let imageItem = NSPasteboardItem()
      imageItem.setData(Data([0xFF, 0x00, 0xAB]), forType: .png)
      let fileItem = NSPasteboardItem()
      fileItem.setString("file:///tmp/a/../sample.png", forType: .fileURL)
      let dupFileItem = NSPasteboardItem()
      dupFileItem.setString("file:///tmp/sample.png", forType: .URL)
      let badURLItem = NSPasteboardItem()
      badURLItem.setString("not a valid url", forType: .URL)
      pasteboard.writeObjects([imageItem, fileItem, dupFileItem, badURLItem])
      let rawContent = textView.extractRawPasteContent(from: pasteboard)
      let dropItems = textView.extractDropItems(from: pasteboard)

      // Assert
      #expect(zeroByteContent.images.isEmpty)
      #expect(!zeroByteContent.hasAnyContent)
      #expect(rawContent.images.count == 1)
      #expect(rawContent.images.first?.data == Data([0xFF, 0x00, 0xAB]))
      #expect(rawContent.fileURLs.map(\.path) == ["/tmp/sample.png"])
      #expect(rawContent.urls.isEmpty)
      #expect(dropItems.count == 2)
      #expect(dropItems.contains(.fileURL(URL(fileURLWithPath: "/tmp/sample.png"))))
    }

    @Test func appKitDropFallback_TableDelimiterTableCellAndAlert_ProtectsStructure() {
      // Arrange
      let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n\n> [!NOTE]\n> Body"
      let (window, textView) = makeMountedTextView(markdown: source)
      defer { window.orderOut(nil) }

      // Act
      let droppedOnDelimiter = textView.performDropItems(
        [.text("bad")], at: TextPosition(paragraph: 1, offset: 0))
      let droppedInTableCell = textView.performDropItems(
        [.text("x\ty"), .text("z")], at: TextPosition(paragraph: 2, offset: 1))
      let droppedOnAlert = textView.performDropItems(
        [.text("added")], at: TextPosition(paragraph: 4, offset: 0))

      let cellParagraphText = textView.model.document.paragraphs[2].content.string
      let alertKindPreserved = textView.model.document.paragraphs[4].content.block.kind.isAlert

      // Assert
      #expect(!droppedOnDelimiter)
      #expect(droppedInTableCell)
      #expect(TableCellLayout.cellRanges(Array(cellParagraphText.utf16)).count == 2)
      #expect(droppedOnAlert)
      #expect(alertKindPreserved)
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
  #endif
}
