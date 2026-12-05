import CoreGraphics

public struct EditorMathTarget: Equatable, Hashable, Sendable {
  public let paragraphID: Int
  public let paragraphRange: ClosedRange<Int>
  public let inlineRange: Range<Int>?
  public let latex: String
  public let isDisplay: Bool
  public let isMultiline: Bool
  public let revision: Int
  public let rect: CGRect

  public init(
    paragraphID: Int,
    paragraphRange: ClosedRange<Int>,
    inlineRange: Range<Int>?,
    latex: String,
    isDisplay: Bool,
    isMultiline: Bool,
    revision: Int,
    rect: CGRect
  ) {
    self.paragraphID = paragraphID
    self.paragraphRange = paragraphRange
    self.inlineRange = inlineRange
    self.latex = latex
    self.isDisplay = isDisplay
    self.isMultiline = isMultiline
    self.revision = revision
    self.rect = rect
  }
}
