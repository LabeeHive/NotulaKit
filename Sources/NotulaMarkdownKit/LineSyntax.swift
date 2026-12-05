import NotulaKit

public struct LineSyntax: Equatable {
  public var quote: Int
  public var leadingSpaces: Int
  public var kind: BlockKind
  public var content: [UInt16]
  public var contentColumn: Int
  public var isFenceOpen: Bool
}
