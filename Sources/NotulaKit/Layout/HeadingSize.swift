import CoreGraphics

public enum HeadingSize: Hashable, Sendable {
  case scale(CGFloat)
  case points(CGFloat)

  // MARK: - Public methods

  public func resolvedPoints(bodySize: CGFloat, fallbackScale: CGFloat) -> CGFloat {
    let safeBodySize = bodySize.isFinite && bodySize > 0 ? min(max(bodySize, 1), 512) : 14
    let safeFallbackScale =
      fallbackScale.isFinite && fallbackScale > 0 ? min(max(fallbackScale, 0.25), 8.0) : 1.0
    switch self {
    case .scale(let factor):
      guard factor.isFinite, factor > 0 else {
        return min(max(safeBodySize * safeFallbackScale, 1), 512)
      }
      let clampedFactor = min(max(factor, 0.25), 8.0)
      return min(max(safeBodySize * clampedFactor, 1), 512)
    case .points(let value):
      guard value.isFinite, value > 0 else {
        return min(max(safeBodySize * safeFallbackScale, 1), 512)
      }
      return min(max(value, 1), 512)
    }
  }

  func sanitized() -> Self? {
    switch self {
    case .scale(let factor):
      guard factor.isFinite, factor > 0 else { return nil }
      return .scale(min(max(factor, 0.25), 8.0))
    case .points(let value):
      guard value.isFinite, value > 0 else { return nil }
      return .points(min(max(value, 1), 512))
    }
  }
}
