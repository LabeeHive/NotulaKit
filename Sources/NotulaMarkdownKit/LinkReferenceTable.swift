import Foundation
import NotulaKit

struct LinkReferenceTable: Sendable {
  enum DefinitionLineState: Equatable {
    case resets
    case list(quote: Int)
    case paragraph(quote: Int)
    case definitionCandidate
  }

  private struct Definition: Sendable {
    let destination: String
    let title: String?
  }

  static let empty = LinkReferenceTable()

  var isEmpty: Bool { definitions.isEmpty }

  private let definitions: [String: Definition]
  private let definitionLines: Set<Int>

  init() {
    definitions = [:]
    definitionLines = []
  }

  private init(definitions: [String: Definition], definitionLines: Set<Int>) {
    self.definitions = definitions
    self.definitionLines = definitionLines
  }

  func resolve(for label: ArraySlice<UInt16>) -> (destination: String, title: String?)? {
    guard !definitions.isEmpty, let normalized = Self.normalizeLabel(label),
      let definition = definitions[normalized]
    else { return nil }
    return (definition.destination, definition.title)
  }

  func isDefinitionLine(_ index: Int) -> Bool {
    definitionLines.contains(index)
  }

  func merging(fallback other: LinkReferenceTable) -> LinkReferenceTable {
    guard !other.definitions.isEmpty else { return self }
    if definitions.isEmpty {
      return LinkReferenceTable(definitions: other.definitions, definitionLines: definitionLines)
    }
    var merged = definitions
    for (label, definition) in other.definitions where merged[label] == nil {
      merged[label] = definition
    }
    return LinkReferenceTable(definitions: merged, definitionLines: definitionLines)
  }

  static func collect(_ lines: [[UInt16]]) -> LinkReferenceTable {
    guard lines.contains(where: mayContainReferenceDefinition) else { return .empty }
    var fence: FenceContext?
    var fenceListColumn: Int?
    var openParagraphQuote: Int?
    var definitions: [String: Definition] = [:]
    var definitionLines: Set<Int> = []
    for (index, units) in lines.enumerated() {
      var syntax = BlockSyntax.parse(
        units, fence: fence, continuingParagraphIn: nil, listFenceColumn: fenceListColumn)
      if let open = fence, syntax.quote < open.quote {
        fence = nil
        fenceListColumn = nil
        syntax = BlockSyntax.parse(units, fence: nil, continuingParagraphIn: nil)
      }
      if fence != nil, syntax.kind != .code {
        let isClosingFence: Bool
        if case .fence = syntax.kind {
          isClosingFence = !syntax.isFenceOpen
        } else {
          isClosingFence = false
        }
        if !isClosingFence {
          fence = nil
          fenceListColumn = nil
        }
      }
      if case .fence(let marker) = syntax.kind {
        openParagraphQuote = nil
        if fence == nil, syntax.isFenceOpen, let unit = marker.utf16.first {
          fence = FenceContext(
            unit: unit, length: marker.utf16.count, quote: syntax.quote,
            indent: syntax.leadingSpaces)
          fenceListColumn = syntax.contentColumn > 0 ? syntax.contentColumn : nil
        } else {
          fence = nil
          fenceListColumn = nil
        }
        continue
      }
      if fence != nil {
        openParagraphQuote = nil
        continue
      }
      if syntax.kind.isList {
        let hasContent =
          syntax.kind.task != nil || syntax.content.contains { $0 != 0x20 && $0 != 0x09 }
        openParagraphQuote = hasContent ? syntax.quote : nil
        continue
      }
      guard syntax.kind == .paragraph else {
        openParagraphQuote = nil
        continue
      }
      let hasContent = syntax.content.contains { $0 != 0x20 && $0 != 0x09 }
      if !hasContent || BlockSyntax.startsInterruptingHTMLBlock(syntax.content) {
        openParagraphQuote = nil
        continue
      }
      if let openQuote = openParagraphQuote, syntax.quote <= openQuote {
        continue
      }
      if let (label, definition) = parseDefinition(syntax.content) {
        openParagraphQuote = nil
        definitionLines.insert(index)
        if definitions[label] == nil {
          definitions[label] = definition
        }
      } else {
        openParagraphQuote = syntax.quote
      }
    }
    if definitions.isEmpty { return .empty }
    return LinkReferenceTable(definitions: definitions, definitionLines: definitionLines)
  }

  static func collect(contents: [LineContent]) -> LinkReferenceTable {
    collect(lines: contents)
  }

  static func collect(paragraphs: [Paragraph]) -> LinkReferenceTable {
    collect(lines: paragraphs.lazy.map(\.content))
  }

