import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

@MainActor
private final class SpyOutlineEditorHost: EditorHostProtocol {
  var isAlive = true
  let underlyingModel: EditorModel
  let underlyingLayout: NoteLayout
  let underlyingHeadingOutline: EditorHeadingOutline
  let underlyingAttachmentResizer = EditorAttachmentResizer()
  var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  var isReadOnly = false
  var isFocused = true
  var isUpstream = false
  var hasPendingExport = false
  var visibleY: CGFloat = 0
  var highlightedBlockRange: ClosedRange<Int>?
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?
  var notifySelectionChangeCount = 0
  var stateChangeCount = 0

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
  var headingOutline: EditorHeadingOutline? { isAlive ? underlyingHeadingOutline : nil }
  var attachmentResizer: EditorAttachmentResizer? {
    isAlive ? underlyingAttachmentResizer : nil
  }
  var visibleRect: CGRect { CGRect(x: 0, y: visibleY, width: underlyingLayout.width, height: 400) }

  init(markdown: String) {
    let document = NoteDocument(source: markdown, codec: GFMMarkdownCodec())
    underlyingModel = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
    )
    underlyingLayout = NoteLayout(width: 400, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    underlyingHeadingOutline = EditorHeadingOutline(
      model: underlyingModel, layout: underlyingLayout)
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
    notifySelectionChangeCount += 1
    stateChangeCount += 1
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

  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {}

  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    highlightedBlockRange = range
  }

  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect.offsetBy(dx: -visibleRect.minX, dy: -visibleRect.minY)
  }

  func resetCounts() {
    notifySelectionChangeCount = 0
    stateChangeCount = 0
  }
}

