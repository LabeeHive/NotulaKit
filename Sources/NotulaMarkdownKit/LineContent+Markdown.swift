import Foundation
import NotulaKit

extension LineContent {
  var originalQuote: Int { preservation.quote }
  var originalLeadingSpaces: Int { preservation.leadingSpaces }
  var originalContentColumn: Int { preservation.contentColumn }
  var originalParagraphIndent: Int? { preservation.paragraphIndent }

  init(
    tableCells: [[UInt16]], block: BlockStyle, original: String?,
    lineEnding: LineEnding? = nil, hasLeadingBOM: Bool = false,
    references: LinkReferenceTable = .empty
  ) {
    let row = TableSyntax.rowContent(tableCells, references: references)
    self.init(
      rawText: row.text, rawSpans: row.spans, linkReferences: row.linkReferences,
      inlineDelimiters: row.inlineDelimiters, inlineSources: row.inlineSources,
      inlineLinkFormats: row.inlineLinkFormats, block: block, original: original,
      lineEnding: lineEnding, hasLeadingBOM: hasLeadingBOM, originalQuote: block.quote)
  }

  init(
    syntax: LineSyntax, depth: Int, original: String,
    lineEnding: LineEnding? = nil, hasLeadingBOM: Bool = false,
    originalQuote: Int? = nil, originalParagraphIndent: Int? = nil,
    references: LinkReferenceTable = .empty
  ) {
    let block = BlockStyle(kind: syntax.kind, depth: depth, quote: syntax.quote)
    let text: [UInt16]
    let spans: [InlineSpan]
    let linkReferences: [LinkReferenceAnnotation]
    let inlineDelimiters: [InlineDelimiterAnnotation]
    let inlineSources: [InlineSourceAnnotation]
    let inlineLinkFormats: [InlineLinkFormatAnnotation]
    if syntax.kind.isVerbatim || syntax.kind == .rule {
      text = syntax.kind == .rule ? [] : syntax.content
      spans = []
      linkReferences = []
      inlineDelimiters = []
      inlineSources = []
      inlineLinkFormats = []
    } else {
      let parsed = InlineParser.parse(syntax.content, references: references)
      text = parsed.text
      spans = parsed.spans
      linkReferences = parsed.linkReferences
      inlineDelimiters = parsed.inlineDelimiters
      inlineSources = parsed.inlineSources
      inlineLinkFormats = parsed.inlineLinkFormats
    }
    self.init(
      rawText: text, rawSpans: spans, linkReferences: linkReferences,
      inlineDelimiters: inlineDelimiters, inlineSources: inlineSources,
      inlineLinkFormats: inlineLinkFormats, block: block,
      original: original,
      lineEnding: lineEnding, hasLeadingBOM: hasLeadingBOM,
      originalQuote: originalQuote ?? syntax.quote,
      originalLeadingSpaces: syntax.leadingSpaces,
      originalContentColumn: syntax.contentColumn,
      originalParagraphIndent: originalParagraphIndent)
  }

  public func exportable() -> LineContent {
    exportable(references: .empty)
  }

  func exportable(references: LinkReferenceTable) -> LineContent {
    var copy = withPreservedLineMetadata(text: text, spans: spans, block: block)
    copy.reduceToRepresentable(references: references)
    return copy
  }

  private mutating func reduceToRepresentable(references: LinkReferenceTable) {
    guard !spans.isEmpty, !block.kind.isVerbatim else { return }
    if MarkdownLine.printBody(self, references: references) != nil { return }
    let shrunk = spans.compactMap { span -> InlineSpan? in
      guard span.style.shouldAvoidEdgeWhitespace else { return span }
      var lower = span.range.lowerBound
      var upper = span.range.upperBound
      while lower < upper, CharacterClass.isPunctuation(text[upper - 1]) { upper -= 1 }
      while lower < upper, CharacterClass.isPunctuation(text[lower]) { lower += 1 }
      return lower < upper ? InlineSpan(lower..<upper, span.style) : nil
    }
    let repaired = LineContent(
      text: text, spans: shrunk, block: block, linkReferences: linkReferences,
      inlineDelimiters: inlineDelimiters, inlineSources: inlineSources,
      inlineLinkFormats: inlineLinkFormats)
    if !repaired.spans.isEmpty, MarkdownLine.printBody(repaired, references: references) != nil {
      replaceSpans(repaired.spans)
      return
    }
    let candidates = spans.sorted { lhs, rhs in
      let isLeftLink: Bool
      if case .link = lhs.style { isLeftLink = true } else { isLeftLink = false }
      let isRightLink: Bool
      if case .link = rhs.style { isRightLink = true } else { isRightLink = false }
      if isLeftLink != isRightLink { return !isLeftLink }
      return lhs.range.count < rhs.range.count
    }
    var working = spans
    for victim in candidates {
      working.removeAll { $0 == victim }
      let trial = LineContent(
        text: text, spans: working, block: block, linkReferences: linkReferences,
        inlineDelimiters: inlineDelimiters, inlineSources: inlineSources,
        inlineLinkFormats: inlineLinkFormats)
      if MarkdownLine.printBody(trial, references: references) != nil {
        replaceSpans(trial.spans)
        return
      }
    }
    replaceSpans([])
  }

  func strippingUnresolvedLinkReferences(in references: LinkReferenceTable) -> LineContent {
    guard !linkReferences.isEmpty else { return self }
    let kept = linkReferences.filter { annotation in
      guard let resolved = references.resolve(for: Array(annotation.kind.rawLabel.utf16)[...])
      else { return false }
      return spans.contains { span in
        guard span.range == annotation.range,
          case .link(let destination, title: let title) = span.style
        else { return false }
        return resolved.destination == destination && resolved.title == title
      }
    }
    guard kept.count != linkReferences.count else { return self }
    var copy = LineContent(
      text: text, spans: spans, block: block, linkReferences: kept,
      inlineDelimiters: inlineDelimiters, inlineSources: inlineSources,
      inlineLinkFormats: inlineLinkFormats)
    copy.originalLineEnding = originalLineEnding
    copy.hasLeadingBOM = hasLeadingBOM
    copy.literalContext = literalContext
    return copy
  }
}
