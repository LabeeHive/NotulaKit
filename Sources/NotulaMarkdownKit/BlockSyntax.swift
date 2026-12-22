import Foundation
import NotulaKit

public enum BlockSyntax {
  struct ParagraphContinuation {
    var quote: Int
    var indent: Int

    func contains(quote: Int, indent: Int) -> Bool {
      self.quote == quote && indent >= self.indent
    }
  }

  struct FenceRun {
    var unit: UInt16
    var length: Int
    var indent: Int
    var info: [UInt16]

    var hasOnlyTrailingWhitespace: Bool {
      info.allSatisfy { $0 == 0x20 || $0 == 0x09 }
    }
  }

  private struct ListItem {
    var kind: BlockKind
    var content: [UInt16]
    var width: Int
    var hasContent: Bool
  }

  static let htmlBlockTags: Set<String> = [
    "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center",
    "col", "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset",
    "figcaption", "figure", "footer", "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5",
    "h6", "head", "header", "hr", "html", "iframe", "legend", "li", "link", "main", "menu",
    "menuitem", "nav", "noframes", "ol", "optgroup", "option", "p", "param", "section", "summary",
    "table", "tbody", "td", "tfoot", "th", "thead", "title", "tr", "track", "ul",
  ]

  public static func parse(_ line: [UInt16], fence: FenceContext?) -> LineSyntax {
    parse(line, fence: fence, continuingParagraphIn: nil)
  }

