import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

enum RoundTrip {
  static func stripped(_ lines: [LineContent]) -> [LineContent] {
    lines.map { LineContent(text: $0.text, spans: $0.spans, block: $0.block) }
  }

  static func isFixedPoint(_ markdown: String) -> Bool {
    let first = MarkdownCodec.importMarkdown(markdown).lines
    let again = MarkdownCodec.importMarkdown(MarkdownCodec.exportMarkdown(stripped(first))).lines
    return first == again
  }

  static func textLines(_ lines: [LineContent]) -> [String] {
    lines.map { $0.string.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  static func problems(model: [LineContent], exported: String) -> [String] {
    var report: [String] = []
    let reopened = NoteDocument(markdown: exported).exportMarkdown()
    if reopened != exported {
      report.append("reopening changes the file:\n\(exported)\n--- reopened:\n\(reopened)")
    }
    let reimported = MarkdownCodec.importMarkdown(exported).lines
    let expected = textLines(
      model.map { line -> LineContent in
        if case .alert(let kind) = line.block.kind {
          return line.block.quote == 1 ? LineContent() : LineContent(kind.marker)
        }
        return headingTrimmed(line)
      })
    let actual = textLines(reimported.filter { !$0.block.kind.isAlert })
    if expected != actual {
      report.append("text changed:\n  model \(expected)\n  read  \(actual)\n\(exported)")
    }
    return report
  }

  static func headingTrimmed(_ line: LineContent) -> LineContent {
    switch line.block.kind {
    case .heading, .fence: return trimmed(line)
    case .tableHeader, .tableRow:
      var text: [UInt16] = []
      var spans: [InlineSpan] = []
      for (index, range) in TableSyntax.cellRanges(line.text).enumerated() {
        if index > 0 { text.append(0x09) }
        let cell = trimmed(line.slice(range).withBlock(.paragraph))
        spans += cell.spans.map { InlineSpan($0.range.shifted(by: text.count), $0.style) }
        text += cell.text
      }
      return LineContent(text: text, spans: spans, block: line.block)
    default: return line
    }
  }

  static func trimmed(_ line: LineContent) -> LineContent {
    let text = line.text
    let protected = line.spans.filter {
      switch $0.style {
      case .code, .link: true
      default: false
      }
    }
    func isLoose(_ index: Int) -> Bool {
      CharacterClass.isWhitespace(text[index])
        && !protected.contains { $0.range.contains(index) }
    }
    var lower = 0
    var upper = text.count
    while lower < upper, isLoose(lower) { lower += 1 }
    while upper > lower, isLoose(upper - 1) { upper -= 1 }
    return line.slice(lower..<upper)
  }

  static func mismatches(_ expected: [LineContent], _ actual: [LineContent], printed: String)
    -> [String]
  {
    let printedLines = printed.components(separatedBy: "\n")
    var report: [String] = []
    if expected.count != actual.count {
      report.append("line count \(expected.count) -> \(actual.count)\n\(printed)")
      return report
    }
    for index in expected.indices {
      let want = headingTrimmed(expected[index])
      let got = actual[index]
      if want != got {
        report.append(
          """
          line \(index): \(index < printedLines.count ? printedLines[index] : "?")
            want \(want.string.debugDescription) \(want.spans) \(want.block)
            got  \(got.string.debugDescription) \(got.spans) \(got.block)
          """)
      }
    }
    if !report.isEmpty { report.append("full export:\n\(printed)") }
    return report
  }
}
