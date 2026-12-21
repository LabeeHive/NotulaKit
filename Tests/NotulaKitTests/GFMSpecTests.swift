import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct GFMSpecTests {
  @Test func specFile_WhenLoaded_HasAllExamples() {
    // Act & Assert
    #expect(GFMSpec.examples.count == 672)
  }

  @Test func import_EveryExample_ReadsBackByteIdentical() {
    // Arrange
    var failures: [Int] = []

    // Act
    for example in GFMSpec.examples {
      let exported = NoteDocument(markdown: example.markdown).exportMarkdown()
      if !exported.utf8.elementsEqual(example.markdown.utf8) { failures.append(example.number) }
    }

    // Assert
    #expect(failures.isEmpty, "examples: \(failures)")
  }

  @Test func import_CRLFExamples_PreserveBytesAndMatchLFStructure() {
    // Arrange
    var changedStructure: [Int] = []
    var changedBytes: [Int] = []

    // Act
    for example in GFMSpec.examples {
      let lf = example.markdown.replacingOccurrences(of: "\r\n", with: "\n")
      let crlf = lf.replacingOccurrences(of: "\n", with: "\r\n")
      let imported = MarkdownCodec.importMarkdown(crlf)
      if imported.lines != MarkdownCodec.importMarkdown(lf).lines {
        changedStructure.append(example.number)
      }
      let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
      if !exported.utf8.elementsEqual(crlf.utf8) {
        changedBytes.append(example.number)
      }
    }

    // Assert
    #expect(changedStructure.isEmpty, "GFM examples with changed structure: \(changedStructure)")
    #expect(changedBytes.isEmpty, "GFM examples with changed bytes: \(changedBytes)")
  }

  @Test func edit_EveryExample_StaysConsistent() {
    // Arrange
    var failures: [Int] = []

    // Act
    for example in GFMSpec.examples {
      let model = EditorModel(markdown: example.markdown)
      model.setCaret(TextPosition(paragraph: 0, offset: model.document.paragraphs[0].length))
      model.insert("x")
      let exported = model.document.exportMarkdown()
      if !RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty {
        failures.append(example.number)
      }
    }

    // Assert
    #expect(failures.isEmpty, "examples: \(failures)")
  }

  @Test func import_ExtensionExamples_MatchSpec() {
    // Arrange
    var report: [String] = []
    var checked = 0

    // Act
    for example in GFMSpec.examples where example.section.contains("(extension)") {
      let lines = MarkdownCodec.importMarkdown(example.markdown).lines
      let kinds = lines.map(\.block.kind)
      let spans = lines.flatMap(\.spans)
      var mismatch: String?
      switch example.section {
      case "Tables (extension)":
        let expectedRows = GFMSpec.count("<tr>", in: example.html)
        let rows = kinds.filter { $0 == .tableHeader || $0 == .tableRow }.count
        if expectedRows != rows { mismatch = "rows \(rows), spec \(expectedRows)" }
      case "Task list items (extension)":
        let expected = GFMSpec.count("type=\"checkbox\"", in: example.html)
        let expectedDone = GFMSpec.count("checked=\"\"", in: example.html)
        let tasks = kinds.filter { $0.task != nil }.count
        let done = kinds.filter { $0.task == .done }.count
        if expected != tasks || expectedDone != done {
          mismatch = "tasks \(tasks)/\(done), spec \(expected)/\(expectedDone)"
        }
      case "Strikethrough (extension)":
        let expected = GFMSpec.count("<del>", in: example.html) > 0
        let actual = spans.contains { $0.style == .strike }
        if expected != actual { mismatch = "strike \(actual), spec \(expected)" }
      case "Autolinks (extension)":
        let expected = GFMSpec.count("<a href", in: example.html)
        let actual = spans.filter { if case .link = $0.style { true } else { false } }.count
        if expected != actual { mismatch = "links \(actual), spec \(expected)" }
      default:
        continue
      }
      checked += 1
      Self.appendMismatch(
        mismatch,
        number: example.number,
        section: example.section,
        markdown: example.markdown,
        to: &report
      )
    }

    // Assert
    #expect(checked > 0)
    #expect(
      report.isEmpty,
      "\(report.count) mismatches of \(checked) checked\n\(report.joined(separator: "\n"))"
    )
  }

  @Test func render_AllExamples_MeetsHTMLComplianceFloor() {
    // Arrange
    var passed = 0
    var bySection: [String: (passed: Int, total: Int)] = [:]

    // Act
    for example in GFMSpec.examples {
      let imported = MarkdownCodec.importMarkdown(example.markdown)
      let rendered = SpecHTMLRenderer.render(imported.lines)
      let expected = example.html.replacingOccurrences(of: "→", with: "\t")
      let isMatch = rendered == expected
      if isMatch { passed += 1 }
      var counts = bySection[example.section] ?? (0, 0)
      counts.total += 1
      if isMatch { counts.passed += 1 }
      bySection[example.section] = counts
    }

    // Assert
    let summary = bySection.keys.sorted().compactMap { section in
      guard let counts = bySection[section] else { return nil }
      return "\(section): \(counts.passed)/\(counts.total)"
    }.joined(separator: "\n")
    #expect(passed >= 511, "GFM HTML compliance \(passed)/\(GFMSpec.examples.count)\n\(summary)")
    let sectionFloors: [String: Int] = [
      "ATX headings": 18,
      "Autolinks": 15,
      "Autolinks (extension)": 11,
      "Backslash escapes": 12,
      "Block quotes": 24,
      "Code spans": 21,
      "Emphasis and strong emphasis": 115,
      "Entity and numeric character references": 15,
      "Fenced code blocks": 29,
      "Hard line breaks": 11,
      "Indented code blocks": 11,
      "Link reference definitions": 21,
      "Links": 78,
      "List items": 26,
      "Lists": 16,
      "Paragraphs": 8,
      "Setext headings": 24,
      "Soft line breaks": 2,
      "Strikethrough (extension)": 2,
      "Tables (extension)": 8,
      "Tabs": 8,
      "Task list items (extension)": 2,
      "Thematic breaks": 18,
    ]
    for (section, floor) in sectionFloors {
      let actual = bySection[section]?.passed ?? 0
      #expect(actual >= floor, "\(section): \(actual) < \(floor)\n\(summary)")
    }
  }

  private static func appendMismatch(
    _ mismatch: String?,
    number: Int,
    section: String,
    markdown: String,
    to report: inout [String]
  ) {
    guard let mismatch else { return }
    report.append("#\(number) \(section): \(mismatch)\n  md: \(markdown.debugDescription)")
  }
}
