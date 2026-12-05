import Foundation
import NotulaKit

package struct ClipboardFragment: Codable, Equatable, Sendable {
  private struct SpanRecord: Codable, Equatable {
    let lower: Int
    let upper: Int
    let kind: String
    let url: String?
    let title: String?
  }

  private struct LineRecord: Codable, Equatable {
    let text: [UInt16]
    let spans: [SpanRecord]
  }

  private let markdown: String
  private let lines: [LineRecord]

  package var data: Data? {
    // regula:disable-next-line no-silent-try -- the fragment is an optional enhancement; copy still writes markdown
    try? JSONEncoder().encode(self)
  }

  package init?(lines: [LineContent], markdown: String) {
    let imported = MarkdownCodec.importMarkdown(markdown).lines
    let isLossless =
      imported.count == lines.count
      && zip(imported, lines).allSatisfy { $0.text == $1.text && Set($0.spans) == Set($1.spans) }
    if isLossless { return nil }
    self.markdown = markdown
    self.lines = lines.map { LineRecord(text: $0.text, spans: $0.spans.map(Self.record)) }
  }

  package init?(data: Data) {
    // regula:disable-next-line no-silent-try -- foreign pasteboard data that does not decode falls back to the markdown paste
    guard let decoded = try? JSONDecoder().decode(ClipboardFragment.self, from: data) else {
      return nil
    }
    self = decoded
  }

  func restoringSpans(in imported: [LineContent], markdown pasted: String) -> [LineContent] {
    guard pasted == markdown, imported.count == lines.count,
      zip(imported, lines).allSatisfy({ $0.text == $1.text })
    else { return imported }
    return zip(imported, lines).map { line, record in
      let spans = record.spans.compactMap(Self.span)
      return Set(line.spans) == Set(spans) ? line : line.withSpans(spans)
    }
  }

  private static func record(_ span: InlineSpan) -> SpanRecord {
    let range = span.range
    switch span.style {
    case .link(let url, let title):
      return SpanRecord(
        lower: range.lowerBound, upper: range.upperBound, kind: "link", url: url, title: title)
    case .bold: return plain(range, "bold")
    case .italic: return plain(range, "italic")
    case .strike: return plain(range, "strike")
    case .highlight: return plain(range, "highlight")
    case .code: return plain(range, "code")
    }
  }

  private static func plain(_ range: Range<Int>, _ kind: String) -> SpanRecord {
    SpanRecord(
      lower: range.lowerBound, upper: range.upperBound, kind: kind, url: nil, title: nil)
  }

  private static func span(_ record: SpanRecord) -> InlineSpan? {
    guard record.lower >= 0, record.lower <= record.upper else { return nil }
    let range = record.lower..<record.upper
    switch record.kind {
    case "link":
      guard let url = record.url else { return nil }
      return InlineSpan(range, .link(url, title: record.title))
    case "bold": return InlineSpan(range, .bold)
    case "italic": return InlineSpan(range, .italic)
    case "strike": return InlineSpan(range, .strike)
    case "highlight": return InlineSpan(range, .highlight)
    case "code": return InlineSpan(range, .code)
    default: return nil
    }
  }
}
