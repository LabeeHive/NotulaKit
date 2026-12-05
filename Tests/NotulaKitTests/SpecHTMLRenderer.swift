import Foundation

@testable import NotulaKit
@testable import NotulaMarkdownKit

enum SpecHTMLRenderer {
  private struct ListFrame {
    var isOrdered: Bool
    var marker: UInt16
    var depth: Int
    var isLoose: Bool
    var hasTrailingNewline: Bool
    var hasOpenParagraph = false
    var hasSeenBlankSinceLastBlock = false
  }

  static func render(_ lines: [LineContent]) -> String {
    let rawUnits = lines.map { Array(($0.original ?? $0.string).utf16) }
    let references = LinkReferenceTable.collect(rawUnits)
    var output = ""
    var quoteDepth = 0
    var listStack: [ListFrame] = []
    var paragraphLines: [LineContent] = []
    var index = 0

    func flushParagraph() {
      guard !paragraphLines.isEmpty else { return }
      var body = ""
      let multilineInfo = multilineCodeInfo(for: paragraphLines, references: references)
      for (offset, line) in paragraphLines.enumerated() {
        let info = multilineInfo?[offset]
        let trimmed = trimParagraphLine(line)
        body += renderInline(
          trimmed.text, spans: trimmed.spans,
          startsInCodeSpan: info?.isStartingInCodeSpan ?? false,
          endsInCodeSpan: info?.isEndingInCodeSpan ?? false)
        if offset + 1 < paragraphLines.count {
          if info?.isEndingInCodeSpan == true {
            let nextInfo = multilineInfo?[offset + 1]
            let stripSpace =
              (info?.shouldStripLeadingBreakSpace == true)
              || (nextInfo?.shouldStripTrailingBreakSpace == true)
            if !stripSpace {
              body += " "
            }
          } else {
            body += line.block.hardBreak != .none ? "<br />\n" : "\n"
          }
        }
      }
      output += "<p>\(body)</p>\n"
      paragraphLines.removeAll()
    }

    func closeLists(downTo targetDepth: Int) {
      if let last = listStack.last, last.depth >= targetDepth {
        flushParagraph()
      }
      while let last = listStack.last, last.depth >= targetDepth {
        output += "</li>\n"
        output += last.isOrdered ? "</ol>\n" : "</ul>\n"
        listStack.removeLast()
      }
    }

    func setQuoteDepth(_ target: Int) {
      if target != quoteDepth {
        flushParagraph()
        closeLists(downTo: 0)
      }
      while quoteDepth > target {
        output += "</blockquote>\n"
        quoteDepth -= 1
      }
      while quoteDepth < target {
        output += "<blockquote>\n"
        quoteDepth += 1
      }
    }

    func nextNonBlankContinuesList(after startIndex: Int) -> Bool {
      var i = startIndex + 1
      while i < lines.count {
        let next = lines[i]
        if next.block.quote != quoteDepth { return false }
        if references.isDefinitionLine(i) || isBlankParagraph(next) {
          i += 1
          continue
        }
        switch next.block.kind {
        case .bullet(let marker, _):
          let nextDepth = next.block.depth
          return listStack.contains { frame in
            frame.depth < nextDepth
              || (frame.depth == nextDepth && !frame.isOrdered && frame.marker == marker)
          }
        case .ordered(_, let delimiter, _):
          let nextDepth = next.block.depth
          return listStack.contains { frame in
            frame.depth < nextDepth
              || (frame.depth == nextDepth && frame.isOrdered && frame.marker == delimiter)
          }
        case .paragraph where next.block.isListContinuation:
          let nextDepth = next.block.depth
          return listStack.contains { frame in frame.depth <= nextDepth }
        default:
          return false
        }
      }
      return false
    }

    func appendListItem(
      isOrdered: Bool, marker: UInt16, startNumber: Int, task: TaskMark?, line: LineContent,
      at itemIndex: Int
    ) {
      flushParagraph()
      let depth = line.block.depth
      closeLists(downTo: depth + 1)
      if let last = listStack.last, last.depth == depth {
        if last.isOrdered != isOrdered || last.marker != marker {
          closeLists(downTo: depth)
        } else {
          output += "</li>\n"
        }
      } else if let last = listStack.last {
        if !last.hasTrailingNewline {
          output += "\n"
          listStack[listStack.count - 1].hasTrailingNewline = true
        }
      }
      if listStack.last?.depth != depth {
        let isLoose = isLooseList(
          startingAt: itemIndex, depth: depth, isOrdered: isOrdered, marker: marker,
          quote: quoteDepth, lines: lines, references: references)
        if isOrdered {
          let start = startNumber == 1 ? "" : " start=\"\(startNumber)\""
          output += "<ol\(start)>\n"
        } else {
          output += "<ul>\n"
        }
        listStack.append(
          ListFrame(
            isOrdered: isOrdered, marker: marker, depth: depth, isLoose: isLoose,
            hasTrailingNewline: false))
      }
      let trimmed = trimTrailingWhitespace(in: line)
      let body = taskPrefix(task) + renderInline(trimmed.text, spans: trimmed.spans)
      let isLoose = listStack.last?.isLoose ?? false
      if isLoose && !body.isEmpty {
        output += "<li>\n<p>\(body)</p>\n"
        listStack[listStack.count - 1].hasTrailingNewline = true
        listStack[listStack.count - 1].hasOpenParagraph = true
        listStack[listStack.count - 1].hasSeenBlankSinceLastBlock = false
      } else {
        output += "<li>\(body)"
        listStack[listStack.count - 1].hasTrailingNewline = false
        listStack[listStack.count - 1].hasOpenParagraph = !body.isEmpty
        listStack[listStack.count - 1].hasSeenBlankSinceLastBlock = false
      }
    }

    while index < lines.count {
      let line = lines[index]
      setQuoteDepth(line.block.quote)
      if references.isDefinitionLine(index) {
        flushParagraph()
        if !listStack.isEmpty, !nextNonBlankContinuesList(after: index) {
          closeLists(downTo: 0)
        }
        index += 1
        continue
      }
      switch line.block.kind {
      case .paragraph:
        if isBlankParagraph(line) {
          flushParagraph()
          if !listStack.isEmpty {
            if !nextNonBlankContinuesList(after: index) {
              closeLists(downTo: 0)
            } else {
              listStack[listStack.count - 1].hasSeenBlankSinceLastBlock = true
            }
          }
        } else if line.block.isListContinuation, !listStack.isEmpty,
          listStack.contains(where: { $0.depth <= line.block.depth })
        {
          closeLists(downTo: line.block.depth + 1)
          let lastIndex = listStack.count - 1
          if !listStack[lastIndex].hasSeenBlankSinceLastBlock,
            listStack[lastIndex].hasOpenParagraph,
            paragraphLines.isEmpty
          {
            let trimmed = trimParagraphLine(line)
            let body = renderInline(trimmed.text, spans: trimmed.spans)
            if listStack[lastIndex].isLoose && output.hasSuffix("</p>\n") {
              output.removeLast(5)
              output += "\n\(body)</p>\n"
            } else {
              output += "\n\(body)"
            }
          } else {
            if !listStack[lastIndex].hasTrailingNewline {
              output += "\n"
              listStack[lastIndex].hasTrailingNewline = true
            }
            listStack[lastIndex].hasSeenBlankSinceLastBlock = false
            listStack[lastIndex].hasOpenParagraph = false
            paragraphLines.append(line)
          }
        } else {
          closeLists(downTo: 0)
          paragraphLines.append(line)
        }
        index += 1
      case .heading(let level):
        flushParagraph()
        closeLists(downTo: 0)
        let body = renderInline(line.text, spans: line.spans)
        output += "<h\(level)>\(body)</h\(level)>\n"
        index += 1
      case .rule:
        flushParagraph()
        closeLists(downTo: 0)
        output += "<hr />\n"
        index += 1
      case .fence:
        flushParagraph()
        closeLists(downTo: 0)
        let info = line.string.split(whereSeparator: { $0 == " " || $0 == "\t" }).first
        if let info, !info.isEmpty {
          output += "<pre><code class=\"language-\(escapeHTML(String(info)))\">"
        } else {
          output += "<pre><code>"
        }
        index += 1
        while index < lines.count, lines[index].block.kind == .code,
          lines[index].block.quote == quoteDepth
        {
          output += escapeHTML(lines[index].string) + "\n"
          index += 1
        }
        if index < lines.count, case .fence = lines[index].block.kind,
          lines[index].block.quote == quoteDepth
        {
          index += 1
        }
        output += "</code></pre>\n"
      case .code:
        flushParagraph()
        closeLists(downTo: 0)
        output += "<pre><code>"
        while index < lines.count, lines[index].block.kind == .code,
          lines[index].block.quote == quoteDepth
        {
          output += escapeHTML(lines[index].string) + "\n"
          index += 1
        }
        output += "</code></pre>\n"
      case .tableHeader:
        flushParagraph()
        closeLists(downTo: 0)
        let headerCells = cellContents(in: line)
        var alignments: [TableAlignment] = []
        index += 1
        if index < lines.count, case .tableDelimiter(let parsed) = lines[index].block.kind {
          alignments = parsed
          index += 1
        }
        output += "<table>\n<thead>\n<tr>\n"
        for (col, cell) in headerCells.enumerated() {
          let align = col < alignments.count ? alignAttribute(alignments[col]) : ""
          output += "<th\(align)>\(cell)</th>\n"
        }
        output += "</tr>\n</thead>\n"
        var bodyRows: [[String]] = []
        while index < lines.count, lines[index].block.kind == .tableRow,
          lines[index].block.quote == quoteDepth
        {
          bodyRows.append(cellContents(in: lines[index]))
          index += 1
        }
        if !bodyRows.isEmpty {
          output += "<tbody>\n"
          for row in bodyRows {
            output += "<tr>\n"
            for (col, cell) in row.enumerated() {
              let align = col < alignments.count ? alignAttribute(alignments[col]) : ""
              output += "<td\(align)>\(cell)</td>\n"
            }
            output += "</tr>\n"
          }
          output += "</tbody>\n"
        }
        output += "</table>\n"
      case .tableDelimiter, .tableRow:
        index += 1
      case .bullet(let marker, let task):
        appendListItem(
          isOrdered: false, marker: marker, startNumber: 1, task: task, line: line, at: index)
        index += 1
      case .ordered(let number, let delimiter, let task):
        appendListItem(
          isOrdered: true, marker: delimiter, startNumber: number, task: task, line: line,
          at: index)
        index += 1
      case .alert(let kind):
        flushParagraph()
        closeLists(downTo: 0)
        output += "<p>[\(kind.marker)]</p>\n"
        index += 1
      case .attachment(let reference):
        flushParagraph()
        closeLists(downTo: 0)
        let src = escapeHTML(percentEncodeURL(reference.source))
        let alt = escapeHTML(reference.alt)
        output += "<p><img src=\"\(src)\" alt=\"\(alt)\" /></p>\n"
        index += 1
      }
    }
    flushParagraph()
    closeLists(downTo: 0)
    setQuoteDepth(0)
    return output.hasSuffix("\n") ? String(output.dropLast()) : output
  }

