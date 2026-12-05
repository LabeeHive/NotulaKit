import CoreGraphics

public struct EditorCodeBlockSummary: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let id: Int
  public let revision: Int
  public let language: String
  public let paragraphRange: ClosedRange<Int>
  public let bodyParagraphRange: Range<Int>
  public let rect: CGRect
  public let isFenced: Bool
  public let isClosed: Bool
  public let fenceMarker: String?
  public let quoteDepth: Int

  // MARK: - Initialization

  public init(
    id: Int,
    revision: Int,
    language: String,
    paragraphRange: ClosedRange<Int>,
    bodyParagraphRange: Range<Int>,
    rect: CGRect,
    isFenced: Bool,
    isClosed: Bool,
    fenceMarker: String?,
    quoteDepth: Int
  ) {
    self.id = id
    self.revision = revision
    self.language = language
    self.paragraphRange = paragraphRange
    self.bodyParagraphRange = bodyParagraphRange
    self.rect = rect
    self.isFenced = isFenced
    self.isClosed = isClosed
    self.fenceMarker = fenceMarker
    self.quoteDepth = quoteDepth
  }
}
