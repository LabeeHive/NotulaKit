public struct EditorBlockCapabilities: Equatable, Sendable {
  // MARK: - Properties

  public let targetRange: ClosedRange<Int>?
  public let canMoveUp: Bool
  public let canMoveDown: Bool
  public let canDuplicate: Bool
  public let canDelete: Bool
  public let isReadOnly: Bool

  // MARK: - Initialization

  public init(
    targetRange: ClosedRange<Int>?,
    canMoveUp: Bool,
    canMoveDown: Bool,
    canDuplicate: Bool,
    canDelete: Bool,
    isReadOnly: Bool
  ) {
    self.targetRange = targetRange
    self.canMoveUp = canMoveUp
    self.canMoveDown = canMoveDown
    self.canDuplicate = canDuplicate
    self.canDelete = canDelete
    self.isReadOnly = isReadOnly
  }
}
