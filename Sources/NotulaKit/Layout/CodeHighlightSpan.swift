import CoreGraphics

public struct CodeHighlightSpan: Equatable, Sendable {
  public var range: Range<Int>
  public var color: CGColor
  public var fontStyle: CodeHighlightFontStyle
  public var backgroundColor: CGColor?

  public var isBold: Bool { fontStyle.contains(.bold) }
  public var isItalic: Bool { fontStyle.contains(.italic) }

  public init(
    range: Range<Int>,
    color: CGColor,
    fontStyle: CodeHighlightFontStyle = [],
    backgroundColor: CGColor? = nil
  ) {
    self.range = range
    self.color = color
    self.fontStyle = fontStyle
    self.backgroundColor = backgroundColor
  }
}
