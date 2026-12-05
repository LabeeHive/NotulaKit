public struct AppliedOperation: Equatable, Sendable {
  public let operation: Operation
  public let joinedAt: Int
  public let landing: ModelPosition?
  public let resultLength: Int
}
