import Foundation

public enum EditorTabularTextParser {
  // MARK: - Nested types

  private struct ParsedRecord {
    var fields: [String]
    var quotedFieldFlags: [Bool]
  }

  // MARK: - Public methods

  public static func parse(_ text: String, insideTable: Bool) -> EditorParsedTabularText? {
    let hasTab = text.contains("\t")
    let hasComma = hasTab ? false : text.contains(",")
    guard hasTab || hasComma else {
      return nil
    }
    guard hasNonWhitespaceScalar(text) else {
      return nil
    }
    guard !isMarkdownPipeTable(text) else {
      return nil
    }

    if hasTab {
      return parseTSV(text, insideTable: insideTable)
    }

    return parseCSV(text, insideTable: insideTable)
  }

  public static func parseDelimited(_ text: String, delimiter: Character) -> [[String]] {
    let parsed = parseDelimitedRecords(
      text, delimiter: delimiter, requiresUniformColumns: false)
    return parsed?.map(\.fields) ?? []
  }

  public static func isMarkdownPipeTable(_ text: String) -> Bool {
    guard let firstTwo = firstTwoNonEmptyLines(in: text) else { return false }
    guard firstTwo.first.contains("|") else { return false }
    return isMarkdownTableDelimiterLine(firstTwo.second)
  }

  // MARK: - Private methods

  private static func parseTSV(_ text: String, insideTable: Bool) -> EditorParsedTabularText? {
    guard
      let rawRecords = parseDelimitedRecords(
        text, delimiter: "\t", requiresUniformColumns: false)
    else { return nil }
    let records = trimTrailingEmptyRecords(rawRecords)
    guard !records.isEmpty else { return nil }

    let rows = records.map(\.fields)
    let maxColumns = rows.map(\.count).max() ?? 0
    if insideTable {
      let isValidInsideTable =
        (rows.count >= 1 && maxColumns >= 2) || (rows.count >= 2 && maxColumns >= 1)
      guard isValidInsideTable else { return nil }
      return EditorParsedTabularText(
        format: .tsv,
        rows: padToRectangle(rows, columnCount: maxColumns)
      )
    }

    let multiColumnRowCount = rows.filter { $0.count >= 2 }.count
    guard rows.count >= 2, maxColumns >= 2, multiColumnRowCount >= 2 else {
      return nil
    }
    return EditorParsedTabularText(
      format: .tsv,
      rows: padToRectangle(rows, columnCount: maxColumns)
    )
  }

  private static func parseCSV(_ text: String, insideTable: Bool) -> EditorParsedTabularText? {
    guard
      let rawRecords = parseDelimitedRecords(
        text, delimiter: ",", requiresUniformColumns: true)
    else { return nil }
    let records = trimTrailingEmptyRecords(rawRecords)
    guard !records.isEmpty else { return nil }

    let rows = records.map(\.fields)
    let maxColumns = rows.map(\.count).max() ?? 0
    guard maxColumns >= 2 else { return nil }

    let isUniform = rows.allSatisfy { $0.count == maxColumns }
    if rows.count >= 2 && isUniform {
      return EditorParsedTabularText(
        format: .csv,
        rows: padToRectangle(rows, columnCount: maxColumns)
      )
    }

    if insideTable, records.count == 1, isExplicitSingleRowCSV(records[0]) {
      return EditorParsedTabularText(
        format: .csv,
        rows: padToRectangle(rows, columnCount: maxColumns)
      )
    }

    return nil
  }

  private static func isExplicitSingleRowCSV(_ record: ParsedRecord) -> Bool {
    guard record.fields.count >= 2 else { return false }
    let hasQuotedField = record.quotedFieldFlags.contains(true)
    guard hasQuotedField else { return false }
    return record.fields.allSatisfy { field in
      field.trimmingCharacters(in: .whitespacesAndNewlines).count <= 40
    }
  }