  private static func cellContents(in line: LineContent) -> [String] {
    TableSyntax.cellRanges(line.text).map { range in
      let slice = line.slice(range)
      return renderInline(slice.text, spans: slice.spans)
    }
  }

  private static func alignAttribute(_ alignment: TableAlignment) -> String {
    switch alignment {
    case .none: ""
    case .left: " align=\"left\""
    case .center: " align=\"center\""
    case .right: " align=\"right\""
    }
  }

  private static func taskPrefix(_ task: TaskMark?) -> String {
    switch task {
    case .none: ""
    case .open: "<input disabled=\"\" type=\"checkbox\"> "
    case .done: "<input checked=\"\" disabled=\"\" type=\"checkbox\"> "
    }
  }

  private static func renderInline(
    _ units: [UInt16], spans: [InlineSpan],
    startsInCodeSpan: Bool = false, endsInCodeSpan: Bool = false
  ) -> String {
    if startsInCodeSpan && endsInCodeSpan && units.isEmpty && spans.isEmpty {
      return ""
    }
    var boundaries: Set<Int> = [0, units.count]
    for span in spans {
      boundaries.insert(span.range.lowerBound)
      boundaries.insert(span.range.upperBound)
    }
    let points = boundaries.sorted()
    var output = ""
    var active: [InlineSpan] = []
    if startsInCodeSpan {
      if let leadingCode = spans.first(where: { $0.style == .code && $0.range.lowerBound == 0 }) {
        active.append(leadingCode)
      } else {
        output += "</code>"
      }
    }
    for pairIndex in 0..<(points.count - 1) {
      let start = points[pairIndex]
      let end = points[pairIndex + 1]
      let desired = spans.filter { $0.range.lowerBound <= start && end <= $0.range.upperBound }
        .sorted { lhs, rhs in
          if lhs.range.count != rhs.range.count { return lhs.range.count > rhs.range.count }
          let lhsRank = nestingRank(for: lhs.style)
          let rhsRank = nestingRank(for: rhs.style)
          if lhsRank != rhsRank { return lhsRank < rhsRank }
          return lhs.style < rhs.style
        }
      var common = 0
      while common < active.count, common < desired.count, active[common] == desired[common] {
        common += 1
      }
      while active.count > common {
        output += closingTag(for: active.removeLast().style)
      }
      for span in desired[common...] {
        output += openingTag(for: span.style)
        active.append(span)
      }
      if start < end {
        output += escapeHTML(String(decoding: units[start..<end], as: UTF16.self))
      }
    }
    if endsInCodeSpan {
      let hasTrailingCode = active.last?.style == .code
      while let last = active.popLast() {
        if last.style == .code && active.isEmpty {
          break
        }
        output += closingTag(for: last.style)
      }
      if !hasTrailingCode {
        output += "<code>"
      }
    } else {
      while let last = active.popLast() {
        output += closingTag(for: last.style)
      }
    }
    return output
  }

