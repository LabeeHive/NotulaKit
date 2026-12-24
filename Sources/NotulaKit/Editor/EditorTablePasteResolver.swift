import Foundation

public enum EditorTablePasteResolver {
  // MARK: - Public methods

  public static func resolve(
    fragmentData: Data?,
    hasValidFragment: Bool,
    explicitMarkdown: String?,
    plainText: String?,
    htmlLines: [LineContent],
    isInsideTable: Bool,
    pastePosition: TextPosition?,
    tabularPasteMode: EditorTabularPasteMode = .automatic
  ) -> EditorTablePasteResolution {
    if hasValidFragment, let fragmentData {
      return .insertFragment(fragmentData)
    }

    let effectiveMarkdown = explicitMarkdown.flatMap { $0.isEmpty ? nil : $0 }
    let text = effectiveMarkdown ?? plainText
    let hasPlainText = plainText.map { !$0.isEmpty } ?? false
    let shouldPasteHTML =
      effectiveMarkdown == nil
      && !htmlLines.isEmpty
      && (!hasPlainText || HTMLDecoder.hasRichFormatting(htmlLines))

    if isInsideTable {
      if tabularPasteMode != .disabled {
        if let plainText, !plainText.isEmpty,
          let parsed = EditorTabularTextParser.parse(plainText, insideTable: true)
        {
          return .pasteTableRows(parsed.rows, at: pastePosition, hasHeaderRow: false)
        }
        if let htmlRows = extractSingleTableRows(from: htmlLines) {
          return .pasteTableRows(htmlRows, at: pastePosition, hasHeaderRow: false)
        }
        if let effectiveMarkdown, EditorTabularTextParser.isMarkdownPipeTable(effectiveMarkdown),
          let plainText, !plainText.isEmpty,
          let tsvRows = trimmedDelimitedRows(from: plainText)
        {
          return .pasteTableRows(tsvRows, at: pastePosition, hasHeaderRow: false)
        }
      }
      if shouldPasteHTML {
        return .insertDecodedLines(htmlLines)
      }
      if tabularPasteMode == .disabled,
        let effectiveMarkdown, EditorTabularTextParser.isMarkdownPipeTable(effectiveMarkdown),
        let plainText, !plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      {
        return .insertText(plainText)
      }
      if let text, !text.isEmpty {
        return .insertText(text)
      }
      return .none
    }

    if shouldPasteHTML {
      return .insertDecodedLines(htmlLines)
    }

    if let effectiveMarkdown {
      return .insertText(effectiveMarkdown)
    }

    if let text, !text.isEmpty {
      if tabularPasteMode == .automatic,
        let parsed = EditorTabularTextParser.parse(text, insideTable: false)
      {
        return .pasteTableRows(parsed.rows, at: nil, hasHeaderRow: true)
      }
      return .insertText(text)
    }

    return .none
  }

  // MARK: - Private methods

  private static func extractSingleTableRows(from lines: [LineContent]) -> [[String]]? {
    let nonEmptyLines = lines.filter { line in
      !(line.block.kind == .paragraph && line.isEmpty)
    }
    guard nonEmptyLines.count >= 2 else { return nil }
    guard nonEmptyLines[0].block.kind == .tableHeader else { return nil }
    let quote = nonEmptyLines[0].block.quote
    guard case .tableDelimiter = nonEmptyLines[1].block.kind,
      nonEmptyLines[1].block.quote == quote
    else { return nil }

    var rows: [[String]] = [extractCellStrings(from: nonEmptyLines[0])]
    for line in nonEmptyLines.dropFirst(2) {
      guard line.block.kind == .tableRow, line.block.quote == quote else { return nil }
      rows.append(extractCellStrings(from: line))
    }

    let columnCount = rows.map(\.count).max() ?? 0
    guard columnCount > 0 else { return nil }
    return rows.map { row in
      if row.count >= columnCount {
        return row
      }
      return row + Array(repeating: "", count: columnCount - row.count)
    }
  }

  private static func extractCellStrings(from line: LineContent) -> [String] {
    let ranges = TableCellLayout.cellRanges(line.text)
    return ranges.map { range in
      String(decoding: line.text[range], as: UTF16.self)
    }
  }

  private static func trimmedDelimitedRows(from plainText: String) -> [[String]]? {
    var rows = EditorTabularTextParser.parseDelimited(plainText, delimiter: "\t")
    while let last = rows.last, last.allSatisfy(\.isEmpty) {
      rows.removeLast()
    }
    guard !rows.isEmpty else { return nil }
    let columnCount = rows.map(\.count).max() ?? 0
    guard columnCount > 0 else { return nil }
    return rows.map { row in
      if row.count >= columnCount {
        return row
      }
      return row + Array(repeating: "", count: columnCount - row.count)
    }
  }
}
