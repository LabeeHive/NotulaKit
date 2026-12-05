import Foundation
import NotulaKit

public enum TableSyntax {
  private struct BacktickRunIndex {
    private var positionsByLength: [Int: [Int]] = [:]
    private var cursorsByLength: [Int: Int] = [:]
    private var pipePositions: [Int] = []
    private var pipeCursor = 0
    private var hasIndexed = false

    mutating func closingCodeSpan(
      in units: [UInt16], from openStart: Int
    ) -> (openEnd: Int, closeEnd: Int)? {
      var openEnd = openStart
      while openEnd < units.count, units[openEnd] == 0x60 { openEnd += 1 }
      let run = openEnd - openStart
      if !hasIndexed {
        index(units, from: openStart)
        hasIndexed = true
      }
      while pipeCursor < pipePositions.count, pipePositions[pipeCursor] < openEnd {
        pipeCursor += 1
      }
      let nextPipe = pipeCursor < pipePositions.count ? pipePositions[pipeCursor] : units.count
      guard let positions = positionsByLength[run] else { return nil }
      var cursor = cursorsByLength[run] ?? 0
      while cursor < positions.count, positions[cursor] < openEnd {
        cursor += 1
      }
      cursorsByLength[run] = cursor
      guard cursor < positions.count, positions[cursor] < nextPipe else { return nil }
      return (openEnd, positions[cursor] + run)
    }

    private mutating func index(_ units: [UInt16], from start: Int) {
      var cursor = start
      while cursor < units.count {
        if units[cursor] == 0x5C, cursor + 1 < units.count, units[cursor + 1] == 0x7C {
          cursor += 2
          continue
        }
        if units[cursor] == 0x7C {
          pipePositions.append(cursor)
          cursor += 1
          continue
        }
        if units[cursor] == 0x60 {
          var end = cursor
          while end < units.count, units[end] == 0x60 { end += 1 }
          positionsByLength[end - cursor, default: []].append(cursor)
          cursor = end
          continue
        }
        cursor += 1
      }
    }
  }

  static let separator = TableCellLayout.separator

  public static func cells(_ units: [UInt16]) -> [[UInt16]]? {
    var body = BlockSyntax.trim(units)
    guard !body.isEmpty else { return nil }
    var lastPipe: Int?
    var firstPassBackticks = BacktickRunIndex()
    var index = 0
    while index < body.count {
      if body[index] == 0x5C {
        index += 2
        continue
      }
      if body[index] == 0x60 {
        if let span = firstPassBackticks.closingCodeSpan(in: body, from: index) {
          index = span.closeEnd
        } else {
          while index < body.count, body[index] == 0x60 { index += 1 }
        }
        continue
      }
      if body[index] == 0x7C { lastPipe = index }
      index += 1
    }
    guard let lastPipe else { return nil }
    if lastPipe == body.count - 1 { body.removeLast() }
    if body.first == 0x7C { body.removeFirst() }
    var result: [[UInt16]] = []
    var current: [UInt16] = []
    var secondPassBackticks = BacktickRunIndex()
    index = 0
    while index < body.count {
      let unit = body[index]
      if unit == 0x5C, index + 1 < body.count, body[index + 1] == 0x7C {
        current.append(0x7C)
        index += 2
        continue
      }
      if unit == 0x5C, index + 1 < body.count {
        current.append(unit)
        current.append(body[index + 1])
        index += 2
        continue
      }
      if unit == 0x60 {
        if let span = secondPassBackticks.closingCodeSpan(in: body, from: index) {
          appendCodeSpan(body[index..<span.closeEnd], into: &current)
          index = span.closeEnd
        } else {
          while index < body.count, body[index] == 0x60 {
            current.append(0x60)
            index += 1
          }
        }
        continue
      }
      if unit == 0x7C {
        result.append(BlockSyntax.trim(current))
        current = []
      } else {
        current.append(unit)
      }
      index += 1
    }
    result.append(BlockSyntax.trim(current))
    return result
  }

  public static func delimiter(_ units: [UInt16]) -> [TableAlignment]? {
    guard let cells = cells(units), !cells.isEmpty else { return nil }
    var alignments: [TableAlignment] = []
    for cell in cells {
      guard !cell.isEmpty else { return nil }
      let leading = cell.first == 0x3A
      let trailing = cell.last == 0x3A && cell.count > 1
      let dashes = cell.dropFirst(leading ? 1 : 0).dropLast(trailing ? 1 : 0)
      guard !dashes.isEmpty, dashes.allSatisfy({ $0 == 0x2D }) else { return nil }
      switch (leading, trailing) {
      case (true, true): alignments.append(.center)
      case (true, false): alignments.append(.left)
      case (false, true): alignments.append(.right)
      case (false, false): alignments.append(.none)
      }
    }
    return alignments
  }

  static func normalizedCells(_ cells: [[UInt16]], columnCount: Int) -> [[UInt16]] {
    guard columnCount > 0 else { return cells }
    var result = Array(cells.prefix(columnCount))
    while result.count < columnCount { result.append([]) }
    return result
  }

