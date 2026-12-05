import Foundation

package enum TableCellLayout {
  package static let separator: UInt16 = 0x09

  package static func cellRanges(_ text: [UInt16]) -> [Range<Int>] {
    var ranges: [Range<Int>] = []
    var start = 0
    for (index, unit) in text.enumerated() where unit == separator {
      ranges.append(start..<index)
      start = index + 1
    }
    ranges.append(start..<text.count)
    return ranges
  }

  static func normalizedRow(_ content: LineContent, columnCount: Int) -> LineContent {
    guard columnCount > 0 else { return content }
    let ranges = cellRanges(content.text)
    if ranges.count == columnCount { return content }
    if ranges.count < columnCount {
      let text = content.text + [UInt16](repeating: separator, count: columnCount - ranges.count)
      return LineContent(
        rawText: text, rawSpans: content.spans, linkReferences: content.linkReferences,
        inlineDelimiters: content.inlineDelimiters, inlineSources: content.inlineSources,
        inlineLinkFormats: content.inlineLinkFormats, block: content.block, original: nil,
        lineEnding: content.originalLineEnding, hasLeadingBOM: content.hasLeadingBOM,
        originalQuote: content.preservation.quote)
    }
    let prefixEnd = ranges[columnCount - 1].upperBound
    let sliced = content.slice(0..<prefixEnd)
    return LineContent(
      rawText: sliced.text, rawSpans: sliced.spans, linkReferences: sliced.linkReferences,
      inlineDelimiters: sliced.inlineDelimiters, inlineSources: sliced.inlineSources,
      inlineLinkFormats: sliced.inlineLinkFormats, block: content.block, original: nil,
      lineEnding: content.originalLineEnding, hasLeadingBOM: content.hasLeadingBOM,
      originalQuote: content.preservation.quote)
  }
}
