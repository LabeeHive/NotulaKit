import CoreGraphics

struct BlockMetricsSpec {
  private static let headingScales: [CGFloat] = [1.65, 1.38, 1.18, 1.08, 1.0, 0.94]

  let fontSize: CGFloat
  let isBold: Bool
  let isMono: Bool
  let isCode: Bool
  let textColor: CGColor
  let spacingBefore: CGFloat
  let spacingAfter: CGFloat
  let quoteInset: CGFloat
  let estimatedInset: CGFloat
  let lineGapFactor: CGFloat
  let fixedHeight: CGFloat?

  init(block: BlockStyle, theme: NoteTheme, edges: BlockEdges = []) {
    let quoteInset = CGFloat(block.quote) * 14
    var fontSize = theme.bodySize
    var isBold = false
    var isMono = false
    var textColor = theme.textColor
    var spacingBefore = CGFloat(edges.topInset)
    var spacingAfter = CGFloat(edges.bottomInset)
    var extraInset: CGFloat = 0
    var fixedHeight: CGFloat?

    switch block.kind {
    case .tableDelimiter:
      fixedHeight = 2
    case .rule:
      fixedHeight = 20
    case .heading(let level):
      fontSize = theme.bodySize * Self.headingScales[min(max(level, 1), 6) - 1]
      isBold = true
      spacingBefore += level <= 2 ? 9 : 7
      spacingAfter += level <= 2 ? 4 : 2
      if level == 6 { textColor = theme.secondaryColor }
    case .bullet(_, let task), .ordered(_, _, let task):
      extraInset = CGFloat(block.depth) * 20 + 22
      if task == .done { textColor = theme.secondaryColor }
    case .fence(let marker):
      isMono = true
      textColor = theme.secondaryColor
      fontSize = theme.bodySize * 0.85
      extraInset = CGFloat(marker.count) * fontSize * 0.6 + 26
    case .code:
      isMono = true
      extraInset = 20
    case .alert(let kind):
      isBold = true
      textColor = theme.alertColor(kind)
      extraInset = theme.bodySize + 16
    case .tableHeader:
      isBold = true
    case .attachment:
      spacingBefore += 4
      fixedHeight = 140
    case .paragraph:
      if block.isListContinuation {
        extraInset = CGFloat(block.depth) * 20 + 22
      }
    case .tableRow:
      break
    }

    self.fontSize = fontSize
    self.isBold = isBold
    self.isMono = isMono
    isCode = block.kind.isVerbatim
    self.textColor = textColor
    self.spacingBefore = spacingBefore
    self.spacingAfter = spacingAfter
    self.quoteInset = quoteInset
    estimatedInset = quoteInset + extraInset
    let baseGapFactor: CGFloat = block.kind.isTable ? 0.8 : 0.35
    let multiplier = max(0.5, theme.lineHeightMultiplier)
    if multiplier == 1.0 {
      lineGapFactor = baseGapFactor
    } else {
      lineGapFactor = max(0, baseGapFactor + (1.2 + baseGapFactor) * (multiplier - 1.0))
    }
    self.fixedHeight = fixedHeight
  }
}
