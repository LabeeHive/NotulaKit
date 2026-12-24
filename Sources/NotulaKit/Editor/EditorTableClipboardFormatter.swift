import Foundation

public enum EditorTableClipboardFormatter {
  // MARK: - Public methods

  public static func format(
    rows: [[String]],
    includesHeaderRow: Bool = true,
    alignments: [TableAlignment] = []
  ) -> EditorTableClipboardData {
    let columnCount = rows.map(\.count).max() ?? 0
    guard !rows.isEmpty, columnCount > 0 else {
      return EditorTableClipboardData(plainTextTSV: "", html: "", markdown: "")
    }

    let normalizedRows = rows.map { row in
      if row.count >= columnCount {
        return row
      }
      return row + Array(repeating: "", count: columnCount - row.count)
    }

    return EditorTableClipboardData(
      plainTextTSV: formatTSV(normalizedRows),
      html: formatHTML(
        normalizedRows,
        includesHeaderRow: includesHeaderRow,
        alignments: alignments
      ),
      markdown: formatMarkdown(
        normalizedRows,
        columnCount: columnCount,
        includesHeaderRow: includesHeaderRow,
        alignments: alignments
      )
    )
  }

  // MARK: - Private methods

  private static func formatTSV(_ rows: [[String]]) -> String {
    rows
      .map { row in row.map(escapeTSVCell).joined(separator: "\t") }
      .joined(separator: "\n")
  }

  private static func escapeTSVCell(_ cell: String) -> String {
    let shouldQuote =
      cell.contains("\t") || cell.contains("\n") || cell.contains("\r") || cell.contains("\"")
    guard shouldQuote else { return cell }
    let escaped = cell.replacingOccurrences(of: "\"", with: "\"\"")
    return "\"\(escaped)\""
  }

  private static func formatHTML(
    _ rows: [[String]],
    includesHeaderRow: Bool,
    alignments: [TableAlignment]
  ) -> String {
    var output = "<table>"
    let bodyStartIndex: Int
    if includesHeaderRow, let headerRow = rows.first {
      output += "<thead>"
      output += formatHTMLRow(headerRow, tagName: "th", alignments: alignments)
      output += "</thead>"
      bodyStartIndex = 1
    } else {
      bodyStartIndex = 0
    }

    if bodyStartIndex < rows.count {
      output += "<tbody>"
      for rowIndex in bodyStartIndex..<rows.count {
        output += formatHTMLRow(rows[rowIndex], tagName: "td", alignments: alignments)
      }
      output += "</tbody>"
    }

    output += "</table>"
    return output
  }

  private static func formatHTMLRow(
    _ row: [String],
    tagName: String,
    alignments: [TableAlignment]
  ) -> String {
    var output = "<tr>"
    for (columnIndex, cell) in row.enumerated() {
      let alignment = columnIndex < alignments.count ? alignments[columnIndex] : .none
      let style = htmlAlignmentAttribute(alignment)
      output += "<\(tagName)\(style)>\(escapeHTMLCell(cell))</\(tagName)>"
    }
    output += "</tr>"
    return output
  }

  private static func htmlAlignmentAttribute(_ alignment: TableAlignment) -> String {
    switch alignment {
    case .none: ""
    case .left: " style=\"text-align:left\""
    case .center: " style=\"text-align:center\""
    case .right: " style=\"text-align:right\""
    }
  }

  private static func escapeHTMLCell(_ cell: String) -> String {
    let normalized = normalizeNewlines(cell)
    var escaped = ""
    escaped.reserveCapacity(normalized.utf8.count)
    for scalar in normalized.unicodeScalars {
      switch scalar {
      case "&": escaped += "&amp;"
      case "<": escaped += "&lt;"
      case ">": escaped += "&gt;"
      case "\"": escaped += "&quot;"
      case "\n": escaped += "<br>"
      default: escaped.unicodeScalars.append(scalar)
      }
    }
    return escaped
  }

  private static func formatMarkdown(
    _ rows: [[String]],
    columnCount: Int,
    includesHeaderRow: Bool,
    alignments: [TableAlignment]
  ) -> String {
    var lines: [String] = []
    let delimiterCells = (0..<columnCount).map { columnIndex -> String in
      let alignment = columnIndex < alignments.count ? alignments[columnIndex] : .none
      return markdownDelimiterCell(alignment)
    }
    let delimiterLine = "| " + delimiterCells.joined(separator: " | ") + " |"

    if includesHeaderRow, let headerRow = rows.first {
      lines.append(formatMarkdownRow(headerRow))
      lines.append(delimiterLine)
      for rowIndex in 1..<rows.count {
        lines.append(formatMarkdownRow(rows[rowIndex]))
      }
      return lines.joined(separator: "\n")
    }

    lines.append(formatMarkdownRow(Array(repeating: "", count: columnCount)))
    lines.append(delimiterLine)
    for row in rows {
      lines.append(formatMarkdownRow(row))
    }
    return lines.joined(separator: "\n")
  }

  private static func formatMarkdownRow(_ row: [String]) -> String {
    let escaped = row.map(escapeMarkdownCell)
    return "| " + escaped.joined(separator: " | ") + " |"
  }

  private static func escapeMarkdownCell(_ cell: String) -> String {
    normalizeNewlines(cell)
      .replacingOccurrences(of: "|", with: "\\|")
      .replacingOccurrences(of: "\n", with: "<br>")
  }

  private static func markdownDelimiterCell(_ alignment: TableAlignment) -> String {
    switch alignment {
    case .none: "---"
    case .left: ":---"
    case .center: ":---:"
    case .right: "---:"
    }
  }

  private static func normalizeNewlines(_ text: String) -> String {
    text
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
  }
}