  static func parse(
    _ line: [UInt16], fence: FenceContext?, continuingParagraphIn paragraph: ParagraphContinuation?,
    listFenceColumn: Int? = nil, listColumns: [Int] = [], listQuote: Int = 0
  ) -> LineSyntax {
    let stripped = stripQuotes(line, limit: fence?.quote ?? Int.max)
    let quote = stripped.quote
    let column = stripped.column
    let rest = stripped.rest
    if let fence {
      if let listColumn = listFenceColumn {
        let leading = leadingIndentColumns(rest, startColumn: column)
        if !leading.isBlank && leading.columns < listColumn {
          return parse(
            line, fence: nil, continuingParagraphIn: paragraph, listColumns: listColumns,
            listQuote: listQuote)
        }
        let body = fencedCodeContent(rest, indent: listColumn, startColumn: column)
        if let closing = fenceRun(body), closing.unit == fence.unit,
          closing.length >= fence.length, closing.hasOnlyTrailingWhitespace
        {
          return LineSyntax(
            quote: quote, leadingSpaces: listColumn + closing.indent,
            kind: .fence(
              marker: String(
                decoding: repeatElement(fence.unit, count: closing.length), as: UTF16.self)
            ),
            content: [], contentColumn: 0, isFenceOpen: false)
        }
        return LineSyntax(
          quote: quote, leadingSpaces: 0, kind: .code,
          content: fencedCodeContent(rest, indent: fence.indent, startColumn: column),
          contentColumn: 0, isFenceOpen: false)
      }
      if let closing = fenceRun(rest), closing.unit == fence.unit, closing.length >= fence.length,
        closing.hasOnlyTrailingWhitespace
      {
        return LineSyntax(
          quote: quote, leadingSpaces: closing.indent,
          kind: .fence(
            marker: String(
              decoding: repeatElement(fence.unit, count: closing.length), as: UTF16.self)
          ),
          content: [], contentColumn: 0, isFenceOpen: false)
      }
      return LineSyntax(
        quote: quote, leadingSpaces: 0, kind: .code,
        content: fencedCodeContent(rest, indent: fence.indent, startColumn: column),
        contentColumn: 0,
        isFenceOpen: false)
    }
    var indentIndex = 0
    var indentColumns = 0
    while indentIndex < rest.count {
      if rest[indentIndex] == 0x20 {
        indentColumns += 1
        indentIndex += 1
      } else if rest[indentIndex] == 0x09 {
        indentColumns += 4 - (column + indentColumns) % 4
        indentIndex += 1
      } else {
        break
      }
    }
    let body = Array(rest[indentIndex...])
    let parentColumn =
      (listQuote == quote ? listColumns.last(where: { $0 <= indentColumns }) : nil) ?? 0
    let codeIndent = indentedCodeWidth(parentColumn: parentColumn)
    if indentColumns < codeIndent, let opening = fenceRun(body),
      !(opening.unit == 0x60 && opening.info.contains(0x60))
    {
      let info = decodeInfoString(trim(opening.info))
      let marker = String(
        decoding: repeatElement(opening.unit, count: opening.length), as: UTF16.self)
      return LineSyntax(
        quote: quote, leadingSpaces: indentColumns, kind: .fence(marker: marker), content: info,
        contentColumn: indentColumns >= 4 ? parentColumn : 0, isFenceOpen: true)
    }
    if indentColumns <= 3 {
      if let heading = heading(body) {
        return LineSyntax(
          quote: quote, leadingSpaces: indentColumns, kind: .heading(level: heading.level),
          content: heading.content, contentColumn: 0, isFenceOpen: false)
      }
      if isRule(body) {
        return LineSyntax(
          quote: quote, leadingSpaces: indentColumns, kind: .rule, content: [], contentColumn: 0,
          isFenceOpen: false)
      }
    }
    if indentColumns - parentColumn <= 3,
      let item = listItem(body, startColumn: column + indentColumns),
      paragraph?.contains(quote: quote, indent: indentColumns) != true
        || listCanInterruptParagraph(
          item.kind, hasContent: item.hasContent)
    {
      let contentColumn = indentColumns + item.width
      if item.kind.task == nil, let opening = fenceRun(item.content),
        !(opening.unit == 0x60 && opening.info.contains(0x60))
      {
        let info = decodeInfoString(trim(opening.info))
        let marker = String(
          decoding: repeatElement(opening.unit, count: opening.length), as: UTF16.self)
        return LineSyntax(
          quote: quote, leadingSpaces: contentColumn + opening.indent,
          kind: .fence(marker: marker), content: info, contentColumn: contentColumn,
          isFenceOpen: true)
      }
      return LineSyntax(
        quote: quote, leadingSpaces: indentColumns, kind: item.kind, content: item.content,
        contentColumn: contentColumn, isFenceOpen: false)
    }
    let leading = leadingIndentColumns(rest, startColumn: column)
    if !leading.isBlank, leading.columns >= codeIndent, paragraph.map({ quote > $0.quote }) ?? true
    {
      return LineSyntax(
        quote: quote, leadingSpaces: codeIndent, kind: .code,
        content: fencedCodeContent(rest, indent: codeIndent, startColumn: column),
        contentColumn: 0, isFenceOpen: false)
    }
    return LineSyntax(
      quote: quote, leadingSpaces: 0, kind: .paragraph, content: rest, contentColumn: 0,
      isFenceOpen: false)
  }

  static func indentedCodeWidth(parentColumn: Int) -> Int {
    parentColumn >= 4 ? parentColumn + 4 : 4
  }

  static func listCanInterruptParagraph(_ kind: BlockKind, hasContent: Bool) -> Bool {
    guard hasContent else { return false }
    switch kind {
    case .ordered(let number, _, _): return number == 1
    case .bullet: return true
    default: return false
    }
  }

  static func closesListFence(_ line: [UInt16], quote fenceQuote: Int, listColumn: Int) -> Bool {
    let stripped = stripQuotes(line, limit: fenceQuote)
    guard stripped.quote == fenceQuote else { return true }
    let leading = leadingIndentColumns(stripped.rest, startColumn: stripped.column)
    return !leading.isBlank && leading.columns < listColumn
  }

