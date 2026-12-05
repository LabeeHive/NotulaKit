import Foundation

public struct LineContent: Equatable, Sendable {
  public private(set) var text: [UInt16]
  public private(set) var spans: [InlineSpan]
  public private(set) var block: BlockStyle
  package var preservation: LinePreservation

  public var length: Int { text.count }
  public var isEmpty: Bool { text.isEmpty }
  public var string: String { String(decoding: text, as: UTF16.self) }
  public var original: String? { preservation.original }
  public var linkReferences: [LinkReferenceAnnotation] { preservation.linkReferences }
  public var inlineDelimiters: [InlineDelimiterAnnotation] { preservation.inlineDelimiters }
  public var inlineSources: [InlineSourceAnnotation] { preservation.inlineSources }
  public var inlineLinkFormats: [InlineLinkFormatAnnotation] { preservation.inlineLinkFormats }

  package var originalLineEnding: LineEnding? {
    get { preservation.lineEnding }
    set { preservation.lineEnding = newValue }
  }
  package var hasLeadingBOM: Bool {
    get { preservation.hasLeadingBOM }
    set { preservation.hasLeadingBOM = newValue }
  }
  package var literalContext: LinePreservation.LiteralContext {
    get { preservation.literalContext }
    set { preservation.literalContext = newValue }
  }
  package var isAutomaticFormattingDisabled: Bool { preservation.isAutomaticFormattingDisabled }

  package var isBreakingListContext: Bool {
    guard block.kind == .paragraph, !text.isEmpty else { return false }
    let printsIndented = text.first == 0x20 && !spans.contains { $0.range.lowerBound == 0 }
    return !printsIndented
  }

  public init(
    text: [UInt16] = [], spans: [InlineSpan] = [], block: BlockStyle = .paragraph,
    linkReferences: [LinkReferenceAnnotation] = [],
    inlineDelimiters: [InlineDelimiterAnnotation] = [],
    inlineSources: [InlineSourceAnnotation] = [],
    inlineLinkFormats: [InlineLinkFormatAnnotation] = []
  ) {
    self.text = text
    self.block = block
    let canonicalSpans = Self.canonical(spans, text: text, block: block)
    self.spans = canonicalSpans
    self.preservation = LinePreservation(
      linkReferences: linkReferences, inlineDelimiters: inlineDelimiters,
      inlineSources: inlineSources, inlineLinkFormats: inlineLinkFormats,
      spans: canonicalSpans, text: text, block: block)
  }

  public init(
    _ string: String, spans: [InlineSpan] = [], block: BlockStyle = .paragraph,
    linkReferences: [LinkReferenceAnnotation] = [],
    inlineDelimiters: [InlineDelimiterAnnotation] = [],
    inlineSources: [InlineSourceAnnotation] = [],
    inlineLinkFormats: [InlineLinkFormatAnnotation] = []
  ) {
    self.init(
      text: Array(string.utf16), spans: spans, block: block, linkReferences: linkReferences,
      inlineDelimiters: inlineDelimiters, inlineSources: inlineSources,
      inlineLinkFormats: inlineLinkFormats)
  }

  package init(
    rawText: [UInt16], rawSpans: [InlineSpan], linkReferences: [LinkReferenceAnnotation] = [],
    inlineDelimiters: [InlineDelimiterAnnotation] = [],
    inlineSources: [InlineSourceAnnotation] = [],
    inlineLinkFormats: [InlineLinkFormatAnnotation] = [],
    block: BlockStyle, original: String?,
    lineEnding: LineEnding? = nil, hasLeadingBOM: Bool = false,
    originalQuote: Int = 0, originalLeadingSpaces: Int = 0,
    originalContentColumn: Int = 0, originalParagraphIndent: Int? = nil,
    literalContext: LinePreservation.LiteralContext = .none
  ) {
    self.text = rawText
    self.block = block
    let canonicalSpans = Self.canonical(rawSpans, text: rawText, block: block)
    self.spans = canonicalSpans
    self.preservation = LinePreservation(
      linkReferences: linkReferences, inlineDelimiters: inlineDelimiters,
      inlineSources: inlineSources, inlineLinkFormats: inlineLinkFormats,
      spans: canonicalSpans, text: rawText, block: block,
      original: original, lineEnding: lineEnding, hasLeadingBOM: hasLeadingBOM,
      quote: originalQuote, leadingSpaces: originalLeadingSpaces,
      contentColumn: originalContentColumn, paragraphIndent: originalParagraphIndent,
      literalContext: literalContext)
  }