  static func definitionLineState(for line: LineContent) -> DefinitionLineState {
    if line.isAutomaticFormattingDisabled {
      return .resets
    }
    let block = line.block
    if block.kind.isList {
      let hasContent =
        block.kind.task != nil || line.text.contains { $0 != 0x20 && $0 != 0x09 }
      return hasContent ? .list(quote: block.quote) : .resets
    }
    guard block.kind == .paragraph else {
      return .resets
    }
    if block.isListContinuation {
      let hasContent = line.text.contains { $0 != 0x20 && $0 != 0x09 }
      return hasContent ? .list(quote: block.quote) : .resets
    }
    guard hasParagraphContent(line), !startsInterruptingHTMLBlock(line) else {
      return .resets
    }
    if parseDefinitionCandidate(for: line) != nil {
      return .definitionCandidate
    }
    return .paragraph(quote: block.quote)
  }

  static func plainDefinitionCandidate(for line: LineContent) -> [UInt16]? {
    guard line.spans.isEmpty else { return nil }
    let units: [UInt16]
    if line.inlineSources.isEmpty {
      units = line.text
    } else {
      units = InlinePrinter.print(
        text: line.text, spans: [], escaping: .minimal, italic: .asterisk,
        inlineSources: line.inlineSources)
    }
    guard mayContainReferenceDefinition(units), parseDefinition(units) != nil else { return nil }
    return units
  }

  static func normalizeLabel(_ raw: ArraySlice<UInt16>) -> String? {
    var collapsed: [UInt16] = []
    collapsed.reserveCapacity(raw.count)
    var isInWhitespace = true
    var isASCIIOnly = true
    for unit in raw {
      if unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D {
        if !isInWhitespace {
          collapsed.append(0x20)
          isInWhitespace = true
        }
      } else {
        if unit >= 0x80 { isASCIIOnly = false }
        collapsed.append(unit)
        isInWhitespace = false
      }
    }
    if collapsed.last == 0x20 { collapsed.removeLast() }
    guard !collapsed.isEmpty else { return nil }
    if isASCIIOnly {
      for index in collapsed.indices where (0x41...0x5A).contains(collapsed[index]) {
        collapsed[index] += 0x20
      }
      return String(decoding: collapsed, as: UTF16.self)
    }
    return unicodeCaseFold(String(decoding: collapsed, as: UTF16.self))
  }

  static func scanTitle(_ units: [UInt16], from start: Int) -> (title: String?, end: Int)? {
    let n = units.count
    guard start < n else { return nil }
    let open = units[start]
    let close: UInt16
    switch open {
    case 0x22: close = 0x22
    case 0x27: close = 0x27
    case 0x28: close = 0x29
    default: return nil
    }
    var i = start + 1
    let contentStart = i
    var decoded: [UInt16]?
    while i < n {
      let unit = units[i]
      if unit == 0x0A || unit == 0x0D { return nil }
      if unit == 0x5C, i + 1 < n, CharacterClass.isASCIIPunctuation(units[i + 1]) {
        if decoded == nil { decoded = Array(units[contentStart..<i]) }
        decoded?.append(units[i + 1])
        i += 2
        continue
      }
      if unit == 0x26, let (entity, end) = CharacterEntityTable.decode(units, from: i),
        entity != [0x0A], entity != [0x0D]
      {
        if decoded == nil { decoded = Array(units[contentStart..<i]) }
        decoded?.append(contentsOf: entity)
        i = end
        continue
      }
      if unit == close {
        let title: String?
        if let decoded {
          title = decoded.isEmpty ? nil : String(decoding: decoded, as: UTF16.self)
        } else if contentStart == i {
          title = nil
        } else {
          title = String(decoding: units[contentStart..<i], as: UTF16.self)
        }
        return (title, i + 1)
      }
      if open == 0x28, unit == 0x28 { return nil }
      decoded?.append(unit)
      i += 1
    }
    return nil
  }

  private static func collect<S: Sequence>(lines: S) -> LinkReferenceTable
  where S.Element == LineContent {
    var openParagraphQuote: Int?
    var definitions: [String: Definition] = [:]
    var definitionLines: Set<Int> = []
    for (index, line) in lines.enumerated() {
      if line.isAutomaticFormattingDisabled {
        openParagraphQuote = nil
        continue
      }
      let block = line.block
      if block.kind.isList {
        let hasContent =
          block.kind.task != nil || line.text.contains { $0 != 0x20 && $0 != 0x09 }
        openParagraphQuote = hasContent ? block.quote : nil
        continue
      }
      guard block.kind == .paragraph else {
        openParagraphQuote = nil
        continue
      }
      if block.isListContinuation {
        let hasContent = line.text.contains { $0 != 0x20 && $0 != 0x09 }
        openParagraphQuote = hasContent ? block.quote : nil
        continue
      }
      guard hasParagraphContent(line), !startsInterruptingHTMLBlock(line) else {
        openParagraphQuote = nil
        continue
      }
      if let openQuote = openParagraphQuote, block.quote <= openQuote {
        continue
      }
      if let (label, definition) = parseDefinitionCandidate(for: line) {
        openParagraphQuote = nil
        definitionLines.insert(index)
        if definitions[label] == nil {
          definitions[label] = definition
        }
      } else {
        openParagraphQuote = block.quote
      }
    }
    if definitions.isEmpty { return .empty }
    return LinkReferenceTable(definitions: definitions, definitionLines: definitionLines)
  }

