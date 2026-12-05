import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct AlertTests {
  static let docs = """
    > [!NOTE]
    > Useful information that users should know, even when skimming content.

    > [!TIP]
    > Helpful advice for doing things better or more easily.

    > [!IMPORTANT]
    > Key information users need to know to achieve their goal.

    > [!WARNING]
    > Urgent info that needs immediate user attention to avoid problems.

    > [!CAUTION]
    > Advises about risks or negative outcomes of certain actions.
    """

  @Test func import_GitHubDocsAlerts_KeepsBytes() {
    // Act
    let document = NoteDocument(markdown: Self.docs)

    // Assert
    let alerts = document.paragraphs.compactMap { paragraph -> AlertKind? in
      if case .alert(let kind) = paragraph.content.block.kind { return kind }
      return nil
    }
    #expect(alerts == [.note, .tip, .important, .warning, .caution])
    #expect(document.exportMarkdown() == Self.docs)
  }

  @Test func import_MarkerInsideQuote_IsNotAnAlert() {
    // Act
    let lines = MarkdownCodec.importMarkdown("> intro\n> [!NOTE]\n\n> > [!TIP]").lines

    // Assert
    #expect(!lines.contains { $0.block.kind.isAlert })
  }

  @Test func enter_AfterTypingMarker_CreatesAlertWithBody() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "> [!WARNING]")
    #expect(model.document.paragraphs[0].content.block.kind == .alert(.warning))
    model.newline()
    type(model, "気をつけて")

    // Assert
    #expect(model.document.exportMarkdown() == "> [!WARNING]\n> 気をつけて")
  }

  @Test func type_OnTitle_MovesIntoBody() {
    // Arrange
    let model = EditorModel(markdown: "> [!NOTE]")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    type(model, "本文")

    // Assert
    #expect(model.document.exportMarkdown() == "> [!NOTE]\n> 本文")
  }

  @Test func compose_OnTitle_MovesIntoBody() {
    // Arrange
    let model = EditorModel(markdown: "> [!TIP]")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    model.setMarked("ほん", selected: 2..<2)
    model.insert("本")

    // Assert
    #expect(model.document.exportMarkdown() == "> [!TIP]\n> 本")
  }

  @Test func backspace_OnTitle_RemovesAlert() {
    // Arrange
    let model = EditorModel(markdown: "> [!CAUTION]\n> body")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    model.deleteBackward()

    // Assert
    #expect(!model.document.paragraphs.contains { $0.content.block.kind.isAlert })
    let exported = model.document.exportMarkdown()
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func setAlert_OnParagraph_WrapsAndChangesKind() {
    // Arrange
    let model = EditorModel(markdown: "intro\n\nwatch out")
    model.setCaret(TextPosition(paragraph: 2, offset: 2))

    // Act
    model.setAlert(.warning)
    let wrapped = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 3, offset: 1))
    model.setAlert(.caution)

    // Assert
    #expect(wrapped == "intro\n\n> [!WARNING]\n> watch out")
    #expect(model.document.exportMarkdown() == "intro\n\n> [!CAUTION]\n> watch out")
  }

  @Test func setAlert_DirectlyAfterQuote_GetsSeparated() {
    // Arrange
    let model = EditorModel(markdown: "> quoted\n> x")
    model.setCaret(TextPosition(paragraph: 1, offset: 1))

    // Act
    model.setAlert(.note)

    // Assert
    let exported = model.document.exportMarkdown()
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
    #expect(model.document.paragraphs.contains { $0.content.block.kind == .alert(.note) })
  }

  @Test func export_LiteralMarkerInQuote_IsEscaped() {
    // Arrange
    let lines = [
      LineContent("quote", block: BlockStyle(quote: 1)),
      LineContent("[!NOTE]", block: BlockStyle(quote: 1)),
      LineContent(""),
      LineContent("[!TIP]", block: BlockStyle(quote: 1)),
    ]

    // Act
    let printed = MarkdownCodec.exportMarkdown(lines)

    // Assert
    #expect(MarkdownCodec.importMarkdown(printed).lines == lines, "\(printed)")
  }

  @Test func layout_AlertBodyLines_UseAlertColour() {
    // Arrange
    let model = EditorModel(markdown: "> [!TIP]\n> body\n\nafter")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))

    // Act
    layout.update(model)

    // Assert
    #expect(layout.layout(0).alert == .tip)
    #expect(layout.layout(1).alert == .tip)
    #expect(layout.layout(3).alert == nil)
  }

  @Test(arguments: [
    "[!TIP]- Custom title",
    "[!TIP]+ Custom title",
    "[!NOTE] Custom title",
    "[!NOTE]",
  ])
  func print_QuotedObsidianCalloutParagraph_RoundTripsAsParagraph(text: String) {
    // Arrange
    let line = LineContent(text, block: BlockStyle(quote: 1))

    // Act
    let printed = String(decoding: MarkdownLine.print(line, indent: 0), as: UTF16.self)
    let reimported = MarkdownCodec.importMarkdown(printed).lines

    // Assert
    #expect(reimported == [line], "printed: \(printed)")
    #expect(reimported.first?.block == BlockStyle(quote: 1))
    #expect(reimported.first?.string == text)
  }

  private func type(_ model: EditorModel, _ text: String) {
    for character in text { model.insert(String(character)) }
  }
}