  private static func multilineCodeInfo(
    for paragraphLines: [LineContent], references: LinkReferenceTable
  ) -> [InlineParser.ParagraphLineParse]? {
    guard paragraphLines.count >= 2 else { return nil }
    let rawContents = paragraphLines.map { line -> [UInt16] in
      guard let original = line.original else { return line.text }
      return stripQuotePrefix(Array(original.utf16), quote: line.block.quote)
    }
    guard rawContents.filter({ $0.contains(0x60) }).count >= 2 else { return nil }
    let parsed = InlineParser.parseParagraph(rawContents, references: references)
    guard parsed.contains(where: { $0.isEndingInCodeSpan || $0.isStartingInCodeSpan }) else {
      return nil
    }
    return parsed
  }

  private static func stripQuotePrefix(_ units: [UInt16], quote: Int) -> [UInt16] {
    var pos = 0
    for _ in 0..<quote {
      var spaces = 0
      while pos < units.count, spaces < 3, units[pos] == 0x20 {
        pos += 1
        spaces += 1
      }
      if pos < units.count, units[pos] == 0x3E {
        pos += 1
        if pos < units.count, units[pos] == 0x20 { pos += 1 }
      }
    }
    return Array(units[pos...])
  }

  private static func openingTag(for style: InlineStyle) -> String {
    switch style {
    case .link(let url, let title):
      if let title, !title.isEmpty {
        return
          "<a href=\"\(escapeHTML(percentEncodeURL(url)))\" title=\"\(escapeHTML(title))\">"
      }
      return "<a href=\"\(escapeHTML(percentEncodeURL(url)))\">"
    case .bold: return "<strong>"
    case .italic: return "<em>"
    case .strike: return "<del>"
    case .highlight: return "<mark>"
    case .code: return "<code>"
    }
  }

