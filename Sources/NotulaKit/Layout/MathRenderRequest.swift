import CoreGraphics

public struct MathRenderRequest: Hashable, Sendable {
  public var latex: String
  public var isDisplay: Bool
  public var fontSize: CGFloat
  public var themeIdentifier: Int
  public var maxWidth: CGFloat

  public init(
    latex: String, isDisplay: Bool, fontSize: CGFloat, themeIdentifier: Int, maxWidth: CGFloat
  ) {
    self.latex = latex
    self.isDisplay = isDisplay
    self.fontSize = fontSize
    self.themeIdentifier = themeIdentifier
    self.maxWidth = maxWidth
  }
}
