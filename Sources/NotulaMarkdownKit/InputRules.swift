import Foundation
import NotulaKit

public enum InputRules {
  public static func blockPrefix(_ content: LineContent, caret: Int) -> InputRuleResult? {
    guard !content.isAutomaticFormattingDisabled,
      caret > 0, caret <= content.length, content.text[caret - 1] == 0x20
    else { return nil }
    let typed = Array(content.text[..<caret])
    let rest = content.slice(caret..<content.length)
    let block = content.block
    func converted(_ kind: BlockKind, depth: Int = 0, quote: Int? = nil) -> InputRuleResult {
      let style = BlockStyle(kind: kind, depth: depth, quote: quote ?? block.quote)
      var next = rest.withBlock(style)
      next.hasLeadingBOM = content.hasLeadingBOM
      next.originalLineEnding = content.originalLineEnding
      return InputRuleResult(content: next, caretOffset: 0)
    }
    switch block.kind {
    case .paragraph:
      let prefix = String(decoding: typed.dropLast(), as: UTF16.self)
      switch prefix {
      case "-", "*", "+":
        return converted(.bullet(marker: typed[0], task: nil))
      case "- [ ]", "* [ ]", "[ ]":
        return converted(.bullet(marker: 0x2D, task: .open))
      case "- [x]", "[x]":
        return converted(.bullet(marker: 0x2D, task: .done))
      case ">":
        return converted(.paragraph, quote: block.quote + 1)
      default:
        break
      }
      if (1...6).contains(prefix.count), prefix.allSatisfy({ $0 == "#" }) {
        return converted(.heading(level: prefix.count))
      }
      let prefixUnits = typed.dropLast()
      if let delimiter = prefixUnits.last, delimiter == 0x2E || delimiter == 0x29 {
        let digits = prefixUnits.dropLast()
        if (1...9).contains(digits.count), digits.allSatisfy(CharacterClass.isDigit),
          let number = Int(String(decoding: digits, as: UTF16.self)), number >= 0
        {
          return converted(.ordered(number: number, delimiter: delimiter, task: nil))
        }
      }
      return nil
    case .bullet, .ordered:
      guard block.kind.task == nil else { return nil }
      let prefix = String(decoding: typed.dropLast(), as: UTF16.self)
      let task: TaskMark?
      switch prefix {
      case "[ ]", "[]": task = .open
      case "[x]", "[X]": task = .done
      default: task = nil
      }
      guard let task else { return nil }
      return converted(block.kind.withTask(task), depth: block.depth)
    default:
      return nil
    }
  }

  public static func fence(_ content: LineContent) -> (marker: String, info: String)? {
    guard !content.isAutomaticFormattingDisabled,
      content.block.kind == .paragraph, content.spans.isEmpty
    else { return nil }
    let text = content.string
    guard text.hasPrefix("```") || text.hasPrefix("~~~") else { return nil }
    let marker = String(text.prefix(3))
    let info = String(text.dropFirst(3))
    if info.contains("`") || info.contains(" ") { return nil }
    return (marker, info)
  }

  static func linkify(_ content: LineContent, before end: Int) -> InputRuleResult? {
    var start = end
    while start > 0, !CharacterClass.isWhitespace(content.text[start - 1]),
      content.text[start - 1] != TableSyntax.separator
    {
      start -= 1
    }
    guard start < end, !content.spans.contains(where: { $0.range.overlaps(start..<end) }) else {
      return nil
    }
    let token = Array(content.text[start..<end])
    let link: InlineSpan
    if let (text, url) = InlineParser.scanExtendedAutolink(token, from: 0) {
      link = InlineSpan(start..<(start + text.count), .link(url))
    } else if let at = token.firstIndex(of: 0x40),
      let email = InlineParser.scanEmailAutolink(token, at: at, available: at)
    {
      link = InlineSpan((start + email.start)..<(start + email.end), .link(email.url))
    } else {
      return nil
    }
    let linked = content.withPreservedLineMetadata(
      text: content.text, spans: content.spans + [link], block: content.block)
    guard linked.spans.contains(link) else { return nil }
    return InputRuleResult(content: linked, caretOffset: end + 1)
  }

