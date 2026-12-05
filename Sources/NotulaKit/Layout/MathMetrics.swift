import CoreGraphics

public struct MathMetrics: Equatable, Sendable {
  public var width: CGFloat
  public var ascent: CGFloat
  public var descent: CGFloat

  public init(width: CGFloat, ascent: CGFloat, descent: CGFloat) {
    self.width = width
    self.ascent = ascent
    self.descent = descent
  }
}