  private static func hasParagraphContent(_ line: LineContent) -> Bool {
    if let original = line.original {
      if line.block.quote == 0 {
        return original.utf16.contains { $0 != 0x20 && $0 != 0x09 }
      }
      let units = Array(original.utf16)
      let stripped = MarkdownCodec.stripQuotes(units, limit: line.block.quote).rest
      return stripped.contains { $0 != 0x20 && $0 != 0x09 }
    }
    return line.text.contains { $0 != 0x20 && $0 != 0x09 }
  }

  private static func startsInterruptingHTMLBlock(_ line: LineContent) -> Bool {
    if let original = line.original {
      var index = original.utf16.startIndex
      let end = original.utf16.endIndex
      while index < end {
        let unit = original.utf16[index]
        if unit != 0x20 && unit != 0x09 && unit != 0x3E { break }
        index = original.utf16.index(after: index)
      }
      guard index < end, original.utf16[index] == 0x3C else { return false }
      let units = Array(original.utf16)
      let stripped =
        line.block.quote > 0
        ? MarkdownCodec.stripQuotes(units, limit: line.block.quote).rest : units
      return BlockSyntax.startsInterruptingHTMLBlock(stripped)
    }
    guard let firstNonSpace = line.text.first(where: { $0 != 0x20 && $0 != 0x09 }),
      firstNonSpace == 0x3C
    else { return false }
    return BlockSyntax.startsInterruptingHTMLBlock(line.text)
  }

  private static func parseDefinitionCandidate(
    for line: LineContent
  ) -> (label: String, definition: Definition)? {
    if let original = line.original {
      guard mayContainReferenceDefinition(original.utf16) else { return nil }
      let units = Array(original.utf16)
      let candidateUnits =
        line.block.quote > 0
        ? MarkdownCodec.stripQuotes(units, limit: line.block.quote).rest : units
      guard mayContainReferenceDefinition(candidateUnits) else { return nil }
      return parseDefinition(candidateUnits)
    }
    if line.spans.isEmpty {
      if line.inlineSources.isEmpty {
        guard mayContainReferenceDefinition(line.text) else { return nil }
        return parseDefinition(line.text)
      }
      let candidateUnits = InlinePrinter.print(
        text: line.text, spans: [], escaping: .minimal, italic: .asterisk,
        inlineSources: line.inlineSources)
      guard mayContainReferenceDefinition(candidateUnits) else { return nil }
      return parseDefinition(candidateUnits)
    }
    var leading = 0
    while leading < line.text.count, leading < 3, line.text[leading] == 0x20 { leading += 1 }
    guard leading < line.text.count else { return nil }
    if line.spans.contains(where: { span in
      guard span.range.lowerBound <= leading, leading < span.range.upperBound else { return false }
      if case .link = span.style { return false }
      return true
    }) {
      return nil
    }
    let hasPotentialBracket =
      line.text[leading] == 0x5B
      || line.spans.contains(where: { span in
        if case .link = span.style {
          return span.range.lowerBound == leading
        }
        return false
      })
    guard hasPotentialBracket else { return nil }
    let candidateUnits =
      MarkdownLine.printBody(line)
      ?? InlinePrinter.print(text: line.text, spans: [], escaping: .everything, italic: .asterisk)
    guard mayContainReferenceDefinition(candidateUnits) else { return nil }
    return parseDefinition(candidateUnits)
  }

  private static func mayContainReferenceDefinition(_ units: String.UTF16View) -> Bool {
    var index = units.startIndex
    let end = units.endIndex
    while index < end {
      let unit = units[index]
      if unit != 0x20 && unit != 0x09 && unit != 0x3E { break }
      index = units.index(after: index)
    }
    guard index < end, units[index] == 0x5B else { return false }
    index = units.index(after: index)
    while index < end {
      let next = units.index(after: index)
      if next < end, units[index] == 0x5D, units[next] == 0x3A { return true }
      index = next
    }
    return false
  }