  static func fenceRun(_ units: [UInt16]) -> FenceRun? {
    var indent = 0
    while indent < units.count, units[indent] == 0x20, indent < 3 { indent += 1 }
    guard indent < units.count, units[indent] == 0x60 || units[indent] == 0x7E else { return nil }
    let unit = units[indent]
    var length = 0
    while indent + length < units.count, units[indent + length] == unit { length += 1 }
    guard length >= 3 else { return nil }
    return FenceRun(
      unit: unit, length: length, indent: indent, info: Array(units[(indent + length)...]))
  }

  static func setextHeadingUnderline(_ line: [UInt16]) -> (quote: Int, level: Int)? {
    let stripped = stripQuotes(line, limit: Int.max)
    let rest = stripped.rest
    var indentIndex = 0
    var indentColumns = 0
    while indentIndex < rest.count {
      if rest[indentIndex] == 0x20 {
        indentColumns += 1
        indentIndex += 1
      } else if rest[indentIndex] == 0x09 {
        indentColumns += 4 - (stripped.column + indentColumns) % 4
        indentIndex += 1
      } else {
        break
      }
    }
    guard indentColumns <= 3, indentIndex < rest.count else { return nil }
    guard let level = setextUnderlineLevel(rest[indentIndex...]) else { return nil }
    return (stripped.quote, level)
  }