  private init(
    text: [UInt16], canonicalSpans: [InlineSpan], block: BlockStyle,
    preservation: LinePreservation
  ) {
    self.text = text
    self.spans = canonicalSpans
    self.block = block
    self.preservation = preservation
  }

  public static func == (lhs: LineContent, rhs: LineContent) -> Bool {
    lhs.text == rhs.text && lhs.spans == rhs.spans && lhs.block == rhs.block
  }

  package static func canonical(_ spans: [InlineSpan], text: [UInt16], block: BlockStyle)
    -> [InlineSpan]
  {
    switch block.kind {
    case .fence, .code, .rule, .tableDelimiter, .attachment:
      return []
    case .tableHeader, .tableRow:
      let cells = TableCellLayout.cellRanges(text)
      let clipped = spans.flatMap { span in
        cells.compactMap { cell -> InlineSpan? in
          let lower = max(span.range.lowerBound, cell.lowerBound)
          let upper = min(span.range.upperBound, cell.upperBound)
          return lower < upper ? InlineSpan(lower..<upper, span.style) : nil
        }
      }
      return InlineSpanNormalizer.canonicalSpans(clipped, text: text)
    default:
      return InlineSpanNormalizer.canonicalSpans(spans, text: text)
    }
  }

  public func styles(at offset: Int) -> Set<InlineStyle> {
    var result = Set<InlineStyle>()
    for span in spans where span.range.lowerBound <= offset && offset < span.range.upperBound {
      result.insert(span.style)
    }
    return result
  }

  public func typingStyles(at offset: Int) -> Set<InlineStyle> {
    var result = Set<InlineStyle>()
    for span in spans {
      if span.range.lowerBound < offset && offset < span.range.upperBound {
        result.insert(span.style)
      } else if span.range.upperBound == offset && span.style.shouldExtendAtEnd {
        result.insert(span.style)
      }
    }
    return result
  }

  public func isInvertibleReplace(_ range: Range<Int>, insertCount: Int) -> Bool {
    guard preservation.isInvertibleReplace(range) else { return false }
    let a = range.lowerBound
    let b = range.upperBound
    for span in spans {
      if span.range.lowerBound <= b && span.range.upperBound >= a { return false }
    }
    return true
  }

  public mutating func replace(
    _ range: Range<Int>, with units: [UInt16], styles: Set<InlineStyle>? = nil
  ) {
    let a = range.lowerBound
    let b = range.upperBound
    let inserted = units.count
    let removed = b - a
    if removed == 0 && inserted == 0 { return }
    text.replaceSubrange(range, with: units)
    preservation.original = nil
    if block.kind.isVerbatim { return }
    let delta = inserted - removed
    let insertedEnd = a + inserted
    let previousSpans = spans
    var kept: [InlineSpan] = []
    for span in previousSpans {
      let lowerBefore = span.range.lowerBound
      let upperBefore = span.range.upperBound
      if removed > 0 && a <= lowerBefore && upperBefore <= b { continue }
      let lower: Int
      if lowerBefore < a {
        lower = lowerBefore
      } else if lowerBefore >= b {
        lower = lowerBefore + delta
      } else {
        lower = insertedEnd
      }
      let upper: Int
      if upperBefore < a {
        upper = upperBefore
      } else if upperBefore == a {
        let extends = removed == 0 && styles == nil && span.style.shouldExtendAtEnd
        upper = extends ? insertedEnd : a
      } else if upperBefore < b {
        upper = a
      } else {
        upper = upperBefore + delta
      }
      if let styles, !styles.contains(span.style), lower < insertedEnd, upper > a, inserted > 0 {
        if lower < a { kept.append(InlineSpan(lower..<a, span.style)) }
        if upper > insertedEnd { kept.append(InlineSpan(insertedEnd..<upper, span.style)) }
        continue
      }
      if lower < upper { kept.append(InlineSpan(lower..<upper, span.style)) }
    }
    if let styles, inserted > 0 {
      for style in styles { kept.append(InlineSpan(a..<(a + inserted), style)) }
    }
    spans = Self.canonical(kept, text: text, block: block)
    preservation.adjustForReplace(
      range, inserted: inserted, styles: styles, previousSpans: previousSpans,
      spans: spans, text: text, block: block)
  }

