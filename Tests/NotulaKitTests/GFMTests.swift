import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct GFMTests {
  static let table = "| 項目 | 状態 |\n| :-- | --: |\n| 見積もり | **済** |\n| a \\| b | `x\\|y` |"

  @Test func import_Table_BuildsStructure() {
    // Act
    let lines = MarkdownCodec.importMarkdown(Self.table).lines

    // Assert
    #expect(
      lines.map(\.block.kind) == [
        .tableHeader, .tableDelimiter(alignments: [.left, .right]), .tableRow, .tableRow,
      ])
    #expect(lines[0].string == "項目\t状態")
    #expect(lines[2].string == "見積もり\t済")
    #expect(lines[2].spans == [InlineSpan(5..<6, .bold)])
    #expect(lines[3].string == "a | b\tx|y")
    #expect(lines[3].spans == [InlineSpan(6..<9, .code)])
  }

  @Test(arguments: ["<div>html</div>", "<!-- note -->", "<script>", "</p>", "<details>"])
  func import_HTMLBlockStart_EndsTable(line: String) {
    // Act
    let lines = MarkdownCodec.importMarkdown("| a |\n|---|\n| 1 |\n\(line)\nafter").lines

    // Assert
    #expect(lines.map(\.block.kind).filter(\.isTable).count == 3)
    #expect(lines[3].block.kind == .paragraph)
    #expect(lines[4].block.kind == .paragraph)
  }

  @Test func edit_Elsewhere_AddsNoBlankLineBeforeHTMLAfterTable() {
    // Arrange
    let source = "x\n| a |\n|---|\n| 1 |\n<div>html</div>\nafter"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    model.insert("!")

    // Assert
    #expect(model.document.exportMarkdown() == "x!\n| a |\n|---|\n| 1 |\n<div>html</div>\nafter")
  }

  @Test func import_PlainLineAfterTable_IsStillRow() {
    // Act
    let lines = MarkdownCodec.importMarkdown("| a |\n|---|\n| 1 |\nbar").lines

    // Assert
    #expect(lines[3].block.kind == .tableRow)
  }

  @Test func export_UntouchedTable_IsByteIdenticalAndEditedRowNormalized() {
    // Arrange
    let model = EditorModel(markdown: Self.table)

    // Act
    model.setCaret(TextPosition(paragraph: 3, offset: 1))
    model.insert("!")

    // Assert
    #expect(
      model.document.exportMarkdown()
        == "| 項目 | 状態 |\n| :-- | --: |\n| 見積もり | **済** |\n| a! \\| b | `x\\|y` |")
    #expect(
      RoundTrip.problems(
        model: model.document.contents, exported: model.document.exportMarkdown()
      ).isEmpty)
  }

  @Test func enter_OnPipeRow_CreatesTableAndTabAddsRows() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "| 名前 | 値 |")
    model.newline()
    type(model, "a")
    _ = model.moveCell(forward: true)
    type(model, "1")
    _ = model.moveCell(forward: true)
    type(model, "b")
    model.newline()
    model.newline()
    type(model, "after")

    // Assert
    #expect(
      model.document.exportMarkdown()
        == "| 名前 | 値 |\n| --- | --- |\n| a | 1 |\n| b |  |\n\nafter")
  }

  @Test func backspace_AtCellStart_DoesNotMergeCells() {
    // Arrange
    let model = EditorModel(markdown: "| a | b |\n| - | - |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 2, offset: 2))

    // Act
    model.deleteBackward()
    model.deleteBackward()

    // Assert
    #expect(model.document.exportMarkdown() == "| a | b |\n| - | - |\n|  | 2 |")
  }

  @Test func type_ParagraphRightAfterTable_GetsSeparatedByBlankLine() {
    // Arrange
    let model = EditorModel(markdown: "| a |\n| - |\n| 1 |\n")
    model.setCaret(TextPosition(paragraph: 3, offset: 0))

    // Act
    model.insert("x")

    // Assert
    let exported = model.document.exportMarkdown()
    #expect(exported == "| a |\n| - |\n| 1 |\n\nx")
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func edit_RemovingDelimiter_DemotesRowsToPlainText() {
    // Arrange
    let model = EditorModel(markdown: "| a | b |\n| - | - |\n| 1 | 2 |")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 3), head: TextPosition(paragraph: 2, offset: 0))
    model.deleteSelection()

    // Assert
    let exported = model.document.exportMarkdown()
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
    #expect(!model.document.paragraphs.contains { $0.content.block.kind.isTable })
  }

  @Test func edit_HeaderColumnChange_KeepsDelimiterInSync() {
    // Arrange
    let model = EditorModel(markdown: "| a | b |\n| :-: | --: |\n| 1 | 2 |")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1), head: TextPosition(paragraph: 0, offset: 2))
    model.deleteSelection()

    // Assert
    let exported = model.document.exportMarkdown()
    #expect(exported == "| ab |\n| :-: |\n| 1 | 2 |")
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test(arguments: [
    ("see https://example.com/a).", "https://example.com/a", "https://example.com/a"),
    ("www.example.com.", "www.example.com", "http://www.example.com"),
    (
      "(https://en.wikipedia.org/wiki/A_(b))", "https://en.wikipedia.org/wiki/A_(b)",
      "https://en.wikipedia.org/wiki/A_(b)"
    ),
    ("日本語 https://例.jp は対象外", "", ""),
  ])
  func detect_ExtendedAutolinks_FindsLinks(source: String, text: String, url: String) {
    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    let links = line.spans.compactMap { span -> (String, String)? in
      guard case .link(let target, _) = span.style else { return nil }
      return (String(decoding: line.text[span.range], as: UTF16.self), target)
    }
    if text.isEmpty {
      #expect(links.isEmpty)
    } else {
      #expect(links.count == 1)
      #expect(links.first?.0 == text)
      #expect(links.first?.1 == url)
    }
  }

  @Test func detect_UnderscoreInLastDomainSegment_IsNotAutolink() {
    // Act
    let line = MarkdownCodec.importMarkdown("http://a.b_c.d").lines[0]

    // Assert
    #expect(line.spans.isEmpty)
  }

  @Test func edit_AutolinkLine_StaysBare() {
    // Arrange
    let model = EditorModel(markdown: "go https://example.com now")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    model.insert("!")

    // Assert
    #expect(model.document.exportMarkdown() == "!go https://example.com now")
  }

  @Test func typeURL_ThenSpace_Linkifies() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "www.apple.com ")

    // Assert
    #expect(
      model.document.paragraphs[0].content.spans == [
        InlineSpan(0..<13, .link("http://www.apple.com"))
      ])
    #expect(model.document.exportMarkdown() == "www.apple.com ")
  }

  @Test func typeEmail_ThenSpace_Linkifies() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    for character in "連絡 foo@example.com " { model.insert(String(character)) }

    // Assert
    #expect(
      model.document.paragraphs[0].content.spans == [
        InlineSpan(3..<18, .link("mailto:foo@example.com"))
      ])
    #expect(model.document.exportMarkdown() == "連絡 foo@example.com ")
  }

  @Test func parse_SingleTildeStrikethrough_PreservesDelimiterOnSameLineEdit() {
    // Arrange
    let model = EditorModel(markdown: "~a~ b")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 3))
    model.insert("c")

    // Assert
    #expect(model.document.paragraphs[0].content.spans == [InlineSpan(0..<1, .strike)])
    #expect(model.document.exportMarkdown() == "~a~ bc")
  }

  @Test func insertTable_Command_CreatesEditableTable() {
    // Arrange
    let model = EditorModel(markdown: "intro")
    model.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    model.insertTable(columns: 2)
    type(model, "x")

    // Assert
    #expect(model.document.exportMarkdown() == "intro\n|  |  |\n| --- | --- |\n| x |  |")
  }

  @Test func layout_TableRows_ShareColumnPositions() {
    // Arrange
    let model = EditorModel(markdown: "| short | b |\n| - | - |\n| a much longer cell | c |")
    let layout = NoteLayout(width: 600, theme: .standard(dark: false))

    // Act
    layout.update(model)

    // Assert
    let headerSecond = layout.caretRect(TextPosition(paragraph: 0, offset: 6)).minX
    let rowSecond = layout.caretRect(TextPosition(paragraph: 2, offset: 19)).minX
    #expect(abs(headerSecond - rowSecond) < 1)
    #expect(headerSecond > layout.caretRect(TextPosition(paragraph: 2, offset: 18)).minX)
  }

  private func type(_ model: EditorModel, _ text: String) {
    for character in text { model.insert(String(character)) }
  }
}
