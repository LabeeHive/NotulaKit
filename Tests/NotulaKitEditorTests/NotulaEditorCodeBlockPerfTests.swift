import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit
import Testing

@testable import NotulaKitEditor

@MainActor
private final class StubCodeBlockEditorHost: EditorHostProtocol {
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
  var highlightedBlockRange: ClosedRange<Int>?
  var onStateChange: (() -> Void)?
  var onBeforePaste: ((String?, TextPosition) -> Bool)?
  var onInterceptKey: ((EditorInterceptedKey) -> Bool)?

  var model: EditorModel? { isAlive ? underlyingModel : nil }
  var layout: NoteLayout? { isAlive ? underlyingLayout : nil }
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
    underlyingLayout = NoteLayout(width: 480, theme: .standard(dark: false))
    underlyingLayout.update(underlyingModel)
    underlyingLayout.prepare(visible: CGRect(x: 0, y: 0, width: 480, height: 600))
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

  func updateSearchHighlights(_ matches: [FindMatch], activeIndex: Int?) {}

  func updateHighlightedBlockRange(_ range: ClosedRange<Int>?) {
    highlightedBlockRange = range
  }

  func viewRect(forDocumentRect rect: CGRect) -> CGRect {
    rect.offsetBy(dx: -visibleRect.minX, dy: -visibleRect.minY)
  }
}

@MainActor
struct NotulaEditorCodeBlockPerfTests {
  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x02))

  @Test func codeBlocksSummary_CaretParagraphIDPointVisibleAndAll_MatchesFullInfoAndBody() throws {
    // Arrange
    let markdown = """
      前文
      ```swift
      let a = 1
      let b = 2
      ```
      本文
      ```python
      print(1)
      ```
      """
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = StubCodeBlockEditorHost(markdown: markdown)
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let info = try #require(session.codeBlocks.at(paragraph: 2))
    let atCaret = try #require(session.codeBlocks.summaryAtCaret())
    let atParagraph = try #require(session.codeBlocks.summary(atParagraph: 2))
    let byID = try #require(session.codeBlocks.summary(withID: info.id))
    let atPoint = try #require(
      session.codeBlocks.summary(atPoint: CGPoint(x: info.rect.midX, y: info.rect.midY)))
    let visible = session.codeBlocks.visibleSummaries()
    let all = session.codeBlocks.allSummaries()
    let body = try #require(session.codeBlocks.body(for: info.id))

    // Assert
    #expect(atCaret == atParagraph)
    #expect(atCaret == byID)
    #expect(atCaret == atPoint)
    #expect(atCaret.id == info.id)
    #expect(atCaret.language == info.language)
    #expect(atCaret.paragraphRange == info.paragraphRange)
    #expect(atCaret.bodyParagraphRange == info.bodyParagraphRange)
    #expect(atCaret.rect == info.rect)
    #expect(body == info.body)
    #expect(visible.count == 2)
    #expect(all.count == 2)
  }

  @Test func codeBlocksSummary_DetachedSession_ReturnsNilOrEmpty() {
    // Arrange
    let session = NotulaEditorSession(documentID: Self.docID)

    // Act
    let atCaret = session.codeBlocks.summaryAtCaret()
    let atParagraph = session.codeBlocks.summary(atParagraph: 0)
    let atPoint = session.codeBlocks.summary(atPoint: .zero)
    let byID = session.codeBlocks.summary(withID: 1)
    let visible = session.codeBlocks.visibleSummaries()
    let all = session.codeBlocks.allSummaries()
    let body = session.codeBlocks.body(for: 1)

    // Assert
    #expect(atCaret == nil)
    #expect(atParagraph == nil)
    #expect(atPoint == nil)
    #expect(byID == nil)
    #expect(visible.isEmpty)
    #expect(all.isEmpty)
    #expect(body == nil)
  }

  @Test func codeBlocksSummary_LargeCodeBlock_ReturnsMetadataWithoutHistoryMutation() throws {
    // Arrange
    let lineCount = 20_000
    var lines: [String] = []
    lines.reserveCapacity(lineCount + 2)
    lines.append("```rust")
    for index in 0..<lineCount {
      lines.append("let n\(index) = \(index);")
    }
    lines.append("```")
    let session = NotulaEditorSession(documentID: Self.docID)
    let host = StubCodeBlockEditorHost(markdown: lines.joined(separator: "\n"))
    session.attachHost(host)
    host.underlyingModel.setCaret(TextPosition(paragraph: lineCount / 2, offset: 0))
    let revisionBefore = host.underlyingModel.revision

    // Act
    let summary = try #require(session.codeBlocks.summaryAtCaret())
    let visible = session.codeBlocks.visibleSummaries()

    // Assert
    #expect(summary.language == "rust")
    #expect(summary.paragraphRange == 0...(lineCount + 1))
    #expect(summary.bodyParagraphRange == 1..<(lineCount + 1))
    #expect(summary.rect.height > 0)
    #expect(visible.map(\.id) == [summary.id])
    #expect(host.underlyingModel.revision == revisionBefore)
    #expect(!host.underlyingModel.history.canUndo)
  }
}