  public func split(at offset: Int, tailBlock: BlockStyle) -> (LineContent, LineContent) {
    var left: [InlineSpan] = []
    var right: [InlineSpan] = []
    for span in spans {
      if span.range.upperBound <= offset {
        left.append(span)
      } else if span.range.lowerBound >= offset {
        right.append(InlineSpan(span.range.shifted(by: -offset), span.style))
      } else {
        left.append(InlineSpan(span.range.lowerBound..<offset, span.style))
        right.append(InlineSpan(0..<(span.range.upperBound - offset), span.style))
      }
    }
    let headText = Array(text[..<offset])
    let headSpans = Self.canonical(left, text: headText, block: block)
    let tailText = Array(text[offset...])
    let tailSpans = Self.canonical(right, text: tailText, block: tailBlock)
    let (headPreservation, tailPreservation) = preservation.split(
      at: offset,
      headText: headText, headSpans: headSpans, headBlock: block,
      tailText: tailText, tailSpans: tailSpans, tailBlock: tailBlock)
    return (
      LineContent(
        text: headText, canonicalSpans: headSpans, block: block, preservation: headPreservation),
      LineContent(
        text: tailText, canonicalSpans: tailSpans, block: tailBlock, preservation: tailPreservation)
    )
  }

  public mutating func append(_ other: LineContent) {
    let base = text.count
    text.append(contentsOf: other.text)
    if block.kind.isVerbatim {
      spans = []
    } else {
      spans = Self.canonical(
        spans + other.spans.map { InlineSpan($0.range.shifted(by: base), $0.style) }, text: text,
        block: block)
    }
    preservation.append(other.preservation, base: base, spans: spans, text: text, block: block)
  }

  public func withBlock(_ newBlock: BlockStyle) -> LineContent {
    let canonicalSpans = Self.canonical(spans, text: text, block: newBlock)
    return LineContent(
      text: text, canonicalSpans: canonicalSpans, block: newBlock,
      preservation: preservation.preservingLineMetadata(
        spans: canonicalSpans, text: text, block: newBlock, includeAnnotations: true))
  }

  package func withSpans(_ newSpans: [InlineSpan]) -> LineContent {
    let canonicalSpans = Self.canonical(newSpans, text: text, block: block)
    return LineContent(
      text: text, canonicalSpans: canonicalSpans, block: block,
      preservation: preservation.preservingLineMetadata(
        spans: canonicalSpans, text: text, block: block, includeAnnotations: false))
  }

