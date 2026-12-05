public struct HistoryEntry: Sendable {
  public var forward: [Operation]
  public var selectionBefore: ModelSelection?
  public var selectionAfter: ModelSelection?
  public var origin: Origin
  public var startTime: Double
  public var endTime: Double
  var inverseSegments: [[Operation]]
  var isTextOnly: Bool

  public var inverse: [Operation] { inverseSegments.reversed().flatMap { $0 } }

  init(
    forward: [Operation], inverse: [Operation], selectionBefore: ModelSelection?,
    selectionAfter: ModelSelection?, origin: Origin, startTime: Double, endTime: Double
  ) {
    self.forward = forward
    self.selectionBefore = selectionBefore
    self.selectionAfter = selectionAfter
    self.origin = origin
    self.startTime = startTime
    self.endTime = endTime
    inverseSegments = [inverse]
    isTextOnly = forward.allSatisfy { if case .replaceText = $0 { true } else { false } }
  }
}