  static func normalizedRow(_ content: LineContent, columnCount: Int) -> LineContent {
    guard columnCount > 0 else { return content }
    let ranges = cellRanges(content.text)
    if ranges.count == columnCount { return content }
    let text: [UInt16]
    let spans: [InlineSpan]
    let linkReferences: [LinkReferenceAnnotation]
    let inlineDelimiters: [InlineDelimiterAnnotation]
    let inlineSources: [InlineSourceAnnotation]
    let inlineLinkFormats: [InlineLinkFormatAnnotation]
    if ranges.count < columnCount {
      text = content.text + [UInt16](repeating: separator, count: columnCount - ranges.count)
      spans = content.spans
      linkReferences = content.linkReferences
      inlineDelimiters = content.inlineDelimiters
      inlineSources = content.inlineSources
      inlineLinkFormats = content.inlineLinkFormats
    } else {
      let prefixEnd = ranges[columnCount - 1].upperBound
      let sliced = content.slice(0..<prefixEnd)
      text = sliced.text
      spans = sliced.spans
      linkReferences = sliced.linkReferences
      inlineDelimiters = sliced.inlineDelimiters
      inlineSources = sliced.inlineSources
      inlineLinkFormats = sliced.inlineLinkFormats
    }
    let preservedOriginal =
      isOriginalRowMatching(content, text: text, spans: spans, columnCount: columnCount)
      ? content.original : nil
    return LineContent(
      rawText: text, rawSpans: spans, linkReferences: linkReferences,
      inlineDelimiters: inlineDelimiters, inlineSources: inlineSources,
      inlineLinkFormats: inlineLinkFormats, block: content.block, original: preservedOriginal,
      lineEnding: content.originalLineEnding, hasLeadingBOM: content.hasLeadingBOM,
      originalQuote: content.originalQuote)
  }

  static func isOriginalRowMatching(
    _ line: LineContent, text: [UInt16], spans: [InlineSpan], columnCount: Int
  ) -> Bool {
    guard let original = line.original, columnCount > 0 else { return false }
    let syntax = BlockSyntax.parse(Array(original.utf16), fence: nil)
    guard syntax.kind == .paragraph, syntax.quote == line.block.quote else { return false }
    let body = BlockSyntax.trim(syntax.content)
    guard !body.isEmpty, !BlockSyntax.startsInterruptingHTMLBlock(syntax.content) else {
      return false
    }
    let parsedCells = normalizedCells(cells(body) ?? [body], columnCount: columnCount)
    let reparsed = LineContent(tableCells: parsedCells, block: line.block, original: nil)
    return reparsed.text == text && reparsed.spans == spans
  }

  static func rowContent(
    _ cells: [[UInt16]], references: LinkReferenceTable = .empty
  ) -> InlineParseResult {
    var text: [UInt16] = []
    var spans: [InlineSpan] = []
    var linkReferences: [LinkReferenceAnnotation] = []
    var inlineDelimiters: [InlineDelimiterAnnotation] = []
    var inlineSources: [InlineSourceAnnotation] = []
    var inlineLinkFormats: [InlineLinkFormatAnnotation] = []
    for (index, cell) in cells.enumerated() {
      if index > 0 { text.append(separator) }
      let parsed = InlineParser.parse(
        cell.map { $0 == separator ? 0x20 : $0 }, references: references)
      let base = text.count
      spans += parsed.spans.map { InlineSpan($0.range.shifted(by: base), $0.style) }
      linkReferences += parsed.linkReferences.map {
        LinkReferenceAnnotation($0.range.shifted(by: base), $0.kind)
      }
      inlineDelimiters += parsed.inlineDelimiters.map {
        InlineDelimiterAnnotation($0.range.shifted(by: base), $0.kind)
      }
      inlineSources += parsed.inlineSources.map {
        InlineSourceAnnotation($0.range.shifted(by: base), source: $0.source)
      }
      inlineLinkFormats += parsed.inlineLinkFormats.map {
        InlineLinkFormatAnnotation($0.range.shifted(by: base), rawSuffix: $0.rawSuffix)
      }
      text.append(contentsOf: parsed.text)
    }
    return InlineParseResult(
      text: text, spans: spans, linkReferences: linkReferences, inlineDelimiters: inlineDelimiters,
      inlineSources: inlineSources, inlineLinkFormats: inlineLinkFormats)
  }

