public struct FrontmatterBlock: Equatable, Sendable {
  public var lineRange: Range<Int>
  public var rawBody: String
  public var properties: [String: String]
  public var tags: [String]

  public init(
    lineRange: Range<Int>,
    rawBody: String,
    properties: [String: String],
    tags: [String]
  ) {
    self.lineRange = lineRange
    self.rawBody = rawBody
    self.properties = properties
    self.tags = tags
  }

  public static func parse(lines: [String]) -> FrontmatterBlock? {
    guard let firstLine = lines.first, isOpeningDelimiter(firstLine) else {
      return nil
    }

    guard let closingIndex = (1..<lines.count).first(where: { isClosingDelimiter(lines[$0]) })
    else {
      return nil
    }

    let bodyLines = Array(lines[1..<closingIndex])
    let rawBody = bodyLines.joined(separator: "\n")
    let (properties, tags, hasTopLevelKey) = parseBody(lines: bodyLines)
    guard hasTopLevelKey else {
      return nil
    }

    return FrontmatterBlock(
      lineRange: 0..<(closingIndex + 1),
      rawBody: rawBody,
      properties: properties,
      tags: tags
    )
  }

  static func closingLineIndex(in allUnits: [[UInt16]]) -> Int? {
    guard allUnits.count >= 3, isOpeningDelimiter(allUnits[0]) else {
      return nil
    }
    guard
      let closingIndex = (1..<allUnits.count).first(where: { isClosingDelimiter(allUnits[$0]) })
    else {
      return nil
    }
    guard (1..<closingIndex).contains(where: { isTopLevelKeyLine(allUnits[$0]) }) else {
      return nil
    }
    return closingIndex
  }

  static func isOpeningDelimiter(_ units: [UInt16]) -> Bool {
    var start = 0
    if units.first == 0xFEFF {
      start = 1
    }
    let trimmed = stripTrailingHorizontalWhitespace(units[start...])
    return trimmed.count == 3 && trimmed.allSatisfy { $0 == 0x2D }
  }

  static func isClosingDelimiter(_ units: [UInt16]) -> Bool {
    let trimmed = stripTrailingHorizontalWhitespace(units[...])
    guard trimmed.count == 3 else {
      return false
    }
    return trimmed.allSatisfy { $0 == 0x2D } || trimmed.allSatisfy { $0 == 0x2E }
  }

  static func isTopLevelKeyLine(_ units: [UInt16]) -> Bool {
    let line = stripTrailingHorizontalWhitespace(units[...])
    guard let first = line.first else {
      return false
    }
    if first == 0x20 || first == 0x09 || first == 0x23 {
      return false
    }
    guard let colonIndex = line.firstIndex(of: 0x3A) else {
      return false
    }
    let afterColon = line.index(after: colonIndex)
    if afterColon < line.endIndex {
      let nextUnit = line[afterColon]
      if nextUnit != 0x20 && nextUnit != 0x09 {
        return false
      }
    }
    let key = trimHorizontalWhitespace(line[..<colonIndex])
    guard let keyFirst = key.first, keyFirst != 0x2D else {
      return false
    }
    return true
  }

  public static func extractInlineTags(from text: String) -> [String] {
    var tags: [String] = []
    var index = text.startIndex
    var previous: Character?

    while index < text.endIndex {
      let current = text[index]
      if current == "#", isTagBoundary(previous) {
        let start = text.index(after: index)
        var end = start
        while end < text.endIndex, isTagCharacter(text[end]) {
          end = text.index(after: end)
        }
        let candidate = String(text[start..<end])
        if isValidTag(candidate) {
          tags.append(candidate)
        }
        if end > start {
          previous = text[text.index(before: end)]
          index = end
          continue
        }
      }
      previous = current
      index = text.index(after: index)
    }

    return tags
  }

  private static func isOpeningDelimiter(_ line: String) -> Bool {
    var content = Substring(line)
    if content.first == "\u{FEFF}" {
      content = content.dropFirst()
    }
    return stripTrailingHorizontalWhitespace(content) == "---"
  }

  private static func isClosingDelimiter(_ line: String) -> Bool {
    let trimmed = stripTrailingHorizontalWhitespace(Substring(line))
    return trimmed == "---" || trimmed == "..."
  }

  private static func stripTrailingHorizontalWhitespace(_ substring: Substring) -> Substring {
    var end = substring.endIndex
    while end > substring.startIndex {
      let before = substring.index(before: end)
      let ch = substring[before]
      if ch == " " || ch == "\t" || ch == "\r" {
        end = before
      } else {
        break
      }
    }
    return substring[..<end]
  }

  private static func trimHorizontalWhitespace(_ substring: Substring) -> Substring {
    var start = substring.startIndex
    while start < substring.endIndex {
      let ch = substring[start]
      if ch == " " || ch == "\t" || ch == "\r" {
        start = substring.index(after: start)
      } else {
        break
      }
    }
    return stripTrailingHorizontalWhitespace(substring[start...])
  }

