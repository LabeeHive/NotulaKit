import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

@MainActor
private final class CoverageHost: EditorHostProtocol {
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
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
  var highlightedBlockRange: ClosedRange<Int>?
  var performEditCount = 0
  var flushExportCount = 0

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: visibleY, width: underlyingLayout.width, height: 240) }

  init(markdown: String) {
    let document = NoteDocument(source: markdown, codec: GFMMarkdownCodec())
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
    )
    underlyingLayout = NoteLayout(width: 320, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 320, height: 600))
    let last = document.count - 1
    underlyingModel.setCaret(
      TextPosition(paragraph: last, offset: document.paragraphs[last].length))
  }

  func performEdit(_ action: () -> Void) {
    performEditCount += 1
    action()
    underlyingLayout.update(underlyingModel)
    onStateChange?()
  }

  func flushExport() { flushExportCount += 1 }
  func refreshAfterAttachmentPreview() { onStateChange?() }
  func notifySelectionChange() { onStateChange?() }
  func scrollToViewportY(_ y: CGFloat, movesCaret: Bool) { visibleY = max(0, y) }
  func focus() { isFocused = true }
  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {}
  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) { highlightedBlockRange = range }
  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect.offsetBy(dx: -visibleRect.minX, dy: -visibleRect.minY)
  }
}

