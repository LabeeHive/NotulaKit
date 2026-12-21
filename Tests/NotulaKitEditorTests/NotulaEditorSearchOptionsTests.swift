import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

@MainActor
private final class StubSearchOptionsHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var visibleY: CGFloat = 0
  var highlightedMatches: [FindMatch] = []
  var activeHighlightIndex: Int?
  var highlightedBlockRange: ClosedRange<Int>?
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: visibleY, width: underlyingLayout.width, height: 240) }

  init(markdown: String) {
    let document = NoteDocument(
      source: markdown, codec: GFMMarkdownCodec(attachmentAdapters: [])
    )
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

  func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) {
    visibleY = max(0, y)
    onStateChange?()
  }

  func focus() {
    isFocused = true
    onStateChange?()
  }

  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {
    highlightedMatches = matches
    activeHighlightIndex = activeIndex
  }

  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    highlightedBlockRange = range
  }

  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect.offsetBy(dx: -visibleRect.minX, dy: -visibleRect.minY)
  }
}

@MainActor
struct NotulaEditorSearchOptionsTests {
  private static let documentID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x07, 0x01))

  @Test func searchProxy_CaseSensitiveAndWholeWordOptions_UpdatesOptionsHighlightsAndMatches() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubSearchOptionsHost(markdown: "Cat cat Cats (Cat) 日本語Cat")
    session.attachHost(host)
    let options = FindOptions(isCaseSensitive: true, isWholeWord: true)

    // Act
    let matches = session.search.search("Cat", options: options)
    let storedOptions = session.search.options
    let highlighted = host.highlightedMatches
    let activeIndex = host.activeHighlightIndex
    let firstSelected = session.search.next()
    let secondSelected = session.search.next()
    session.search.clear()
    let clearedOptions = session.search.options

    // Assert
    #expect(matches.count == 2)
    #expect(storedOptions == options)
    #expect(highlighted == matches)
    #expect(activeIndex == 0)
    #expect(firstSelected == matches[0])
    #expect(secondSelected == matches[1])
    #expect(clearedOptions == .default)
    #expect(host.highlightedMatches.isEmpty)
  }

  @Test func searchProxy_RegularExpressionReplaceAndInvalidPattern_AppliesAndUndoes() {
    // Arrange
    let original = "id-10 and id-20"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubSearchOptionsHost(markdown: original)
    session.attachHost(host)
    let regexOptions = FindOptions(isRegularExpression: true)

    // Act
    let invalidMatches = session.search.search("(", options: regexOptions)
    let validMatches = session.search.search("([a-z]+)-([0-9]+)", options: regexOptions)
    let replaceOutcome = session.search.replaceAll(with: "$2:$1")
    let afterReplace = host.underlyingModel.document.exportMarkdown()
    let undoOutcome = session.formatting.undo()
    let afterUndo = host.underlyingModel.document.exportMarkdown()

    // Assert
    #expect(invalidMatches.isEmpty)
    #expect(validMatches.count == 2)
    #expect(replaceOutcome == .applied)
    #expect(afterReplace == "10:id and 20:id")
    #expect(undoOutcome == .applied)
    #expect(afterUndo == original)
  }

  @Test func searchProxy_MultiParagraphAndNewlineReplacement_AppliesAndUndoes() {
    // Arrange
    let original = "first foo\nbar second"
    let session = NotulaEditorSession(documentID: Self.documentID)
    let host = StubSearchOptionsHost(markdown: original)
    session.attachHost(host)

    // Act
    let crossMatches = session.search.search("foo\nbar")
    let joinOutcome = session.search.replaceAll(with: "MERGED")
    let afterJoin = host.underlyingModel.document.exportMarkdown()
    let undoJoinOutcome = session.formatting.undo()
    let afterJoinUndo = host.underlyingModel.document.exportMarkdown()

    let spaceMatches = session.search.search(" ")
    let splitOutcome = session.search.replaceCurrent(with: "\n")
    let afterSplit = host.underlyingModel.document.exportMarkdown()
    let undoSplitOutcome = session.formatting.undo()
    let afterSplitUndo = host.underlyingModel.document.exportMarkdown()

    // Assert
    #expect(crossMatches.count == 1)
    #expect(crossMatches[0].isMultiParagraph)
    #expect(joinOutcome == .applied)
    #expect(afterJoin == "first MERGED second")
    #expect(undoJoinOutcome == .applied)
    #expect(afterJoinUndo == original)
    #expect(spaceMatches.count == 2)
    #expect(splitOutcome == .applied)
    #expect(afterSplit == "first\nfoo\nbar second")
    #expect(undoSplitOutcome == .applied)
    #expect(afterSplitUndo == original)
  }
}
