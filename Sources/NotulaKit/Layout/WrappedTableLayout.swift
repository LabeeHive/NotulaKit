import CoreGraphics
import CoreText
import Foundation

struct WrappedTableLayout {
  let geometry: TableGeometry
  let isStacked: Bool
  private let shouldWrapAllLines: Bool
  private let explicitColumnWidths: [CGFloat?]
  private let starts: [CGFloat]

  init?(
    table: TableGeometry, availableWidth: CGFloat, bodySize: CGFloat,
    hasHardBreaks: Bool = false, isHorizontalScrollEnabled: Bool = false
  ) {
    let natural = table.columnWidths
    guard !natural.isEmpty else { return nil }
    let hasExplicit = table.hasExplicitColumnWidths
    if table.totalWidth <= availableWidth || isHorizontalScrollEnabled {
      guard hasHardBreaks || hasExplicit else { return nil }
      geometry = table
      isStacked = false
      shouldWrapAllLines = false
      explicitColumnWidths = table.explicitColumnWidths
      starts = geometry.columnStarts
      return
    }
    let contentWidth = availableWidth - CGFloat(natural.count) * TableGeometry.padding * 2
    let minimumColumnWidth = max(28, ceil(bodySize * 2))
    let compactLimit = min(bodySize * 3, contentWidth / CGFloat(natural.count))
    let minima = natural.map { $0 <= compactLimit ? $0 : min($0, minimumColumnWidth) }
    let minimum = minima.reduce(0, +)
    let widths: [CGFloat]
    if contentWidth < minimum {
      widths = [max(1, availableWidth - 2 * TableGeometry.padding)]
    } else {
      let fraction = (contentWidth - minimum) / max(1, natural.reduce(0, +) - minimum)
      widths = zip(natural, minima).map { width, base in base + (width - base) * fraction }
    }
    geometry = TableGeometry(
      columnWidths: widths, alignments: table.alignments,
      explicitColumnWidths: table.explicitColumnWidths)
    isStacked = widths.count < natural.count
    shouldWrapAllLines = true
    explicitColumnWidths = table.explicitColumnWidths
    starts = geometry.columnStarts
  }

  func column(at x: CGFloat) -> Int {
    starts.lastIndex(where: { $0 <= x }) ?? 0
  }

  func lines(
    for text: NSAttributedString, units: [UInt16], ascent: CGFloat, descent: CGFloat,
    gap: CGFloat, top: CGFloat
  ) -> [ParagraphLayout.Line] {
    let typesetter = CTTypesetterCreateWithAttributedString(text)
    var result: [ParagraphLayout.Line] = []
    var bottom = top
    for (index, cell) in TableCellLayout.cellRanges(units).enumerated() {
      let column = isStacked ? 0 : min(index, starts.count - 1)
      let width = geometry.columnWidths[column]
      let alignment = index < geometry.alignments.count ? geometry.alignments[index] : .none
      let shouldWrapColumn =
        shouldWrapAllLines
        || (column < explicitColumnWidths.count && explicitColumnWidths[column] != nil)
      var y = isStacked ? bottom : top
      for segment in hardBreakSegments(in: units, cell: cell) {
        var start = segment.lowerBound
        repeat {
          let range =
            shouldWrapColumn
            ? lineRange(
              in: text, typesetter: typesetter, remaining: start..<segment.upperBound, width: width)
            : start..<segment.upperBound
          let line =
            range.isEmpty
            ? nil
            : CTTypesetterCreateLine(typesetter, CFRange(location: start, length: range.count))
          var lineAscent: CGFloat = 0
          var lineDescent: CGFloat = 0
          let advance =
            line.map { CGFloat(CTLineGetTypographicBounds($0, &lineAscent, &lineDescent, nil)) }
            ?? 0
          let spare = max(0, width - advance)
          let shift: CGFloat
          switch alignment {
          case .center: shift = spare / 2
          case .right: shift = spare
          case .left, .none: shift = 0
          }
          let baseline = max(lineAscent, ascent)
          let height = ceil(baseline + max(lineDescent, descent) + gap)
          result.append(
            ParagraphLayout.Line(
              line: line, range: range, top: y, baseline: y + gap / 2 + baseline,
              height: height, x: starts[column] + shift, column: column, cellIndex: index))
          y += height
          start = range.upperBound
        } while start < segment.upperBound
      }
      bottom = max(bottom, y)
    }
    return result
  }

  private func hardBreakSegments(in units: [UInt16], cell: Range<Int>) -> [Range<Int>] {
    var segments: [Range<Int>] = []
    var start = cell.lowerBound
    var index = cell.lowerBound
    while index < cell.upperBound {
      if units[index] == 0x0A {
        segments.append(start..<index)
        start = index + 1
      }
      index += 1
    }
    segments.append(start..<cell.upperBound)
    return segments
  }

  private func lineRange(
    in text: NSAttributedString, typesetter: CTTypesetter, remaining: Range<Int>, width: CGFloat
  ) -> Range<Int> {
    guard !remaining.isEmpty else { return remaining }
    let start = remaining.lowerBound
    var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
    if count <= 0 {
      count = (text.string as NSString).rangeOfComposedCharacterSequence(at: start).length
    }
    return start..<(start + min(count, remaining.count))
  }
}
