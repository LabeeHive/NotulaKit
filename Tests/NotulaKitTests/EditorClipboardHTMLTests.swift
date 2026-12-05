import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorClipboardHTMLTests {
  @Test func selectedHTMLString_WithAndWithoutSelection_ExportsSelectedHTMLFragment() {
    // Arrange
    let model = EditorModel(markdown: "# Title\nHello **world** and *swift*!")

    // Act
    let withoutSelection = model.selectedHTMLString()
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0),
      head: TextPosition(paragraph: 1, offset: 21))
    let withSelection = model.selectedHTMLString()

    // Assert
    #expect(withoutSelection == nil)
    #expect(withSelection == "<p>Hello <strong>world</strong> and <em>swift</em></p>")
  }

  @Test func pasteHTML_ReplacingSelection_PreservesStylesAndRevertsInSingleUndo() {
    // Arrange
    let source = "前[置換]後"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 0, offset: 5)
    model.select(anchor: start, head: end)
    let html =
      "<p><strong>太字</strong>と<a href=\"https://example.com\">リンク</a></p>"

    // Act
    let didPaste = model.pasteHTML(html)
    let pastedContent = model.document.paragraphs[0].content
    let historyDepth = model.history.depth
    model.undo()
    let undoneMarkdown = model.document.exportMarkdown()
    let restoredSelection = model.selection
    model.redo()
    let redoneContent = model.document.paragraphs[0].content

    // Assert
    #expect(didPaste)
    #expect(historyDepth == 1)
    #expect(pastedContent.string == "前太字とリンク後")
    #expect(
      pastedContent.spans == [
        InlineSpan(1..<3, .bold),
        InlineSpan(4..<7, .link("https://example.com")),
      ])
    #expect(undoneMarkdown == source)
    #expect(restoredSelection?.start == start)
    #expect(restoredSelection?.end == end)
    #expect(redoneContent == pastedContent)
  }

  @Test func pasteHTML_WhenReadOnly_ReturnsFalseWithoutModifyingDocument() {
    // Arrange
    let model = EditorModel(markdown: "keep")
    model.selectAll()

    // Act
    let didPaste = model.pasteHTML("<p><strong>changed</strong></p>", isReadOnly: true)

    // Assert
    #expect(!didPaste)
    #expect(model.document.exportMarkdown() == "keep")
    #expect(model.selection != nil)
    #expect(!model.history.canUndo)
  }

  @Test func pasteHTML_EmptyOrScriptOnlyMarkup_ReturnsFalseWithoutMutatingHistory() {
    // Arrange
    let model = EditorModel(markdown: "keep")
    model.selectAll()

    // Act
    let emptyResult = model.pasteHTML("")
    let scriptResult = model.pasteHTML("<script>alert(1)</script><style>p{}</style><!-- x -->")

    // Assert
    #expect(!emptyResult)
    #expect(!scriptResult)
    #expect(model.document.exportMarkdown() == "keep")
    #expect(model.selection != nil)
    #expect(!model.history.canUndo)
  }

  @Test func pasteHTML_RichBlocksAndUnsafeLinks_ImportsBlocksDirectlyAndStripsUnsafeSchemes() {
    // Arrange
    let model = EditorModel(markdown: "")
    let html = """
      <h2>Summary</h2>
      <ul>
        <li><input type="checkbox" checked> Done <a href="javascript:alert(1)"><strong>click</strong></a></li>
      </ul>
      <blockquote><p>Note</p></blockquote>
      """

    // Act
    let didPaste = model.pasteHTML(html)
    let lines = model.document.paragraphs.map(\.content)

    // Assert
    #expect(didPaste)
    #expect(lines.count == 3)
    #expect(lines[0].block.kind == .heading(level: 2))
    #expect(lines[0].string == "Summary")
    #expect(lines[1].block.kind == .bullet(marker: 0x2D, task: .done))
    #expect(lines[1].string == "Done click")
    #expect(lines[1].spans == [InlineSpan(5..<10, .bold)])
    #expect(lines[2].block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(lines[2].string == "Note")
  }

  @Test func pasteHTML_IntoTableCell_SanitizesMultiLineAndPreservesTableColumns() {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 2, offset: 1))

    // Act
    let didPaste = model.pasteHTML("<p><strong>x</strong></p><p>y</p>")
    let row = model.document.paragraphs[2].content

    // Assert
    #expect(didPaste)
    #expect(row.block.kind == .tableRow)
    #expect(TableCellLayout.cellRanges(row.text).count == 2)
    #expect(row.string.contains("x"))
    #expect(row.string.contains("y"))
    #expect(row.spans.contains { $0.style == .bold })
  }

  @Test func pasteHTML_BetweenModels_RoundTripsSelectedHTMLSelection() throws {
    // Arrange
    let origin = EditorModel(markdown: "## Heading\n\n**Bold** and `code` and ==mark==")
    origin.selectAll()
    let html = try #require(origin.selectedHTMLString())
    let destination = EditorModel(markdown: "")

    // Act
    let didPaste = destination.pasteHTML(html)

    // Assert
    #expect(didPaste)
    #expect(destination.document.paragraphs[0].content.block.kind == .heading(level: 2))
    #expect(destination.document.paragraphs[0].content.string == "Heading")
    let bodyLine = destination.document.paragraphs[1].content
    #expect(bodyLine.string == "Bold and code and mark")
    #expect(
      bodyLine.spans == [
        InlineSpan(0..<4, .bold),
        InlineSpan(9..<13, .code),
        InlineSpan(18..<22, .highlight),
      ])
  }
}
