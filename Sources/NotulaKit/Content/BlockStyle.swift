public struct BlockStyle: Hashable, Sendable {
  public static let paragraph = BlockStyle()

  public var kind: BlockKind
  public var depth: Int
  public var quote: Int
  public var hardBreak: HardBreakKind
  public var isListContinuation: Bool

  public var continuation: BlockStyle {
    BlockStyle(kind: kind.continuation, depth: depth, quote: quote)
  }

  public init(
    kind: BlockKind = .paragraph, depth: Int = 0, quote: Int = 0,
    hardBreak: HardBreakKind = .none, isListContinuation: Bool = false
  ) {
    let isContinuation = kind == .paragraph && isListContinuation
    self.kind = kind
    self.depth = (kind.isList || isContinuation) ? max(0, depth) : 0
    self.quote = max(0, quote)
    self.hardBreak = kind == .paragraph ? hardBreak : .none
    self.isListContinuation = isContinuation
  }
}