  private static func closingTag(for style: InlineStyle) -> String {
    switch style {
    case .link: "</a>"
    case .bold: "</strong>"
    case .italic: "</em>"
    case .strike: "</del>"
    case .highlight: "</mark>"
    case .code: "</code>"
    }
  }

  private static func escapeHTML(_ text: String) -> String {
    var output = ""
    output.reserveCapacity(text.utf8.count)
    for scalar in text.unicodeScalars {
      switch scalar {
      case "&": output += "&amp;"
      case "<": output += "&lt;"
      case ">": output += "&gt;"
      case "\"": output += "&quot;"
      default: output.unicodeScalars.append(scalar)
      }
    }
    return output
  }

  private static func isBlankParagraph(_ line: LineContent) -> Bool {
    guard line.block.kind == .paragraph, line.block.hardBreak != .backslash, line.spans.isEmpty,
      line.text.allSatisfy({ $0 == 0x20 || $0 == 0x09 })
    else { return false }
    if let original = line.original {
      let stripped = stripQuotePrefix(Array(original.utf16), quote: line.block.quote)
      return stripped.allSatisfy { $0 == 0x20 || $0 == 0x09 }
    }
    return true
  }

  private static func isLooseList(
    startingAt startIndex: Int, depth: Int, isOrdered: Bool, marker: UInt16, quote: Int,
    lines: [LineContent], references: LinkReferenceTable
  ) -> Bool {
    var i = startIndex + 1
    var hasSeenBlank = false
    var isInNested = false
    while i < lines.count {
      let line = lines[i]
      if line.block.quote != quote { break }
      if references.isDefinitionLine(i) {
        i += 1
        continue
      }
      if isBlankParagraph(line) {
        hasSeenBlank = true
        i += 1
        continue
      }
      switch line.block.kind {
      case .bullet(let itemMarker, _):
        let itemDepth = line.block.depth
        if itemDepth < depth { return false }
        if itemDepth == depth {
          if isOrdered || itemMarker != marker { return false }
          if hasSeenBlank { return true }
          isInNested = false
        } else {
          if hasSeenBlank && !isInNested { return true }
          hasSeenBlank = false
          isInNested = true
        }
      case .ordered(_, let itemDelimiter, _):
        let itemDepth = line.block.depth
        if itemDepth < depth { return false }
        if itemDepth == depth {
          if !isOrdered || itemDelimiter != marker { return false }
          if hasSeenBlank { return true }
          isInNested = false
        } else {
          if hasSeenBlank && !isInNested { return true }
          hasSeenBlank = false
          isInNested = true
        }
      case .paragraph where line.block.isListContinuation:
        let itemDepth = line.block.depth
        if itemDepth < depth { return false }
        if hasSeenBlank && (itemDepth == depth || !isInNested) { return true }
        hasSeenBlank = false
      default:
        return false
      }
      i += 1
    }
    return false
  }

