import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct LinkTitleTests {
  @Test(arguments: [
    (#"[link](/uri "title")"#, "/uri", "title"),
    ("[link](/uri 'title')", "/uri", "title"),
    ("[link](/uri (title))", "/uri", "title"),
    (#"[link]( /uri  "padded title"  )"#, "/uri", "padded title"),
    (#"[link](</my uri> "angle dest")"#, "/my uri", "angle dest"),
    (#"[link](<> "empty dest")"#, "", "empty dest"),
    ("[link](/uri\t'tab separator')", "/uri", "tab separator"),
  ])
  func import_InlineLinkTitleDelimiters_ParsesDestinationAndTitle(
    source: String, expectedURL: String, expectedTitle: String
  ) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == "link")
    #expect(line.spans == [InlineSpan(0..<4, .link(expectedURL, title: expectedTitle))])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    (#"[a](/u "foo \"bar\" \\baz")"#, #"foo "bar" \baz"#),
    (#"[a](/u 'it\'s ok')"#, "it's ok"),
    (#"[a](/u (paren \(inner\)))"#, "paren (inner)"),
    (#"[a](/u "non-punct \a")"#, #"non-punct \a"#),
    (#"[a](/u "Tom &amp; Jerry &quot;2026&quot;")"#, #"Tom & Jerry "2026""#),
    (#"[a](/u "f&ouml;&ouml; &#35; &#x1F600;")"#, "föö # 😀"),
  ])
  func import_InlineLinkTitleEscapesAndEntities_DecodesContent(
    source: String, expectedTitle: String
  ) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == "a")
    #expect(line.spans == [InlineSpan(0..<1, .link("/u", title: expectedTitle))])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    #"[a](/u "")"#,
    "[a](/u '')",
    "[a](/u ())",
  ])
  func import_EmptyInlineLinkTitle_NormalizesTitleToNil(source: String) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == "a")
    #expect(line.spans == [InlineSpan(0..<1, .link("/u", title: nil))])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(
      NoteDocument(source: source, codec: GFMMarkdownCodec()).export(using: HTMLCodec())
        == "<p><a href=\"/u\">a</a></p>")
  }

  @Test(arguments: [
    #"[a](</u/>"no-space")"#,
    "[a](/u (nested (paren)))",
    #"[a](/u "title" trailing)"#,
    #"[a](/u "unclosed)"#,
    "[a](/u invalid)",
  ])
  func import_InvalidInlineLinkTitle_KeepsLiteralSyntax(source: String) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == source)
    #expect(line.spans.isEmpty)
  }

  @Test func import_ReferenceLinkDefinitionsWithTitles_ResolvesTitleAcrossAllForms() throws {
    // Arrange
    let source = #"""
      [Full][r1] and [Collapsed][] and [Shortcut] and [Empty][r4]

      [r1]: /one "Double \"quoted\" &amp; more"
      [collapsed]: </two path> 'Single \'quoted\''
      [shortcut]: /three (Paren \(title\))
      [r4]: /four ""
      """#

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == "Full and Collapsed and Shortcut and Empty")
    #expect(
      line.spans == [
        InlineSpan(0..<4, .link("/one", title: #"Double "quoted" & more"#)),
        InlineSpan(9..<18, .link("/two path", title: "Single 'quoted'")),
        InlineSpan(23..<31, .link("/three", title: "Paren (title)")),
        InlineSpan(36..<41, .link("/four", title: nil)),
      ])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func edit_LineWithTitledLink_RoundTripsEscapedTitleAndRestoresOnUndo() throws {
    // Arrange
    let source = #"[doc](/note "Say \"hello\" \\ world")"#
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 3))

    // Act
    model.insert("!")
    let edited = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(edited)
    let line = try #require(reparsed.lines.first)

    // Assert
    #expect(edited == #"[doc](/note "Say \"hello\" \\ world")!"#)
    #expect(line.string == "doc!")
    #expect(line.spans == [InlineSpan(0..<3, .link("/note", title: #"Say "hello" \ world"#))])
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)

    model.undo()
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test func export_URLMatchingLabelWithTitle_DoesNotCollapseToAutolink() {
    // Arrange
    let url = "https://example.com"
    let line = LineContent(
      text: Array(url.utf16),
      spans: [InlineSpan(0..<url.utf16.count, .link(url, title: "Example"))])

    // Act
    let printed = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(printed).lines[0]

    // Assert
    #expect(printed == #"[https://example.com](https://example.com "Example")"#)
    #expect(reparsed.string == url)
    #expect(reparsed.spans == line.spans)
  }

  @Test func export_EmptyDestinationWithTitle_RoundTripsThroughAngleDestination() {
    // Arrange
    let line = LineContent(
      text: Array("open".utf16),
      spans: [InlineSpan(0..<4, .link("", title: "Note"))])

    // Act
    let printed = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(printed).lines[0]

    // Assert
    #expect(printed == #"[open](<> "Note")"#)
    #expect(reparsed.string == "open")
    #expect(reparsed.spans == line.spans)
  }

  @Test func export_HTMLCodecAndSpecRenderer_RenderTitledLinks() {
    // Arrange
    let source = #"[a](/path?x=1&y=2 "A & \"B\"") [b][ref]"# + "\n\n" + #"[ref]: /r "Ref <Title>""#
    let imported = MarkdownCodec.importMarkdown(source)
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())
    let specHTML = SpecHTMLRenderer.render(imported.lines)

    // Assert
    #expect(
      html
        == "<p><a href=\"/path?x=1&amp;y=2\" title=\"A &amp; &quot;B&quot;\">a</a> <a href=\"/r\" title=\"Ref &lt;Title&gt;\">b</a></p>\n<p>[ref]: /r &quot;Ref &lt;Title&gt;&quot;</p>"
    )
    #expect(
      specHTML
        == "<p><a href=\"/path?x=1&amp;y=2\" title=\"A &amp; &quot;B&quot;\">a</a> <a href=\"/r\" title=\"Ref &lt;Title&gt;\">b</a></p>"
    )
  }

  @Test func comparable_InlineStyleLinkWithSameURL_OrdersByTitleDeterministically() {
    // Arrange
    let styles: [InlineStyle] = [
      .link("/a", title: "b"),
      .link("/a", title: nil),
      .link("/a", title: "a"),
      .link("/b", title: nil),
    ]

    // Act
    let sorted = styles.sorted()

    // Assert
    #expect(
      sorted == [
        .link("/a", title: nil),
        .link("/a", title: "a"),
        .link("/a", title: "b"),
        .link("/b", title: nil),
      ])
  }
}
