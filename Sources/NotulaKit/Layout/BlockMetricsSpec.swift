import CoreGraphics

struct BlockMetricsSpec {
  static let collapsedCodeFenceHeight: CGFloat = 6

  let fontSize: CGFloat
  let fontWeight: NoteThemeFontWeight?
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

  init(
    block: BlockStyle,
    theme: NoteTheme,
    edges: BlockEdges = [],
    isEmptyLine: Bool = false,
    isBlankLineCompact: Bool = false,
    isCodeFenceHidden: Bool = false,
    isCodeFenceLanguageLabel: Bool = false
  ) {
    let quoteInset = CGFloat(block.quote) * 14
    var fontSize = theme.bodySize
    var fontWeight: NoteThemeFontWeight?
    var isBold = false
    var isMono = false
    var textColor = block.quote > 0 ? (theme.quoteTextColor ?? theme.textColor) : theme.textColor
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
      let clampedLevel = min(max(level, 1), 6)
      let customStyle = theme.headingStyles[clampedLevel]
      fontSize = theme.resolvedHeadingSize(for: clampedLevel)
      fontWeight = customStyle?.weight
      isBold = customStyle?.weight?.isBold ?? true
      spacingBefore += clampedLevel <= 2 ? 9 : 7
      spacingAfter += clampedLevel <= 2 ? 4 : 2
      if clampedLevel == 6 { textColor = theme.secondaryColor }
    case .bullet(_, let task), .ordered(_, _, let task):
      extraInset = CGFloat(block.depth) * 20 + 22
      if task == .done {
        textColor = theme.completedTaskTextColor ?? theme.secondaryColor
      }
      if theme.listItemSpacing > 0 {
        spacingAfter += theme.listItemSpacing
      }
    case .fence(let marker):
      if isCodeFenceHidden {
        isMono = true
        textColor = theme.secondaryColor
        fontSize = theme.bodySize * 0.85
        spacingBefore = 0
        spacingAfter = 0
        fixedHeight = Self.collapsedCodeFenceHeight
      } else if isCodeFenceLanguageLabel {
        isMono = false
        textColor = theme.secondaryColor
        fontSize = max(10, theme.bodySize * 0.80)
        extraInset = 10
        spacingBefore = 4
        spacingAfter = 2
      } else {
        isMono = true
        textColor = theme.secondaryColor
        fontSize = theme.bodySize * 0.85
        extraInset = CGFloat(marker.count) * fontSize * 0.6 + 26
      }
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
      } else if isEmptyLine, isBlankLineCompact {
        switch theme.blankLineDisplayMode {
        case .fullLine:
          break
        case .fixed(let height), .compactBetweenBlocks(let height):
          fixedHeight = height
        }
      } else if !isEmptyLine, theme.paragraphSpacing > 0 {
        spacingAfter += theme.paragraphSpacing
      }
    case .tableRow:
      break
    }

    self.fontSize = fontSize
    self.fontWeight = fontWeight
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