  public static func inline(_ content: LineContent, typedAt offset: Int) -> InputRuleResult? {
    inline(content, typedAt: offset, emojiTable: .standard)
  }

  public static func inline(
    _ content: LineContent, typedAt offset: Int, emojiTable: EmojiShortcodeTable
  ) -> InputRuleResult? {
    guard !content.block.kind.isVerbatim, !content.isAutomaticFormattingDisabled,
      offset > 0, offset <= content.length
    else { return nil }
    let typed = content.text[offset - 1]
    if typed == 0x20 || typed == 0x3000, let linked = linkify(content, before: offset - 1) {
      return linked
    }
    if typed == 0x3A, let replaced = emojiShortcode(content, typedAt: offset, table: emojiTable) {
      return replaced
    }
    let end: Int
    switch typed {
    case 0x60, 0x29:
      end = offset
    case 0x2A, 0x5F, 0x7E:
      return nil
    default:
      let triggerStart: Int
      if UTF16.isTrailSurrogate(typed), offset >= 2, UTF16.isLeadSurrogate(content.text[offset - 2])
      {
        triggerStart = offset - 2
      } else {
        triggerStart = offset - 1
      }
      guard triggerStart >= 1, [0x2A, 0x5F, 0x7E].contains(content.text[triggerStart - 1]) else {
        return nil
      }
      end = triggerStart
    }
    return closing(content, end: end, caret: offset)
  }

  public static func emojiShortcode(
    _ content: LineContent, typedAt offset: Int, table: EmojiShortcodeTable
  ) -> InputRuleResult? {
    guard !content.block.kind.isVerbatim, !content.isAutomaticFormattingDisabled,
      offset >= 3, offset <= content.length, content.text[offset - 1] == 0x3A
    else { return nil }
    let closeIndex = offset - 1
    let minOpenIndex = max(0, closeIndex - 41)
    var index = closeIndex - 1
    var openIndex: Int?
    while index >= minOpenIndex {
      let unit = content.text[index]
      if unit == 0x3A {
        openIndex = index
        break
      }
      guard isEmojiShortcodeUnit(unit) else { return nil }
      index -= 1
    }
    guard let open = openIndex else { return nil }
    let nameStart = open + 1
    let nameLength = closeIndex - nameStart
    guard (1...40).contains(nameLength) else { return nil }
    guard isEmojiShortcodeBoundary(before: open, in: content.text) else { return nil }
    let range = open..<offset
    let isProtected = content.spans.contains { span in
      span.style.isContainer && span.range.overlaps(range)
    }
    if isProtected || hasUnclosedInlineCode(before: open, in: content) { return nil }
    let name = String(decoding: content.text[nameStart..<closeIndex], as: UTF16.self)
    guard let emoji = table.emoji(for: name) else { return nil }
    let emojiUnits = Array(emoji.utf16)
    let coveredStyles = Set(
      content.spans.compactMap { span -> InlineStyle? in
        span.range.lowerBound <= open && offset <= span.range.upperBound ? span.style : nil
      })
    var updated = content
    updated.replace(range, with: emojiUnits, styles: coveredStyles.isEmpty ? nil : coveredStyles)
    return InputRuleResult(content: updated, caretOffset: open + emojiUnits.count)
  }

  public static func pending(_ content: LineContent, at caret: Int) -> InputRuleResult? {
    guard !content.block.kind.isVerbatim, !content.isAutomaticFormattingDisabled,
      caret > 0, caret <= content.length
    else { return nil }
    if let linked = linkify(content, before: caret) {
      return InputRuleResult(content: linked.content, caretOffset: caret)
    }
    guard [0x2A, 0x5F, 0x7E].contains(content.text[caret - 1]) else { return nil }
    return closing(content, end: caret, caret: caret)
  }

