import CoreGraphics

public enum BlankLineDisplayMode: Hashable, Sendable {
  case fullLine
  case fixed(CGFloat)
  case compactBetweenBlocks(CGFloat)

  func sanitized() -> Self {
    switch self {
    case .fullLine:
      return .fullLine
    case .fixed(let height):
      return .fixed(Self.sanitizedHeight(height))
    case .compactBetweenBlocks(let height):
      return .compactBetweenBlocks(Self.sanitizedHeight(height))
    }
  }

  // MARK: - Private methods

  private static func sanitizedHeight(_ value: CGFloat) -> CGFloat {
    guard value.isFinite, value > 0 else { return 8 }
    return min(max(value, 4), 256)
  }
}
