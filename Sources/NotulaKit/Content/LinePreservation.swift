import Foundation

package struct LinePreservation: Equatable, Sendable {
  package enum LiteralContext: Equatable, Sendable {
    case none, continuing, final
  }

  package var original: String?
  package var lineEnding: LineEnding?
  package var hasLeadingBOM = false
  package var quote = 0
  package var leadingSpaces = 0
  package var contentColumn = 0
  package var paragraphIndent: Int?
  package var literalContext = LiteralContext.none
  package var linkReferences: [LinkReferenceAnnotation]
  package var inlineDelimiters: [InlineDelimiterAnnotation]
  package var inlineSources: [InlineSourceAnnotation]
  package var inlineLinkFormats: [InlineLinkFormatAnnotation]

  package var isAutomaticFormattingDisabled: Bool { literalContext != .none }

  init(
    linkReferences: [LinkReferenceAnnotation] = [],
    inlineDelimiters: [InlineDelimiterAnnotation] = [],
    inlineSources: [InlineSourceAnnotation] = [],
    inlineLinkFormats: [InlineLinkFormatAnnotation] = [],
    spans: [InlineSpan],
    text: [UInt16],
    block: BlockStyle,
    original: String? = nil,
    lineEnding: LineEnding? = nil,
    hasLeadingBOM: Bool = false,
    quote: Int = 0,
    leadingSpaces: Int = 0,
    contentColumn: Int = 0,
    paragraphIndent: Int? = nil,
    literalContext: LiteralContext = .none
  ) {
    self.original = original
    self.lineEnding = lineEnding
    self.hasLeadingBOM = hasLeadingBOM
    self.quote = quote
    self.leadingSpaces = leadingSpaces
    self.contentColumn = contentColumn
    self.paragraphIndent = paragraphIndent
    self.literalContext = literalContext
    self.linkReferences = Self.canonicalLinkReferences(
      linkReferences, spans: spans, text: text, block: block)
    self.inlineDelimiters = Self.canonicalInlineDelimiters(
      inlineDelimiters, spans: spans, text: text, block: block)
    self.inlineSources = Self.canonicalInlineSources(
      inlineSources, spans: spans, text: text, block: block)
    self.inlineLinkFormats = Self.canonicalInlineLinkFormats(
      inlineLinkFormats, spans: spans, text: text, block: block)
  }

  static func canonicalLinkReferences(
    _ linkReferences: [LinkReferenceAnnotation], spans: [InlineSpan], text: [UInt16],
    block: BlockStyle
  ) -> [LinkReferenceAnnotation] {
    guard !linkReferences.isEmpty else { return [] }
    switch block.kind {
    case .fence, .code, .rule, .tableDelimiter, .attachment:
      return []
    default:
      break
    }
    var linkRanges = Set<Range<Int>>()
    var codeRanges: [Range<Int>] = []
    for span in spans {
      if case .link = span.style {
        linkRanges.insert(span.range)
      } else if span.style == .code {
        codeRanges.append(span.range)
      }
    }
    guard !linkRanges.isEmpty else { return [] }
    var kept: [LinkReferenceAnnotation] = []
    var seen = Set<Range<Int>>()
    for annotation in linkReferences {
      var lower = max(0, annotation.range.lowerBound)
      var upper = min(text.count, annotation.range.upperBound)
      if lower > 0, lower < text.count, UTF16.isTrailSurrogate(text[lower]) { lower -= 1 }
      if upper > 0, upper < text.count, UTF16.isTrailSurrogate(text[upper]) { upper += 1 }
      guard lower < upper else { continue }
      let rawRange = lower..<upper
      let range: Range<Int>
      if linkRanges.contains(rawRange) {
        range = rawRange
      } else if let trimmed = InlineSpanNormalizer.trimLinkRange(rawRange, against: codeRanges),
        linkRanges.contains(trimmed)
      {
        range = trimmed
      } else {
        continue
      }
      guard seen.insert(range).inserted else { continue }
      kept.append(LinkReferenceAnnotation(range, annotation.kind))
    }
    return kept.sorted { $0.range.lowerBound < $1.range.lowerBound }
  }

  static func canonicalInlineDelimiters(
    _ inlineDelimiters: [InlineDelimiterAnnotation], spans: [InlineSpan], text: [UInt16],
    block: BlockStyle
  ) -> [InlineDelimiterAnnotation] {
    guard !inlineDelimiters.isEmpty else { return [] }
    switch block.kind {
    case .fence, .code, .rule, .tableDelimiter, .attachment:
      return []
    default:
      break
    }
    let spanSet = Set(spans)
    guard !spanSet.isEmpty else { return [] }
    var kept: [InlineDelimiterAnnotation] = []
    var seen = Set<InlineSpan>()
    for annotation in inlineDelimiters {
      if case .codeBackticks(let count) = annotation.kind, count < 2 { continue }
      var lower = max(0, annotation.range.lowerBound)
      var upper = min(text.count, annotation.range.upperBound)
      if lower > 0, lower < text.count, UTF16.isTrailSurrogate(text[lower]) { lower -= 1 }
      if upper > 0, upper < text.count, UTF16.isTrailSurrogate(text[upper]) { upper += 1 }
      guard lower < upper,
        let trimmed = InlineSpanNormalizer.trimmed(
          InlineSpan(lower..<upper, annotation.kind.style), text: text),
        spanSet.contains(trimmed), seen.insert(trimmed).inserted
      else {
        continue
      }
      kept.append(InlineDelimiterAnnotation(trimmed.range, annotation.kind))
    }
    return kept.sorted { lhs, rhs in
      if lhs.range.lowerBound != rhs.range.lowerBound {
        return lhs.range.lowerBound < rhs.range.lowerBound
      }
      if lhs.range.upperBound != rhs.range.upperBound {
        return lhs.range.upperBound < rhs.range.upperBound
      }
      return lhs.kind.style < rhs.kind.style
    }
  }

  static func canonicalInlineSources(
    _ inlineSources: [InlineSourceAnnotation], spans: [InlineSpan], text: [UInt16],
    block: BlockStyle
  ) -> [InlineSourceAnnotation] {
    guard !inlineSources.isEmpty else { return [] }
    switch block.kind {
    case .fence, .code, .rule, .tableDelimiter, .attachment:
      return []
    default:
      break
    }
    let codeRanges = spans.compactMap { $0.style == .code ? $0.range : nil }
    let sorted = inlineSources.sorted {
      if $0.range.lowerBound != $1.range.lowerBound {
        return $0.range.lowerBound < $1.range.lowerBound
      }
      return $0.range.upperBound < $1.range.upperBound
    }
    var kept: [InlineSourceAnnotation] = []
    var lastEnd = 0
    for annotation in sorted {
      let lower = annotation.range.lowerBound
      let upper = annotation.range.upperBound
      guard lower >= lastEnd, upper <= text.count, lower < upper, !annotation.source.isEmpty else {
        continue
      }
      if lower > 0, lower < text.count, UTF16.isTrailSurrogate(text[lower]) { continue }
      if upper > 0, upper < text.count, UTF16.isTrailSurrogate(text[upper]) { continue }
      if codeRanges.contains(where: { $0.overlaps(annotation.range) }) { continue }
      kept.append(annotation)
      lastEnd = upper
    }
    return kept
  }

  static func canonicalInlineLinkFormats(
    _ inlineLinkFormats: [InlineLinkFormatAnnotation], spans: [InlineSpan], text: [UInt16],
    block: BlockStyle
  ) -> [InlineLinkFormatAnnotation] {
    guard !inlineLinkFormats.isEmpty else { return [] }
    switch block.kind {
    case .fence, .code, .rule, .tableDelimiter, .attachment:
      return []
    default:
      break
    }
    var linkRanges = Set<Range<Int>>()
    var codeRanges: [Range<Int>] = []
    for span in spans {
      if case .link = span.style {
        linkRanges.insert(span.range)
      } else if span.style == .code {
        codeRanges.append(span.range)
      }
    }
    guard !linkRanges.isEmpty else { return [] }
    var kept: [InlineLinkFormatAnnotation] = []
    var seen = Set<Range<Int>>()
    for annotation in inlineLinkFormats {
      var lower = max(0, annotation.range.lowerBound)
      var upper = min(text.count, annotation.range.upperBound)
      if lower > 0, lower < text.count, UTF16.isTrailSurrogate(text[lower]) { lower -= 1 }
      if upper > 0, upper < text.count, UTF16.isTrailSurrogate(text[upper]) { upper += 1 }
      guard lower < upper, !annotation.rawSuffix.isEmpty else { continue }
      let rawRange = lower..<upper
      let range: Range<Int>
      if linkRanges.contains(rawRange) {
        range = rawRange
      } else if let trimmed = InlineSpanNormalizer.trimLinkRange(rawRange, against: codeRanges),
        linkRanges.contains(trimmed)
      {
        range = trimmed
      } else {
        continue
      }
      guard seen.insert(range).inserted else { continue }
      kept.append(InlineLinkFormatAnnotation(range, rawSuffix: annotation.rawSuffix))
    }
    return kept.sorted { $0.range.lowerBound < $1.range.lowerBound }
  }

  func isInvertibleReplace(_ range: Range<Int>) -> Bool {
    if original != nil { return false }
    let a = range.lowerBound
    let b = range.upperBound
    for source in inlineSources {
      if source.range.lowerBound <= b && source.range.upperBound >= a { return false }
    }
    return true
  }

  mutating func canonicalize(spans: [InlineSpan], text: [UInt16], block: BlockStyle) {
    linkReferences = Self.canonicalLinkReferences(
      linkReferences, spans: spans, text: text, block: block)
    inlineDelimiters = Self.canonicalInlineDelimiters(
      inlineDelimiters, spans: spans, text: text, block: block)
    inlineSources = Self.canonicalInlineSources(
      inlineSources, spans: spans, text: text, block: block)
    inlineLinkFormats = Self.canonicalInlineLinkFormats(
      inlineLinkFormats, spans: spans, text: text, block: block)
  }

  mutating func adjustForReplace(
    _ range: Range<Int>, inserted: Int, styles: Set<InlineStyle>?,
    previousSpans: [InlineSpan], spans: [InlineSpan], text: [UInt16], block: BlockStyle
  ) {
    let a = range.lowerBound
    let b = range.upperBound
    let removed = b - a
    let delta = inserted - removed
    let insertedEnd = a + inserted
    let previousLinkStyleByRange: [Range<Int>: InlineStyle] =
      styles == nil
      ? [:]
      : Dictionary(
        previousSpans.compactMap { span -> (Range<Int>, InlineStyle)? in
          if case .link = span.style { return (span.range, span.style) }
          return nil
        },
        uniquingKeysWith: { first, _ in first }
      )
    var keptRefs: [LinkReferenceAnnotation] = []
    for ref in linkReferences {
      let lowerBefore = ref.range.lowerBound
      let upperBefore = ref.range.upperBound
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
        upper = a
      } else if upperBefore < b {
        upper = a
      } else {
        upper = upperBefore + delta
      }
      if let styles, inserted > 0, lower < insertedEnd, upper > a {
        let keepsAcrossInsert =
          previousLinkStyleByRange[ref.range].map { styles.contains($0) } ?? false
        if !keepsAcrossInsert {
          if lower < a { keptRefs.append(LinkReferenceAnnotation(lower..<a, ref.kind)) }
          if upper > insertedEnd {
            keptRefs.append(LinkReferenceAnnotation(insertedEnd..<upper, ref.kind))
          }
          continue
        }
      }
      if lower < upper { keptRefs.append(LinkReferenceAnnotation(lower..<upper, ref.kind)) }
    }
    var keptDelimiters: [InlineDelimiterAnnotation] = []
    for delimiter in inlineDelimiters {
      let lowerBefore = delimiter.range.lowerBound
      let upperBefore = delimiter.range.upperBound
      if removed > 0 && a <= lowerBefore && upperBefore <= b { continue }
      let style = delimiter.kind.style
      let lower: Int
      if lowerBefore < a {
        lower = lowerBefore
      } else if lowerBefore == a && removed == 0 && styles?.contains(style) == true && inserted > 0
      {
        lower = a
      } else if lowerBefore >= b {
        lower = lowerBefore + delta
      } else {
        lower = insertedEnd
      }
      let upper: Int
      if upperBefore < a {
        upper = upperBefore
      } else if upperBefore == a {
        let extends =
          removed == 0 && inserted > 0
          && ((styles == nil && style.shouldExtendAtEnd) || styles?.contains(style) == true)
        upper = extends ? insertedEnd : a
      } else if upperBefore < b {
        upper = a
      } else {
        upper = upperBefore + delta
      }
      if let styles, !styles.contains(style), lower < insertedEnd, upper > a, inserted > 0 {
        if lower < a { keptDelimiters.append(InlineDelimiterAnnotation(lower..<a, delimiter.kind)) }
        if upper > insertedEnd {
          keptDelimiters.append(InlineDelimiterAnnotation(insertedEnd..<upper, delimiter.kind))
        }
        continue
      }
      if lower < upper {
        keptDelimiters.append(InlineDelimiterAnnotation(lower..<upper, delimiter.kind))
      }
    }
    var keptSources: [InlineSourceAnnotation] = []
    for source in inlineSources {
      let lowerBefore = source.range.lowerBound
      let upperBefore = source.range.upperBound
      if upperBefore <= a {
        keptSources.append(source)
      } else if lowerBefore >= b {
        keptSources.append(
          InlineSourceAnnotation(
            (lowerBefore + delta)..<(upperBefore + delta), source: source.source)
        )
      }
    }
    var keptLinkFormats: [InlineLinkFormatAnnotation] = []
    for format in inlineLinkFormats {
      let lowerBefore = format.range.lowerBound
      let upperBefore = format.range.upperBound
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
        upper = a
      } else if upperBefore < b {
        upper = a
      } else {
        upper = upperBefore + delta
      }
      if let styles, inserted > 0, lower < insertedEnd, upper > a {
        let keepsAcrossInsert =
          previousLinkStyleByRange[format.range].map { styles.contains($0) } ?? false
        if !keepsAcrossInsert {
          if lower < a {
            keptLinkFormats.append(
              InlineLinkFormatAnnotation(lower..<a, rawSuffix: format.rawSuffix))
          }
          if upper > insertedEnd {
            keptLinkFormats.append(
              InlineLinkFormatAnnotation(insertedEnd..<upper, rawSuffix: format.rawSuffix))
          }
          continue
        }
      }
      if lower < upper {
        keptLinkFormats.append(
          InlineLinkFormatAnnotation(lower..<upper, rawSuffix: format.rawSuffix))
      }
    }
    linkReferences = Self.canonicalLinkReferences(keptRefs, spans: spans, text: text, block: block)
    inlineDelimiters = Self.canonicalInlineDelimiters(
      keptDelimiters, spans: spans, text: text, block: block)
    inlineSources = Self.canonicalInlineSources(keptSources, spans: spans, text: text, block: block)
    inlineLinkFormats = Self.canonicalInlineLinkFormats(
      keptLinkFormats, spans: spans, text: text, block: block)
  }

  func split(
    at offset: Int,
    headText: [UInt16], headSpans: [InlineSpan], headBlock: BlockStyle,
    tailText: [UInt16], tailSpans: [InlineSpan], tailBlock: BlockStyle
  ) -> (LinePreservation, LinePreservation) {
    var leftRefs: [LinkReferenceAnnotation] = []
    var rightRefs: [LinkReferenceAnnotation] = []
    for ref in linkReferences {
      if ref.range.upperBound <= offset {
        leftRefs.append(ref)
      } else if ref.range.lowerBound >= offset {
        rightRefs.append(LinkReferenceAnnotation(ref.range.shifted(by: -offset), ref.kind))
      } else {
        leftRefs.append(LinkReferenceAnnotation(ref.range.lowerBound..<offset, ref.kind))
        rightRefs.append(
          LinkReferenceAnnotation(0..<(ref.range.upperBound - offset), ref.kind))
      }
    }
    var leftDelimiters: [InlineDelimiterAnnotation] = []
    var rightDelimiters: [InlineDelimiterAnnotation] = []
    for delimiter in inlineDelimiters {
      if delimiter.range.upperBound <= offset {
        leftDelimiters.append(delimiter)
      } else if delimiter.range.lowerBound >= offset {
        rightDelimiters.append(
          InlineDelimiterAnnotation(delimiter.range.shifted(by: -offset), delimiter.kind))
      } else {
        leftDelimiters.append(
          InlineDelimiterAnnotation(delimiter.range.lowerBound..<offset, delimiter.kind))
        rightDelimiters.append(
          InlineDelimiterAnnotation(0..<(delimiter.range.upperBound - offset), delimiter.kind))
      }
    }
    var leftSources: [InlineSourceAnnotation] = []
    var rightSources: [InlineSourceAnnotation] = []
    for source in inlineSources {
      if source.range.upperBound <= offset {
        leftSources.append(source)
      } else if source.range.lowerBound >= offset {
        rightSources.append(
          InlineSourceAnnotation(source.range.shifted(by: -offset), source: source.source))
      }
    }
    var leftLinkFormats: [InlineLinkFormatAnnotation] = []
    var rightLinkFormats: [InlineLinkFormatAnnotation] = []
    for format in inlineLinkFormats {
      if format.range.upperBound <= offset {
        leftLinkFormats.append(format)
      } else if format.range.lowerBound >= offset {
        rightLinkFormats.append(
          InlineLinkFormatAnnotation(format.range.shifted(by: -offset), rawSuffix: format.rawSuffix)
        )
      } else {
        leftLinkFormats.append(
          InlineLinkFormatAnnotation(format.range.lowerBound..<offset, rawSuffix: format.rawSuffix))
        rightLinkFormats.append(
          InlineLinkFormatAnnotation(
            0..<(format.range.upperBound - offset), rawSuffix: format.rawSuffix))
      }
    }
    let headLiteralContext: LiteralContext
    let tailLiteralContext: LiteralContext
    switch literalContext {
    case .none:
      headLiteralContext = .none
      tailLiteralContext = .none
    case .continuing:
      headLiteralContext = .continuing
      tailLiteralContext = .continuing
    case .final:
      if tailText.isEmpty {
        headLiteralContext = .final
        tailLiteralContext = .none
      } else {
        headLiteralContext = .continuing
        tailLiteralContext = .final
      }
    }
    let head = LinePreservation(
      linkReferences: leftRefs, inlineDelimiters: leftDelimiters,
      inlineSources: leftSources, inlineLinkFormats: leftLinkFormats,
      spans: headSpans, text: headText, block: headBlock,
      hasLeadingBOM: hasLeadingBOM,
      literalContext: headLiteralContext)
    let tail = LinePreservation(
      linkReferences: rightRefs, inlineDelimiters: rightDelimiters,
      inlineSources: rightSources, inlineLinkFormats: rightLinkFormats,
      spans: tailSpans, text: tailText, block: tailBlock,
      lineEnding: lineEnding,
      literalContext: tailLiteralContext)
    return (head, tail)
  }

  mutating func append(
    _ other: LinePreservation, base: Int, spans: [InlineSpan], text: [UInt16], block: BlockStyle
  ) {
    original = nil
    lineEnding = other.lineEnding
    if literalContext != .none { literalContext = other.literalContext }
    if block.kind.isVerbatim {
      linkReferences = []
      inlineDelimiters = []
      inlineSources = []
      inlineLinkFormats = []
      return
    }
    let mergedRefs =
      linkReferences
      + other.linkReferences.map { LinkReferenceAnnotation($0.range.shifted(by: base), $0.kind) }
    linkReferences = Self.canonicalLinkReferences(
      mergedRefs, spans: spans, text: text, block: block)
    let mergedDelimiters =
      inlineDelimiters
      + other.inlineDelimiters.map {
        InlineDelimiterAnnotation($0.range.shifted(by: base), $0.kind)
      }
    inlineDelimiters = Self.canonicalInlineDelimiters(
      mergedDelimiters, spans: spans, text: text, block: block)
    let mergedSources =
      inlineSources
      + other.inlineSources.map {
        InlineSourceAnnotation($0.range.shifted(by: base), source: $0.source)
      }
    inlineSources = Self.canonicalInlineSources(
      mergedSources, spans: spans, text: text, block: block)
    let mergedLinkFormats =
      inlineLinkFormats
      + other.inlineLinkFormats.map {
        InlineLinkFormatAnnotation($0.range.shifted(by: base), rawSuffix: $0.rawSuffix)
      }
    inlineLinkFormats = Self.canonicalInlineLinkFormats(
      mergedLinkFormats, spans: spans, text: text, block: block)
  }

  func toggling(
    _ style: InlineStyle, in range: Range<Int>,
    spans: [InlineSpan], text: [UInt16], block: BlockStyle
  ) -> LinePreservation {
    let isLinkToggle: Bool
    if case .link = style { isLinkToggle = true } else { isLinkToggle = false }
    var nextRefs: [LinkReferenceAnnotation] = []
    for ref in linkReferences {
      if isLinkToggle && ref.range.overlaps(range) {
        if ref.range.lowerBound < range.lowerBound {
          nextRefs.append(
            LinkReferenceAnnotation(ref.range.lowerBound..<range.lowerBound, ref.kind))
        }
        if ref.range.upperBound > range.upperBound {
          nextRefs.append(
            LinkReferenceAnnotation(range.upperBound..<ref.range.upperBound, ref.kind))
        }
      } else {
        nextRefs.append(ref)
      }
    }
    var nextDelimiters: [InlineDelimiterAnnotation] = []
    for delimiter in inlineDelimiters {
      if delimiter.kind.style == style && delimiter.range.overlaps(range) {
        if delimiter.range.lowerBound < range.lowerBound {
          nextDelimiters.append(
            InlineDelimiterAnnotation(delimiter.range.lowerBound..<range.lowerBound, delimiter.kind)
          )
        }
        if delimiter.range.upperBound > range.upperBound {
          nextDelimiters.append(
            InlineDelimiterAnnotation(range.upperBound..<delimiter.range.upperBound, delimiter.kind)
          )
        }
      } else {
        nextDelimiters.append(delimiter)
      }
    }
    var nextLinkFormats: [InlineLinkFormatAnnotation] = []
    for format in inlineLinkFormats {
      if isLinkToggle && format.range.overlaps(range) {
        if format.range.lowerBound < range.lowerBound {
          nextLinkFormats.append(
            InlineLinkFormatAnnotation(
              format.range.lowerBound..<range.lowerBound, rawSuffix: format.rawSuffix))
        }
        if format.range.upperBound > range.upperBound {
          nextLinkFormats.append(
            InlineLinkFormatAnnotation(
              range.upperBound..<format.range.upperBound, rawSuffix: format.rawSuffix))
        }
      } else {
        nextLinkFormats.append(format)
      }
    }
    return LinePreservation(
      linkReferences: nextRefs, inlineDelimiters: nextDelimiters,
      inlineSources: inlineSources, inlineLinkFormats: nextLinkFormats,
      spans: spans, text: text, block: block,
      lineEnding: lineEnding, hasLeadingBOM: hasLeadingBOM,
      literalContext: literalContext)
  }

  func removing(
    in range: Range<Int>, where matches: (InlineStyle) -> Bool,
    previousSpans: [InlineSpan], spans: [InlineSpan], text: [UInt16], block: BlockStyle
  ) -> LinePreservation {
    var nextRefs: [LinkReferenceAnnotation] = []
    for ref in linkReferences {
      let matchingSpan = previousSpans.first { span in
        if case .link = span.style { return span.range == ref.range }
        return false
      }
      guard let span = matchingSpan, matches(span.style), ref.range.overlaps(range) else {
        nextRefs.append(ref)
        continue
      }
      if ref.range.lowerBound < range.lowerBound {
        nextRefs.append(
          LinkReferenceAnnotation(ref.range.lowerBound..<range.lowerBound, ref.kind))
      }
      if ref.range.upperBound > range.upperBound {
        nextRefs.append(
          LinkReferenceAnnotation(range.upperBound..<ref.range.upperBound, ref.kind))
      }
    }
    var nextDelimiters: [InlineDelimiterAnnotation] = []
    for delimiter in inlineDelimiters {
      guard matches(delimiter.kind.style), delimiter.range.overlaps(range) else {
        nextDelimiters.append(delimiter)
        continue
      }
      if delimiter.range.lowerBound < range.lowerBound {
        nextDelimiters.append(
          InlineDelimiterAnnotation(delimiter.range.lowerBound..<range.lowerBound, delimiter.kind))
      }
      if delimiter.range.upperBound > range.upperBound {
        nextDelimiters.append(
          InlineDelimiterAnnotation(range.upperBound..<delimiter.range.upperBound, delimiter.kind))
      }
    }
    var nextLinkFormats: [InlineLinkFormatAnnotation] = []
    for format in inlineLinkFormats {
      let matchingSpan = previousSpans.first { span in
        if case .link = span.style { return span.range == format.range }
        return false
      }
      guard let span = matchingSpan, matches(span.style), format.range.overlaps(range) else {
        nextLinkFormats.append(format)
        continue
      }
      if format.range.lowerBound < range.lowerBound {
        nextLinkFormats.append(
          InlineLinkFormatAnnotation(
            format.range.lowerBound..<range.lowerBound, rawSuffix: format.rawSuffix))
      }
      if format.range.upperBound > range.upperBound {
        nextLinkFormats.append(
          InlineLinkFormatAnnotation(
            range.upperBound..<format.range.upperBound, rawSuffix: format.rawSuffix))
      }
    }
    return LinePreservation(
      linkReferences: nextRefs, inlineDelimiters: nextDelimiters,
      inlineSources: inlineSources, inlineLinkFormats: nextLinkFormats,
      spans: spans, text: text, block: block,
      lineEnding: lineEnding, hasLeadingBOM: hasLeadingBOM,
      literalContext: literalContext)
  }

  func slice(
    _ range: Range<Int>, spans: [InlineSpan], text: [UInt16], block: BlockStyle
  ) -> LinePreservation {
    let refs = linkReferences.compactMap { ref -> LinkReferenceAnnotation? in
      let lower = max(ref.range.lowerBound, range.lowerBound)
      let upper = min(ref.range.upperBound, range.upperBound)
      return lower < upper
        ? LinkReferenceAnnotation((lower - range.lowerBound)..<(upper - range.lowerBound), ref.kind)
        : nil
    }
    let delimiters = inlineDelimiters.compactMap { delimiter -> InlineDelimiterAnnotation? in
      let lower = max(delimiter.range.lowerBound, range.lowerBound)
      let upper = min(delimiter.range.upperBound, range.upperBound)
      return lower < upper
        ? InlineDelimiterAnnotation(
          (lower - range.lowerBound)..<(upper - range.lowerBound), delimiter.kind)
        : nil
    }
    let sources = inlineSources.compactMap { source -> InlineSourceAnnotation? in
      guard source.range.lowerBound >= range.lowerBound, source.range.upperBound <= range.upperBound
      else { return nil }
      return InlineSourceAnnotation(
        (source.range.lowerBound - range.lowerBound)..<(source.range.upperBound - range.lowerBound),
        source: source.source)
    }
    let linkFormats = inlineLinkFormats.compactMap { format -> InlineLinkFormatAnnotation? in
      let lower = max(format.range.lowerBound, range.lowerBound)
      let upper = min(format.range.upperBound, range.upperBound)
      return lower < upper
        ? InlineLinkFormatAnnotation(
          (lower - range.lowerBound)..<(upper - range.lowerBound), rawSuffix: format.rawSuffix)
        : nil
    }
    return LinePreservation(
      linkReferences: refs, inlineDelimiters: delimiters,
      inlineSources: sources, inlineLinkFormats: linkFormats,
      spans: spans, text: text, block: block)
  }

  func preservingLineMetadata(
    spans: [InlineSpan], text: [UInt16], block: BlockStyle, includeAnnotations: Bool
  ) -> LinePreservation {
    LinePreservation(
      linkReferences: includeAnnotations ? linkReferences : [],
      inlineDelimiters: includeAnnotations ? inlineDelimiters : [],
      inlineSources: includeAnnotations ? inlineSources : [],
      inlineLinkFormats: includeAnnotations ? inlineLinkFormats : [],
      spans: spans, text: text, block: block,
      lineEnding: lineEnding, hasLeadingBOM: hasLeadingBOM,
      literalContext: literalContext)
  }

  func hasSameOriginal(as other: LinePreservation) -> Bool {
    original == other.original
      && lineEnding == other.lineEnding
      && hasLeadingBOM == other.hasLeadingBOM
      && quote == other.quote
      && leadingSpaces == other.leadingSpaces
      && contentColumn == other.contentColumn
      && paragraphIndent == other.paragraphIndent
      && literalContext == other.literalContext
      && linkReferences == other.linkReferences
      && inlineDelimiters == other.inlineDelimiters
      && inlineSources == other.inlineSources
      && inlineLinkFormats == other.inlineLinkFormats
  }
}