  static func closing(_ content: LineContent, end: Int, caret offset: Int) -> InputRuleResult? {
    if content.spans.contains(where: { $0.range.lowerBound < end && end < $0.range.upperBound }) {
      return nil
    }
    let lastSeparator =
      content.text[..<end].lastIndex(of: TableSyntax.separator).map { $0 + 1 } ?? 0
    let segmentStart = max(
      lastSeparator, content.spans.map(\.range.upperBound).filter { $0 <= end }.max() ?? 0)
    let text = content.text
    var k = end - 2
    while k >= segmentStart {
      let unit = text[k]
      let isOpener = unit == 0x2A || unit == 0x5F || unit == 0x7E || unit == 0x60 || unit == 0x5B
      if isOpener, k == segmentStart || text[k - 1] != unit {
        let previous: UInt16? = k > 0 ? text[k - 1] : nil
        let blockedUnderscore =
          unit == 0x5F && previous.map { CharacterClass.isAlphanumeric($0) } == true
        if !blockedUnderscore {
          let suffix = Array(text[k..<end])
          let parsed = InlineParser.parse(suffix)
          let spans = InlinePrinter.canonicalSpans(parsed.spans, text: parsed.text)
          if parsed.text.count < suffix.count,
            spans.contains(where: { $0.range == 0..<parsed.text.count })
          {
            var updated = content
            updated.replace(k..<end, with: [], styles: nil)
            let before = updated.slice(0..<k)
            let after = updated.slice(k..<updated.length)
            var merged = before.withBlock(content.block)
            merged.append(
              LineContent(
                text: parsed.text, spans: spans, linkReferences: parsed.linkReferences,
                inlineDelimiters: parsed.inlineDelimiters, inlineSources: parsed.inlineSources,
                inlineLinkFormats: parsed.inlineLinkFormats))
            merged.append(after)
            let removed = suffix.count - parsed.text.count
            var result = merged.withBlock(content.block)
            result.hasLeadingBOM = content.hasLeadingBOM
            result.originalLineEnding = content.originalLineEnding
            return InputRuleResult(content: result, caretOffset: offset - removed)
          }
        }
      }
      k -= 1
    }
    return nil
  }

  private static func isEmojiShortcodeUnit(_ unit: UInt16) -> Bool {
    CharacterClass.isAlphanumeric(unit) || unit == 0x5F || unit == 0x2B || unit == 0x2D
  }

  private static func isEmojiShortcodeBoundary(before open: Int, in text: [UInt16]) -> Bool {
    if open == 0 { return true }
    let prev = text[open - 1]
    if CharacterClass.isWhitespace(prev) || CharacterClass.isCJK(prev) || prev == 0xFE0F {
      return true
    }
    if UTF16.isTrailSurrogate(prev) {
      guard open >= 2, UTF16.isLeadSurrogate(text[open - 2]) else { return false }
      let lead = UInt32(text[open - 2])
      let trail = UInt32(prev)
      let codePoint = 0x10000 + ((lead - 0xD800) << 10) + (trail - 0xDC00)
      guard let scalar = Unicode.Scalar(codePoint) else { return false }
      return scalar.properties.isEmojiPresentation || scalar.properties.isEmoji
        || (0x20000...0x323AF).contains(codePoint)
    }
    guard !UTF16.isLeadSurrogate(prev), let scalar = Unicode.Scalar(prev) else { return false }
    if scalar.properties.isEmojiPresentation { return true }
    switch scalar.properties.generalCategory {
    case .openPunctuation, .initialPunctuation:
      return true
    default:
      return false
    }
  }

  private static func hasUnclosedInlineCode(before open: Int, in content: LineContent) -> Bool {
    let text = content.text
    let segmentStart =
      text[..<open].lastIndex(of: TableSyntax.separator).map { $0 + 1 } ?? 0
    var openBacktickCount: Int?
    var index = segmentStart
    while index < open {
      if let span = content.spans.first(where: {
        $0.style == .code && $0.range.lowerBound <= index && index < $0.range.upperBound
      }) {
        index = span.range.upperBound
        continue
      }
      if openBacktickCount == nil, text[index] == 0x5C, index + 1 < open, text[index + 1] == 0x60 {
        index += 2
        continue
      }
      if text[index] == 0x60 {
        let start = index
        while index < open, text[index] == 0x60 {
          index += 1
        }
        let count = index - start
        if let active = openBacktickCount {
          if count == active { openBacktickCount = nil }
        } else {
          openBacktickCount = count
        }
        continue
      }
      index += 1
    }
    return openBacktickCount != nil
  }
}
