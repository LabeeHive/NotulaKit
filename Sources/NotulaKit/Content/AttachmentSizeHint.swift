import CoreGraphics

public struct AttachmentSizeHint: Hashable, Sendable {
  public static let maximumDimension = 100_000

  public var width: CGFloat?
  public var height: CGFloat?

  public init(width: CGFloat? = nil, height: CGFloat? = nil) {
    self.width = width
    self.height = height
  }

  public static func dimension(_ value: CGFloat) -> Int? {
    guard value.isFinite, value > 0, value <= CGFloat(maximumDimension),
      let rounded = Int(exactly: value.rounded()), rounded > 0
    else { return nil }
    return rounded
  }
}
