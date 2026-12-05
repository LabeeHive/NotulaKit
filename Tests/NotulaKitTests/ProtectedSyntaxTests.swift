import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ProtectedSyntaxTests {
  @Test(arguments: ["<pre>", "<div>"])
  func newline_InHTMLBody_KeepsInsertedAndPastedTextLiteral(opener: String) {
    // Arrange
    let closer = opener == "<pre>" ? "</pre>" : "</div>"
    let source = opener + "\nabc\n" + closer + "\n\nAfter"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: 3))

    // Act
    model.newline()
    model.insert("#")
    model.insert(" ")
    model.insertMarkdown("**text**\r\n*more*\rfinal")
    let edited = model.document.exportMarkdown()
    model.undo()

    // Assert
    #expect(edited == opener + "\nabc\n# **text**\n*more*\nfinal\n" + closer + "\n\nAfter")
    #expect(model.document.contents[2].block.kind == .paragraph)
    #expect(model.document.contents[2].string == "# ")
  }

  @Test func newline_AtUnclosedHTMLEnd_RemainsLiteral() {
    // Arrange
    let model = EditorModel(markdown: "<pre>\nbody")
    model.setCaret(TextPosition(paragraph: 1, offset: 4))

    // Act
    model.newline()
    model.insert("#")
    model.insert(" ")

    // Assert
    #expect(model.document.exportMarkdown() == "<pre>\nbody\n# ")
    #expect(model.document.contents[2].block.kind == .paragraph)
  }

  @Test(arguments: ["", "\n<pre>b</pre>"])
  func newline_AfterExplicitHTMLCloser_ResumesShortcuts(suffix: String) {
    // Arrange
    let model = EditorModel(markdown: "<pre>\nbody\n</pre>" + suffix)
    model.setCaret(TextPosition(paragraph: 2, offset: 6))

    // Act
    model.newline()
    model.insert("#")
    model.insert(" ")

    // Assert
    #expect(model.document.contents[3].block.kind == .heading(level: 1))
  }

  @Test(arguments: ["\n", "\r", "\r\n"])
  func insert_InsideRawHTML_PreservesLiteralDelimitersAndPhysicalLines(ending: String) {
    // Arrange
    let prefix = "\u{FEFF}<div>\(ending)**Keep this**"
    let suffix = "\(ending)</div>\(ending)\(ending)After"
    let source = prefix + suffix
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: "**Keep this**".utf16.count))

    // Act
    model.insert("追")
    let edited = model.document.exportMarkdown()
    let reopened = NoteDocument(markdown: edited)
    let contents = model.document.contents
    model.undo()
    let restored = model.document.exportMarkdown()
    model.redo()

    // Assert
    #expect(edited.utf8.elementsEqual((prefix + "追" + suffix).utf8))
    #expect(contents[1].spans.isEmpty)
    #expect(reopened.contents == contents)
    #expect(restored.utf8.elementsEqual(source.utf8))
    #expect(model.document.exportMarkdown().utf8.elementsEqual(edited.utf8))
  }

  @Test func insert_ProtectedLines_DisablesShortcutsOnlyInsideTheBlock() {
    // Arrange
    let model = EditorModel(markdown: "<div>\n#\n</div>\n\n")
    model.setCaret(TextPosition(paragraph: 1, offset: 1))

    // Act
    model.insert(" ")
    model.setCaret(TextPosition(paragraph: 4, offset: 0))
    model.insert("#")
    model.insert(" ")

    // Assert
    #expect(model.document.paragraphs[1].content.string == "# ")
    #expect(model.document.paragraphs[1].content.block.kind == .paragraph)
    #expect(model.document.paragraphs[4].content.block.kind == .heading(level: 1))
  }

  @Test(arguments: [
    "before <span class=\"a_b\" data-x=\"*c* ~~d~~ https://example.com\">text</span> after",
    "before <!-- *not italic* _not italic_ [link](https://example.com) --> after",
    "before <a href=\"https://example.com/a_b\">label</a> after",
    "before <?xml version=\"1.0\" attr=\"*x*\"?> after",
    "before <![CDATA[*a* _b_ https://example.com]]> after",
  ])
  func parse_InlineHTML_ProtectsInnerSyntax(source: String) {
    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == source)
    #expect(line.spans.isEmpty)
  }

  @Test func parse_InlineHTMLSurroundingMarkdown_KeepsOuterStyles() {
    // Arrange
    let source = "**bold** <span data-x=\"*ignored*\">mid</span> *italic*"

    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == "bold <span data-x=\"*ignored*\">mid</span> italic")
    #expect(line.spans == [InlineSpan(0..<4, .bold), InlineSpan(41..<47, .italic)])
  }

  @Test func parse_InlineObsidianComment_ProtectsInnerSyntaxAndKeepsOuterStyles() {
    // Arrange
    let source =
      "**bold** %% *not italic* _not italic_ ~~strike~~ [a](https://example.com) %% *italic*"

    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(
      line.string
        == "bold %% *not italic* _not italic_ ~~strike~~ [a](https://example.com) %% italic")
    #expect(line.spans == [InlineSpan(0..<4, .bold), InlineSpan(73..<79, .italic)])
  }

  @Test func parse_EscapedAndUnclosedObsidianComment_DoesNotProtectFollowingMarkup() {
    // Arrange
    let escaped = "\\%% *italic* %%"
    let unclosed = "hello %% *italic*"

    // Act
    let escapedLine = MarkdownCodec.importMarkdown(escaped).lines[0]
    let unclosedLine = MarkdownCodec.importMarkdown(unclosed).lines[0]

    // Assert
    #expect(escapedLine.string == "%% italic %%")
    #expect(escapedLine.spans == [InlineSpan(3..<9, .italic)])
    #expect(unclosedLine.string == "hello %% italic")
    #expect(unclosedLine.spans == [InlineSpan(9..<15, .italic)])
  }

  @Test(arguments: [
    "$a_1 + b_2$",
    "$x * y * z$",
    "$\\alpha_1 + \\beta_2$",
    "$f(x) = [a, b](c)$",
    "式$a_1 + b_2$と$c_3 * d_4$です",
    "$$a_1 + b_2$$",
    "inline $$ x_i * y_j + https://example.com $$ end",
    "$\\$5 + a_1$",
  ])
  func parse_InlineMath_ProtectsInnerSyntax(source: String) {
    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == source)
    #expect(line.spans.isEmpty)
  }

  @Test(arguments: [
    ("$5 *and* $10", "$5 and $10", [InlineSpan(3..<6, .italic)]),
    ("$5-$10 *italic*", "$5-$10 italic", [InlineSpan(7..<13, .italic)]),
    ("price is $ *italic*", "price is $ italic", [InlineSpan(11..<17, .italic)]),
    ("$ *italic* $", "$ italic $", [InlineSpan(2..<8, .italic)]),
    ("\\$*italic*\\$", "$italic$", [InlineSpan(1..<7, .italic)]),
  ])
  func parse_NonMathDollarSigns_ParsesSurroundingMarkdown(
    source: String, expectedText: String, expectedSpans: [InlineSpan]
  ) {
    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == expectedText)
    #expect(line.spans == expectedSpans)
  }

  @Test func parse_CodeSpanWithProtectedMarkers_KeepsCodeSpanPriority() {
    // Arrange
    let source = "`$a_1$` `%%*x*%%` `<span class=\"a_b\">` *italic*"

    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == "$a_1$ %%*x*%% <span class=\"a_b\"> italic")
    #expect(
      line.spans == [
        InlineSpan(0..<5, .code),
        InlineSpan(6..<13, .code),
        InlineSpan(14..<32, .code),
        InlineSpan(33..<39, .italic),
      ])
  }

  @Test func parse_MultilineHTMLBlock_ProtectsInnerLinesUntilBlankLine() {
    // Arrange
    let source = """
      <details>
      <summary>*詳細*</summary>
      _中身_ と [link](https://example.com)
      - not list
      # not heading
      </details>

      *after*
      """

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines

    // Assert
    #expect(lines.count == 8)
    #expect(lines[0..<6].allSatisfy { $0.block.kind == .paragraph && $0.spans.isEmpty })
    #expect(lines[1].string == "<summary>*詳細*</summary>")
    #expect(lines[2].string == "_中身_ と [link](https://example.com)")
    #expect(lines[3].string == "- not list")
    #expect(lines[4].string == "# not heading")
    #expect(lines[7].string == "after")
    #expect(lines[7].spans == [InlineSpan(0..<5, .italic)])
    #expect(MarkdownCodec.exportMarkdown(lines) == source)
  }

  @Test func parse_MultilineHTMLCommentAndPre_ProtectsAcrossBlankLines() {
    // Arrange
    let source = """
      <!--
      *comment*

      _still comment_
      -->
      <pre>
      *pre*

      _still pre_
      </pre>
      *after*
      """

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines

    // Assert
    #expect(lines[0..<10].allSatisfy { $0.block.kind == .paragraph && $0.spans.isEmpty })
    #expect(lines[1].string == "*comment*")
    #expect(lines[3].string == "_still comment_")
    #expect(lines[6].string == "*pre*")
    #expect(lines[8].string == "_still pre_")
    #expect(lines[10].string == "after")
    #expect(lines[10].spans == [InlineSpan(0..<5, .italic)])
    #expect(MarkdownCodec.exportMarkdown(lines) == source)
  }

  @Test func parse_MultilineObsidianComment_ProtectsInnerLinesAndPreservesBytes() {
    // Arrange
    let source = """
      %%
      *not italic*
      _not italic_
      # not heading
      - not list
      %%
      *after*
      """

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines

    // Assert
    #expect(lines.count == 7)
    #expect(lines[0..<6].allSatisfy { $0.block.kind == .paragraph && $0.spans.isEmpty })
    #expect(lines[1].string == "*not italic*")
    #expect(lines[3].string == "# not heading")
    #expect(lines[6].string == "after")
    #expect(lines[6].spans == [InlineSpan(0..<5, .italic)])
    #expect(MarkdownCodec.exportMarkdown(lines) == source)
  }

  @Test func parse_MultilineMathBlock_ProtectsInnerLinesIncludingInQuote() {
    // Arrange
    let source = """
      > $$
      > a_1 + b_2 = c_3
      > *not italic*
      > $$
      > *after*
      """

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines

    // Assert
    #expect(lines.count == 5)
    #expect(
      lines[0..<4].allSatisfy {
        $0.block == BlockStyle(kind: .paragraph, quote: 1) && $0.spans.isEmpty
      })
    #expect(lines[1].string == "a_1 + b_2 = c_3")
    #expect(lines[2].string == "*not italic*")
    #expect(lines[4].string == "after")
    #expect(lines[4].spans == [InlineSpan(0..<5, .italic)])
    #expect(MarkdownCodec.exportMarkdown(lines) == source)
  }

  @Test(arguments: [
    "式 $a_1 + b_2$ と **太字**",
    "メモ %% *非表示* _x_ %% 本文",
    "本文 <span class=\"a_b\">内容</span> 続き",
    "$$\na_1 + b_2\n$$",
    "%%\n*comment*\n_line_\n%%",
    "<div>\n*raw*\n_line_\n</div>\n\n*after*",
  ])
  func export_NormalizedProtectedSyntax_RoundTripsWithoutEscaping(source: String) {
    // Arrange
    let imported = MarkdownCodec.importMarkdown(source).lines
    let normalized = imported.map { LineContent(text: $0.text, spans: $0.spans, block: $0.block) }

    // Act
    let exported = MarkdownCodec.exportMarkdown(normalized)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(exported == source)
    #expect(reimported == normalized)
  }

  @Test func edit_LineInsideMultilineMathBlock_KeepsRawSyntaxWithoutEscaping() {
    // Arrange
    let source = "$$\na_1 + b_2\n$$"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: model.document.paragraphs[1].length))
    model.insert(" + c_3")
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == "$$\na_1 + b_2 + c_3\n$$")
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }
}