  public func toggling(_ style: InlineStyle, in range: Range<Int>) -> LineContent {
    guard !block.kind.isVerbatim, !range.isEmpty else { return self }
    let isAlreadyCovered = isCovered(range, by: style)
    var next: [InlineSpan] = []
    for span in spans {
      let isSameKind: Bool
      switch (span.style, style) {
      case (.link, .link): isSameKind = true
      default: isSameKind = span.style == style
      }
      if isSameKind && span.range.overlaps(range) {
        if span.range.lowerBound < range.lowerBound {
          next.append(InlineSpan(span.range.lowerBound..<range.lowerBound, span.style))
        }
        if span.range.upperBound > range.upperBound {
          next.append(InlineSpan(range.upperBound..<span.range.upperBound, span.style))
        }
      } else {
        next.append(span)
      }
    }
    if !isAlreadyCovered { next.append(InlineSpan(range, style)) }
    let canonicalSpans = Self.canonical(next, text: text, block: block)
    return LineContent(
      text: text, canonicalSpans: canonicalSpans, block: block,
      preservation: preservation.toggling(
        style, in: range, spans: canonicalSpans, text: text, block: block))
  }

  public func removing(in range: Range<Int>, where matches: (InlineStyle) -> Bool) -> LineContent {
    var next: [InlineSpan] = []
    for span in spans {
      guard matches(span.style), span.range.overlaps(range) else {
        next.append(span)
        continue
      }
      if span.range.lowerBound < range.lowerBound {
        next.append(InlineSpan(span.range.lowerBound..<range.lowerBound, span.style))
      }
      if span.range.upperBound > range.upperBound {
        next.append(InlineSpan(range.upperBound..<span.range.upperBound, span.style))
      }
    }
    let canonicalSpans = Self.canonical(next, text: text, block: block)
    return LineContent(
      text: text, canonicalSpans: canonicalSpans, block: block,
      preservation: preservation.removing(
        in: range, where: matches, previousSpans: spans, spans: canonicalSpans,
        text: text, block: block))
  }

  public func isCovered(_ range: Range<Int>, by style: InlineStyle) -> Bool {
    var position = range.lowerBound
    for span in spans.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
      let isMatching: Bool
      switch (span.style, style) {
      case (.link, .link): isMatching = true
      default: isMatching = span.style == style
      }
      guard isMatching else { continue }
      if span.range.lowerBound <= position && span.range.upperBound > position {
        position = span.range.upperBound
      }
      if position >= range.upperBound { return true }
    }
    return false
  }

  public func hasOverlap(_ range: Range<Int>, with style: InlineStyle) -> Bool {
    guard !range.isEmpty else { return false }
    return spans.contains { span in
      let isMatching: Bool
      switch (span.style, style) {
      case (.link, .link): isMatching = true
      default: isMatching = span.style == style
      }
      return isMatching && span.range.overlaps(range)
    }
  }

  public func slice(_ range: Range<Int>) -> LineContent {
    let slicedSpans = spans.compactMap { span -> InlineSpan? in
      let lower = max(span.range.lowerBound, range.lowerBound)
      let upper = min(span.range.upperBound, range.upperBound)
      return lower < upper
        ? InlineSpan((lower - range.lowerBound)..<(upper - range.lowerBound), span.style) : nil
    }
    let slicedText = Array(text[range])
    let canonicalSpans = Self.canonical(slicedSpans, text: slicedText, block: block)
    return LineContent(
      text: slicedText, canonicalSpans: canonicalSpans, block: block,
      preservation: preservation.slice(range, spans: canonicalSpans, text: slicedText, block: block)
    )
  }

  func hasSameOriginal(as other: LineContent) -> Bool {
    preservation.hasSameOriginal(as: other.preservation)
  }

  package func withPreservedLineMetadata(text: [UInt16], spans: [InlineSpan], block: BlockStyle)
    -> LineContent
  {
    let canonicalSpans = Self.canonical(spans, text: text, block: block)
    return LineContent(
      text: text, canonicalSpans: canonicalSpans, block: block,
      preservation: preservation.preservingLineMetadata(
        spans: canonicalSpans, text: text, block: block, includeAnnotations: true))
  }

  package mutating func replaceSpans(_ newSpans: [InlineSpan]) {
    spans = newSpans
    preservation.canonicalize(spans: newSpans, text: text, block: block)
  }
}
