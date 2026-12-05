import Foundation

public struct EditorContainingSectionInfo: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let paragraphID: Int
  public let paragraphIndex: Int
  public let level: Int
  public let hasBody: Bool
  public let isCollapsed: Bool
  public let hasCollapsedAncestor: Bool

  // MARK: - Initialization

  public init(
    paragraphID: Int,
    paragraphIndex: Int,
    level: Int,
    hasBody: Bool,
    isCollapsed: Bool,
    hasCollapsedAncestor: Bool
  ) {
    self.paragraphID = paragraphID
    self.paragraphIndex = paragraphIndex
    self.level = level
    self.hasBody = hasBody
    self.isCollapsed = isCollapsed
    self.hasCollapsedAncestor = hasCollapsedAncestor
  }
}
