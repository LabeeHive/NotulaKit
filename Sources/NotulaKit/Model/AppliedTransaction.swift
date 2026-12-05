public struct AppliedTransaction: Sendable {
  public let specification: TransactionSpecification
  public let applied: [AppliedOperation]
  public let inverse: [Operation]
}
