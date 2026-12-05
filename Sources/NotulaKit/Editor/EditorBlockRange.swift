public struct EditorBlockRange: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let paragraphRange: ClosedRange<Int>

  public var lowerBound: Int { paragraphRange.lowerBound }
  public var upperBound: Int { paragraphRange.upperBound }
  public var count: Int { paragraphRange.count }

  // MARK: - Initialization

  public init(paragraphRange: ClosedRange<Int>) {
    self.paragraphRange = paragraphRange
  }
}