@MainActor
struct CompletionAndSessionCoverageTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0C, 0x02))
  private static let otherDocID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0C, 0x03))

  // MARK: - Tests

  @Test func documentStatistics_NoHost_ReturnsNil() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)

    // Act
    let statistics = session.documentStatistics()

    // Assert
    #expect(statistics == nil)
  }

  @Test func documentStatistics_HostDeallocated_ReturnsNil() {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "hello world")
    host.isAlive = false

    // Act
    let statistics = session.documentStatistics()

    // Assert
    #expect(statistics == nil)
    #expect(!session.isAttached)
  }

  @Test func documentStatistics_MultiParagraphJapaneseAndEmoji_CountsCharactersUTF16AndParagraphs()
    throws
  {
    // Arrange
    let (session, _) = Self.attachedSession(markdown: "こんにちは 世界\n\n😀 ok\n\n")

    // Act
    let statistics = try #require(session.documentStatistics())

    // Assert
    #expect(statistics.characterCount == 12)
    #expect(statistics.utf16Count == 13)
    #expect(statistics.paragraphCount == 5)
    #expect(statistics.nonEmptyParagraphCount == 2)
    #expect(statistics.selectionCharacterCount == 0)
    #expect(!statistics.hasSelection)
  }

  @Test func documentStatistics_WithSelectionAcrossParagraphs_ReportsSelectionCounts() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "alpha beta\n\ngamma")
    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 6), head: TextPosition(paragraph: 2, offset: 3))

    // Act
    let statistics = try #require(session.documentStatistics())

    // Assert
    #expect(statistics.selectionCharacterCount == 7)
    #expect(statistics.selectionUTF16Count == 7)
    #expect(statistics.selectionWordCount == 2)
    #expect(statistics.hasSelection)
  }

  @Test func documentStatistics_SelectionEndingInsideSurrogatePair_DoesNotSplitPair() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "a😀b")
    host.underlyingModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0), head: TextPosition(paragraph: 0, offset: 2))

    // Act
    let statistics = try #require(session.documentStatistics())

    // Assert
    #expect(statistics.selectionCharacterCount == 1)
    #expect(statistics.selectionUTF16Count == 1)
  }

  @Test func documentStatistics_AfterEditAndUndo_TracksCurrentDocument() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "one two")
    let before = try #require(session.documentStatistics())

    // Act
    host.performEdit { host.underlyingModel.insert(" three") }
    let afterEdit = try #require(session.documentStatistics())
    host.performEdit { host.underlyingModel.undo() }
    let afterUndo = try #require(session.documentStatistics())

    // Assert
    #expect(before.wordCount == 2)
    #expect(afterEdit.wordCount == 3)
    #expect(afterEdit.characterCount == 13)
    #expect(afterUndo == before)
  }

  @Test func documentStatistics_AfterDetachAndAttachingOtherHost_DoesNotReuseOldCache() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let first = CoverageHost(markdown: "alpha beta gamma")
    session.attachHost(first)
    let firstStatistics = try #require(session.documentStatistics())
    session.detachHost(first)
    let detachedStatistics = session.documentStatistics()
    let second = CoverageHost(markdown: "x")

    // Act
    session.attachHost(second)
    let secondStatistics = try #require(session.documentStatistics())

    // Assert
    #expect(firstStatistics.wordCount == 3)
    #expect(detachedStatistics == nil)
    #expect(secondStatistics.wordCount == 1)
    #expect(secondStatistics.characterCount == 1)
    #expect(secondStatistics.paragraphCount == 1)
  }

  @Test func documentStatistics_AttachingNextHostAfterDetachingCurrent_ReportsPromotedHost() throws
  {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let first = CoverageHost(markdown: "first host text")
    let second = CoverageHost(markdown: "second")
    session.attachHost(first)
    session.attachHost(second)
    let beforeDetach = try #require(session.documentStatistics())

    // Act
    session.detachHost(first)
    let afterPromotion = try #require(session.documentStatistics())

    // Assert
    #expect(beforeDetach.wordCount == 3)
    #expect(afterPromotion.wordCount == 1)
    #expect(afterPromotion.characterCount == 6)
  }

  @Test func documentStatistics_ReattachingSameHostAfterExternalEdit_ReflectsEdit() throws {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = CoverageHost(markdown: "abc")
    session.attachHost(host)
    _ = session.documentStatistics()
    session.detachHost(host)
    host.underlyingModel.insert("def ghi")

    // Act
    session.attachHost(host)
    let statistics = try #require(session.documentStatistics())

    // Assert
    #expect(statistics.characterCount == 10)
    #expect(statistics.wordCount == 2)
  }

  @Test func completionMatch_NoHost_ReturnsNil() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)

    // Act
    let match = session.completion.match(for: [.mention])

    // Assert
    #expect(match == nil)
  }

  @Test func completionMatch_HostDeallocated_ReturnsNil() {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    host.isAlive = false

    // Act
    let match = session.completion.match(for: [.mention])

    // Assert
    #expect(match == nil)
  }

  @Test func completionMatch_AttachedHost_UsesSessionDocumentID() throws {
    // Arrange
    let (session, _) = Self.attachedSession(markdown: "@ali")

    // Act
    let match = try #require(session.completion.match(for: [.mention]))

    // Assert
    #expect(match.anchor.documentID == Self.docID)
    #expect(match.query == "ali")
  }

  @Test func completionMatch_EmptyTriggers_ReturnsNil() {
    // Arrange
    let (session, _) = Self.attachedSession(markdown: "@ali")

    // Act
    let match = session.completion.match(for: [])

    // Assert
    #expect(match == nil)
  }

  @Test func anchorRect_ValidMatch_EqualsViewRectOfCaretRectAtTriggerStart() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "Hello @ali")
    host.visibleY = 4
    let match = try #require(session.completion.match(for: [.mention]))
    let expected = host.viewRect(
      forDocumentRect: host.underlyingLayout.caretRect(TextPosition(paragraph: 0, offset: 6)))

    // Act
    let rect = session.completion.anchorRect(for: match)

    // Assert
    #expect(rect == expected)
  }

  @Test func anchorRect_MatchInLaterParagraph_IsBelowMatchInFirstParagraph() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@one\n\n@two")
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 4))
    let first = try #require(session.completion.match(for: [.mention]))
    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 4))
    let second = try #require(session.completion.match(for: [.mention]))

    // Act
    let firstRect = try #require(session.completion.anchorRect(for: first))
    let secondRect = try #require(session.completion.anchorRect(for: second))

    // Assert
    #expect(secondRect.minY > firstRect.minY)
  }

  @Test func anchorRect_NoHost_ReturnsNil() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    session.detachHost(host)

    // Act
    let rect = session.completion.anchorRect(for: match)

    // Assert
    #expect(rect == nil)
  }

  @Test func anchorRect_MatchFromOtherDocument_ReturnsNil() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let foreign = Self.rebuilt(
      match, documentID: Self.otherDocID, revision: host.underlyingModel.revision)

    // Act
    let rect = session.completion.anchorRect(for: foreign)

    // Assert
    #expect(rect == nil)
  }

  @Test func anchorRect_AnchorCapturedWhileComposing_ReturnsNil() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let composing = Self.rebuilt(
      match, documentID: Self.docID, revision: host.underlyingModel.revision,
      isComposingAtCapture: true)

    // Act
    let rect = session.completion.anchorRect(for: composing)

    // Assert
    #expect(rect == nil)
  }

  @Test func anchorRect_RevisionAdvancedByEdit_ReturnsNil() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    host.performEdit { host.underlyingModel.insert("c") }

    // Act
    let rect = session.completion.anchorRect(for: match)

    // Assert
    #expect(rect == nil)
  }

  @Test func anchorRect_ParagraphCollapsed_ReturnsNilAndRestoresWhenExpanded() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "# Title\n\n@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let paragraphID = match.paragraphID
    let visible = host.visibleRect
    host.underlyingLayout.setCollapsed(true, paragraphIDs: [paragraphID], visible: visible)
    let collapsedRect = session.completion.anchorRect(for: match)
    host.underlyingLayout.setCollapsed(false, paragraphIDs: [paragraphID], visible: visible)

    // Act
    let expandedRect = session.completion.anchorRect(for: match)

    // Assert
    #expect(collapsedRect == nil)
    #expect(expandedRect != nil)
  }

  @Test func anchorRect_UnknownParagraphWithCurrentRevision_ReturnsNil() {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let bogus = EditorInlineCompletionMatch(
      trigger: .mention,
      paragraphIndex: 0,
      paragraphID: 424_242,
      triggerRange: 0..<4,
      queryRange: 1..<4,
      query: "ali",
      anchor: EditorInsertionAnchor(
        documentID: Self.docID, paragraphID: 424_242, offset: 0,
        revision: host.underlyingModel.revision))

    // Act
    let rect = session.completion.anchorRect(for: bogus)

    // Assert
    #expect(rect == nil)
  }

  @Test(arguments: [-1, 5, 1_000])
  func anchorRect_TriggerStartOutsideParagraph_ReturnsNil(lowerBound: Int) throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let outOfRange = EditorInlineCompletionMatch(
      trigger: match.trigger,
      paragraphIndex: match.paragraphIndex,
      paragraphID: match.paragraphID,
      triggerRange: lowerBound..<(max(lowerBound, 0) + 4),
      queryRange: match.queryRange,
      query: match.query,
      anchor: EditorInsertionAnchor(
        documentID: Self.docID, paragraphID: match.paragraphID, offset: 0,
        revision: host.underlyingModel.revision))

    // Act
    let rect = session.completion.anchorRect(for: outOfRange)

    // Assert
    #expect(rect == nil)
  }

  @Test func anchorRect_TriggerStartAtParagraphEnd_ReturnsRect() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let atEnd = EditorInlineCompletionMatch(
      trigger: match.trigger,
      paragraphIndex: match.paragraphIndex,
      paragraphID: match.paragraphID,
      triggerRange: 4..<4,
      queryRange: 4..<4,
      query: "",
      anchor: EditorInsertionAnchor(
        documentID: Self.docID, paragraphID: match.paragraphID, offset: 4,
        revision: host.underlyingModel.revision))

    // Act
    let rect = session.completion.anchorRect(for: atEnd)

    // Assert
    #expect(rect != nil)
  }

  @Test func apply_NoHost_RejectsAsDetached() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    session.detachHost(host)

    // Act
    let outcome = session.completion.apply(.text("@alice"), replacing: match)

    // Assert
    #expect(outcome == .rejected(.detached))
    #expect(host.performEditCount == 0)
  }

  @Test func apply_ReadOnlyWithCancelledPayloadAndStaleMatch_ReadOnlyWins() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    host.performEdit { host.underlyingModel.insert("c") }
    host.performEditCount = 0
    host.isReadOnly = true

    // Act
    let outcome = session.completion.apply(.cancelled, replacing: match)

    // Assert
    #expect(outcome == .rejected(.readOnly))
    #expect(host.performEditCount == 0)
  }

  @Test func apply_ComposingWithCancelledPayload_ComposingWins() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    host.underlyingModel.setMarked("あ", selected: 1..<1)

    // Act
    let outcome = session.completion.apply(.cancelled, replacing: match)

    // Assert
    #expect(outcome == .rejected(.composing))
    #expect(host.performEditCount == 0)
  }

  @Test func apply_AnchorComposingAtCapture_RejectsAsComposing() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let composing = Self.rebuilt(
      match, documentID: Self.docID, revision: host.underlyingModel.revision,
      isComposingAtCapture: true)

    // Act
    let outcome = session.completion.apply(.text("x"), replacing: composing)

    // Assert
    #expect(outcome == .rejected(.composing))
    #expect(host.performEditCount == 0)
  }

  @Test func apply_CancelledPayloadWithOtherDocumentMatch_NoChangeWins() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let foreign = Self.rebuilt(match, documentID: Self.otherDocID, revision: 0)

    // Act
    let outcome = session.completion.apply(.cancelled, replacing: foreign)

    // Assert
    #expect(outcome == .rejected(.noChange))
    #expect(host.performEditCount == 0)
  }

  @Test func apply_OtherDocumentAndStaleRevision_InactiveDocumentWins() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let foreign = Self.rebuilt(match, documentID: Self.otherDocID, revision: -1)

    // Act
    let outcome = session.completion.apply(.text("x"), replacing: foreign)

    // Assert
    #expect(outcome == .rejected(.inactiveDocument))
    #expect(host.performEditCount == 0)
  }

  @Test func apply_StaleRevisionWithUnknownParagraph_StaleRevisionWins() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let stale = EditorInlineCompletionMatch(
      trigger: match.trigger, paragraphIndex: 0, paragraphID: 999_999,
      triggerRange: match.triggerRange, queryRange: match.queryRange, query: match.query,
      anchor: EditorInsertionAnchor(
        documentID: Self.docID, paragraphID: 999_999, offset: 0, revision: -1))

    // Act
    let outcome = session.completion.apply(.text("x"), replacing: stale)

    // Assert
    #expect(outcome == .rejected(.staleRevision))
    #expect(host.performEditCount == 0)
  }

  @Test func apply_UnknownParagraphWithCurrentRevision_RejectsAsInvalidRangeWithoutEditing() throws
  {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let bogus = EditorInlineCompletionMatch(
      trigger: match.trigger, paragraphIndex: 0, paragraphID: 999_999,
      triggerRange: match.triggerRange, queryRange: match.queryRange, query: match.query,
      anchor: EditorInsertionAnchor(
        documentID: Self.docID, paragraphID: 999_999, offset: 0,
        revision: host.underlyingModel.revision))

    // Act
    let outcome = session.completion.apply(.text("x"), replacing: bogus)

    // Assert
    #expect(outcome == .rejected(.invalidRange))
    #expect(host.performEditCount == 0)
    #expect(host.underlyingModel.document.exportMarkdown() == "@ali")
  }

  @Test(arguments: [
    (EditorInsertionPayload.link(title: "Alice", url: ""), EditorCommandRejection.invalidRange),
    (.text(""), .noChange),
    (.markdown(""), .noChange),
    (.declined(fallbackPlainText: nil), .noChange),
  ])
  func apply_PayloadRejectedByOperations_IsRejectedBeforePerformEdit(
    payload: EditorInsertionPayload, rejection: EditorCommandRejection
  ) throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))

    // Act
    let outcome = session.completion.apply(payload, replacing: match)

    // Assert
    #expect(outcome == .rejected(rejection))
    #expect(host.performEditCount == 0)
    #expect(host.underlyingModel.document.exportMarkdown() == "@ali")
  }

  @Test func apply_ValidMatch_RunsOneEditAndUndoRestoresInOneStep() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "Hello @ali world")
    host.underlyingModel.setCaret(TextPosition(paragraph: 0, offset: 10))
    let match = try #require(session.completion.match(for: [.mention]))

    // Act
    let outcome = session.completion.apply(.text("@alice"), replacing: match)
    let applied = host.underlyingModel.document.exportMarkdown()
    let undo = session.formatting.undo()
    let undone = host.underlyingModel.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(host.performEditCount == 2)
    #expect(applied == "Hello @alice world")
    #expect(undo == .applied)
    #expect(undone == "Hello @ali world")
  }

  @Test func apply_SameMatchTwice_SecondIsStale() throws {
    // Arrange
    let (session, host) = Self.attachedSession(markdown: "@ali")
    let match = try #require(session.completion.match(for: [.mention]))
    let first = session.completion.apply(.text("@alice"), replacing: match)
    host.performEditCount = 0

    // Act
    let second = session.completion.apply(.text("@alice"), replacing: match)

    // Assert
    #expect(first == .applied)
    #expect(second == .rejected(.staleRevision))
    #expect(host.performEditCount == 0)
    #expect(host.underlyingModel.document.exportMarkdown() == "@alice")
  }

  @Test func apply_ValidMatchThenStatistics_ReflectsReplacedText() throws {
    // Arrange
    let (session, _) = Self.attachedSession(markdown: "Hi @al")
    let before = try #require(session.documentStatistics())
    let match = try #require(session.completion.match(for: [.mention]))

    // Act
    session.completion.apply(.text("@alice smith"), replacing: match)
    let after = try #require(session.documentStatistics())

    // Assert
    #expect(before.characterCount == 6)
    #expect(after.characterCount == 15)
    #expect(after.wordCount == 3)
  }

  // MARK: - Private methods

  private static func attachedSession(
    markdown: String
  ) -> (session: NotulaEditorSession, host: CoverageHost) {
    let session = NotulaEditorSession(documentID: docID)
    let host = CoverageHost(markdown: markdown)
    session.attachHost(host)
    return (session, host)
  }

  private static func rebuilt(
    _ match: EditorInlineCompletionMatch,
    documentID: UUID,
    revision: Int,
    isComposingAtCapture: Bool = false
  ) -> EditorInlineCompletionMatch {
    EditorInlineCompletionMatch(
      trigger: match.trigger,
      paragraphIndex: match.paragraphIndex,
      paragraphID: match.paragraphID,
      triggerRange: match.triggerRange,
      queryRange: match.queryRange,
      query: match.query,
      anchor: EditorInsertionAnchor(
        documentID: documentID,
        paragraphID: match.paragraphID,
        offset: match.triggerRange.lowerBound,
        revision: revision,
        isComposingAtCapture: isComposingAtCapture))
  }
}
