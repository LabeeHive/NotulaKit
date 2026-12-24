import CoreGraphics

public struct HeadingStyle: Hashable, Sendable {
  // MARK: - Properties

  public var size: HeadingSize? {
    didSet {
      let normalized = size?.sanitized()
      if normalized != size { size = normalized }
    }
  }
  public var weight: NoteThemeFontWeight?

  // MARK: - Initialization

  public init(size: HeadingSize? = nil, weight: NoteThemeFontWeight? = nil) {
    self.size = size?.sanitized()
    self.weight = weight
  }

  public init(scale: CGFloat, weight: NoteThemeFontWeight? = nil) {
    self.init(size: .scale(scale), weight: weight)
  }

  public init(points: CGFloat, weight: NoteThemeFontWeight? = nil) {
    self.init(size: .points(points), weight: weight)
  }
}