  private static func parseDelimitedRecords(
    _ text: String,
    delimiter: Character,
    requiresUniformColumns: Bool
  ) -> [ParsedRecord]? {
    let scalars = text.unicodeScalars
    let delimiterScalars = Array(String(delimiter).unicodeScalars)
    guard !delimiterScalars.isEmpty else { return [] }
    let singleDelimiterScalar = delimiterScalars.count == 1 ? delimiterScalars[0] : nil

    var records: [ParsedRecord] = []
    var currentFields: [String] = []
    var currentQuotedFlags: [Bool] = []
    var currentField = String.UnicodeScalarView()
    var isInsideQuotes = false
    var isAtFieldStart = true
    var isCurrentFieldQuoted = false
    var isCurrentFieldCleanlyQuoted = false
    var expectedColumnCount: Int?
    var hasSeenBlankRecord = false
    var index = scalars.startIndex

    func finishField() {
      currentFields.append(String(currentField))
      currentQuotedFlags.append(isCurrentFieldQuoted && isCurrentFieldCleanlyQuoted)
      currentField = String.UnicodeScalarView()
      isAtFieldStart = true
      isCurrentFieldQuoted = false
      isCurrentFieldCleanlyQuoted = false
    }

    func finishRecord() -> Bool {
      finishField()
      let record = ParsedRecord(fields: currentFields, quotedFieldFlags: currentQuotedFlags)
      currentFields = []
      currentQuotedFlags = []

      if requiresUniformColumns {
        let isTrailingBlankCandidate = record.fields.count == 1 && record.fields[0].isEmpty
        if let expected = expectedColumnCount {
          if record.fields.count == expected {
            if hasSeenBlankRecord {
              return false
            }
          } else if isTrailingBlankCandidate {
            hasSeenBlankRecord = true
          } else {
            return false
          }
        } else {
          if record.fields.count < 2 {
            return false
          }
          expectedColumnCount = record.fields.count
        }
      }

      records.append(record)
      return true
    }

    while index < scalars.endIndex {
      let scalar = scalars[index]

      if isInsideQuotes {
        if scalar == "\"" {
          let next = scalars.index(after: index)
          if next < scalars.endIndex, scalars[next] == "\"" {
            currentField.append("\"")
            index = scalars.index(after: next)
            continue
          }
          isInsideQuotes = false
          isCurrentFieldCleanlyQuoted = true
          index = next
          continue
        }
        if scalar == "\r" {
          currentField.append("\n")
          let next = scalars.index(after: index)
          if next < scalars.endIndex, scalars[next] == "\n" {
            index = scalars.index(after: next)
            continue
          }
          index = next
          continue
        }
        currentField.append(scalar)
        index = scalars.index(after: index)
        continue
      }

      if isAtFieldStart, scalar == "\"" {
        isInsideQuotes = true
        isAtFieldStart = false
        isCurrentFieldQuoted = true
        isCurrentFieldCleanlyQuoted = false
        index = scalars.index(after: index)
        continue
      }

      if let singleDelimiterScalar {
        if scalar == singleDelimiterScalar {
          finishField()
          index = scalars.index(after: index)
          continue
        }
      } else if let afterDelimiter = matchDelimiter(
        in: scalars, at: index, delimiterScalars: delimiterScalars)
      {
        finishField()
        index = afterDelimiter
        continue
      }

      if scalar == "\r" {
        guard finishRecord() else { return nil }
        let next = scalars.index(after: index)
        if next < scalars.endIndex, scalars[next] == "\n" {
          index = scalars.index(after: next)
          continue
        }
        index = next
        continue
      }

      if scalar == "\n" {
        guard finishRecord() else { return nil }
        index = scalars.index(after: index)
        continue
      }

      if isCurrentFieldCleanlyQuoted {
        isCurrentFieldCleanlyQuoted = false
      }
      isAtFieldStart = false
      currentField.append(scalar)
      index = scalars.index(after: index)
    }

    if requiresUniformColumns && isInsideQuotes {
      return nil
    }

    if !currentFields.isEmpty || !currentField.isEmpty || !isAtFieldStart {
      guard finishRecord() else { return nil }
    }

    return records
  }

  private static func matchDelimiter(
    in scalars: String.UnicodeScalarView,
    at index: String.UnicodeScalarView.Index,
    delimiterScalars: [Unicode.Scalar]
  ) -> String.UnicodeScalarView.Index? {
    var cursor = index
    for expected in delimiterScalars {
      guard cursor < scalars.endIndex, scalars[cursor] == expected else { return nil }
      cursor = scalars.index(after: cursor)
    }
    return cursor
  }

  private static func trimTrailingEmptyRecords(_ records: [ParsedRecord]) -> [ParsedRecord] {
    var trimmed = records
    while let last = trimmed.last, last.fields.allSatisfy(\.isEmpty) {
      trimmed.removeLast()
    }
    return trimmed
  }

  private static func padToRectangle(_ rows: [[String]], columnCount: Int) -> [[String]] {
    rows.map { row in
      if row.count >= columnCount {
        return row
      }
      return row + Array(repeating: "", count: columnCount - row.count)
    }
  }

  private static func hasNonWhitespaceScalar(_ text: String) -> Bool {
    text.unicodeScalars.contains { !CharacterSet.whitespacesAndNewlines.contains($0) }
  }

  private static func firstTwoNonEmptyLines(in text: String) -> (
    first: Substring, second: Substring
  )? {
    var firstLine: Substring?
    var cursor = text.startIndex
    var lineStart = text.startIndex

    func consumeLine(upTo lineEnd: String.Index) -> (first: Substring, second: Substring)? {
      let trimmed = trimHorizontalWhitespace(text[lineStart..<lineEnd])
      guard !trimmed.isEmpty else { return nil }
      if let first = firstLine {
        return (first, trimmed)
      }
      firstLine = trimmed
      return nil
    }

    while cursor < text.endIndex {
      let character = text[cursor]
      if character == "\n" || character == "\r" || character == "\r\n" {
        if let pair = consumeLine(upTo: cursor) {
          return pair
        }
        cursor = text.index(after: cursor)
        lineStart = cursor
        continue
      }
      cursor = text.index(after: cursor)
    }

    if lineStart < text.endIndex {
      return consumeLine(upTo: text.endIndex)
    }
    return nil
  }

  private static func trimHorizontalWhitespace(_ substring: Substring) -> Substring {
    var start = substring.startIndex
    var end = substring.endIndex
    while start < end, substring[start] == " " || substring[start] == "\t" {
      start = substring.index(after: start)
    }
    while end > start {
      let before = substring.index(before: end)
      guard substring[before] == " " || substring[before] == "\t" else {
        break
      }
      end = before
    }
    return substring[start..<end]
  }

  private static func isMarkdownTableDelimiterLine(_ line: Substring) -> Bool {
    guard line.contains("|"), line.contains("-") else { return false }
    var content = line
    if content.hasPrefix("|") {
      content = content.dropFirst()
    }
    if content.hasSuffix("|") {
      content = content.dropLast()
    }
    let cells = content.split(separator: "|", omittingEmptySubsequences: false)
    guard !cells.isEmpty else { return false }

    for rawCell in cells {
      let cell = trimHorizontalWhitespace(rawCell)
      guard !cell.isEmpty else { return false }
      var core = cell
      if core.hasPrefix(":") {
        core = core.dropFirst()
      }
      if core.hasSuffix(":") {
        core = core.dropLast()
      }
      guard !core.isEmpty, core.allSatisfy({ $0 == "-" }) else {
        return false
      }
    }
    return true
  }
}
