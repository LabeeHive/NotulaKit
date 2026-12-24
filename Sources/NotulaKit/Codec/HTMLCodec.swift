public struct HTMLCodec: DocumentEncoderProtocol {
  private struct ListFrame {
    var isOrdered: Bool
    var depth: Int
  }

  public static let formatIdentifier = "html"

  public init() {}

  public func decode(_ input: String) -> DecodedDocument<DefaultDocumentMetadata> {
    HTMLDecoder().decodeDocument(input)
  }

  public func encode(_ lines: [LineContent], metadata: DefaultDocumentMetadata) -> String {
    var output = ""
    var isInAlert = false
    var quoteDepth = 0
    var listStack: [ListFrame] = []
    var paragraphLines: [LineContent] = []
    var index = 0

    func flushParagraph() {
      guard !paragraphLines.isEmpty else { return }
      var body = ""
      for (offset, line) in paragraphLines.enumerated() {
        var start = 0
        if !line.spans.contains(where: { $0.range.lowerBound == 0 }) {
          while start < line.text.count, line.text[start] == 0x20 || line.text[start] == 0x09 {
            start += 1
          }
        }
        let trimmed = start > 0 ? line.slice(start..<line.text.count) : line
        body += renderInline(trimmed.text, spans: trimmed.spans)
        if offset + 1 < paragraphLines.count {
          body += line.block.hardBreak != .none ? "<br />\n" : "\n"
        }
      }
      output += "<p>\(body)</p>\n"
      paragraphLines.removeAll()
    }

    func closeLists(downTo targetDepth: Int) {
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

    func closeAlert() {
      guard isInAlert else { return }
      flushParagraph()
      closeLists(downTo: 0)
      setQuoteDepth(0)
      output += "</div>\n"
      isInAlert = false
    }

    while index < lines.count {
      let line = lines[index]
      if case .alert(let kind) = line.block.kind {
        flushParagraph()
        closeLists(downTo: 0)
        setQuoteDepth(0)
        closeAlert()
        output += "<div class=\"markdown-alert markdown-alert-\(kind.rawValue.lowercased())\">\n"
        output += "<p class=\"markdown-alert-title\">\(escapeHTML(kind.title))</p>\n"
        isInAlert = true
        index += 1
        continue
      }

      if line.block.quote == 0 && isInAlert {
        closeAlert()
      }

      let targetQuoteDepth = max(0, line.block.quote - (isInAlert ? 1 : 0))
      setQuoteDepth(targetQuoteDepth)
      let blockQuote = line.block.quote

      switch line.block.kind {
      case .paragraph:
        if line.block.hardBreak != .backslash,
          line.text.allSatisfy({ $0 == 0x20 || $0 == 0x09 })
        {
          flushParagraph()
          closeLists(downTo: 0)
        } else {
          closeLists(downTo: 0)
          paragraphLines.append(line)
        }
        index += 1
      case .heading(let level):
        flushParagraph()
        closeLists(downTo: 0)
        let clamped = min(max(level, 1), 6)
        let body = renderInline(line.text, spans: line.spans)
        output += "<h\(clamped)>\(body)</h\(clamped)>\n"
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
          lines[index].block.quote == blockQuote
        {
          output += escapeHTML(lines[index].string) + "\n"
          index += 1
        }
        if index < lines.count, case .fence = lines[index].block.kind,
          lines[index].block.quote == blockQuote
        {
          index += 1
        }
        output += "</code></pre>\n"
      case .code:
        flushParagraph()
        closeLists(downTo: 0)
        output += "<pre><code>"
        while index < lines.count, lines[index].block.kind == .code,
          lines[index].block.quote == blockQuote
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
        var columnWidths: [Double?]?
        index += 1
        if index < lines.count, case .tableDelimiter(let parsed) = lines[index].block.kind {
          alignments = parsed
          columnWidths = lines[index].block.tableColumnWidths
          index += 1
        }
        output += "<table>\n"
        if let columnWidths, columnWidths.contains(where: { $0 != nil }) {
          let columnCount = max(headerCells.count, alignments.count)
          output += "<colgroup>\n"
          for col in 0..<columnCount {
            if col < columnWidths.count, let width = columnWidths[col], width.isFinite, width > 0 {
              let clamped = max(
                BlockStyle.minimumTableColumnWidth,
                min(width, BlockStyle.maximumTableColumnWidth))
              output += "<col style=\"width:\(Int(clamped.rounded()))px\" />\n"
            } else {
              output += "<col />\n"
            }
          }
          output += "</colgroup>\n"
        }
        output += "<thead>\n<tr>\n"
        for (col, cell) in headerCells.enumerated() {
          let align = col < alignments.count ? alignAttribute(alignments[col]) : ""
          output += "<th\(align)>\(cell)</th>\n"
        }
        output += "</tr>\n</thead>\n"
        var bodyRows: [[String]] = []
        while index < lines.count, lines[index].block.kind == .tableRow,
          lines[index].block.quote == blockQuote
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
      case .bullet(_, let task):
        flushParagraph()
        let depth = line.block.depth
        closeLists(downTo: depth + 1)
        if let last = listStack.last, last.depth == depth {
          if last.isOrdered {
            closeLists(downTo: depth)
          } else {
            output += "</li>\n"
          }
        } else if !listStack.isEmpty {
          output += "\n"
        }
        if listStack.last?.depth != depth {
          output += "<ul>\n"
          listStack.append(ListFrame(isOrdered: false, depth: depth))
        }
        let body = taskPrefix(task) + renderInline(line.text, spans: line.spans)
        output += "<li>\(body)"
        index += 1
      case .ordered(let number, _, let task):
        flushParagraph()
        let depth = line.block.depth
        closeLists(downTo: depth + 1)
        if let last = listStack.last, last.depth == depth {
          if !last.isOrdered {
            closeLists(downTo: depth)
          } else {
            output += "</li>\n"
          }
        } else if !listStack.isEmpty {
          output += "\n"
        }
        if listStack.last?.depth != depth {
          let start = number == 1 ? "" : " start=\"\(number)\""
          output += "<ol\(start)>\n"
          listStack.append(ListFrame(isOrdered: true, depth: depth))
        }
        let body = taskPrefix(task) + renderInline(line.text, spans: line.spans)
        output += "<li>\(body)"
        index += 1
      case .alert:
        index += 1
      case .attachment(let reference):
        flushParagraph()
        closeLists(downTo: 0)
        let src =
          HTMLURLValidator.isSafeImageURL(reference.source)
          ? " src=\"\(escapeHTML(reference.source))\"" : ""
        let alt = escapeHTML(reference.alt)
        if let title = reference.title {
          output +=
            "<figure><img\(src) alt=\"\(alt)\" title=\"\(escapeHTML(title))\" /></figure>\n"
        } else {
          output += "<figure><img\(src) alt=\"\(alt)\" /></figure>\n"
        }
        index += 1
      }
    }

    flushParagraph()
    closeLists(downTo: 0)
    setQuoteDepth(0)
    closeAlert()
    return output.hasSuffix("\n") ? String(output.dropLast()) : output
  }

  private func cellContents(in line: LineContent) -> [String] {
    TableCellLayout.cellRanges(line.text).map { range in
      let slice = line.slice(range)
      return renderInline(slice.text, spans: slice.spans)
    }
  }

  private func alignAttribute(_ alignment: TableAlignment) -> String {
    switch alignment {
    case .none: ""
    case .left: " align=\"left\""
    case .center: " align=\"center\""
    case .right: " align=\"right\""
    }
  }

  private func taskPrefix(_ task: TaskMark?) -> String {
    switch task {
    case .none: ""
    case .open: "<input disabled=\"\" type=\"checkbox\"> "
    case .done: "<input checked=\"\" disabled=\"\" type=\"checkbox\"> "
    }
  }

  private func renderInline(_ units: [UInt16], spans: [InlineSpan]) -> String {
    var boundaries: Set<Int> = [0, units.count]
    for span in spans {
      boundaries.insert(span.range.lowerBound)
      boundaries.insert(span.range.upperBound)
    }
    let points = boundaries.sorted()
    var output = ""
    var active: [InlineSpan] = []
    for pairIndex in 0..<(points.count - 1) {
      let start = points[pairIndex]
      let end = points[pairIndex + 1]
      let desired = spans.filter { $0.range.lowerBound <= start && end <= $0.range.upperBound }
        .sorted { lhs, rhs in
          if lhs.range.count != rhs.range.count { return lhs.range.count > rhs.range.count }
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
    while let last = active.popLast() {
      output += closingTag(for: last.style)
    }
    return output
  }

  private func openingTag(for style: InlineStyle) -> String {
    switch style {
    case .link(let url, let title):
      let href = HTMLURLValidator.isSafeLinkURL(url) ? " href=\"\(escapeHTML(url))\"" : ""
      if let title, !title.isEmpty {
        return "<a\(href) title=\"\(escapeHTML(title))\">"
      }
      return "<a\(href)>"
    case .bold: return "<strong>"
    case .italic: return "<em>"
    case .strike: return "<del>"
    case .highlight: return "<mark>"
    case .code: return "<code>"
    }
  }

  private func closingTag(for style: InlineStyle) -> String {
    switch style {
    case .link: "</a>"
    case .bold: "</strong>"
    case .italic: "</em>"
    case .strike: "</del>"
    case .highlight: "</mark>"
    case .code: "</code>"
    }
  }

  private func escapeHTML(_ text: String) -> String {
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
}
