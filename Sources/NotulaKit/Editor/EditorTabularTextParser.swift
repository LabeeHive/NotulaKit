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
      if hasUnquotedTab(in: text) {
        return parseTSV(text, insideTable: insideTable)
      }
      if text.contains(","), let csv = parseCSV(text, insideTable: insideTable) {
        return csv
      }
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
    guard hasNonEmptyCell(in: rows) else { return nil }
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
    if looksLikeNonTabularTSV(records: records, maxColumns: maxColumns) {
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
    guard hasNonEmptyCell(in: rows) else { return nil }
    let maxColumns = rows.map(\.count).max() ?? 0
    guard maxColumns >= 2 else { return nil }

    let isUniform = rows.allSatisfy { $0.count == maxColumns }
    if rows.count >= 2 && isUniform {
      if !insideTable, looksLikeNonTabularCSV(records: records, maxColumns: maxColumns) {
        return nil
      }
      if insideTable, isThousandsGroupedNumberColumn(records) {
        return nil
      }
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

  private static func hasNonEmptyCell(in rows: [[String]]) -> Bool {
    rows.contains { row in
      row.contains { hasNonWhitespaceScalar($0) }
    }
  }

  private static func looksLikeNonTabularTSV(records: [ParsedRecord], maxColumns: Int) -> Bool {
    guard hasAtLeastTwoPopulatedColumns(in: records, columnCount: maxColumns) else {
      return true
    }
    let multiColumnRecords = records.filter { $0.fields.count >= 2 }
    if multiColumnRecords.allSatisfy({ !hasNonWhitespaceScalar($0.fields[0]) }) {
      return true
    }
    let populatedMultiCellRows = records.filter { record in
      record.fields.filter(hasNonWhitespaceScalar).count >= 2
    }.count
    if populatedMultiCellRows == 0 {
      return true
    }
    if populatedMultiCellRows < 2,
      multiColumnRecords.contains(where: { !hasNonWhitespaceScalar($0.fields[0]) })
    {
      return true
    }

    if let firstMultiColumn = multiColumnRecords.first,
      isUnquotedMarkdownOrBulletTSVRow(firstMultiColumn)
    {
      let markerRowCount = multiColumnRecords.filter(isUnquotedMarkdownOrBulletTSVRow).count
      if maxColumns == 2, markerRowCount >= 2 {
        return true
      }
      if maxColumns >= 3, markerRowCount == multiColumnRecords.count {
        return true
      }
    }
    return false
  }

  private static func isUnquotedMarkdownOrBulletTSVRow(_ record: ParsedRecord) -> Bool {
    guard let firstField = record.fields.first, !(record.quotedFieldFlags.first ?? false) else {
      return false
    }
    return startsWithMarkdownBlockPrefix(firstField) || isBareMarkdownOrBulletMarker(firstField)
  }

  private static func looksLikeNonTabularCSV(records: [ParsedRecord], maxColumns: Int) -> Bool {
    guard hasAtLeastTwoPopulatedColumns(in: records, columnCount: maxColumns) else {
      return true
    }
    for record in records {
      if let firstField = record.fields.first,
        !(record.quotedFieldFlags.first ?? false),
        startsWithMarkdownBlockPrefix(firstField)
      {
        return true
      }
    }
    if isThousandsGroupedNumberColumn(records) {
      return true
    }
    let hasUnquotedSpacedComma = records.contains { record in
      for column in 1..<record.fields.count {
        let field = record.fields[column]
        if !(record.quotedFieldFlags[column]), !field.isEmpty,
          field.hasPrefix(" ") || field.hasPrefix("\t")
        {
          return true
        }
      }
      return false
    }
    if hasUnquotedSpacedComma {
      return true
    }
    return false
  }

  private static func isThousandsGroupedNumberColumn(_ records: [ParsedRecord]) -> Bool {
    !records.contains { $0.quotedFieldFlags.contains(true) }
      && records.allSatisfy(isThousandsGroupedNumericRecord)
  }

  private static func hasUnquotedTab(in text: String) -> Bool {
    var isInsideQuotes = false
    var isAtFieldStart = true
    let scalars = text.unicodeScalars
    var index = scalars.startIndex
    while index < scalars.endIndex {
      let scalar = scalars[index]
      if isInsideQuotes {
        if scalar == "\"" {
          let next = scalars.index(after: index)
          if next < scalars.endIndex, scalars[next] == "\"" {
            index = scalars.index(after: next)
            continue
          }
          isInsideQuotes = false
        }
        index = scalars.index(after: index)
        continue
      }
      if isAtFieldStart, scalar == "\"" {
        isInsideQuotes = true
        isAtFieldStart = false
        index = scalars.index(after: index)
        continue
      }
      if scalar == "\t" {
        return true
      }
      if scalar == "," || scalar == "\r" || scalar == "\n" {
        isAtFieldStart = true
      } else {
        isAtFieldStart = false
      }
      index = scalars.index(after: index)
    }
    return false
  }

  private static func isThousandsGroupedNumericRecord(_ record: ParsedRecord) -> Bool {
    guard record.fields.count >= 2 else { return false }
    var first = trimLeadingHorizontalWhitespace(record.fields[0][...])
    guard !first.isEmpty else { return false }
    var hasStrippedSign = false
    var hasStrippedCurrency = false
    while let leading = first.first {
      if !hasStrippedSign, leading == "+" || leading == "-" || leading == "\u{2212}" {
        hasStrippedSign = true
        first = first.dropFirst()
      } else if !hasStrippedCurrency,
        leading == "$" || leading == "¥" || leading == "￥" || leading == "€"
          || leading == "£" || leading == "₩"
      {
        hasStrippedCurrency = true
        first = first.dropFirst()
      } else {
        break
      }
    }
    guard (1...3).contains(first.count),
      first.first != "0",
      first.allSatisfy({ $0.isASCII && $0.isNumber })
    else {
      return false
    }
    for middleIndex in 1..<(record.fields.count - 1) {
      let middle = record.fields[middleIndex]
      guard middle.count == 3, middle.allSatisfy({ $0.isASCII && $0.isNumber }) else {
        return false
      }
    }
    let last = trimTrailingHorizontalWhitespace(record.fields[record.fields.count - 1][...])
    guard last.count >= 3 else { return false }
    let digitsEnd = last.index(last.startIndex, offsetBy: 3)
    guard last[..<digitsEnd].allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
    var suffix = last[digitsEnd...]
    if suffix.isEmpty { return true }
    if suffix.first == "." {
      suffix = suffix.dropFirst()
      guard let firstFrac = suffix.first, firstFrac.isASCII, firstFrac.isNumber else {
        return false
      }
      while let char = suffix.first, char.isASCII, char.isNumber {
        suffix = suffix.dropFirst()
      }
    }
    return suffix.isEmpty || suffix == "%" || suffix == "円"
  }

  private static func trimLeadingHorizontalWhitespace(_ slice: Substring) -> Substring {
    var start = slice.startIndex
    while start < slice.endIndex, slice[start] == " " || slice[start] == "\t" {
      start = slice.index(after: start)
    }
    return slice[start..<slice.endIndex]
  }

  private static func trimTrailingHorizontalWhitespace(_ slice: Substring) -> Substring {
    var end = slice.endIndex
    while end > slice.startIndex {
      let prev = slice.index(before: end)
      guard slice[prev] == " " || slice[prev] == "\t" else { break }
      end = prev
    }
    return slice[slice.startIndex..<end]
  }

  private static func hasAtLeastTwoPopulatedColumns(
    in records: [ParsedRecord], columnCount: Int
  ) -> Bool {
    guard columnCount >= 2 else { return false }
    var populatedColumns = 0
    for column in 0..<columnCount {
      if records.contains(where: {
        column < $0.fields.count && hasNonWhitespaceScalar($0.fields[column])
      }) {
        populatedColumns += 1
        if populatedColumns >= 2 {
          return true
        }
      }
    }
    return false
  }

  private static func isBareMarkdownOrBulletMarker(_ field: String) -> Bool {
    let trimmed = trimHorizontalWhitespace(field[...])
    guard let first = trimmed.first else { return false }
    if trimmed == "-" || trimmed == "*" || trimmed == "+" || trimmed == ">" || trimmed == "•"
      || trimmed == "・"
    {
      return true
    }
    if first == "#" {
      let count = trimmed.count
      return count >= 1 && count <= 6 && trimmed.allSatisfy { $0 == "#" }
    }
    if first.isASCII, first.isNumber {
      var cursor = trimmed.startIndex
      var digits = 0
      while cursor < trimmed.endIndex, trimmed[cursor].isASCII, trimmed[cursor].isNumber,
        digits < 9
      {
        digits += 1
        cursor = trimmed.index(after: cursor)
      }
      guard digits >= 1, cursor < trimmed.endIndex else { return false }
      let delimiter = trimmed[cursor]
      guard delimiter == "." || delimiter == ")" else { return false }
      return trimmed.index(after: cursor) == trimmed.endIndex
    }
    return false
  }

  private static func startsWithMarkdownBlockPrefix(_ field: String) -> Bool {
    let trimmed = trimHorizontalWhitespace(field[...])
    guard let first = trimmed.first else { return false }
    if first == ">" {
      let after = trimmed.dropFirst()
      return after.isEmpty || after.first == " " || after.first == "\t"
    }
    if first == "-" || first == "*" || first == "+" {
      let after = trimmed.dropFirst()
      return after.first == " " || after.first == "\t"
    }
    if first == "#" {
      var cursor = trimmed.startIndex
      var hashes = 0
      while cursor < trimmed.endIndex, trimmed[cursor] == "#", hashes < 6 {
        hashes += 1
        cursor = trimmed.index(after: cursor)
      }
      return hashes >= 1 && cursor < trimmed.endIndex
        && (trimmed[cursor] == " " || trimmed[cursor] == "\t")
    }
    if first.isASCII, first.isNumber {
      var cursor = trimmed.startIndex
      var digits = 0
      while cursor < trimmed.endIndex, trimmed[cursor].isASCII, trimmed[cursor].isNumber,
        digits < 9
      {
        digits += 1
        cursor = trimmed.index(after: cursor)
      }
      guard digits >= 1, cursor < trimmed.endIndex else { return false }
      let delimiter = trimmed[cursor]
      guard delimiter == "." || delimiter == ")" else { return false }
      let afterDelimiter = trimmed.index(after: cursor)
      return afterDelimiter < trimmed.endIndex
        && (trimmed[afterDelimiter] == " " || trimmed[afterDelimiter] == "\t")
    }
    return false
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