  static func startsInterruptingHTMLBlock(_ units: [UInt16]) -> Bool {
    var start = 0
    while start < units.count, start < 3, units[start] == 0x20 { start += 1 }
    let line = String(decoding: units[start...], as: UTF16.self)
    guard line.hasPrefix("<") else { return false }
    let lower = line.lowercased()
    for tag in ["<script", "<pre", "<style", "<textarea"] where lower.hasPrefix(tag) {
      let rest = lower.dropFirst(tag.count)
      if rest.isEmpty || rest.first == " " || rest.first == "\t" || rest.first == ">" {
        return true
      }
    }
    if line.hasPrefix("<!--") || line.hasPrefix("<?") || line.hasPrefix("<![CDATA[") { return true }
    if line.hasPrefix("<!"), let next = line.dropFirst(2).first, next.isASCII, next.isUppercase {
      return true
    }
    var name = lower.dropFirst()
    if name.hasPrefix("/") { name = name.dropFirst() }
    let tag = String(name.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) })
    guard htmlBlockTags.contains(tag) else { return false }
    let rest = name.dropFirst(tag.count)
    return rest.isEmpty || rest.first == " " || rest.first == "\t" || rest.hasPrefix(">")
      || rest.hasPrefix("/>")
  }

  static func trim(_ units: [UInt16]) -> [UInt16] {
    var lower = 0
    var upper = units.count
    while lower < upper, units[lower] == 0x20 || units[lower] == 0x09 { lower += 1 }
    while upper > lower, units[upper - 1] == 0x20 || units[upper - 1] == 0x09 { upper -= 1 }
    return Array(units[lower..<upper])
  }

  public static func prefix(for style: BlockStyle, indent: Int, isEmpty: Bool) -> [UInt16] {
    var output: [UInt16] = []
    for level in 0..<style.quote {
      output.append(0x3E)
      if !(isEmpty && level == style.quote - 1 && style.kind == .paragraph) {
        output.append(0x20)
      }
    }
    switch style.kind {
    case .paragraph, .code, .rule, .fence, .tableHeader, .tableDelimiter, .tableRow, .alert,
      .attachment:
      return output
    case .heading(let level):
      output.append(contentsOf: [UInt16](repeating: 0x23, count: level))
      if !isEmpty { output.append(0x20) }
      return output
    case .bullet(let marker, let task):
      output.append(contentsOf: [UInt16](repeating: 0x20, count: indent))
      output.append(marker)
      return output + taskSuffix(task, isEmpty: isEmpty)
    case .ordered(let number, let delimiter, let task):
      output.append(contentsOf: [UInt16](repeating: 0x20, count: indent))
      output.append(contentsOf: Array(String(number).utf16))
      output.append(delimiter)
      return output + taskSuffix(task, isEmpty: isEmpty)
    }
  }

  public static func markerWidth(_ kind: BlockKind) -> Int {
    switch kind {
    case .bullet: return 2
    case .ordered(let number, _, _): return String(number).count + 2
    default: return 0
    }
  }

  static func fencedCodeContent(
    _ body: [UInt16], indent: Int, startColumn: Int
  ) -> [UInt16] {
    var remaining = indent
    var index = 0
    while remaining > 0, index < body.count {
      let unit = body[index]
      guard unit == 0x20 || unit == 0x09 else { break }
      let column = startColumn + indent - remaining
      remaining -= unit == 0x20 ? 1 : 4 - column % 4
      index += 1
    }
    let leftover = [UInt16](repeating: 0x20, count: max(0, -remaining))
    return leftover + Array(body.dropFirst(index))
  }

  private static func stripQuotes(
    _ line: [UInt16], limit: Int
  ) -> (quote: Int, column: Int, rest: [UInt16]) {
    var i = 0
    var quote = 0
    var column = 0
    var leftoverQuoteTab = 0
    while quote < limit {
      var j = i
      var spaces = leftoverQuoteTab
      while j < line.count, line[j] == 0x20, spaces < 3 {
        j += 1
        spaces += 1
      }
      guard j < line.count, line[j] == 0x3E else { break }
      j += 1
      column += spaces + 1
      leftoverQuoteTab = 0
      if j < line.count, line[j] == 0x20 || line[j] == 0x09 {
        if line[j] == 0x09 { leftoverQuoteTab = 3 - column % 4 }
        column += 1
        j += 1
      }
      i = j
      quote += 1
    }
    let rest = [UInt16](repeating: 0x20, count: leftoverQuoteTab) + Array(line[i...])
    return (quote, column, rest)
  }

  private static func leadingIndentColumns(
    _ units: [UInt16], startColumn: Int
  ) -> (columns: Int, isBlank: Bool) {
    var column = startColumn
    for unit in units {
      if unit == 0x20 {
        column += 1
      } else if unit == 0x09 {
        column += 4 - column % 4
      } else {
        return (column - startColumn, false)
      }
    }
    return (column - startColumn, true)
  }

  private static func heading(_ body: [UInt16]) -> (level: Int, content: [UInt16])? {
    var level = 0
    while level < body.count, body[level] == 0x23 { level += 1 }
    guard (1...6).contains(level) else { return nil }
    if level < body.count && body[level] != 0x20 && body[level] != 0x09 { return nil }
    func isBlank(_ unit: UInt16) -> Bool { unit == 0x20 || unit == 0x09 }
    var start = level
    while start < body.count, isBlank(body[start]) { start += 1 }
    let content = Array(body[start...])
    var end = content.count
    while end > 0, isBlank(content[end - 1]) { end -= 1 }
    var hashes = end
    while hashes > 0, content[hashes - 1] == 0x23 { hashes -= 1 }
    if hashes < end && (hashes == 0 || isBlank(content[hashes - 1])) {
      end = hashes
      while end > 0, isBlank(content[end - 1]) { end -= 1 }
    }
    return (level, Array(content[..<end]))
  }

  private static func isRule(_ body: [UInt16]) -> Bool {
    guard let first = body.first, first == 0x2D || first == 0x2A || first == 0x5F else {
      return false
    }
    var count = 0
    for unit in body {
      if unit == first {
        count += 1
      } else if unit != 0x20 && unit != 0x09 {
        return false
      }
    }
    return count >= 3
  }

  private static func setextUnderlineLevel(_ body: ArraySlice<UInt16>) -> Int? {
    guard let first = body.first, first == 0x3D || first == 0x2D else { return nil }
    var index = body.startIndex
    while index < body.endIndex, body[index] == first {
      index = body.index(after: index)
    }
    while index < body.endIndex {
      let unit = body[index]
      guard unit == 0x20 || unit == 0x09 else { return nil }
      index = body.index(after: index)
    }
    return first == 0x3D ? 1 : 2
  }

  private static func listItem(_ body: [UInt16], startColumn: Int) -> ListItem? {
    guard let first = body.first else { return nil }
    var markerEnd: Int
    var kindWithoutTask: (TaskMark?) -> BlockKind
    if first == 0x2D || first == 0x2A || first == 0x2B {
      markerEnd = 1
      kindWithoutTask = { .bullet(marker: first, task: $0) }
    } else if CharacterClass.isDigit(first) {
      var digits = 0
      while digits < body.count, CharacterClass.isDigit(body[digits]), digits < 9 { digits += 1 }
      guard digits < body.count, body[digits] == 0x2E || body[digits] == 0x29 else { return nil }
      let number = Int(String(decoding: body[..<digits], as: UTF16.self)) ?? 1
      let delimiter = body[digits]
      markerEnd = digits + 1
      kindWithoutTask = { .ordered(number: number, delimiter: delimiter, task: $0) }
    } else {
      return nil
    }
    if markerEnd == body.count {
      return ListItem(
        kind: kindWithoutTask(nil), content: [], width: markerEnd + 1, hasContent: false)
    }
    guard body[markerEnd] == 0x20 || body[markerEnd] == 0x09 else { return nil }
    let markerColumn = startColumn + markerEnd
    var index = markerEnd
    var column = markerColumn
    while index < body.count, body[index] == 0x20 || body[index] == 0x09 {
      column += body[index] == 0x20 ? 1 : 4 - column % 4
      index += 1
    }
    let hasContent = index < body.count
    let spacesAfterMarker = column - markerColumn
    let width: Int
    var content: [UInt16]
    if !hasContent {
      width = markerEnd + 1
      content = []
    } else if spacesAfterMarker <= 4 {
      width = markerEnd + spacesAfterMarker
      content = Array(body[index...])
    } else {
      width = markerEnd + 1
      if body[markerEnd] == 0x09 {
        let leftover = 4 - markerColumn % 4 - 1
        content = [UInt16](repeating: 0x20, count: leftover) + Array(body[(markerEnd + 1)...])
      } else {
        content = Array(body[(markerEnd + 1)...])
      }
    }
    var task: TaskMark?
    if content.count >= 3, content[0] == 0x5B, content[2] == 0x5D,
      content.count == 3 || content[3] == 0x20 || content[3] == 0x09
    {
      switch content[1] {
      case 0x20: task = .open
      case 0x78, 0x58: task = .done
      default: break
      }
      if task != nil { content = Array(content[min(4, content.count)...]) }
    }
    return ListItem(
      kind: kindWithoutTask(task), content: content, width: width, hasContent: hasContent)
  }

  private static func decodeInfoString(_ units: [UInt16]) -> [UInt16] {
    guard units.contains(0x5C) || units.contains(0x26) else { return units }
    var decoded: [UInt16] = []
    decoded.reserveCapacity(units.count)
    var i = 0
    while i < units.count {
      let unit = units[i]
      if unit == 0x5C, i + 1 < units.count, CharacterClass.isASCIIPunctuation(units[i + 1]) {
        decoded.append(units[i + 1])
        i += 2
      } else if unit == 0x26, let (entity, end) = CharacterEntityTable.decode(units, from: i),
        entity != [0x0A], entity != [0x0D]
      {
        decoded.append(contentsOf: entity)
        i = end
      } else {
        decoded.append(unit)
        i += 1
      }
    }
    return decoded
  }

  private static func taskSuffix(_ task: TaskMark?, isEmpty: Bool) -> [UInt16] {
    switch task {
    case .none: return isEmpty ? [] : [0x20]
    case .open: return Array((isEmpty ? " [ ]" : " [ ] ").utf16)
    case .done: return Array((isEmpty ? " [x]" : " [x] ").utf16)
    }
  }
}
