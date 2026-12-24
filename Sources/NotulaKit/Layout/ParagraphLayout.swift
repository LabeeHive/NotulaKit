import CoreGraphics
import CoreText
import Foundation

private final class MathRunDelegateBox {
  let width: CGFloat
  let ascent: CGFloat
  let descent: CGFloat

  init(width: CGFloat, ascent: CGFloat, descent: CGFloat) {
    self.width = width
    self.ascent = ascent
    self.descent = descent
  }
}

public final class ParagraphLayout {
  enum DisplayMathRole: Equatable {
    case delimiter
    case body(String)
    case singleLine(String)
  }

  enum CodeFencePresentation: Equatable {
    case raw
    case languageLabel
    case hidden
  }

  package struct MarkedUnderlineSegment: Equatable, Sendable {
    package var rect: CGRect
    package var isSelected: Bool
  }

  package struct InlineMathToken {
    package var range: Range<Int>
    package var latex: String
  }

  package struct TableCellBreakTransform {
    package var displayUnits: [UInt16]
    package var offsetMap: OffsetMap
    package var breakRanges: [Range<Int>]
  }

  struct InlineMathItem {
    var range: Range<Int>
    var request: MathRenderRequest
    var metrics: MathMetrics
  }

  struct DisplayMathItem {
    var request: MathRenderRequest
    var metrics: MathMetrics
  }

  struct CodeHighlightBackground: Equatable {
    var range: Range<Int>
    var color: CGColor
  }

  struct StyledContent {
    var string: NSMutableAttributedString
    var codes: [Range<Int>]
    var strikes: [Range<Int>]
    var highlights: [Range<Int>]
    var codeHighlightBackgrounds: [CodeHighlightBackground]
  }

  struct Line {
    var line: CTLine?
    var range: Range<Int>
    var top: CGFloat
    var baseline: CGFloat
    var height: CGFloat
    var x: CGFloat = 0
    var column = 0
    var cellIndex = 0
  }

  let lines: [Line]
  public let height: CGFloat
  public let inset: CGFloat
  public let offsetMap: OffsetMap
  let spacingBefore: CGFloat
  let decoration: Decoration
  let quoteDepth: Int
  let isCode: Bool
  public let isCollapsed: Bool
  let codeRanges: [Range<Int>]
  let highlightRanges: [Range<Int>]
  let strikeRanges: [Range<Int>]
  let codeHighlightBackgrounds: [CodeHighlightBackground]
  let markedDisplayRange: Range<Int>?
  let markedSelectedDisplayRange: Range<Int>?
  let markedUnderlineOffset: CGFloat
  let markedUnderlineThickness: CGFloat
  let length: Int
  let width: CGFloat
  let theme: NoteTheme
  let table: TableGeometry?
  let tableKind: BlockKind?
  let alert: AlertKind?
  let attachmentReference: AttachmentReference?
  let attachmentDescriptor: AttachmentDescriptor?
  let attachmentProvider: (any AttachmentProviderProtocol)?
  let mathRenderer: (any MathRendererProtocol)?
  let displayMath: DisplayMathItem?
  let inlineMathItems: [InlineMathItem]
  private let wrappedTable: WrappedTableLayout?
  private let edges: BlockEdges
  private let markerBaselineOffset: CGFloat
  private let isCodeFenceHidden: Bool

  public var lineCount: Int { lines.count }
  var isStackedTable: Bool { wrappedTable?.isStacked == true }

  convenience init(
    units: [UInt16], content: LineContent, marked: MarkedText?, width: CGFloat, theme: NoteTheme,
    fonts: FontSet, table: TableGeometry? = nil, displayNumber: Int? = nil,
    listContinuationInset: CGFloat = 0,
    alert: AlertKind? = nil, offsetMap: OffsetMap = .identity,
    codeLanguage: String = "", codeHighlighter: (any CodeHighlighterProtocol)?,
    codeHighlightSpans: [CodeHighlightSpan]? = nil,
    isCollapsed: Bool = false,
    attachmentDescriptor: AttachmentDescriptor? = nil,
    attachmentProvider: (any AttachmentProviderProtocol)?
  ) {
    self.init(
      units: units, content: content, marked: marked, width: width, theme: theme, fonts: fonts,
      table: table, displayNumber: displayNumber, listContinuationInset: listContinuationInset,
      alert: alert, offsetMap: offsetMap, codeLanguage: codeLanguage,
      codeHighlighter: codeHighlighter, codeHighlightSpans: codeHighlightSpans,
      isCollapsed: isCollapsed,
      attachmentDescriptor: attachmentDescriptor, attachmentProvider: attachmentProvider,
      displayMathRole: nil, mathRenderer: nil)
  }

