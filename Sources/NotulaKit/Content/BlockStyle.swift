public struct BlockStyle: Hashable, Sendable {
  public static let paragraph = BlockStyle()
  public static let minimumTableColumnWidth: Double = 36
  public static let maximumTableColumnWidth: Double = 2_000

  public var kind: BlockKind {
    didSet {
      guard tableColumnWidths != nil else { return }
      let normalized = Self.normalizedTableColumnWidths(tableColumnWidths, for: kind)
      if tableColumnWidths != normalized {
        tableColumnWidths = normalized
      }
    }
  }
  public var depth: Int
  public var quote: Int
  public var hardBreak: HardBreakKind
  public var isListContinuation: Bool
  public var tableColumnWidths: [Double?]? {
    didSet {
      let normalized = Self.normalizedTableColumnWidths(tableColumnWidths, for: kind)
      if tableColumnWidths != normalized {
        tableColumnWidths = normalized
      }
    }
  }

  public var continuation: BlockStyle {
    BlockStyle(kind: kind.continuation, depth: depth, quote: quote)
  }

  public init(
    kind: BlockKind = .paragraph, depth: Int = 0, quote: Int = 0,
    hardBreak: HardBreakKind = .none, isListContinuation: Bool = false,
    tableColumnWidths: [Double?]? = nil
  ) {
    let isContinuation = kind == .paragraph && isListContinuation
    self.kind = kind
    self.depth = (kind.isList || isContinuation) ? max(0, depth) : 0
    self.quote = max(0, quote)
    self.hardBreak = kind == .paragraph ? hardBreak : .none
    self.isListContinuation = isContinuation
    self.tableColumnWidths = Self.normalizedTableColumnWidths(tableColumnWidths, for: kind)
  }

  public static func normalizedTableColumnWidths(
    _ widths: [Double?]?, for kind: BlockKind
  ) -> [Double?]? {
    guard case .tableDelimiter = kind, let widths, !widths.isEmpty else { return nil }
    let normalized = widths.map { value -> Double? in
      guard let value, value.isFinite, value > 0 else { return nil }
      return max(minimumTableColumnWidth, min(value, maximumTableColumnWidth))
    }
    return normalized.contains(where: { $0 != nil }) ? normalized : nil
  }
}