  private static func trimParagraphLine(_ line: LineContent) -> LineContent {
    let leadingLimit = leadingLiteralWhitespaceCount(in: line)
    let trailingLimit = trailingLiteralWhitespaceCount(in: line)
    var start = 0
    while start < line.text.count, start < leadingLimit,
      line.text[start] == 0x20 || line.text[start] == 0x09,
      !line.spans.contains(where: { $0.range.lowerBound <= start && start < $0.range.upperBound })
    {
      start += 1
    }
    var end = line.text.count
    var trimmedTrailing = 0
    while end > start, trimmedTrailing < trailingLimit,
      line.text[end - 1] == 0x20 || line.text[end - 1] == 0x09,
      !line.spans.contains(where: { $0.range.lowerBound < end && end <= $0.range.upperBound })
    {
      end -= 1
      trimmedTrailing += 1
    }
    if start == 0 && end == line.text.count { return line }
    return line.slice(start..<end)
  }

  private static func trimTrailingWhitespace(in line: LineContent) -> LineContent {
    let trailingLimit = trailingLiteralWhitespaceCount(in: line)
    var end = line.text.count
    var trimmedTrailing = 0
    while end > 0, trimmedTrailing < trailingLimit,
      line.text[end - 1] == 0x20 || line.text[end - 1] == 0x09,
      !line.spans.contains(where: { $0.range.lowerBound < end && end <= $0.range.upperBound })
    {
      end -= 1
      trimmedTrailing += 1
    }
    if end == line.text.count { return line }
    return line.slice(0..<end)
  }