  static func cellContent(from content: LineContent, range: Range<Int>) -> LineContent {
    let spans = content.spans.compactMap { span -> InlineSpan? in
      let lower = max(span.range.lowerBound, range.lowerBound)
      let upper = min(span.range.upperBound, range.upperBound)
      return lower < upper
        ? InlineSpan((lower - range.lowerBound)..<(upper - range.lowerBound), span.style) : nil
    }
    let linkReferences = content.linkReferences.compactMap { ref -> LinkReferenceAnnotation? in
      let lower = max(ref.range.lowerBound, range.lowerBound)
      let upper = min(ref.range.upperBound, range.upperBound)
      return lower < upper
        ? LinkReferenceAnnotation((lower - range.lowerBound)..<(upper - range.lowerBound), ref.kind)
        : nil
    }
    let inlineDelimiters = content.inlineDelimiters.compactMap {
      delimiter -> InlineDelimiterAnnotation? in
      let lower = max(delimiter.range.lowerBound, range.lowerBound)
      let upper = min(delimiter.range.upperBound, range.upperBound)
      return lower < upper
        ? InlineDelimiterAnnotation(
          (lower - range.lowerBound)..<(upper - range.lowerBound), delimiter.kind)
        : nil
    }
    let inlineSources = content.inlineSources.compactMap { source -> InlineSourceAnnotation? in
      guard source.range.lowerBound >= range.lowerBound, source.range.upperBound <= range.upperBound
      else { return nil }
      return InlineSourceAnnotation(
        (source.range.lowerBound - range.lowerBound)..<(source.range.upperBound - range.lowerBound),
        source: source.source)
    }
    let inlineLinkFormats = content.inlineLinkFormats.compactMap {
      format -> InlineLinkFormatAnnotation? in
      let lower = max(format.range.lowerBound, range.lowerBound)
      let upper = min(format.range.upperBound, range.upperBound)
      return lower < upper
        ? InlineLinkFormatAnnotation(
          (lower - range.lowerBound)..<(upper - range.lowerBound), rawSuffix: format.rawSuffix)
        : nil
    }
    return LineContent(
      text: Array(content.text[range]), spans: spans, linkReferences: linkReferences,
      inlineDelimiters: inlineDelimiters, inlineSources: inlineSources,
      inlineLinkFormats: inlineLinkFormats)
  }

  public static func cellRanges(_ text: [UInt16]) -> [Range<Int>] {
    TableCellLayout.cellRanges(text)
  }

  static func escapePipes(_ units: [UInt16]) -> [UInt16] {
    var output: [UInt16] = []
    for unit in units {
      if unit == 0x7C { output.append(0x5C) }
      output.append(unit)
    }
    return output
  }

  static func printCell(
    _ cell: LineContent, references: LinkReferenceTable = .empty
  ) -> [UInt16]? {
    MarkdownLine.printBody(cell, references: references) { printed in
      let wrapped = [0x7C, 0x20] + escapePipes(printed) + [0x20, 0x7C]
      guard let parsed = cells(wrapped), parsed.count == 1 else { return false }
      return parsed[0] == BlockSyntax.trim(printed)
    }.map(escapePipes)
  }

  static func printCellDroppingSpans(
    _ cell: LineContent, references: LinkReferenceTable = .empty
  ) -> [UInt16] {
    var spans = cell.spans.sorted { lhs, rhs in
      let isLeftLink: Bool
      if case .link = lhs.style { isLeftLink = true } else { isLeftLink = false }
      let isRightLink: Bool
      if case .link = rhs.style { isRightLink = true } else { isRightLink = false }
      if isLeftLink != isRightLink { return !isLeftLink }
      return lhs.range.count < rhs.range.count
    }
    while !spans.isEmpty {
      spans.removeFirst()
      let candidate = LineContent(
        text: cell.text, spans: spans, linkReferences: cell.linkReferences,
        inlineDelimiters: cell.inlineDelimiters, inlineSources: cell.inlineSources,
        inlineLinkFormats: cell.inlineLinkFormats)
      if let printed = printCell(candidate, references: references) { return printed }
    }
    return printCell(LineContent(text: cell.text), references: references)
      ?? escapePipes(
        InlinePrinter.print(text: cell.text, spans: [], escaping: .everything, italic: .asterisk))
  }

  static func printRow(
    _ content: LineContent, references: LinkReferenceTable = .empty
  ) -> [UInt16] {
    var output: [UInt16] = [0x7C]
    for range in cellRanges(content.text) {
      let cell = cellContent(from: content, range: range)
      let body =
        printCell(cell, references: references)
        ?? printCell(cell.exportable(references: references), references: references)
        ?? printCellDroppingSpans(cell, references: references)
      output.append(0x20)
      output.append(contentsOf: body)
      output.append(contentsOf: [0x20, 0x7C])
    }
    return output
  }

  static func printDelimiter(_ alignments: [TableAlignment]) -> [UInt16] {
    var output = "|"
    for alignment in alignments {
      switch alignment {
      case .none: output += " --- |"
      case .left: output += " :-- |"
      case .center: output += " :-: |"
      case .right: output += " --: |"
      }
    }
    return Array(output.utf16)
  }

  private static func appendCodeSpan(
    _ slice: ArraySlice<UInt16>, into output: inout [UInt16]
  ) {
    var index = slice.startIndex
    while index < slice.endIndex {
      let unit = slice[index]
      if unit == 0x5C, index + 1 < slice.endIndex, slice[index + 1] == 0x7C {
        output.append(0x7C)
        index += 2
        continue
      }
      output.append(unit)
      index += 1
    }
  }
}