  private static func stripTrailingHorizontalWhitespace(_ units: ArraySlice<UInt16>)
    -> ArraySlice<UInt16>
  {
    var end = units.endIndex
    while end > units.startIndex {
      let before = units.index(before: end)
      let ch = units[before]
      if ch == 0x20 || ch == 0x09 || ch == 0x0D {
        end = before
      } else {
        break
      }
    }
    return units[..<end]
  }

  private static func trimHorizontalWhitespace(_ units: ArraySlice<UInt16>) -> ArraySlice<UInt16> {
    var start = units.startIndex
    while start < units.endIndex {
      let ch = units[start]
      if ch == 0x20 || ch == 0x09 || ch == 0x0D {
        start = units.index(after: start)
      } else {
        break
      }
    }
    return stripTrailingHorizontalWhitespace(units[start...])
  }

  private static func parseBody(lines: [String]) -> ([String: String], [String], Bool) {
    var properties: [String: String] = [:]
    var tags: [String] = []
    var isCollectingTagList = false
    var hasTopLevelKey = false

    for rawLine in lines {
      let line = stripTrailingHorizontalWhitespace(Substring(rawLine))
      let trimmed = trimHorizontalWhitespace(line)

      if trimmed.isEmpty || trimmed.first == "#" {
        continue
      }

      let isIndented = line.first == " " || line.first == "\t"

      if isCollectingTagList {
        if let item = parseBlockListItem(trimmed) {
          if let normalized = normalizeTagValue(item) {
            tags.append(normalized)
          }
          continue
        }
        if isIndented {
          continue
        }
        isCollectingTagList = false
      }

      if isIndented {
        continue
      }

      guard let (key, value) = parseTopLevelPair(line) else {
        continue
      }
      hasTopLevelKey = true

      let isTagKey = key.lowercased() == "tags" || key.lowercased() == "tag"
      if isTagKey {
        if value.isEmpty {
          isCollectingTagList = true
        } else {
          tags.append(contentsOf: parseInlineTagValues(value))
          properties[key] = unquote(value)
        }
      } else if !value.isEmpty {
        properties[key] = unquote(value)
      }
    }

    return (properties, tags, hasTopLevelKey)
  }

  private static func parseTopLevelPair(_ line: Substring) -> (String, String)? {
    guard let colonIndex = line.firstIndex(of: ":") else {
      return nil
    }
    let afterColon = line.index(after: colonIndex)
    if afterColon < line.endIndex {
      let nextChar = line[afterColon]
      if nextChar != " " && nextChar != "\t" {
        return nil
      }
    }

    let key = String(trimHorizontalWhitespace(line[..<colonIndex]))
    guard !key.isEmpty, key.first != "-" else {
      return nil
    }
    let value = String(trimHorizontalWhitespace(line[afterColon...]))
    return (key, value)
  }

  private static func parseBlockListItem(_ trimmedLine: Substring) -> String? {
    guard trimmedLine.first == "-" else {
      return nil
    }
    let rest = trimmedLine.dropFirst()
    guard rest.isEmpty || rest.first == " " || rest.first == "\t" else {
      return nil
    }
    return String(trimHorizontalWhitespace(rest))
  }

  private static func parseInlineTagValues(_ rawValue: String) -> [String] {
    let trimmed = trimHorizontalWhitespace(Substring(rawValue))
    let inner: Substring
    if trimmed.first == "[", trimmed.last == "]", trimmed.count >= 2 {
      inner = trimmed.dropFirst().dropLast()
    } else {
      inner = trimmed
    }

    return inner.split(separator: ",").compactMap { element in
      normalizeTagValue(String(trimHorizontalWhitespace(element)))
    }
  }

  private static func normalizeTagValue(_ raw: String) -> String? {
    var value = unquote(raw)
    if value.first == "#" {
      value = String(value.dropFirst())
    }
    let cleaned = String(trimHorizontalWhitespace(Substring(value)))
    return cleaned.isEmpty ? nil : cleaned
  }

  private static func unquote(_ value: String) -> String {
    guard value.count >= 2 else {
      return value
    }
    if (value.first == "\"" && value.last == "\"") || (value.first == "'" && value.last == "'") {
      return String(value.dropFirst().dropLast())
    }
    return value
  }

  private static func isTagBoundary(_ previous: Character?) -> Bool {
    guard let previous else {
      return true
    }
    return previous.isWhitespace
  }

  private static func isTagCharacter(_ character: Character) -> Bool {
    character.isLetter || character.isNumber || character == "_" || character == "-"
      || character == "/"
  }

  private static func isValidTag(_ candidate: String) -> Bool {
    guard !candidate.isEmpty, candidate.first != "/", candidate.last != "/",
      !candidate.contains("//")
    else {
      return false
    }
    let hasNonNumber = candidate.contains { !$0.isNumber }
    let hasWordCharacter = candidate.contains { $0.isLetter || $0.isNumber || $0 == "_" }
    return hasNonNumber && hasWordCharacter
  }
}