@MainActor
struct NotulaEditorOutlinePerfTests {
  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x01))

  @Test func outlineContainingSection_CaretParagraphAndID_MatchesHeadings() throws {
    // Arrange
    let markdown = """
      # Parent
      Parent body
      ## Child
      Child body
      """
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = SpyOutlineEditorHost(markdown: markdown)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 3, offset: 2))
    let childID = host.underlyingModel.document.paragraphs[2].id
    let childBodyID = host.underlyingModel.document.paragraphs[3].id
    let parentID = host.underlyingModel.document.paragraphs[0].id

    // Act
    let beforeCollapseCaret = try #require(session.outline.containingSectionAtCaret())
    session.outline.setCollapsed(true, headingID: parentID)
    let afterCollapseCaret = try #require(session.outline.containingSectionAtCaret())
    let atParagraph = try #require(session.outline.containingSection(atParagraph: 3))
    let byID = try #require(session.outline.containingSection(forParagraphID: childBodyID))
    let headings = session.outline.headings()
    let expectedChild = try #require(headings.first { $0.paragraphID == childID })
    let expectedParent = try #require(headings.first { $0.paragraphID == parentID })

    // Assert
    #expect(beforeCollapseCaret.paragraphID == expectedChild.paragraphID)
    #expect(beforeCollapseCaret.paragraphIndex == expectedChild.paragraphIndex)
    #expect(beforeCollapseCaret.level == expectedChild.level)
    #expect(beforeCollapseCaret.hasBody == expectedChild.hasBody)
    #expect(!beforeCollapseCaret.isCollapsed)
    #expect(!beforeCollapseCaret.hasCollapsedAncestor)
    #expect(afterCollapseCaret.paragraphID == expectedParent.paragraphID)
    #expect(afterCollapseCaret.isCollapsed)
    #expect(!afterCollapseCaret.hasCollapsedAncestor)
    #expect(atParagraph == byID)
    #expect(atParagraph.paragraphID == expectedChild.paragraphID)
    #expect(atParagraph.paragraphIndex == expectedChild.paragraphIndex)
    #expect(atParagraph.level == expectedChild.level)
    #expect(atParagraph.hasBody == expectedChild.hasBody)
    #expect(atParagraph.isCollapsed == expectedChild.isCollapsed)
    #expect(atParagraph.hasCollapsedAncestor)
  }

  @Test func outlineSetCollapsedBatch_ManyHeadings_NotifiesSelectionChangeOnce() {
    // Arrange
    let headingCount = 300
    var lines: [String] = []
    lines.reserveCapacity(headingCount * 2)
    for index in 0..<headingCount {
      lines.append("# Heading \(index)")
      lines.append("Body \(index)")
    }
    let markdown = lines.joined(separator: "\n")
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = SpyOutlineEditorHost(markdown: markdown)
    session.attachHost(host)
    let targetIDs = Set(session.outline.headings().map(\.paragraphID))
    let revisionBefore = host.underlyingModel.revision
    host.resetCounts()

    // Act
    let batchCollapseDelta = session.outline.setCollapsed(true, forParagraphIDs: targetIDs)
    let batchCollapseNotifications = host.notifySelectionChangeCount
    let batchCollapseStateChanges = host.stateChangeCount
    let allCollapsedAfterBatch = session.outline.headings().allSatisfy(\.isCollapsed)

    host.resetCounts()
    let batchExpandDelta = session.outline.setCollapsed(false, forParagraphIDs: targetIDs)
    let batchExpandNotifications = host.notifySelectionChangeCount
    let allExpandedAfterBatch = session.outline.headings().allSatisfy { !$0.isCollapsed }

    host.resetCounts()
    _ = session.outline.collapseAll()
    let collapseAllNotifications = host.notifySelectionChangeCount

    host.resetCounts()
    _ = session.outline.expandAll()
    let expandAllNotifications = host.notifySelectionChangeCount

    // Assert
    #expect(batchCollapseDelta == 0 || batchCollapseDelta < 0)
    #expect(batchExpandDelta == 0 || batchExpandDelta > 0)
    #expect(batchCollapseNotifications == 1)
    #expect(batchCollapseStateChanges == 1)
    #expect(batchExpandNotifications == 1)
    #expect(collapseAllNotifications == 1)
    #expect(expandAllNotifications == 1)
    #expect(allCollapsedAfterBatch)
    #expect(allExpandedAfterBatch)
    #expect(host.underlyingModel.document.exportMarkdown() == markdown)
    #expect(host.underlyingModel.revision == revisionBefore)
    #expect(!host.underlyingModel.history.canUndo)
  }

  @Test func outlineSetCollapsedBatch_EmptySetAndDetached_DoesNotNotify() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = SpyOutlineEditorHost(markdown: "# Title\nBody")
    let detachedSession = NotulaEditorSession(documentID: Self.docID)
    session.attachHost(host)
    host.resetCounts()

    // Act
    let emptyDelta = session.outline.setCollapsed(true, forParagraphIDs: [])
    let detachedDelta = detachedSession.outline.setCollapsed(true, forParagraphIDs: [1, 2])
    let detachedSection = detachedSession.outline.containingSectionAtCaret()

    // Assert
    #expect(emptyDelta == 0)
    #expect(detachedDelta == 0)
    #expect(detachedSection == nil)
    #expect(host.notifySelectionChangeCount == 0)
  }

  @Test func outlineContainingSection_ThousandsOfHeadings_MatchesHeadings() throws {
    // Arrange
    let headingCount = 2000
    var lines: [String] = []
    lines.reserveCapacity(headingCount * 2)
    for index in 0..<headingCount {
      let hashes = index.isMultiple(of: 4) ? "#" : "##"
      lines.append("\(hashes) Heading \(index)")
      lines.append("Body \(index)")
    }
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = SpyOutlineEditorHost(markdown: lines.joined(separator: "\n"))
    session.attachHost(host)
    let targetIndex = host.underlyingModel.document.count - 1
    host.underlyingModel.setCaret(TextPosition(paragraph: targetIndex, offset: 0))

    // Act
    let actual = try #require(session.outline.containingSectionAtCaret())
    let expected = try #require(
      session.outline.headings().last { $0.sectionRange.contains(targetIndex) })

    // Assert
    #expect(actual.paragraphID == expected.paragraphID)
    #expect(actual.paragraphIndex == expected.paragraphIndex)
    #expect(actual.level == expected.level)
    #expect(actual.hasBody == expected.hasBody)
    #expect(actual.isCollapsed == expected.isCollapsed)
    #expect(!actual.hasCollapsedAncestor)
  }
}
