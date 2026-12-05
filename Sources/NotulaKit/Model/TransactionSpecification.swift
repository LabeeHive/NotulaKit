public struct TransactionSpecification: Sendable {
  public var operations: [Operation]
  public var selectionBefore: ModelSelection?
  public var selectionAfter: ModelSelection?
  public var origin: Origin
  public var time: Double?

  public init(
    operations: [Operation], selectionBefore: ModelSelection? = nil,
    selectionAfter: ModelSelection? = nil, origin: Origin, time: Double? = nil
  ) {
    self.operations = operations
    self.selectionBefore = selectionBefore
    self.selectionAfter = selectionAfter
    self.origin = origin
    self.time = time
  }
}