  private static func leadingLiteralWhitespaceCount(in line: LineContent) -> Int {
    guard let original = line.original else { return line.text.count }
    let units = Array(original.utf16)
    var pos = 0
    for _ in 0..<line.block.quote {
      var spaces = 0
      while pos < units.count, spaces < 3, units[pos] == 0x20 {
        pos += 1
        spaces += 1
      }
      if pos < units.count, units[pos] == 0x3E {
        pos += 1
        if pos < units.count, units[pos] == 0x20 { pos += 1 }
      }
    }
    var count = 0
    while pos < units.count, units[pos] == 0x20 || units[pos] == 0x09 {
      pos += 1
      count += 1
    }
    return count
  }

  private static func trailingLiteralWhitespaceCount(in line: LineContent) -> Int {
    guard let original = line.original else { return line.text.count }
    let units = Array(original.utf16)
    var count = 0
    var pos = units.count
    while pos > 0, units[pos - 1] == 0x20 || units[pos - 1] == 0x09 {
      pos -= 1
      count += 1
    }
    return count
  }

  private static func nestingRank(for style: InlineStyle) -> Int {
    switch style {
    case .link: 0
    case .italic: 1
    case .bold: 2
    case .strike: 3
    case .highlight: 4
    case .code: 5
    }
  }

  private static func percentEncodeURL(_ url: String) -> String {
    let bytes = Array(url.utf8)
    let hexDigits: [UInt8] = Array("0123456789ABCDEF".utf8)
    var output: [UInt8] = []
    output.reserveCapacity(bytes.count)
    var i = 0
    while i < bytes.count {
      let byte = bytes[i]
      if byte == 0x25, i + 2 < bytes.count,
        isASCIIHexDigit(bytes[i + 1]), isASCIIHexDigit(bytes[i + 2])
      {
        output.append(byte)
        output.append(bytes[i + 1])
        output.append(bytes[i + 2])
        i += 3
        continue
      }
      if isSafeURLByte(byte) {
        output.append(byte)
      } else {
        output.append(0x25)
        output.append(hexDigits[Int(byte >> 4)])
        output.append(hexDigits[Int(byte & 0x0F)])
      }
      i += 1
    }
    return String(decoding: output, as: UTF8.self)
  }

  private static func isSafeURLByte(_ byte: UInt8) -> Bool {
    switch byte {
    case 0x30...0x39, 0x41...0x5A, 0x61...0x7A:
      true
    case 0x21, 0x23, 0x24, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F,
      0x3A, 0x3B, 0x3D, 0x3F, 0x40, 0x5F, 0x7E:
      true
    default:
      false
    }
  }

  private static func isASCIIHexDigit(_ byte: UInt8) -> Bool {
    (0x30...0x39).contains(byte) || (0x41...0x46).contains(byte) || (0x61...0x66).contains(byte)
  }
}