  init(
    units: [UInt16], content: LineContent, marked: MarkedText?, width: CGFloat, theme: NoteTheme,
    fonts: FontSet, table: TableGeometry? = nil, displayNumber: Int? = nil,
    listContinuationInset: CGFloat = 0,
    edges: BlockEdges = [],
    alert: AlertKind? = nil, offsetMap: OffsetMap = .identity,
    codeLanguage: String = "", codeHighlighter: (any CodeHighlighterProtocol)?,
    codeHighlightSpans: [CodeHighlightSpan]? = nil,
    isCollapsed: Bool = false,
    attachmentDescriptor: AttachmentDescriptor? = nil,
    attachmentProvider: (any AttachmentProviderProtocol)?,
    displayMathRole: DisplayMathRole? = nil,
    mathRenderer: (any MathRendererProtocol)?,
    isHorizontalScrollEnabled: Bool = false,
    isBlankLineCompact: Bool = false,
    codeFencePresentation: CodeFencePresentation = .raw
  ) {
    self.isCollapsed = isCollapsed
    self.edges = edges
    self.attachmentDescriptor = attachmentDescriptor
    self.attachmentProvider = attachmentProvider
    self.mathRenderer = mathRenderer
    if case .attachment(let reference) = content.block.kind {
      attachmentReference = reference
    } else {
      attachmentReference = nil
    }
    if isCollapsed {
      self.alert = nil
      self.table = nil
      wrappedTable = nil
      tableKind = nil
      self.theme = theme
      self.width = width
      self.offsetMap = offsetMap
      length = units.count
      quoteDepth = 0
      isCode = false
      inset = 0
      spacingBefore = 0
      decoration = .none
      markerBaselineOffset = 0
      isCodeFenceHidden = false
      codeRanges = []
      highlightRanges = []
      strikeRanges = []
      codeHighlightBackgrounds = []
      markedDisplayRange = nil
      markedSelectedDisplayRange = nil
      markedUnderlineOffset = 0
      markedUnderlineThickness = 0
      displayMath = nil
      inlineMathItems = []
      lines = [Line(line: nil, range: 0..<0, top: 0, baseline: 0, height: 0)]
      height = 0
      return
    }
    self.alert = alert
    tableKind = content.block.kind.isTable ? content.block.kind : nil
    self.theme = theme
    self.width = width
    let block = content.block
    let isCodeFenceHidden = block.kind.isFence && codeFencePresentation == .hidden
    let isCodeFenceLanguageLabel = block.kind.isFence && codeFencePresentation == .languageLabel
    self.isCodeFenceHidden = isCodeFenceHidden
    let tableBreakTransform =
      block.kind.isTableCells && offsetMap.isIdentity
      ? Self.transformTableCellBreaks(units: units, content: content, marked: marked)
      : nil
    let displayUnits = tableBreakTransform?.displayUnits ?? units
    let resolvedOffsetMap = tableBreakTransform?.offsetMap ?? offsetMap
    let hasCellLineBreaks = !(tableBreakTransform?.breakRanges.isEmpty ?? true)
    self.offsetMap = resolvedOffsetMap
    length = units.count
    let spec = BlockMetricsSpec(
      block: block, theme: theme, edges: edges,
      isEmptyLine: displayUnits.isEmpty && marked == nil,
      isBlankLineCompact: isBlankLineCompact,
      isCodeFenceHidden: isCodeFenceHidden,
      isCodeFenceLanguageLabel: isCodeFenceLanguageLabel)
    quoteDepth = block.quote
    let quoteInset = spec.quoteInset
    let bodySize = spec.fontSize
    let naturalTable = block.kind.isTable ? table : nil
    wrappedTable = naturalTable.flatMap {
      WrappedTableLayout(
        table: $0, availableWidth: width - quoteInset, bodySize: bodySize,
        hasHardBreaks: hasCellLineBreaks,
        isHorizontalScrollEnabled: isHorizontalScrollEnabled)
    }
    self.table = wrappedTable?.geometry ?? naturalTable
    let isBaseBold = spec.isBold
    let spacing = spec.spacingBefore
    let isMono = spec.isMono
    var decoration = Decoration.none
    var listInset: CGFloat = 0
    var markerBaselineOffset: CGFloat = 0
    isCode = spec.isCode
    switch block.kind {
    case .bullet(_, let task), .ordered(_, _, let task):
      let depthInset = CGFloat(block.depth) * 20
      listInset =
        listContinuationInset > 0
        ? listContinuationInset
        : Self.listItemInset(
          for: block, displayNumber: displayNumber, theme: theme, fonts: fonts)
      let markerSize = min(max(theme.bodySize * theme.listMarkerScale, 1), 512)
      let markerFont = Self.resolvedFont(
        size: markerSize, bold: false, italic: false, mono: false, theme: theme, fonts: fonts)
      if let task {
        let box = CGRect(x: quoteInset + listInset - 20, y: 0, width: 13, height: 13)
        decoration = .checkbox(box, checked: task == .done)
      } else {
        let markerText: String
        if case .ordered(let number, let delimiter, _) = block.kind {
          let delimiterCharacter = Unicode.Scalar(delimiter).map(Character.init) ?? "."
          markerText = "\(displayNumber ?? number)\(delimiterCharacter)"
        } else {
          markerText = ["•", "◦", "▪︎"][block.depth % 3]
        }
        let markerColor = theme.listMarkerColor ?? theme.secondaryColor
        let attributed = NSAttributedString(
          string: markerText,
          attributes: [
            kCTFontAttributeName as NSAttributedString.Key: markerFont,
            kCTForegroundColorAttributeName as NSAttributedString.Key: markerColor,
          ])
        let line = CTLineCreateWithAttributedString(attributed)
        let markerWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let markerX: CGFloat
        if case .ordered = block.kind {
          markerX = listInset - markerWidth - 6
        } else {
          let bulletSlot = listInset - depthInset
          if theme.listMarkerScale == 1.0 {
            markerX = depthInset + 8.5 - markerWidth / 2
          } else {
            markerX = depthInset + max(0, (bulletSlot - 6 - markerWidth) / 2)
            let bodyFont = Self.resolvedFont(
              size: theme.bodySize, bold: false, italic: false, mono: false, theme: theme,
              fonts: fonts)
            markerBaselineOffset =
              (CTFontGetCapHeight(markerFont) - CTFontGetCapHeight(bodyFont)) / 2
          }
        }
        decoration = .marker(line, x: quoteInset + markerX)
      }
    case .fence(let marker):
      if !isCodeFenceHidden && !isCodeFenceLanguageLabel {
        let attributed = NSAttributedString(
          string: marker,
          attributes: [
            kCTFontAttributeName as NSAttributedString.Key: Self.resolvedFont(
              size: bodySize, bold: false, italic: false, mono: true, theme: theme, fonts: fonts),
            kCTForegroundColorAttributeName as NSAttributedString.Key: theme.secondaryColor,
          ])
        let line = CTLineCreateWithAttributedString(attributed)
        decoration = .fence(line)
        listInset = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + 6
      }
    case .rule:
      decoration = .rule
    case .attachment:
      break
    case .alert(let kind):
      let icons: [AlertKind: String] = [
        .note: "ⓘ", .tip: "✦", .important: "❢", .warning: "⚠︎", .caution: "⊘",
      ]
      let icon = icons[kind] ?? ""
      let attributed = NSAttributedString(
        string: units.isEmpty ? "\(icon)  \(kind.title)" : icon,
        attributes: [
          kCTFontAttributeName as NSAttributedString.Key: Self.resolvedFont(
            size: theme.bodySize, bold: true, italic: false, mono: false, theme: theme,
            fonts: fonts),
          kCTForegroundColorAttributeName as NSAttributedString.Key: theme.alertColor(kind),
        ])
      let label = CTLineCreateWithAttributedString(attributed)
      decoration = .alertTitle(label)
      listInset = ceil(CGFloat(CTLineGetTypographicBounds(label, nil, nil, nil))) + 6
    case .paragraph:
      if block.isListContinuation {
        listInset =
          listContinuationInset > 0 ? listContinuationInset : CGFloat(block.depth) * 20 + 22
      }
    case .heading, .code, .tableHeader, .tableRow, .tableDelimiter:
      break
    }
    if case .fence = block.kind {
      listInset += 10
    } else if block.kind == .code {
      listInset = 10
    } else if block.kind.isTable {
      listInset = TableGeometry.padding
    }
    let styled = Self.styled(
      units: units, displayUnits: displayUnits, offsetMap: resolvedOffsetMap, content: content,
      marked: marked, theme: theme, fonts: fonts, codeLanguage: codeLanguage,
      codeHighlighter: codeHighlighter, codeHighlightSpans: codeHighlightSpans,
      isCodeFenceHidden: isCodeFenceHidden,
      isCodeFenceLanguageLabel: isCodeFenceLanguageLabel)
    let attributed = styled.string
    var shift: CGFloat = 0
    if let table = self.table, wrappedTable == nil, block.kind.isTableCells {
      let first = TableCellLayout.cellRanges(units)[0]
      let cellWidth =
        first.isEmpty
        ? 0
        : CGFloat(
          CTLineGetTypographicBounds(
            CTLineCreateWithAttributedString(
              attributed.attributedSubstring(
                from: NSRange(location: first.lowerBound, length: first.count))
                as CFAttributedString), nil, nil, nil))
      shift = table.firstColumnShift(cellWidth: cellWidth)
    }
    inset = quoteInset + listInset + shift
    spacingBefore = spacing
    self.decoration = decoration
    self.markerBaselineOffset = markerBaselineOffset

    let baseFont = Self.resolvedFont(
      size: bodySize, bold: isBaseBold, italic: false, mono: isMono, weight: spec.fontWeight,
      theme: theme, fonts: fonts)
    if let marked {
      let mappedRange = resolvedOffsetMap.modelToDisplay(
        marked.offset..<(marked.offset + marked.units.count))
      let lower = max(0, min(mappedRange.lowerBound, displayUnits.count))
      let upper = max(lower, min(mappedRange.upperBound, displayUnits.count))
      markedDisplayRange = lower < upper ? lower..<upper : nil
      if !marked.selected.isEmpty {
        let mappedSelected = resolvedOffsetMap.modelToDisplay(
          (marked.offset + marked.selected.lowerBound)..<(marked.offset
            + marked.selected.upperBound))
        let selectedLower = max(0, min(mappedSelected.lowerBound, displayUnits.count))
        let selectedUpper = max(selectedLower, min(mappedSelected.upperBound, displayUnits.count))
        markedSelectedDisplayRange =
          selectedLower < selectedUpper ? selectedLower..<selectedUpper : nil
      } else {
        markedSelectedDisplayRange = nil
      }
      let rawUnderlinePosition = CTFontGetUnderlinePosition(baseFont)
      let rawUnderlineThickness = CTFontGetUnderlineThickness(baseFont)
      markedUnderlineOffset =
        rawUnderlinePosition.isFinite ? max(1, -rawUnderlinePosition) : 2
      markedUnderlineThickness =
        rawUnderlineThickness.isFinite ? max(0.75, rawUnderlineThickness) : 1
    } else {
      markedDisplayRange = nil
      markedSelectedDisplayRange = nil
      markedUnderlineOffset = 0
      markedUnderlineThickness = 0
    }
    if let table = self.table, wrappedTable == nil {
      var tabs = table.tabStops(shift: shift) as CFArray
      let interval: CGFloat = 10_000
      let style: CTParagraphStyle? = withUnsafeBytes(of: &tabs) { tabsPointer in
        withUnsafeBytes(of: interval) { intervalPointer in
          guard let tabsBase = tabsPointer.baseAddress,
            let intervalBase = intervalPointer.baseAddress
          else { return nil }
          let settings = [
            CTParagraphStyleSetting(
              spec: .tabStops, valueSize: MemoryLayout<CFArray>.size,
              value: tabsBase),
            CTParagraphStyleSetting(
              spec: .defaultTabInterval, valueSize: MemoryLayout<CGFloat>.size,
              value: intervalBase),
          ]
          return CTParagraphStyleCreate(settings, settings.count)
        }
      }
      if let style {
        attributed.addAttribute(
          kCTParagraphStyleAttributeName as NSAttributedString.Key, value: style,
          range: NSRange(location: 0, length: attributed.length))
      }
    }
    codeRanges = styled.codes
    highlightRanges = styled.highlights
    strikeRanges = styled.strikes
    codeHighlightBackgrounds = styled.codeHighlightBackgrounds

    let trailing: CGFloat = isCode || alert != nil ? 10 : 0
    let available = max(1, width - inset - trailing)
    var resolvedDisplayMath: DisplayMathItem?
    var resolvedInlineMath: [InlineMathItem] = []
    if let mathRenderer {
      switch displayMathRole {
      case .delimiter:
        let full = NSRange(location: 0, length: attributed.length)
        let delimiterFont = Self.resolvedFont(
          size: theme.bodySize * 0.85, bold: false, italic: false, mono: true, theme: theme,
          fonts: fonts)
        attributed.addAttribute(
          kCTFontAttributeName as NSAttributedString.Key, value: delimiterFont, range: full)
        attributed.addAttribute(
          kCTForegroundColorAttributeName as NSAttributedString.Key, value: theme.secondaryColor,
          range: full)
      case .body(let latex), .singleLine(let latex):
        if marked == nil {
          let request = MathRenderRequest(
            latex: latex, isDisplay: true, fontSize: bodySize, themeIdentifier: theme.identifier,
            maxWidth: max(40, available - 16))
          if let metrics = mathRenderer.measure(request) {
            resolvedDisplayMath = DisplayMathItem(request: request, metrics: metrics)
          }
        }
      case nil:
        let supportsInlineMath =
          !spec.isCode && !block.kind.isTable && block.kind != .rule
          && attachmentReference == nil && marked == nil && !units.isEmpty
        if supportsInlineMath {
          let tokens = Self.scanInlineMathTokens(in: units, excluding: styled.codes)
          let clearColor = CGColor(gray: 0, alpha: 0)
          for token in tokens {
            let request = MathRenderRequest(
              latex: token.latex, isDisplay: false, fontSize: bodySize,
              themeIdentifier: theme.identifier, maxWidth: available)
            guard let metrics = mathRenderer.measure(request) else { continue }
            resolvedInlineMath.append(
              InlineMathItem(range: token.range, request: request, metrics: metrics))
            let fullRange = NSRange(location: token.range.lowerBound, length: token.range.count)
            attributed.addAttribute(
              kCTForegroundColorAttributeName as NSAttributedString.Key, value: clearColor,
              range: fullRange)
            if let leadDelegate = Self.makeMathRunDelegate(
              width: metrics.width, ascent: metrics.ascent, descent: metrics.descent)
            {
              attributed.addAttribute(
                kCTRunDelegateAttributeName as NSAttributedString.Key, value: leadDelegate,
                range: NSRange(location: token.range.lowerBound, length: 1))
            }
            if token.range.count > 1,
              let zeroDelegate = Self.makeMathRunDelegate(width: 0, ascent: 0, descent: 0)
            {
              attributed.addAttribute(
                kCTRunDelegateAttributeName as NSAttributedString.Key, value: zeroDelegate,
                range: NSRange(
                  location: token.range.lowerBound + 1, length: token.range.count - 1))
            }
          }
        }
      }
    }
    displayMath = resolvedDisplayMath
    inlineMathItems = resolvedInlineMath

    let ascent = CTFontGetAscent(baseFont)
    let descent = CTFontGetDescent(baseFont)
    let lineGap = round(bodySize * spec.lineGapFactor)
    var built: [Line] = []
    var y = spacing
    if case .tableDelimiter = block.kind {
      built.append(Line(line: nil, range: 0..<0, top: 0, baseline: 2, height: 2))
      y = 2
    } else if let wrappedTable {
      built = wrappedTable.lines(
        for: attributed, units: displayUnits, ascent: ascent, descent: descent, gap: lineGap,
        top: spacing)
      y = built.reduce(spacing) { max($0, $1.top + $1.height) }
    } else if case .attachment(let reference) = block.kind {
      let boxHeight = Self.attachmentHeight(
        reference: reference, descriptor: attachmentDescriptor, availableWidth: available)
      built.append(
        Line(line: nil, range: 0..<0, top: y, baseline: y + boxHeight / 2, height: boxHeight))
      y += boxHeight
    } else if isCodeFenceHidden {
      let height = spec.fixedHeight ?? BlockMetricsSpec.collapsedCodeFenceHeight
      built.append(Line(line: nil, range: 0..<0, top: y, baseline: y + height, height: height))
      y += height
    } else if displayUnits.isEmpty || block.kind == .rule {
      let height = spec.fixedHeight ?? ceil(ascent + descent + lineGap)
      let baseline =
        spec.fixedHeight != nil
        ? y + max(0, (height + ascent - descent) / 2)
        : y + lineGap / 2 + ascent
      built.append(
        Line(line: nil, range: 0..<0, top: y, baseline: baseline, height: height))
      y += height
    } else {
      let typesetter = CTTypesetterCreateWithAttributedString(attributed)
      var start = 0
      while start < displayUnits.count {
        let count =
          self.table == nil
          ? CTTypesetterSuggestLineBreak(typesetter, start, Double(available))
          : displayUnits.count - start
        let length =
          count > 0
          ? count
          : (attributed.string as NSString).rangeOfComposedCharacterSequence(at: start).length
        let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: length))
        var lineAscent: CGFloat = 0
        var lineDescent: CGFloat = 0
        var leading: CGFloat = 0
        CTLineGetTypographicBounds(line, &lineAscent, &lineDescent, &leading)
        let a = max(lineAscent, ascent)
        let d = max(lineDescent, descent)
        let height = ceil(a + d + lineGap)
        built.append(
          Line(
            line: line, range: start..<(start + length), top: y, baseline: y + lineGap / 2 + a,
            height: height))
        y += height
        start += length
      }
    }
    if let resolvedDisplayMath {
      let verticalPadding: CGFloat = 10
      let mathHeight = ceil(
        resolvedDisplayMath.metrics.ascent + resolvedDisplayMath.metrics.descent)
      let cardHeight = max(ceil(ascent + descent + lineGap), mathHeight + verticalPadding * 2)
      let currentContentHeight = y - spacing
      if cardHeight > currentContentHeight {
        if built.count == 1 {
          built[0].height = cardHeight
          built[0].baseline =
            spacing + (cardHeight - mathHeight) / 2 + resolvedDisplayMath.metrics.ascent
        } else if !built.isEmpty {
          let extra = cardHeight - currentContentHeight
          built[built.count - 1].height += extra
        }
        y = spacing + cardHeight
      }
    }
    lines = built
    height = y + spec.spacingAfter
  }

  static func listItemInset(
    for block: BlockStyle, displayNumber: Int?, theme: NoteTheme, fonts: FontSet
  ) -> CGFloat {
    let depth = CGFloat(block.depth) * 20
    let markerSize = min(max(theme.bodySize * theme.listMarkerScale, 1), 512)
    let markerFont = resolvedFont(
      size: markerSize, bold: false, italic: false, mono: false, theme: theme, fonts: fonts)
    if case .ordered(let number, let delimiter, _) = block.kind {
      let digits = String(displayNumber ?? number).utf8.count
      return depth
        + max(22, fonts.numberWidth(digits: digits, delimiter: delimiter, font: markerFont) + 8)
    }
    if case .bullet(_, let task) = block.kind, task == nil, theme.listMarkerScale != 1.0 {
      let markerText = ["•", "◦", "▪︎"][block.depth % 3]
      let line = CTLineCreateWithAttributedString(
        NSAttributedString(
          string: markerText,
          attributes: [kCTFontAttributeName as NSAttributedString.Key: markerFont]))
      let markerWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
      return depth + max(22, ceil(markerWidth) + 10)
    }
    return depth + 22
  }

  static func styled(
    units: [UInt16], content: LineContent, marked: MarkedText?, theme: NoteTheme, fonts: FontSet,
    codeLanguage: String = "", codeHighlighter: (any CodeHighlighterProtocol)?,
    codeHighlightSpans: [CodeHighlightSpan]? = nil
  ) -> StyledContent {
    styled(
      units: units, displayUnits: units, offsetMap: .identity, content: content, marked: marked,
      theme: theme, fonts: fonts, codeLanguage: codeLanguage, codeHighlighter: codeHighlighter,
      codeHighlightSpans: codeHighlightSpans)
  }

  static func cellWidths(
    units: [UInt16], content: LineContent, marked: MarkedText?, theme: NoteTheme, fonts: FontSet
  ) -> [CGFloat] {
    let transformed = transformTableCellBreaks(units: units, content: content, marked: marked)
    let attributed = styled(
      units: units, displayUnits: transformed.displayUnits, offsetMap: transformed.offsetMap,
      content: content, marked: marked, theme: theme, fonts: fonts, codeHighlighter: nil
    ).string
    return TableCellLayout.cellRanges(transformed.displayUnits).map { range in
      if range.isEmpty { return 0 }
      var maxWidth: CGFloat = 0
      var subStart = range.lowerBound
      while subStart <= range.upperBound {
        var subEnd = subStart
        while subEnd < range.upperBound, transformed.displayUnits[subEnd] != 0x0A {
          subEnd += 1
        }
        if subStart < subEnd {
          let line = CTLineCreateWithAttributedString(
            attributed.attributedSubstring(
              from: NSRange(location: subStart, length: subEnd - subStart))
              as CFAttributedString)
          maxWidth = max(maxWidth, ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))))
        }
        if subEnd == range.upperBound { break }
        subStart = subEnd + 1
      }
      return maxWidth
    }
  }

  // MARK: Geometry

  func lineIndex(containing offset: Int, preferEnd: Bool = false) -> Int {
    let displayOffset = offsetMap.modelToDisplay(offset)
    for (index, line) in lines.enumerated() {
      if displayOffset < line.range.upperBound { return index }
      if displayOffset == line.range.upperBound && (preferEnd || !continuesLine(after: index)) {
        return index
      }
    }
    return max(0, lines.count - 1)
  }

  func xOffset(_ offset: Int, in line: Line) -> CGFloat {
    displayXOffset(offsetMap.modelToDisplay(offset), in: line)
  }

  public func caretRect(at offset: Int, upstream: Bool = false) -> CGRect {
    let line = lines[lineIndex(containing: offset, preferEnd: upstream)]
    let x = inset + xOffset(offset, in: line)
    return CGRect(x: x, y: line.top + 1, width: 2, height: max(0, line.height - 2))
  }

  public func index(at point: CGPoint) -> Int { hit(at: point).offset }

  public func hit(at point: CGPoint) -> (offset: Int, upstream: Bool) {
    let column = wrappedTable?.column(at: point.x - inset + TableGeometry.padding) ?? 0
    let index =
      lines.firstIndex { $0.column == column && point.y < $0.top + $0.height }
      ?? lines.lastIndex { $0.column == column } ?? lines.count - 1
    let target = lines[index]
    guard let ctLine = target.line else {
      return (offsetMap.displayToModel(target.range.lowerBound), false)
    }
    let x = point.x - inset - target.x
    if x <= 0 { return (offsetMap.displayToModel(target.range.lowerBound), false) }
    var offset = CTLineGetStringIndexForPosition(ctLine, CGPoint(x: x, y: 0))
    if offset == kCFNotFound { offset = target.range.lowerBound }
    if offset >= target.range.upperBound {
      return (offsetMap.displayToModel(target.range.upperBound), continuesLine(after: index))
    }
    return (offsetMap.displayToModel(max(offset, target.range.lowerBound)), false)
  }

  public func lineBounds(at offset: Int, upstream: Bool = false) -> Range<Int> {
    offsetMap.displayToModel(lines[lineIndex(containing: offset, preferEnd: upstream)].range)
  }

  package func appendLineStarts(to starts: inout [Int], base: Int) {
    for line in lines {
      let start = base + offsetMap.displayToModel(line.range.lowerBound)
      if starts.last != start { starts.append(start) }
    }
  }

  func isWrappedLineEnd(_ offset: Int) -> Bool {
    let displayOffset = offsetMap.modelToDisplay(offset)
    return lines.indices.contains {
      lines[$0].range.upperBound == displayOffset && continuesLine(after: $0)
    }
  }

  public func rects(for range: Range<Int>) -> [CGRect] {
    let displayRange = offsetMap.modelToDisplay(range)
    var result: [CGRect] = []
    for (index, line) in lines.enumerated() {
      let lower = max(displayRange.lowerBound, line.range.lowerBound)
      let upper = min(displayRange.upperBound, line.range.upperBound)
      let hasFollowingLine = index < lines.count - 1
      let isCellSeparator =
        wrappedTable != nil && hasFollowingLine
        && lines[index].cellIndex != lines[index + 1].cellIndex
        && displayRange.contains(line.range.upperBound)
      let isBreakOnlySelection =
        wrappedTable != nil && hasFollowingLine
        && lines[index].cellIndex == lines[index + 1].cellIndex
        && !continuesLine(after: index)
        && lower == upper
        && displayRange.contains(line.range.upperBound)
      let includesSeparator = isCellSeparator || isBreakOnlySelection
      if lower >= upper && !includesSeparator { continue }
      let x0 = inset + displayXOffset(lower, in: line)
      let x1 =
        inset + displayXOffset(upper, in: line)
        + (includesSeparator ? TableGeometry.padding / 2 : 0)
      result.append(CGRect(x: x0, y: line.top, width: max(1, x1 - x0), height: line.height))
    }
    return result
  }

  func verticalNeighbor(of offset: Int, upstream: Bool, up: Bool, goalX: CGFloat) -> (
    offset: Int, upstream: Bool
  )? {
    let index = lineIndex(containing: offset, preferEnd: upstream)
    let target = up ? index - 1 : index + 1
    guard target >= 0, target < lines.count, lines[index].column == lines[target].column else {
      return nil
    }
    return hit(at: CGPoint(x: goalX, y: lines[target].top + 1))
  }

  func edgeLine(top: Bool, goalX: CGFloat) -> (offset: Int, upstream: Bool) {
    hit(at: CGPoint(x: goalX, y: top ? 0 : height))
  }

  // MARK: Drawing

  func draw(in context: CGContext, origin: CGPoint, fullWidth: CGFloat) {
    draw(in: context, origin: origin, fullWidth: fullWidth, horizontalScrollOffset: 0)
  }

  func draw(
    in context: CGContext, origin: CGPoint, fullWidth: CGFloat, horizontalScrollOffset: CGFloat
  ) {
    guard !isCollapsed else { return }
    if let alert, quoteDepth > 0 {
      context.setFillColor(theme.alertColor(alert).copy(alpha: 0.07) ?? theme.codeBackground)
      context.fill(CGRect(x: origin.x, y: origin.y, width: fullWidth, height: height))
    }
    for level in 0..<quoteDepth {
      let barColor =
        if level == 0, let alert {
          theme.alertColor(alert)
        } else {
          theme.quoteBar
        }
      context.setFillColor(barColor)
      context.fill(
        CGRect(x: origin.x + CGFloat(level) * 14, y: origin.y, width: 3, height: height))
    }
    var isTableClipped = false
    if let table, tableKind != nil {
      let quoteInset = CGFloat(quoteDepth) * 14
      let availableTableWidth = max(0, fullWidth - quoteInset)
      if table.totalWidth > availableTableWidth {
        let clampedScroll = max(
          0, min(horizontalScrollOffset, table.totalWidth - availableTableWidth))
        context.saveGState()
        context.clip(
          to: CGRect(
            x: origin.x + quoteInset, y: origin.y, width: availableTableWidth, height: height))
        context.translateBy(x: -clampedScroll, y: 0)
        isTableClipped = true
      }
    }
    defer {
      if isTableClipped {
        context.restoreGState()
      }
    }
    if let table, let tableKind {
      let left = origin.x + CGFloat(quoteDepth) * 14
      let frame = CGRect(x: left, y: origin.y, width: table.totalWidth, height: height)
      if tableKind == .tableHeader {
        context.setFillColor(theme.codeBackground)
        context.fill(frame)
      }
      context.setFillColor(theme.quoteBar)
      for start in table.columnStarts + [table.totalWidth] {
        context.fill(CGRect(x: left + start, y: frame.minY, width: 1, height: frame.height))
      }
      if tableKind.isTableCells {
        if wrappedTable?.isStacked == true {
          for index in lines.indices.dropFirst()
          where lines[index].cellIndex != lines[index - 1].cellIndex {
            context.fill(
              CGRect(x: left, y: frame.minY + lines[index].top, width: frame.width, height: 1))
          }
        }
        context.fill(CGRect(x: left, y: frame.maxY - 1, width: frame.width + 1, height: 1))
      }
      if tableKind == .tableHeader {
        context.fill(CGRect(x: left, y: frame.minY, width: frame.width + 1, height: 1))
      }
    }
    if isCode {
      context.setFillColor(theme.codeBackground)
      let x = origin.x + CGFloat(quoteDepth) * 14
      let rect = CGRect(x: x, y: origin.y, width: fullWidth - x + origin.x, height: height)
      if rect.width > 0, rect.height > 0 {
        if edges.contains(.startsCode) || edges.contains(.endsCode) {
          let baseRadius: CGFloat = 6
          var rounded = rect
          if !edges.contains(.startsCode) {
            rounded.origin.y -= baseRadius
            rounded.size.height += baseRadius
          }
          if !edges.contains(.endsCode) { rounded.size.height += baseRadius }
          let radius = min(baseRadius, rounded.width / 2, rounded.height / 2)
          if radius > 0 {
            context.saveGState()
            context.clip(to: rect)
            context.addPath(
              CGPath(
                roundedRect: rounded, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
            context.restoreGState()
          } else {
            context.fill(rect)
          }
        } else {
          context.fill(rect)
        }
      }
    }
    for background in codeHighlightBackgrounds where background.color.alpha > 0 {
      context.setFillColor(background.color)
      for rect in rects(for: background.range) {
        let verticalInset = min(1.5, rect.height / 4)
        let backgroundRect = rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(
          dx: 0, dy: verticalInset)
        guard backgroundRect.width > 0, backgroundRect.height > 0 else { continue }
        let radius = min(2, backgroundRect.width / 2, backgroundRect.height / 2)
        let path = CGPath(
          roundedRect: backgroundRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.addPath(path)
        context.fillPath()
      }
    }
    for range in highlightRanges {
      context.setFillColor(theme.highlightBackground)
      for rect in rects(for: range) {
        let path = CGPath(
          roundedRect: rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -1, dy: 2),
          cornerWidth: 2, cornerHeight: 2, transform: nil)
        context.addPath(path)
        context.fillPath()
      }
    }
    for range in codeRanges {
      context.setFillColor(theme.codeBackground)
      for rect in rects(for: range) {
        let path = CGPath(
          roundedRect: rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -2, dy: 2),
          cornerWidth: 3, cornerHeight: 3, transform: nil)
        context.addPath(path)
        context.fillPath()
      }
    }
    let first = lines[0]
    switch decoration {
    case .none:
      break
    case .marker(let line, let x):
      context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      context.textPosition = CGPoint(
        x: origin.x + x, y: origin.y + first.baseline + markerBaselineOffset)
      CTLineDraw(line, context)
    case .checkbox(let box, let checked):
      let rect = checkboxFrame(box).offsetBy(dx: origin.x, dy: origin.y)
      let path = CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil)
      if checked {
        context.setFillColor(theme.accentColor)
        context.addPath(path)
        context.fillPath()
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(1.8)
        context.move(to: CGPoint(x: rect.minX + 3, y: rect.midY))
        context.addLine(to: CGPoint(x: rect.minX + 5.5, y: rect.maxY - 3))
        context.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.minY + 3))
        context.strokePath()
      } else {
        context.setStrokeColor(theme.secondaryColor)
        context.setLineWidth(1.2)
        context.addPath(path)
        context.strokePath()
      }
    case .fence(let line):
      context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      context.textPosition = CGPoint(
        x: origin.x + CGFloat(quoteDepth) * 14 + 10, y: origin.y + first.baseline)
      CTLineDraw(line, context)
    case .rule:
      context.setFillColor(theme.quoteBar)
      context.fill(
        CGRect(x: origin.x + inset, y: origin.y + height / 2, width: fullWidth - inset, height: 1))
    case .alertTitle(let line):
      context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      context.textPosition = CGPoint(
        x: origin.x + CGFloat(quoteDepth) * 14, y: origin.y + first.baseline)
      CTLineDraw(line, context)
    }
    if let reference = attachmentReference, let rect = attachmentRect() {
      let drawRect = rect.offsetBy(dx: origin.x, dy: origin.y)
      let descriptor = attachmentDescriptor ?? AttachmentDescriptor()
      let handled =
        attachmentProvider?.drawAttachment(
          reference, descriptor: descriptor, in: context, rect: drawRect, theme: theme) ?? false
      if !handled {
        let path = CGPath(roundedRect: drawRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
        context.setFillColor(theme.codeBackground)
        context.addPath(path)
        context.fillPath()
        context.setStrokeColor(theme.quoteBar)
        context.setLineWidth(1)
        context.addPath(path)
        context.strokePath()
      }
      return
    }
    if let displayMath, let mathRenderer {
      drawDisplayMath(
        displayMath, in: context, origin: origin, fullWidth: fullWidth, renderer: mathRenderer)
      return
    }
    if !isCodeFenceHidden {
      context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
      for line in lines {
        guard let ctLine = line.line else { continue }
        context.textPosition = CGPoint(x: origin.x + inset + line.x, y: origin.y + line.baseline)
        CTLineDraw(ctLine, context)
      }
    }
    drawMarkedUnderlines(in: context, origin: origin)
    if !inlineMathItems.isEmpty, let mathRenderer {
      for item in inlineMathItems {
        guard let line = lines.first(where: { $0.range.contains(item.range.lowerBound) }) else {
          continue
        }
        let x = origin.x + inset + displayXOffset(item.range.lowerBound, in: line)
        let baseline = origin.y + line.baseline
        let rect = CGRect(
          x: x, y: baseline - item.metrics.ascent,
          width: item.metrics.width, height: item.metrics.ascent + item.metrics.descent)
        drawInlineMath(
          item.request, in: context, rect: rect, baseline: baseline, renderer: mathRenderer)
      }
    }
    for range in strikeRanges {
      context.setFillColor(theme.textColor)
      for rect in rects(for: range) {
        context.fill(
          CGRect(x: origin.x + rect.minX, y: origin.y + rect.midY, width: rect.width, height: 1))
      }
    }
  }

  public func attachmentRect() -> CGRect? {
    guard attachmentReference != nil, !isCollapsed, let line = lines.first else { return nil }
    return CGRect(
      x: inset, y: line.top, width: max(40, width - inset), height: max(24, line.height))
  }

  static func attachmentHeight(
    reference: AttachmentReference, descriptor: AttachmentDescriptor?, availableWidth: CGFloat
  ) -> CGFloat {
    let clampedWidth = availableWidth.isFinite ? max(40, availableWidth) : 40
    let maxHeight = CGFloat(AttachmentSizeHint.maximumDimension)
    if let size = descriptor?.intrinsicSize, size.width.isFinite, size.height.isFinite,
      size.width > 0, size.height > 0
    {
      let scale = min(1, clampedWidth / size.width)
      let computed = ceil(size.height * scale)
      if computed.isFinite {
        return min(max(32, computed), maxHeight)
      }
    }
    if let ratio = descriptor?.aspectRatio, ratio.isFinite, ratio > 0 {
      let computed = ceil(clampedWidth / ratio)
      if computed.isFinite {
        return min(max(32, computed), maxHeight)
      }
    }
    if let hint = reference.sizeHint {
      if let height = hint.height.flatMap(AttachmentSizeHint.dimension) {
        return max(32, CGFloat(height))
      }
      if let width = hint.width.flatMap(AttachmentSizeHint.dimension) {
        return max(32, ceil(min(CGFloat(width), clampedWidth) * 0.6))
      }
    }
    return 140
  }

  public func checkboxRect() -> CGRect? {
    if case .checkbox(let box, _) = decoration {
      return checkboxFrame(box).insetBy(dx: -4, dy: -4)
    }
    return nil
  }

  package func markedUnderlineSegments(origin: CGPoint = .zero) -> [MarkedUnderlineSegment] {
    guard let markedDisplayRange, !markedDisplayRange.isEmpty, markedUnderlineThickness > 0 else {
      return []
    }
    var segments: [MarkedUnderlineSegment] = []
    let regularThickness = markedUnderlineThickness
    let selectedThickness = max(markedUnderlineThickness * 2, 1.8)
    let selectedRange = markedSelectedDisplayRange

    func appendSegments(for displayRange: Range<Int>, isSelected: Bool) {
      guard displayRange.lowerBound < displayRange.upperBound else { return }
      let thickness = isSelected ? selectedThickness : regularThickness
      for line in lines {
        let lower = max(displayRange.lowerBound, line.range.lowerBound)
        let upper = min(displayRange.upperBound, line.range.upperBound)
        guard lower < upper else { continue }
        let x0 = origin.x + inset + displayXOffset(lower, in: line)
        let x1 = origin.x + inset + displayXOffset(upper, in: line)
        let minX = min(x0, x1)
        let maxX = max(x0, x1)
        guard maxX > minX else { continue }
        let y = origin.y + line.baseline + markedUnderlineOffset - thickness / 2
        segments.append(
          MarkedUnderlineSegment(
            rect: CGRect(x: minX, y: y, width: maxX - minX, height: thickness),
            isSelected: isSelected))
      }
    }

    if let selectedRange,
      let clampedLower = Optional(max(markedDisplayRange.lowerBound, selectedRange.lowerBound)),
      let clampedUpper = Optional(min(markedDisplayRange.upperBound, selectedRange.upperBound)),
      clampedLower < clampedUpper
    {
      appendSegments(for: markedDisplayRange.lowerBound..<clampedLower, isSelected: false)
      appendSegments(for: clampedLower..<clampedUpper, isSelected: true)
      appendSegments(for: clampedUpper..<markedDisplayRange.upperBound, isSelected: false)
    } else {
      appendSegments(for: markedDisplayRange, isSelected: false)
    }
    return segments
  }

  public func link(at offset: Int, spans: [InlineSpan]) -> String? {
    for span in spans where span.range.contains(offset) {
      if case .link(let url, _) = span.style { return url }
    }
    return nil
  }

  package static func scanInlineMathTokens(
    in units: [UInt16], excluding codeRanges: [Range<Int>]
  ) -> [InlineMathToken] {
    let count = units.count
    var tokens: [InlineMathToken] = []
    var index = 0
    while index < count {
      if codeRanges.contains(where: { $0.contains(index) }) {
        index += 1
        continue
      }
      guard units[index] == 0x24, !isEscaped(units, at: index) else {
        index += 1
        continue
      }
      if index + 1 < count, units[index + 1] == 0x24 {
        var run = 0
        while index + run < count, units[index + run] == 0x24 { run += 1 }
        if run == 2, let end = scanDoubleMathEnd(units, from: index) {
          let tokenRange = index..<end
          let overlapsCode = codeRanges.contains { $0.overlaps(tokenRange) }
          if !overlapsCode {
            let latex = String(decoding: units[(index + 2)..<(end - 2)], as: UTF16.self)
              .trimmingCharacters(in: .whitespacesAndNewlines)
            if !latex.isEmpty {
              tokens.append(InlineMathToken(range: tokenRange, latex: latex))
            }
          }
          index = end
          continue
        }
        index += run
        continue
      }
      if let end = scanSingleMathEnd(units, from: index) {
        let tokenRange = index..<end
        let overlapsCode = codeRanges.contains { $0.overlaps(tokenRange) }
        if !overlapsCode {
          let latex = String(decoding: units[(index + 1)..<(end - 1)], as: UTF16.self)
          if !latex.isEmpty {
            tokens.append(InlineMathToken(range: tokenRange, latex: latex))
          }
        }
        index = end
        continue
      }
      index += 1
    }
    return tokens
  }

  package static func scanTableCellBreakRanges(
    in units: [UInt16],
    excluding codeRanges: [Range<Int>],
    inlineSources: [InlineSourceAnnotation] = [],
    excludingRange: Range<Int>? = nil
  ) -> [Range<Int>] {
    let count = units.count
    var result: [Range<Int>] = []
    var index = 0
    while index < count {
      guard units[index] == 0x3C, let end = matchTableCellBreakTagEnd(in: units, from: index) else {
        index += 1
        continue
      }
      let candidate = index..<end
      if let excludingRange, excludingRange.overlaps(candidate) {
        index += 1
        continue
      }
      if codeRanges.contains(where: { $0.overlaps(candidate) }) {
        index += 1
        continue
      }
      let overlappingSources = inlineSources.filter { $0.range.overlaps(candidate) }
      if !overlappingSources.isEmpty {
        let isExplicitBreakSource =
          overlappingSources.count == 1 && overlappingSources[0].range == candidate
          && isTableCellBreakTag(Array(overlappingSources[0].source.utf16))
        guard isExplicitBreakSource else {
          index += 1
          continue
        }
      }
      result.append(candidate)
      index = end
    }
    return result
  }

  package static func transformTableCellBreaks(
    units: [UInt16], content: LineContent, marked: MarkedText?
  ) -> TableCellBreakTransform {
    let spans = adjustedSpans(
      content.spans, contentLength: content.length, marked: marked, unitsCount: units.count)
    let codeRanges = spans.compactMap { $0.style == .code ? $0.range : nil }
    let inlineSources = adjustedInlineSources(
      content.inlineSources, contentLength: content.length, marked: marked, unitsCount: units.count)
    let markedRange = marked.map { $0.offset..<($0.offset + $0.units.count) }
    let breakRanges = scanTableCellBreakRanges(
      in: units, excluding: codeRanges, inlineSources: inlineSources, excludingRange: markedRange)
    guard !breakRanges.isEmpty else {
      return TableCellBreakTransform(displayUnits: units, offsetMap: .identity, breakRanges: [])
    }
    var displayUnits: [UInt16] = []
    displayUnits.reserveCapacity(units.count)
    var entries: [OffsetMap.Entry] = []
    entries.reserveCapacity(breakRanges.count)
    var cursor = 0
    for range in breakRanges {
      if cursor < range.lowerBound {
        displayUnits.append(contentsOf: units[cursor..<range.lowerBound])
      }
      displayUnits.append(0x0A)
      entries.append(OffsetMap.Entry(modelRange: range, displayLength: 1))
      cursor = range.upperBound
    }
    if cursor < units.count {
      displayUnits.append(contentsOf: units[cursor..<units.count])
    }
    return TableCellBreakTransform(
      displayUnits: displayUnits, offsetMap: OffsetMap(entries: entries), breakRanges: breakRanges)
  }

  private func checkboxFrame(_ box: CGRect) -> CGRect {
    let first = lines[0]
    return box.offsetBy(dx: 0, dy: first.top + round((first.height - box.height) / 2))
  }

  private func continuesLine(after index: Int) -> Bool {
    index + 1 < lines.count && lines[index].range.upperBound == lines[index + 1].range.lowerBound
  }

  private func displayXOffset(_ displayOffset: Int, in line: Line) -> CGFloat {
    guard let ctLine = line.line else { return line.x }
    return line.x + CTLineGetOffsetForStringIndex(ctLine, displayOffset, nil)
  }

  private func drawDisplayMath(
    _ item: DisplayMathItem, in context: CGContext, origin: CGPoint, fullWidth: CGFloat,
    renderer: any MathRendererProtocol
  ) {
    context.saveGState()
    defer { context.restoreGState() }
    let cardX = origin.x + inset
    let cardWidth = max(40, fullWidth - inset)
    let cardRect = CGRect(
      x: cardX, y: origin.y + spacingBefore + 2,
      width: cardWidth, height: max(20, height - spacingBefore - 4))
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
    context.setFillColor(theme.codeBackground)
    context.addPath(cardPath)
    context.fillPath()
    let mathHeight = item.metrics.ascent + item.metrics.descent
    let baseline = cardRect.minY + (cardRect.height - mathHeight) / 2 + item.metrics.ascent
    let drawRect = cardRect.insetBy(dx: 8, dy: 0)
    renderer.draw(item.request, in: context, rect: drawRect, baseline: baseline, theme: theme)
  }

  private func drawInlineMath(
    _ request: MathRenderRequest, in context: CGContext, rect: CGRect, baseline: CGFloat,
    renderer: any MathRendererProtocol
  ) {
    context.saveGState()
    defer { context.restoreGState() }
    renderer.draw(request, in: context, rect: rect, baseline: baseline, theme: theme)
  }

  private static func makeMathRunDelegate(
    width: CGFloat, ascent: CGFloat, descent: CGFloat
  ) -> CTRunDelegate? {
    let box = MathRunDelegateBox(width: width, ascent: ascent, descent: descent)
    var callbacks = CTRunDelegateCallbacks(
      version: kCTRunDelegateCurrentVersion,
      dealloc: { refCon in
        Unmanaged<MathRunDelegateBox>.fromOpaque(refCon).release()
      },
      getAscent: { refCon in
        Unmanaged<MathRunDelegateBox>.fromOpaque(refCon).takeUnretainedValue().ascent
      },
      getDescent: { refCon in
        Unmanaged<MathRunDelegateBox>.fromOpaque(refCon).takeUnretainedValue().descent
      },
      getWidth: { refCon in
        Unmanaged<MathRunDelegateBox>.fromOpaque(refCon).takeUnretainedValue().width
      }
    )
    return CTRunDelegateCreate(&callbacks, Unmanaged.passRetained(box).toOpaque())
  }

  private static func scanDoubleMathEnd(_ units: [UInt16], from start: Int) -> Int? {
    let count = units.count
    var cursor = start + 2
    while cursor + 1 < count {
      if units[cursor] == 0x24, units[cursor + 1] == 0x24, cursor > start + 2,
        !isEscaped(units, at: cursor)
      {
        return cursor + 2
      }
      cursor += 1
    }
    return nil
  }

  private static func scanSingleMathEnd(_ units: [UInt16], from start: Int) -> Int? {
    let count = units.count
    guard start + 2 < count, !UTF16Class.isWhitespace(units[start + 1]) else { return nil }
    var cursor = start + 2
    while cursor < count {
      if units[cursor] == 0x24, !isEscaped(units, at: cursor) {
        let validClose =
          !UTF16Class.isWhitespace(units[cursor - 1])
          && !(cursor + 1 < count && UTF16Class.isDigit(units[cursor + 1]))
        return validClose ? cursor + 1 : nil
      }
      cursor += 1
    }
    return nil
  }

  private static func isEscaped(_ units: [UInt16], at index: Int) -> Bool {
    var backslashes = 0
    var cursor = index - 1
    while cursor >= 0, units[cursor] == 0x5C {
      backslashes += 1
      cursor -= 1
    }
    return backslashes % 2 == 1
  }

  private func drawMarkedUnderlines(in context: CGContext, origin: CGPoint) {
    let segments = markedUnderlineSegments(origin: origin)
    guard !segments.isEmpty else { return }
    let baseColor = theme.markedUnderline
    let regularColor =
      baseColor.copy(alpha: baseColor.alpha * 0.65) ?? baseColor
    for segment in segments {
      context.setFillColor(segment.isSelected ? baseColor : regularColor)
      context.fill(segment.rect)
    }
  }

  private static func resolvedFont(
    size: CGFloat, bold: Bool, italic: Bool, mono: Bool,
    weight: NoteThemeFontWeight? = nil, theme: NoteTheme, fonts: FontSet
  ) -> CTFont {
    let requestedFamily = mono ? theme.monospaceFontFamily : theme.fontFamily
    if let requestedFamily,
      let custom = fonts.customFont(
        family: requestedFamily, size: mono ? size * 0.92 : size, bold: bold, italic: italic,
        weight: weight)
    {
      return custom
    }
    return fonts.font(size: size, bold: bold, italic: italic, mono: mono, weight: weight)
  }

  private static func styled(
    units: [UInt16], displayUnits: [UInt16], offsetMap: OffsetMap, content: LineContent,
    marked: MarkedText?, theme: NoteTheme, fonts: FontSet,
    codeLanguage: String = "", codeHighlighter: (any CodeHighlighterProtocol)?,
    codeHighlightSpans: [CodeHighlightSpan]? = nil,
    isCodeFenceHidden: Bool = false,
    isCodeFenceLanguageLabel: Bool = false
  ) -> StyledContent {
    let spec = BlockMetricsSpec(
      block: content.block, theme: theme,
      isCodeFenceHidden: isCodeFenceHidden,
      isCodeFenceLanguageLabel: isCodeFenceLanguageLabel)
    let attributed = NSMutableAttributedString(
      string: String(decoding: displayUnits, as: UTF16.self))
    let full = NSRange(location: 0, length: attributed.length)
    let baseFont = Self.resolvedFont(
      size: spec.fontSize, bold: spec.isBold, italic: false, mono: spec.isMono,
      weight: spec.fontWeight, theme: theme, fonts: fonts)
    attributed.addAttribute(
      kCTFontAttributeName as NSAttributedString.Key, value: baseFont, range: full)
    attributed.addAttribute(
      kCTForegroundColorAttributeName as NSAttributedString.Key, value: spec.textColor, range: full)
    let spans = adjustedSpans(
      content.spans, contentLength: content.length, marked: marked, unitsCount: units.count)
    var codes: [Range<Int>] = []
    var strikes: [Range<Int>] = []
    var highlights: [Range<Int>] = []
    var codeHighlightBackgrounds: [CodeHighlightBackground] = []
    if !spec.isCode && !spans.isEmpty {
      let displaySpans: [InlineSpan]
      if offsetMap.isIdentity {
        displaySpans = spans
      } else {
        displaySpans = spans.compactMap { span in
          let mapped = offsetMap.modelToDisplay(span.range)
          let lower = max(0, min(mapped.lowerBound, displayUnits.count))
          let upper = max(lower, min(mapped.upperBound, displayUnits.count))
          return lower < upper ? InlineSpan(lower..<upper, span.style) : nil
        }
      }
      var boundaries = Set([0, displayUnits.count])
      for span in displaySpans {
        boundaries.insert(span.range.lowerBound)
        boundaries.insert(span.range.upperBound)
      }
      let points = boundaries.sorted()
      for (a, b) in zip(points, points.dropFirst()) where a < b {
        let active = displaySpans.filter { $0.range.lowerBound <= a && b <= $0.range.upperBound }
        if active.isEmpty { continue }
        let styles = Set(active.map(\.style))
        let hasInlineBold = styles.contains(.bold)
        let resolvedWeight: NoteThemeFontWeight? =
          hasInlineBold ? nil : spec.fontWeight
        let font = Self.resolvedFont(
          size: spec.fontSize, bold: spec.isBold || hasInlineBold,
          italic: styles.contains(.italic), mono: styles.contains(.code),
          weight: resolvedWeight, theme: theme, fonts: fonts)
        let range = NSRange(location: a, length: b - a)
        attributed.addAttribute(
          kCTFontAttributeName as NSAttributedString.Key, value: font, range: range)
        let isLink = styles.contains(where: { if case .link = $0 { true } else { false } })
        if isLink {
          attributed.addAttribute(
            kCTForegroundColorAttributeName as NSAttributedString.Key, value: theme.linkColor,
            range: range)
          if theme.showsLinkUnderline {
            attributed.addAttribute(
              kCTUnderlineStyleAttributeName as NSAttributedString.Key,
              value: CTUnderlineStyle.single.rawValue, range: range)
          }
        } else if styles.contains(.code), let inlineCodeColor = theme.inlineCodeTextColor {
          attributed.addAttribute(
            kCTForegroundColorAttributeName as NSAttributedString.Key, value: inlineCodeColor,
            range: range)
        }
      }
      codes = spans.filter { $0.style == .code }.map(\.range)
      strikes = spans.filter { $0.style == .strike }.map(\.range)
      highlights = spans.filter { $0.style == .highlight }.map(\.range)
    } else if content.block.kind == .code, !units.isEmpty {
      let resolvedSpans: [CodeHighlightSpan]
      if let codeHighlightSpans {
        resolvedSpans = codeHighlightSpans
      } else if let codeHighlighter {
        let text = String(decoding: units, as: UTF16.self)
        let language = codeLanguage.isEmpty ? nil : codeLanguage
        resolvedSpans =
          codeHighlighter.highlightBlock(lines: [text], language: language, theme: theme).first
          ?? []
      } else {
        resolvedSpans = []
      }
      var styledFontSpans: [(range: Range<Int>, style: CodeHighlightFontStyle)] = []
      for span in resolvedSpans {
        let lower = max(0, span.range.lowerBound)
        let upper = min(units.count, span.range.upperBound)
        guard lower < upper else { continue }
        let clampedRange = lower..<upper
        attributed.addAttribute(
          kCTForegroundColorAttributeName as NSAttributedString.Key, value: span.color,
          range: NSRange(location: lower, length: upper - lower))
        if let backgroundColor = span.backgroundColor {
          codeHighlightBackgrounds.append(
            CodeHighlightBackground(range: clampedRange, color: backgroundColor))
        }
        if !span.fontStyle.isEmpty {
          styledFontSpans.append((clampedRange, span.fontStyle))
        }
      }
      if !styledFontSpans.isEmpty {
        var boundaries = Set<Int>()
        for item in styledFontSpans {
          boundaries.insert(item.range.lowerBound)
          boundaries.insert(item.range.upperBound)
        }
        let points = boundaries.sorted()
        for (a, b) in zip(points, points.dropFirst()) where a < b {
          var combinedStyle = CodeHighlightFontStyle()
          for item in styledFontSpans where item.range.lowerBound <= a && b <= item.range.upperBound
          {
            combinedStyle.formUnion(item.style)
          }
          guard !combinedStyle.isEmpty else { continue }
          let font = Self.resolvedFont(
            size: spec.fontSize,
            bold: combinedStyle.contains(.bold),
            italic: combinedStyle.contains(.italic),
            mono: true,
            theme: theme,
            fonts: fonts)
          attributed.addAttribute(
            kCTFontAttributeName as NSAttributedString.Key, value: font,
            range: NSRange(location: a, length: b - a))
        }
      }
    }
    return StyledContent(
      string: attributed, codes: codes, strikes: strikes, highlights: highlights,
      codeHighlightBackgrounds: codeHighlightBackgrounds)
  }

  private static func adjustedSpans(
    _ spans: [InlineSpan], contentLength: Int, marked: MarkedText?, unitsCount: Int
  ) -> [InlineSpan] {
    guard let marked else { return spans }
    let replacedEndOffset: Int
    if let replacedEnd = marked.replacedEnd {
      replacedEndOffset =
        replacedEnd.paragraph == marked.paragraph
        ? min(replacedEnd.offset, contentLength)
        : contentLength
    } else {
      replacedEndOffset = marked.offset
    }
    let removed = max(0, replacedEndOffset - marked.offset)
    let delta = marked.units.count - removed
    let insertedEnd = marked.offset + marked.units.count
    return spans.compactMap { span in
      let lowerBefore = span.range.lowerBound
      let upperBefore = span.range.upperBound
      if removed > 0 && marked.offset <= lowerBefore && upperBefore <= replacedEndOffset {
        return nil
      }
      let lower: Int
      if lowerBefore < marked.offset {
        lower = lowerBefore
      } else if lowerBefore >= replacedEndOffset {
        lower = lowerBefore + delta
      } else {
        lower = insertedEnd
      }
      let upper: Int
      if upperBefore < marked.offset {
        upper = upperBefore
      } else if upperBefore == marked.offset {
        upper = marked.offset
      } else if upperBefore < replacedEndOffset {
        upper = marked.offset
      } else {
        upper = upperBefore + delta
      }
      let clampedLower = max(0, min(lower, unitsCount))
      let clampedUpper = max(clampedLower, min(upper, unitsCount))
      return clampedLower < clampedUpper ? InlineSpan(clampedLower..<clampedUpper, span.style) : nil
    }
  }

  private static func adjustedInlineSources(
    _ inlineSources: [InlineSourceAnnotation], contentLength: Int, marked: MarkedText?,
    unitsCount: Int
  ) -> [InlineSourceAnnotation] {
    guard let marked else { return inlineSources }
    let replacedEndOffset: Int
    if let replacedEnd = marked.replacedEnd {
      replacedEndOffset =
        replacedEnd.paragraph == marked.paragraph
        ? min(replacedEnd.offset, contentLength)
        : contentLength
    } else {
      replacedEndOffset = marked.offset
    }
    let removed = max(0, replacedEndOffset - marked.offset)
    let delta = marked.units.count - removed
    return inlineSources.compactMap { source in
      let lowerBefore = source.range.lowerBound
      let upperBefore = source.range.upperBound
      if upperBefore <= marked.offset {
        return source
      }
      if lowerBefore >= replacedEndOffset {
        let lower = max(0, min(lowerBefore + delta, unitsCount))
        let upper = max(lower, min(upperBefore + delta, unitsCount))
        return lower < upper ? InlineSourceAnnotation(lower..<upper, source: source.source) : nil
      }
      return nil
    }
  }

  private static func isTableCellBreakTag(_ units: [UInt16]) -> Bool {
    !units.isEmpty && matchTableCellBreakTagEnd(in: units, from: 0) == units.count
  }

  private static func matchTableCellBreakTagEnd(in units: [UInt16], from start: Int) -> Int? {
    let count = units.count
    guard start + 3 < count, units[start] == 0x3C else { return nil }
    let first = units[start + 1]
    let second = units[start + 2]
    guard first == 0x62 || first == 0x42, second == 0x72 || second == 0x52 else {
      return nil
    }
    var cursor = start + 3
    while cursor < count, units[cursor] == 0x20 {
      cursor += 1
    }
    if cursor < count, units[cursor] == 0x3E {
      return cursor + 1
    }
    if cursor + 1 < count, units[cursor] == 0x2F, units[cursor + 1] == 0x3E {
      return cursor + 2
    }
    return nil
  }
}