  private static func unicodeCaseFold(_ string: String) -> String {
    var result = ""
    result.reserveCapacity(string.utf8.count)
    for scalar in string.unicodeScalars {
      switch scalar.value {
      case 0x00DF, 0x1E9E:
        result.append("ss")
      case 0x0130:
        result.append("i\u{0307}")
      case 0xFB00:
        result.append("ff")
      case 0xFB01:
        result.append("fi")
      case 0xFB02:
        result.append("fl")
      case 0xFB03:
        result.append("ffi")
      case 0xFB04:
        result.append("ffl")
      case 0xFB05, 0xFB06:
        result.append("st")
      default:
        let folded = String(scalar).folding(options: .caseInsensitive, locale: nil)
        result.append(folded.lowercased())
      }
    }
    return result
  }

  private static func mayContainReferenceDefinition(_ units: [UInt16]) -> Bool {
    var i = 0
    let n = units.count
    while i < n, units[i] == 0x20 || units[i] == 0x09 || units[i] == 0x3E { i += 1 }
    guard i < n, units[i] == 0x5B else { return false }
    i += 1
    while i + 1 < n {
      if units[i] == 0x5D, units[i + 1] == 0x3A { return true }
      i += 1
    }
    return false
  }

  private static func parseDefinition(_ units: [UInt16]) -> (
    label: String, definition: Definition
  )? {
    let n = units.count
    var i = 0
    while i < n, i < 3, units[i] == 0x20 { i += 1 }
    guard i < n, units[i] == 0x5B else { return nil }
    i += 1
    let labelStart = i
    var labelLength = 0
    while i < n {
      let unit = units[i]
      if unit == 0x5C, i + 1 < n {
        i += 2
        labelLength += 2
        if labelLength > 999 { return nil }
        continue
      }
      if unit == 0x5B { return nil }
      if unit == 0x5D { break }
      i += 1
      labelLength += 1
      if labelLength > 999 { return nil }
    }
    guard i + 1 < n, units[i] == 0x5D, units[i + 1] == 0x3A else { return nil }
    if labelStart < i, units[labelStart] == 0x5E {
      let footnoteID = String(decoding: units[(labelStart + 1)..<i], as: UTF16.self)
      if FootnoteReference.isValidIdentifier(footnoteID) {
        return nil
      }
    }
    guard let normalizedLabel = normalizeLabel(units[labelStart..<i]) else { return nil }
    i += 2
    while i < n, units[i] == 0x20 || units[i] == 0x09 { i += 1 }
    guard i < n else { return nil }
    guard let (destination, afterDestination) = scanDestination(units, from: i) else { return nil }
    i = afterDestination
    let whitespaceStart = i
    while i < n, units[i] == 0x20 || units[i] == 0x09 { i += 1 }
    if i == n {
      return (normalizedLabel, Definition(destination: destination, title: nil))
    }
    guard i > whitespaceStart else { return nil }
    guard let (title, afterTitle) = scanTitle(units, from: i) else { return nil }
    i = afterTitle
    while i < n, units[i] == 0x20 || units[i] == 0x09 { i += 1 }
    guard i == n else { return nil }
    return (normalizedLabel, Definition(destination: destination, title: title))
  }

  private static func scanDestination(_ units: [UInt16], from start: Int) -> (String, Int)? {
    let n = units.count
    guard start < n else { return nil }
    if units[start] == 0x3C {
      var i = start + 1
      var decoded: [UInt16] = []
      while i < n {
        let unit = units[i]
        if unit == 0x3E {
          return (String(decoding: decoded, as: UTF16.self), i + 1)
        }
        if unit == 0x3C || unit == 0x0A || unit == 0x0D { return nil }
        if unit == 0x5C, i + 1 < n, CharacterClass.isASCIIPunctuation(units[i + 1]) {
          decoded.append(units[i + 1])
          i += 2
          continue
        }
        if unit == 0x26, let (entity, end) = CharacterEntityTable.decode(units, from: i),
          entity != [0x0A], entity != [0x0D]
        {
          decoded.append(contentsOf: entity)
          i = end
          continue
        }
        decoded.append(unit)
        i += 1
      }
      return nil
    }
    var i = start
    var depth = 0
    var decoded: [UInt16] = []
    while i < n {
      let unit = units[i]
      if unit == 0x20 || unit == 0x09 { break }
      if unit < 0x20 || unit == 0x7F { return nil }
      if unit == 0x5C, i + 1 < n, CharacterClass.isASCIIPunctuation(units[i + 1]) {
        decoded.append(units[i + 1])
        i += 2
        continue
      }
      if unit == 0x26, let (entity, end) = CharacterEntityTable.decode(units, from: i),
        entity != [0x0A], entity != [0x0D]
      {
        decoded.append(contentsOf: entity)
        i = end
        continue
      }
      if unit == 0x28 { depth += 1 }
      if unit == 0x29 {
        if depth == 0 { return nil }
        depth -= 1
      }
      decoded.append(unit)
      i += 1
    }
    guard i > start, depth == 0 else { return nil }
    return (String(decoding: decoded, as: UTF16.self), i)
  }
}
