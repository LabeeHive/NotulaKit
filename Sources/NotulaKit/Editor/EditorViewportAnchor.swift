import CoreGraphics
import Foundation

public struct EditorViewportAnchor: Equatable, Sendable {
  public var documentID: UUID
  public var revision: Int
  public var topParagraph: Int
  public var topOffset: Int
  public var topLineOffset: CGFloat
  public var markdownLine: Int
  public var caret: TextPosition
  public var caretMarkdownLine: Int
  public var visibleParagraphRange: ClosedRange<Int>

  public init(
    documentID: UUID,
    revision: Int,
    topParagraph: Int,
    topOffset: Int,
    topLineOffset: CGFloat,
    markdownLine: Int,
    caret: TextPosition,
    caretMarkdownLine: Int,
    visibleParagraphRange: ClosedRange<Int>
  ) {
    self.documentID = documentID
    self.revision = revision
    self.topParagraph = topParagraph
    self.topOffset = topOffset
    self.topLineOffset = topLineOffset
    self.markdownLine = markdownLine
    self.caret = caret
    self.caretMarkdownLine = caretMarkdownLine
    self.visibleParagraphRange = visibleParagraphRange
  }
}
