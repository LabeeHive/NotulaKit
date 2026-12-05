import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct GFMEdgeCaseTests {
  @Test(arguments: [
    (
      "excess trailing parentheses and UTF-16 boundaries",
      "🙂 (https://ex.test/a(b)))",
      "🙂 (https://ex.test/a(b)))",
      ["link https://ex.test/a(b) → https://ex.test/a(b)"]
    ),
    (
      "interior unmatched parenthesis",
      "https://ex.test/a(b))+tail",
      "https://ex.test/a(b))+tail",
      ["link https://ex.test/a(b))+tail → https://ex.test/a(b))+tail"]
    ),
    (
      "bare URL punctuation",
      "www.ex.test/a.b?!.,:*_~",
      "www.ex.test/a.b?!.,:*_~",
      ["link www.ex.test/a.b → http://www.ex.test/a.b"]
    ),
    (
      "domain underscore placement",
      "http://a_b.ex.test http://a_b.test http://ex.te_st http://localhost",
      "http://a_b.ex.test http://a_b.test http://ex.te_st http://localhost",
      ["link http://a_b.ex.test → http://a_b.ex.test"]
    ),
    (
      "nested explicit links",
      "[outer [middle [inner](/i)](/m)](/o)",
      "[outer [middle inner](/m)](/o)",
      ["link inner → /i"]
    ),
    (
      "code spans outrank link labels",
      "[pref`](/u)`",
      "[pref](/u)",
      ["code ](/u)"]
    ),
    (
      "angle destinations and internal whitespace",
      "[bad](/a b) [good](</a b>) [space] (/u)",
      "[bad](/a b) good [space] (/u)",
      ["link good → /a b"]
    ),
    (
      "escaped punctuation and backslash parity",
      #"\[x](/u) \&copy; \é \\*yes*"#,
      "[x](/u) &copy; \\é \\yes",
      ["italic yes"]
    ),
    (
      "strike marker runs",
      "~~gone~~ and ~older~ but ~~~keep~~~",
      "gone and older but ~~~keep~~~",
      ["strike gone", "strike older"]
    ),
    (
      "strike encloses bold and code",
      "~~**old** `~~raw~~`~~",
      "old ~~raw~~",
      ["strike old ~~raw~~", "bold old", "code ~~raw~~"]
    ),
  ])
  func import_IndependentInlineFixtures_MatchesTextAndSpans(
    name: String, source: String, expectedText: String, expectedSpans: [String]
  ) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(imported.lines.count == 1, "\(name)")
    #expect(line.string == expectedText, "\(name)")
    #expect(spanDescriptions(in: line).sorted() == expectedSpans.sorted(), "\(name)")
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func import_EntityShapedSuffix_EndsTheExtendedAutolink() throws {
    // Arrange
    let source = "www.ex.test/q&key=value www.ex.test/q&fake7;"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == source)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    let query = "link www.ex.test/q&key=value → http://www.ex.test/q&key=value"
    #expect(spanDescriptions(in: line) == [query, "link www.ex.test/q → http://www.ex.test/q"])
  }

  @Test func import_ExplicitMailAndXMPPSchemes_UsesTheWholeAutolinkText() throws {
    // Arrange
    let source = "mailto:a@ex.test/ xmpp:a@ex.test/res@node.test/next"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == source)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(
      spanDescriptions(in: line) == [
        "link mailto:a@ex.test → mailto:a@ex.test",
        "link xmpp:a@ex.test/res@node.test → xmpp:a@ex.test/res@node.test",
      ])
  }

  @Test func export_ExplicitXMPPAutoLink_ReparsesTheWholeResource() {
    // Arrange
    let address = "xmpp:a@ex.test/res@node.test"
    let line = LineContent(
      text: Array(address.utf16), spans: [InlineSpan(0..<address.utf16.count, .link(address))])

    // Act
    let output = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(output)

    // Assert
    #expect(output == "<\(address)>")
    #expect(reparsed.lines.first?.spans == line.spans)
  }

  @Test func import_EntityText_DoesNotCreateInlineDelimiters() throws {
    // Arrange
    let source = "&#42;fake&#42; *real* &#91;x&#93;(/u)"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == "*fake* real [x](/u)")
    #expect(spanDescriptions(in: line) == ["italic real"])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    ("&#35; &#1234; &#992; &#0;", "# Ӓ Ϡ \u{FFFD}"),
    ("&#X22; &#XD06; &#xcab; &#x1F600;", "\" ആ ಫ 😀"),
    ("&#xD800; &#x110000; &#987654321; &#abcdef0;", "\u{FFFD} \u{FFFD} &#987654321; &#abcdef0;"),
    ("&amp; &lt; &gt; &quot; &apos; &copy; &mdash; &ngE;", "& < > \" ' © — \u{2267}\u{0338}"),
    ("&nbsp; &AElig; &Dcaron; &frac34; &HilbertSpace;", "\u{00A0} Æ Ď ¾ ℋ"),
    (#"\&copy; &copy &MadeUpEntity; &#; &#x;"#, "&copy; &copy &MadeUpEntity; &#; &#x;"),
  ])
  func import_CharacterReferences_DecodesValidEntitiesAndPreservesBytes(
    source: String, expectedText: String
  ) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == expectedText)
    #expect(line.spans.isEmpty)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    ("`&amp; &#42;`", "&amp; &#42;", ["code &amp; &#42;"]),
    ("<a href=\"&ouml;.html\">", "<a href=\"&ouml;.html\">", []),
    (
      "<https://ex.test/?a=1&amp;b=2>",
      "https://ex.test/?a=1&amp;b=2",
      ["link https://ex.test/?a=1&amp;b=2 → https://ex.test/?a=1&amp;b=2"]
    ),
    ("$a &amp; b$", "$a &amp; b$", []),
    ("%% &copy; %%", "%% &copy; %%", []),
  ])
  func import_CharacterReferencesInProtectedRegions_StaysUndecoded(
    source: String, expectedText: String, expectedSpans: [String]
  ) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == expectedText)
    #expect(spanDescriptions(in: line) == expectedSpans)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func import_ForwardReferenceWithUnicodeCaseFold_UsesTheFirstDefinition() throws {
    // Arrange
    let source = "[shown][ẞ   key]\n\n[SS key]: /first\n[ss key]: /second"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(line.string == "shown")
    #expect(spanDescriptions(in: line) == ["link shown → /first"])
  }

  @Test func import_ReferenceLinkForms_ResolvesFullCollapsedAndShortcutDefinitions() throws {
    // Arrange
    let source = #"""
      [Full Label][ref] and [Collapsed][] and [Shortcut] and ![alt][img]

      ```
      [fenced]: /ignored
      ```

      [ref]: /full "Title"
      [collapsed]: </collapsed path> 'Single'
      [shortcut]: /shortcut (Paren)
      [shortcut]: /duplicate
      [img]: /image.png "Alt"
      """#

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(line.string == "Full Label and Collapsed and Shortcut and ![alt][img]")
    #expect(
      spanDescriptions(in: line) == [
        "link Full Label → /full",
        "link Collapsed → /collapsed path",
        "link Shortcut → /shortcut",
      ])
  }

  @Test func import_ReferenceLinkEdgeCases_RespectsFenceAndNestingRules() throws {
    // Arrange
    let source = #"""
      [outer [inner][a]][a] and [code `]`][a] and [fenced] and [a][missing]

      ```
      [fenced]: /inside-fence
      ```

      [a]: /target
      """#

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(line.string == "[outer inner]a and code ] and [fenced] and [a][missing]")
    #expect(
      spanDescriptions(in: line).sorted() == [
        "code ]",
        "link a → /target",
        "link code ] → /target",
        "link inner → /target",
      ])
  }

  @Test func import_MultilineCodeSpan_SeparatesItsVisibleContentFromLineEndings() {
    // Arrange
    let source = "before \u{60}foo\nbar\u{60} after"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let code = imported.lines.flatMap { line in
      line.spans.filter { $0.style == .code }.map {
        String(decoding: line.text[$0.range], as: UTF16.self)
      }
    }.joined(separator: " ")

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(imported.lines.map(\.string) == ["before foo", "bar after"])
    #expect(imported.lines.allSatisfy { !$0.text.contains(0x0A) && !$0.text.contains(0x0D) })
    #expect(code == "foo bar")
  }

  @Test func import_MultilineCodeSpan_SuppressesInnerMarkupAndPreservesOuterStyles() {
    // Arrange
    let source = "**bold** \u{60}foo *not em* [not](/u)\n_also raw_ bar\u{60} *italic*"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(
      imported.lines.map(\.string) == ["bold foo *not em* [not](/u)", "_also raw_ bar italic"])
    #expect(
      spanDescriptions(in: imported.lines[0]).sorted() == [
        "bold bold", "code foo *not em* [not](/u)",
      ])
    #expect(
      spanDescriptions(in: imported.lines[1]).sorted() == [
        "code _also raw_ bar", "italic italic",
      ])
  }

  @Test func import_QuotedMultilineCodeSpan_PreservesQuoteDepthAndBytes() {
    // Arrange
    let source = "> \u{60}\u{60}foo\n> *bar*\n> baz\u{60}\u{60} tail"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(imported.lines.map(\.block.quote) == [1, 1, 1])
    #expect(imported.lines.map(\.string) == ["foo", "*bar*", "baz tail"])
    #expect(spanDescriptions(in: imported.lines[0]) == ["code foo"])
    #expect(spanDescriptions(in: imported.lines[1]) == ["code *bar*"])
    #expect(spanDescriptions(in: imported.lines[2]) == ["code baz"])
  }

  @Test(arguments: [
    ("\u{60}unclosed\nstill literal", ["\u{60}unclosed", "still literal"]),
    ("\u{60}split\n\nparagraph\u{60}", ["\u{60}split", "", "paragraph\u{60}"]),
    ("\u{60}\u{60}mismatch\nclose\u{60}", ["\u{60}\u{60}mismatch", "close\u{60}"]),
  ])
  func import_UnclosedMultilineBackticks_StayLiteral(source: String, expectedLines: [String]) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(imported.lines.map(\.string) == expectedLines)
    #expect(imported.lines.allSatisfy { $0.spans.isEmpty })
  }

  @Test func edit_MultilineCodeSpan_StaysConsistentAndUndoRestoresBytes() {
    // Arrange
    let source = "before \u{60}foo\nbar\u{60} after"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 10))
    model.insert("!")
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)
    while model.history.canUndo { model.undo() }
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    (
      "xhttps://ex.test /https://ex.test *https://ex.test*",
      "xhttps://ex.test /https://ex.test https://ex.test",
      [InlineSpan(34..<49, .link("https://ex.test")), InlineSpan(34..<49, .italic)]
    ),
    (
      "<x@y> x@y <a+b@Ex.test>",
      "x@y x@y a+b@Ex.test",
      [InlineSpan(0..<3, .link("mailto:x@y")), InlineSpan(8..<19, .link("mailto:a+b@Ex.test"))]
    ),
  ])
  func import_RepeatedLinkText_LinksOnlyTheExpectedUTF16Ranges(
    source: String, expectedText: String, expectedSpans: [InlineSpan]
  ) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == expectedText)
    #expect(line.spans == expectedSpans)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func import_AutolinkAfterEmoji_UsesUTF16Offsets() throws {
    // Arrange
    let url = "https://ex.test/a(b)"
    let source = "🙂 (\(url)))"

    // Act
    let line = try #require(MarkdownCodec.importMarkdown(source).lines.first)

    // Assert
    #expect(line.spans == [InlineSpan(4..<(4 + url.utf16.count), .link(url))])
  }

  @Test func import_TableWithEscapedPipes_ParsesCellsBeforeInlineMarkup() throws {
    // Arrange
    let source = #"""
      | a\|b | mark |
      | --- | --- |
      | **`x\|y`** | ~~z\|w~~ |
      """#

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let header = try #require(imported.lines.first)
    let row = try #require(imported.lines.last)

    // Assert
    #expect(
      imported.lines.map(\.block.kind) == [
        .tableHeader, .tableDelimiter(alignments: [.none, .none]), .tableRow,
      ])
    #expect(cells(in: header) == ["a|b", "mark"])
    #expect(cells(in: row) == ["x|y", "z|w"])
    #expect(spanDescriptions(in: row).sorted() == ["bold x|y", "code x|y", "strike z|w"])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    ("| x|", "x"),
    (#"| x\|"#, "x|"),
    (#"| x\\|"#, #"x\"#),
    (#"| x\\\|"#, #"x\|"#),
    (#"| x\\\\|"#, #"x\\"#),
    (#"| x\\\\\|"#, #"x\\|"#),
  ])
  func import_FinalTablePipe_AccountsForConsecutiveBackslashes(
    row: String, expectedCell: String
  ) throws {
    // Arrange
    let source = [row, "| --- |", row].joined(separator: "\n")

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let header = try #require(imported.lines.first)
    let body = try #require(imported.lines.last)

    // Assert
    #expect(header.block.kind == .tableHeader)
    #expect(body.block.kind == .tableRow)
    #expect(cells(in: header) == [expectedCell])
    #expect(cells(in: body) == [expectedCell])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func export_EditedTableCellWithPipes_PreservesCodeAndLinkSpans() throws {
    // Arrange
    let source = #"""
      | code | link |
      | --- | --- |
      | `a\|b` | [c\|d](/dest) |
      """#
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 1))

    // Act
    model.insert("X")
    let output = model.document.exportMarkdown()
    let row = try #require(MarkdownCodec.importMarkdown(output).lines.last)

    // Assert
    #expect(row.block.kind == .tableRow)
    #expect(cells(in: row) == ["aX|b", "c|d"])
    #expect(row.spans == [InlineSpan(0..<4, .code), InlineSpan(5..<8, .link("/dest"))])
    model.undo()
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test func import_TableWithMismatchedHeaderAndDelimiter_KeepsParagraphs() {
    // Arrange
    let source = "| alpha | beta |\n| --- |\n| value |"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.map(\.block.kind) == [.paragraph, .paragraph, .paragraph])
    #expect(imported.lines.map(\.string) == ["| alpha | beta |", "| --- |", "| value |"])
  }

  @Test func import_TableBeforeQuote_KeepsSeparateBlockBoundaries() throws {
    // Arrange
    let source = "| item | qty |\n| --- | --- |\n| pear | 1 |\n> after"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let row = try #require(imported.lines.dropFirst(2).first)
    let quote = try #require(imported.lines.last)

    // Assert
    #expect(
      imported.lines.map(\.block.kind) == [
        .tableHeader, .tableDelimiter(alignments: [.none, .none]), .tableRow, .paragraph,
      ])
    #expect(cells(in: row) == ["pear", "1"])
    #expect(quote.block.quote == 1)
    #expect(quote.string == "after")
  }

  @Test func import_TaskListWithMarkup_KeepsDepthStateAndStyles() throws {
    // Arrange
    let source = "- [X] **Review `a|b`**\n  - [ ] ~~Draft~~\n  - [x] `~literal~`\n- Ordinary"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines
    let first = try #require(lines.first)
    let nested = try #require(lines.dropFirst().first)
    let verbatim = try #require(lines.dropFirst(2).first)

    // Assert
    #expect(lines.map(\.block.depth) == [0, 1, 1, 0])
    #expect(lines.map(\.block.kind.task) == [.done, .open, .done, nil])
    #expect(lines.map(\.string) == ["Review a|b", "Draft", "~literal~", "Ordinary"])
    #expect(spanDescriptions(in: first).sorted() == ["bold Review a|b", "code a|b"])
    #expect(spanDescriptions(in: nested) == ["strike Draft"])
    #expect(spanDescriptions(in: verbatim) == ["code ~literal~"])
  }

  @Test func import_NonTaskMarkers_DoesNotCreateCheckboxes() {
    // Arrange
    let source = #"""
      - [x]adjacent
      - [y] other
      - \[x] escaped
      - `[x]` code
      - later [x] marker
      """#

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines.map(\.block.kind.task) == [nil, nil, nil, nil, nil])
    #expect(
      lines.map(\.string) == [
        "[x]adjacent", "[y] other", "[x] escaped", "[x] code", "later [x] marker",
      ])
  }

  @Test func import_FenceEndingAtQuoteBoundary_SeesTheFollowingParagraph() {
    // Arrange
    let source = "> ~~~\n> inside\noutside"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.map(\.block.kind) == [.fence(marker: "~~~"), .code, .paragraph])
    #expect(imported.lines.map(\.block.quote) == [1, 1, 0])
    #expect(imported.lines.map(\.string) == ["", "inside", "outside"])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    ("~~~\n x\n~~~\nafter", [" x"]),
    (" ~~~\n x\n  y\n~~~\nafter", ["x", " y"]),
    ("  ~~~\n x\n   y\tz\n  ~~~\nafter", ["x", " y\tz"]),
    ("  ~~~\n\tx\n  \ty\n~~~", ["  x", "\ty"]),
    ("   ~~~\n   x", ["x"]),
    ("  ~~~\n    ~~~\n  ~~~", ["  ~~~"]),
    (">   ~~~\n>    x\n>   ~~~\n\nafter", [" x"]),
    (">   ~~~\n> \tx\n>   ~~~", ["x"]),
    (">   ~~~\n>\tx\n>   ~~~", ["x"]),
  ])
  func import_IndentedFence_StripsOnlyItsOpeningIndentation(source: String, expectedCode: [String])
  {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let code = imported.lines.filter { $0.block.kind == .code }.map(\.string)

    // Assert
    #expect(code == expectedCode)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func export_EditedCodeInAnIndentedQuoteFence_RestoresItsOpeningIndentation() {
    // Arrange
    let source = ">   ~~~\r\n>  x\r\n>   ~~~\r\n\r\nafter"
    let imported = MarkdownCodec.importMarkdown(source)
    var lines = imported.lines
    lines[1] = LineContent(" edited", block: lines[1].block)
    lines[4] = LineContent("after edit")

    // Act
    let output = MarkdownCodec.exportMarkdown(lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(output == ">   ~~~\r\n>    edited\r\n>   ~~~\r\n\r\nafter edit")
    #expect(MarkdownCodec.importMarkdown(output).lines[1].string == " edited")
  }

  @Test func export_EditedOpeningFence_PreservesTheCodeIndentationAndLineEndings() {
    // Arrange
    let source = "  ~~~swift\r\n   let a = 1\r\n~~~"
    let imported = MarkdownCodec.importMarkdown(source)
    var lines = imported.lines
    lines[0] = LineContent("text", block: lines[0].block)

    // Act
    let output = MarkdownCodec.exportMarkdown(lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(output == "~~~text\r\n let a = 1\r\n~~~")
    #expect(MarkdownCodec.importMarkdown(output).lines[1].string == " let a = 1")
  }

  @Test(arguments: [
    (
      "- ```swift\n  let x = 1\n  ```\nafter",
      [BlockKind.fence(marker: "```"), .code, .fence(marker: "```"), .paragraph],
      ["swift", "let x = 1", "", "after"]
    ),
    (
      "10. ```swift\n    let x = 1\n    ```\n- next",
      [
        BlockKind.fence(marker: "```"), .code, .fence(marker: "```"),
        .bullet(marker: 0x2D, task: nil),
      ],
      ["swift", "let x = 1", "", "next"]
    ),
    (
      "- a\n- ```\n  b\n\n  ```\n- c",
      [
        BlockKind.bullet(marker: 0x2D, task: nil), .fence(marker: "```"), .code, .code,
        .fence(marker: "```"), .bullet(marker: 0x2D, task: nil),
      ],
      ["a", "", "b", "", "", "c"]
    ),
    (
      "> - ~~~\n>   let x = 1\n>   ~~~~\n> after",
      [BlockKind.fence(marker: "~~~"), .code, .fence(marker: "~~~~"), .paragraph],
      ["", "let x = 1", "", "after"]
    ),
    (
      "- ````swift\n  ```\n  ````\nafter",
      [BlockKind.fence(marker: "````"), .code, .fence(marker: "````"), .paragraph],
      ["swift", "```", "", "after"]
    ),
    (
      "- ```swift\n  let x = 1\n- next",
      [BlockKind.fence(marker: "```"), .code, .bullet(marker: 0x2D, task: nil)],
      ["swift", "let x = 1", "next"]
    ),
  ])
  func import_FenceOnListItemLine_ParsesCodeAndClosingBoundary(
    source: String, expectedKinds: [BlockKind], expectedStrings: [String]
  ) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lines.map(\.block.kind) == expectedKinds)
    #expect(imported.lines.map(\.string) == expectedStrings)
    #expect(exported.utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    ("- ```a`b\n  body", [BlockKind.bullet(marker: 0x2D, task: nil), .paragraph]),
    ("- [ ] ```swift\n  body", [BlockKind.bullet(marker: 0x2D, task: .open), .paragraph]),
    ("-     ```swift\n  body", [BlockKind.bullet(marker: 0x2D, task: nil), .paragraph]),
  ])
  func import_ListItemNotStartingAFence_StaysAListItem(
    source: String, expectedKinds: [BlockKind]
  ) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lines.map(\.block.kind) == expectedKinds)
    #expect(exported.utf8.elementsEqual(source.utf8))
  }

  @Test func edit_CodeAndAdjacentLineInListItemFence_StaysConsistent() {
    // Arrange
    let source = "- ```swift\n  let x = 1\n  ```\nafter"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 9))
    model.insert("0")
    model.setCaret(TextPosition(paragraph: 3, offset: 5))
    model.insert("!")
    let edited = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(edited)

    // Assert
    #expect(edited == "- ```swift\n  let x = 10\n  ```\nafter!")
    #expect(
      reparsed.lines.map(\.block.kind) == [
        .fence(marker: "```"), .code, .fence(marker: "```"), .paragraph,
      ])
    #expect(reparsed.lines.map(\.string) == ["swift", "let x = 10", "", "after!"])
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)
    while model.history.canUndo { model.undo() }
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test func export_EditedOpeningOrBodyInWideListFence_AdjustsClosingFence() {
    // Arrange
    let source = "10. ```swift\n    let x = 1\n    ```\nafter"
    let imported = MarkdownCodec.importMarkdown(source)
    var editedOpen = imported.lines
    editedOpen[0] = LineContent("rust", block: editedOpen[0].block)
    var editedBody = imported.lines
    editedBody[1] = LineContent("```", block: editedBody[1].block)

    // Act
    let openOutput = MarkdownCodec.exportMarkdown(editedOpen)
    let openReparsed = MarkdownCodec.importMarkdown(openOutput)
    let bodyOutput = MarkdownCodec.exportMarkdown(editedBody)
    let bodyReparsed = MarkdownCodec.importMarkdown(bodyOutput)

    // Assert
    #expect(openOutput == "```rust\nlet x = 1\n```\nafter")
    #expect(
      openReparsed.lines.map(\.block.kind) == [
        .fence(marker: "```"), .code, .fence(marker: "```"), .paragraph,
      ])
    #expect(openReparsed.lines.map(\.string) == ["rust", "let x = 1", "", "after"])
    #expect(bodyOutput == "````swift\n```\n````\nafter")
    #expect(
      bodyReparsed.lines.map(\.block.kind) == [
        .fence(marker: "````"), .code, .fence(marker: "````"), .paragraph,
      ])
    #expect(bodyReparsed.lines.map(\.string) == ["swift", "```", "", "after"])
  }

  @Test func import_UnmarkedQuoteContinuation_KeepsTheQuoteDepth() {
    // Arrange
    let source = "> alpha\nbeta"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.map(\.string) == ["alpha", "beta"])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(imported.lines.map(\.block.quote) == [1, 1])
  }

  @Test func import_NestedQuoteLazyContinuation_RespectsBreaksAndEdits() {
    // Arrange
    let source = "> > deep\nstill deep\n\noutside\n> lead\n# heading"
    let model = EditorModel(markdown: source)

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    model.setCaret(TextPosition(paragraph: 0, offset: 4))
    model.insert("!")
    let afterEdit = model.document.exportMarkdown()

    // Assert
    #expect(imported.lines.map(\.block.quote) == [2, 2, 0, 0, 1, 0])
    #expect(imported.lines.last?.block.kind == .heading(level: 1))
    #expect(afterEdit == "> > deep!\nstill deep\n\noutside\n> lead\n# heading")
    model.undo()
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test func import_ListMarkerFollowedByTab_ComputesNestedColumnAndPreservesTab() {
    // Arrange
    let source = "-\touter\n    -\tnested\n   -\tsibling"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lines.map(\.block.depth) == [0, 1, 0])
    #expect(imported.lines.map(\.string) == ["outer", "nested", "sibling"])
    #expect(exported.utf8.elementsEqual(source.utf8))
  }

  @Test func import_MixedLineEndings_RecognizesEachPhysicalLine() {
    // Arrange
    let source = "# first\r# second\n# third\r\nlast"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(
      MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding).utf8
        .elementsEqual(
          source.utf8))
    #expect(
      imported.lines.map(\.block.kind) == [
        .heading(level: 1), .heading(level: 1), .heading(level: 1), .paragraph,
      ])
  }

  @Test func edit_MixedLineEndings_PreservesUntouchedLineEndings() {
    // Arrange
    let source = "first\r\nsecond\nthird\rfourth"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: 6))

    // Act
    model.insert("!")
    let exported = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(exported)

    // Assert
    #expect(exported == "first\r\nsecond!\nthird\rfourth")
    #expect(reparsed.lines.map(\.string) == ["first", "second!", "third", "fourth"])
    model.undo()
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test func import_StandaloneCR_ParsesBlocksAndPreservesBytes() {
    // Arrange
    let source = "# heading\r- item\rbody"
    let model = EditorModel(markdown: source)

    // Act
    let untouched = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 2, offset: 4))
    model.insert("!")
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(untouched.utf8.elementsEqual(source.utf8))
    #expect(
      model.document.contents.map(\.block.kind) == [
        .heading(level: 1), .bullet(marker: 0x2D, task: nil), .paragraph,
      ])
    #expect(edited == "# heading\r- item\rbody!")
  }

  @Test func import_LeadingByteOrderMark_LeavesOnlyMidDocumentCharactersVisible() {
    // Arrange
    let source = "\u{FEFF}# title\n\u{FEFF}body"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(imported.lines.last?.string == "\u{FEFF}body")
    #expect(imported.lines.map(\.block.kind) == [.heading(level: 1), .paragraph])
  }

  @Test func edit_DocumentWithLeadingBOM_PreservesBOMAcrossEdits() {
    // Arrange
    let source = "\u{FEFF}# title\nbody"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 4))
    model.insert("!")
    let afterAdjacentEdit = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    model.insert("?")
    let afterFirstLineEdit = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(afterFirstLineEdit)

    // Assert
    #expect(afterAdjacentEdit.utf8.elementsEqual("\u{FEFF}# title\nbody!".utf8))
    #expect(afterFirstLineEdit.utf8.elementsEqual("\u{FEFF}# title?\nbody!".utf8))
    #expect(reparsed.lines.map(\.block.kind) == [.heading(level: 1), .paragraph])
  }

  @Test(arguments: ["\n", "\r\n"])
  func edit_FirstHeading_PreservesTheFollowingBlocksAndUnicodeSpans(newline: String) throws {
    // Arrange
    let tail = ["", "", "- [x] task", "  - child", "", "> 👩🏽‍💻 [e\u{301}😀](/a) and `x`", ""]
      .joined(separator: newline)
    let source = "# start" + tail
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    model.insert("!")
    let output = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(output)
    let quote = try #require(reparsed.lines.dropLast().last)

    // Assert
    #expect(output.utf8.elementsEqual(("# start!" + tail).utf8))
    let items = reparsed.lines.filter { $0.block.kind.isList }
    #expect(items.map(\.block.depth) == [0, 1])
    #expect(items.first?.block.kind.task == .done)
    #expect(quote.block.quote == 1)
    #expect(quote.string == "👩🏽‍💻 e\u{301}😀 and x")
    #expect(quote.spans == [InlineSpan(8..<12, .link("/a")), InlineSpan(17..<18, .code)])
    model.undo()
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test func import_ThematicBreakBetweenItems_EndsTheList() {
    // Arrange
    let source = "* north\n* * *\n* south"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(
      lines.map(\.block.kind) == [
        .bullet(marker: 0x2A, task: nil), .rule, .bullet(marker: 0x2A, task: nil),
      ])
    #expect(lines.map(\.block.depth) == [0, 0, 0])
  }

  @Test func import_ListMarkerWidth_DistinguishesNestedAndRootItems() {
    // Arrange
    let source = "10) outer\n    - nested\n   - sibling"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines.map(\.block.depth) == [0, 1, 0])
    #expect(lines.map(\.string) == ["outer", "nested", "sibling"])
  }

  @Test(arguments: [
    (
      "lead\n2. still prose\n1. first\n9. second",
      [
        BlockKind.paragraph, .paragraph, .ordered(number: 1, delimiter: 0x2E, task: nil),
        .ordered(number: 9, delimiter: 0x2E, task: nil),
      ]
    ),
    (
      "alpha\n*\n\nbeta\n1.",
      [BlockKind.paragraph, .paragraph, .paragraph, .paragraph, .paragraph]
    ),
    (
      "> lead\n> 2) still prose\n> 1) first",
      [BlockKind.paragraph, .paragraph, .ordered(number: 1, delimiter: 0x29, task: nil)]
    ),
    (
      "- item\n  2. still prose\n  continuation\n  3. still prose\n2. root",
      [
        BlockKind.bullet(marker: 0x2D, task: nil), .paragraph, .paragraph, .paragraph,
        .ordered(number: 2, delimiter: 0x2E, task: nil),
      ]
    ),
    (
      "lead\n- []()",
      [BlockKind.paragraph, .bullet(marker: 0x2D, task: nil)]
    ),
  ])
  func import_PrecedingParagraph_OnlyAllowsAnInterruptingListMarker(
    source: String, expectedKinds: [BlockKind]
  ) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.map(\.block.kind) == expectedKinds)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func export_ContinuationAfterChangingThePrecedingBlock_EscapesTheListMarker() {
    // Arrange
    let source = "lead\r\n2. still prose\r\n"
    let imported = MarkdownCodec.importMarkdown(source)
    var lines = imported.lines
    lines[0] = LineContent("lead", block: BlockStyle(kind: .heading(level: 1)))

    // Act
    let output = MarkdownCodec.exportMarkdown(lines, lineEnding: imported.lineEnding)
    let reopened = MarkdownCodec.importMarkdown(output)

    // Assert
    #expect(output == "# lead\r\n2\\. still prose\r\n")
    #expect(reopened.lines.map(\.block.kind) == [.heading(level: 1), .paragraph, .paragraph])
    #expect(reopened.lines[1].string == "2. still prose")
  }

  @Test(arguments: [
    ("2. item", BlockKind.ordered(number: 2, delimiter: 0x2E, task: nil)),
    ("*", BlockKind.bullet(marker: 0x2A, task: nil)),
  ])
  func export_NonInterruptingListAfterAnEditedParagraph_InsertsABlankLine(
    source: String, expectedKind: BlockKind
  ) {
    // Arrange
    let lines = [LineContent("lead")] + MarkdownCodec.importMarkdown(source).lines

    // Act
    let output = MarkdownCodec.exportMarkdown(lines)
    let reopened = MarkdownCodec.importMarkdown(output)

    // Assert
    #expect(output == "lead\n\n" + source)
    #expect(reopened.lines.map(\.block.kind) == [.paragraph, .paragraph, expectedKind])
  }

  @Test func import_IndentedCodeAfterParagraphBreak_UsesTheSpecifiedBlockKinds() {
    // Arrange
    let source = "lead\n    still prose\n\n    code\nend"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(
      imported.lines.map(\.block.kind) == [
        .paragraph, .paragraph, .paragraph, .code, .paragraph,
      ])
    #expect(imported.lines.map(\.string) == ["lead", "    still prose", "", "code", "end"])
  }

  @Test(arguments: [
    (
      "    let x = 1\n    let y = 2\nend",
      [BlockKind.code, .code, .paragraph],
      ["let x = 1", "let y = 2", "end"]
    ),
    (
      "\tlet x = 1\n  \tlet y = 2\n\t\tindented",
      [BlockKind.code, .code, .code],
      ["let x = 1", "let y = 2", "\tindented"]
    ),
    (
      ">     quoted\n>\t\tdeep",
      [BlockKind.code, .code],
      ["quoted", "  deep"]
    ),
    (
      "lead\n\tstill prose\n    also prose",
      [BlockKind.paragraph, .paragraph, .paragraph],
      ["lead", "\tstill prose", "    also prose"]
    ),
    (
      "    \n\t\n    code",
      [BlockKind.paragraph, .paragraph, .code],
      ["    ", "\t", "code"]
    ),
  ])
  func import_IndentedCodeBlocks_StripsFourColumnsAndPreservesBytes(
    source: String, expectedKinds: [BlockKind], expectedStrings: [String]
  ) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lines.map(\.block.kind) == expectedKinds)
    #expect(imported.lines.map(\.string) == expectedStrings)
    #expect(exported.utf8.elementsEqual(source.utf8))
  }

  @Test func edit_IndentedCodeAndAdjacentParagraph_PreservesUntouchedBytesAndRoundTrips() {
    // Arrange
    let source = "lead\r\n\r\n\tfirst\r\n    second\r\nend"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 3, offset: 6))
    model.insert("!")
    model.setCaret(TextPosition(paragraph: 4, offset: 3))
    model.insert("?")
    let edited = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(edited)

    // Assert
    #expect(edited == "lead\r\n\r\n\tfirst\r\n    second!\r\nend?")
    #expect(
      reparsed.lines.map(\.block.kind) == [
        .paragraph, .paragraph, .code, .code, .paragraph,
      ])
    #expect(reparsed.lines.map(\.string) == ["lead", "", "first", "second!", "end?"])
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)
    while model.history.canUndo { model.undo() }
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [BlockKind.paragraph, .bullet(marker: 45, task: nil)])
  func export_IndentedCodeAfterFormattedTab_PreservesLiteralMarkers(kind: BlockKind) {
    // Arrange
    let lines = [
      LineContent("\t", spans: [InlineSpan(0..<1, .code)], block: BlockStyle(kind: kind)),
      LineContent("x**y**", block: BlockStyle(kind: .code)),
      LineContent("- z", block: BlockStyle(kind: .code)),
    ]

    // Act
    let output = MarkdownCodec.exportMarkdown(lines)
    let reopened = MarkdownCodec.importMarkdown(output).lines

    // Assert
    #expect(output.hasSuffix("\n\n    x**y**\n    - z"))
    #expect(Array(reopened.suffix(2)) == Array(lines.suffix(2)))
  }

  @Test func export_IndentedCodeAfterParagraph_InsertsBlankLineSeparator() {
    // Arrange
    let lines = [
      LineContent("lead"),
      LineContent("let x = 1", block: BlockStyle(kind: .code)),
    ]

    // Act
    let output = MarkdownCodec.exportMarkdown(lines)
    let reopened = MarkdownCodec.importMarkdown(output)

    // Assert
    #expect(output == "lead\n\n    let x = 1")
    #expect(reopened.lines.map(\.block.kind) == [.paragraph, .paragraph, .code])
    #expect(reopened.lines[2].string == "let x = 1")
  }

  @Test func export_IndentedContinuationAfterHeadingChange_KeepsParagraphKind() {
    // Arrange
    let source = "lead\n    still prose"
    let imported = MarkdownCodec.importMarkdown(source)
    var lines = imported.lines
    lines[0] = LineContent("lead", block: BlockStyle(kind: .heading(level: 1)))

    // Act
    let output = MarkdownCodec.exportMarkdown(lines)
    let reopened = MarkdownCodec.importMarkdown(output)

    // Assert
    #expect(reopened.lines.map(\.block.kind) == [.heading(level: 1), .paragraph])
    #expect(reopened.lines[1].string == "    still prose")
  }

  @Test func import_OrderedListMarker_RejectsTenDigits() {
    // Act
    let lines = MarkdownCodec.importMarkdown("123456789. nine\n\n1234567890. ten").lines

    // Assert
    #expect(
      lines.map(\.block.kind) == [
        .ordered(number: 123_456_789, delimiter: 0x2E, task: nil), .paragraph, .paragraph,
      ])
  }

  @Test func import_TableWithShortAndLongRows_UsesTheHeaderWidth() throws {
    // Arrange
    let source = "| key | value |\n| :- | -: |\n| short |\n| wide | yes | ignored |"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let short = try #require(imported.lines.dropFirst(2).first)
    let long = try #require(imported.lines.last)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(cells(in: short) == ["short", ""])
    #expect(cells(in: long) == ["wide", "yes"])
  }

  @Test func edit_TableHeaderShrinkAndExpand_KeepsBodyRowsConsistent() throws {
    // Arrange
    let source = "| a | b |\n| :-: | --: |\n| 1 | 2 |"
    let model = EditorModel(markdown: source)

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1), head: TextPosition(paragraph: 0, offset: 2))
    model.deleteSelection()
    let afterShrink = model.document.exportMarkdown()
    let headerID = model.document.paragraphs[0].id
    try model.document.apply(
      TransactionSpecification(
        operations: [
          .setContent(
            id: headerID, content: LineContent("a\tb", block: BlockStyle(kind: .tableHeader)))
        ], origin: .command))
    let fixups = StructureRules.fixups(model.document)
    if !fixups.isEmpty {
      try model.document.apply(TransactionSpecification(operations: fixups, origin: .command))
    }
    let afterExpand = model.document.exportMarkdown()

    // Assert
    #expect(afterShrink == "| ab |\n| :-: |\n| 1 | 2 |")
    #expect(afterExpand == "| a | b |\n| :-: | --- |\n| 1 |  |")
    #expect(RoundTrip.problems(model: model.document.contents, exported: afterExpand).isEmpty)
  }

  @Test func edit_ShortAndLongTableRows_NormalizesEditedRowsAndRestoresOnUndo() {
    // Arrange
    let source = "| key | value |\n| :- | -: |\n| short |\n| wide | yes | ignored |"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 2, offset: 6))
    model.insert("added")
    model.setCaret(TextPosition(paragraph: 3, offset: 4))
    model.insert("!")
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(edited == "| key | value |\n| :- | -: |\n| short | added |\n| wide! | yes |")
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)
    while model.history.canUndo { model.undo() }
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    #"![**親** `code`](<images/空 白.png> "Title")"#,
    #"![alt][ref]"# + "\r\n\r\n" + #"[ref]: ./asset.png "Title""#,
    #"| Asset | Status |"# + "\n| --- | --- |\n" + #"| ![a\|b](./asset.png) | ready |"#,
    #"[![Play](poster.png)](clip.mp4)"#,
    #"![](asset.png "")"#,
    #"<video controls src="./clip.mp4"></video>"#,
    #"![[clip.mp4]] ![[paper.pdf#page=3]]"#,
  ])
  func export_UneditedMediaReference_PreservesTheSourceBytes(source: String) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let output = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(output.utf8.elementsEqual(source.utf8))
  }

  @Test func import_InlineImage_IsNotMisclassifiedAsLink() throws {
    // Arrange
    let source = #"![alt](https://example.com/a.png) and \![escaped](/u) and [![play](p.png)](/v)"#

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(
      spanDescriptions(in: line) == [
        "link escaped → /u",
        "link ![play](p.png) → /v",
      ])
  }

  @Test func import_EmailAutolinkWithUnderscore_LinksFullAddress() {
    // Arrange
    let source = "a.b-c_d@a.b\n\na.b-c_d@a.b.\n\na.b-c_d@a.b-\n\na.b-c_d@a.b_"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
    #expect(spanDescriptions(in: imported.lines[0]) == ["link a.b-c_d@a.b → mailto:a.b-c_d@a.b"])
    #expect(spanDescriptions(in: imported.lines[2]) == ["link a.b-c_d@a.b → mailto:a.b-c_d@a.b"])
    #expect(imported.lines[4].spans.isEmpty)
    #expect(imported.lines[6].spans.isEmpty)
  }

  @Test(arguments: [
    (
      "> foo\n    - bar",
      [BlockKind.paragraph, .paragraph],
      [1, 1]
    ),
    (
      "- a\n - b\n  - c\n   - d\n    - e",
      [
        BlockKind.bullet(marker: 0x2D, task: nil), .bullet(marker: 0x2D, task: nil),
        .bullet(marker: 0x2D, task: nil), .bullet(marker: 0x2D, task: nil), .paragraph,
      ],
      [0, 0, 0, 0, 0]
    ),
    (
      "1. a\n\n  2. b\n\n    3. c",
      [
        BlockKind.ordered(number: 1, delimiter: 0x2E, task: nil), .paragraph,
        .ordered(number: 2, delimiter: 0x2E, task: nil), .paragraph, .code,
      ],
      [0, 0, 0, 0, 0]
    ),
  ])
  func import_FourSpaceListMarkerWithoutParentList_IsNotAListItem(
    source: String, expectedKinds: [BlockKind], expectedQuotes: [Int]
  ) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.map(\.block.kind) == expectedKinds)
    #expect(imported.lines.map(\.block.quote) == expectedQuotes)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test(arguments: [
    ("``` foo\\+bar\nfoo\n```", "foo+bar"),
    ("``` f&ouml;&ouml;\nfoo\n```", "föö"),
  ])
  func import_FencedCodeInfoString_UnescapesBackslashesAndDecodesEntities(
    source: String, expectedInfo: String
  ) throws {
    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let opening = try #require(imported.lines.first)

    // Assert
    #expect(opening.block.kind == .fence(marker: "```"))
    #expect(opening.string == expectedInfo)
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func import_LinkReferenceAfterParagraph_DoesNotInterruptParagraph() {
    // Arrange
    let interrupted = "Foo\n[bar]: /baz\n\n[bar]"
    let afterHeading = "# [Foo]\n[foo]: /url\n> bar"

    // Act
    let interruptedImport = MarkdownCodec.importMarkdown(interrupted)
    let headingImport = MarkdownCodec.importMarkdown(afterHeading)

    // Assert
    #expect(interruptedImport.lines[3].spans.isEmpty)
    #expect(
      MarkdownCodec.exportMarkdown(interruptedImport.lines).utf8.elementsEqual(interrupted.utf8))
    #expect(spanDescriptions(in: headingImport.lines[0]) == ["link Foo → /url"])
    #expect(
      MarkdownCodec.exportMarkdown(headingImport.lines).utf8.elementsEqual(afterHeading.utf8))
  }

  @Test func import_InlineLinkDestinationWithEntities_DecodesCharacterReferences() throws {
    // Arrange
    let source = "[foo](/f&ouml;&ouml;) [bar](</a&amp;b>)"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let line = try #require(imported.lines.first)

    // Assert
    #expect(line.string == "foo bar")
    #expect(spanDescriptions(in: line) == ["link foo → /föö", "link bar → /a&b"])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  @Test func import_NestedListWithTabIndent_ExpandsTabStopsForDepth() {
    // Arrange
    let source = " - foo\n   - bar\n\t - baz"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.map(\.block.depth) == [0, 1, 2])
    #expect(imported.lines.map(\.string) == ["foo", "bar", "baz"])
    #expect(MarkdownCodec.exportMarkdown(imported.lines).utf8.elementsEqual(source.utf8))
  }

  private func spanDescriptions(in line: LineContent) -> [String] {
    line.spans.map { span in
      let text = String(decoding: line.text[span.range], as: UTF16.self)
      switch span.style {
      case .link(let destination, _): return "link \(text) → \(destination)"
      case .bold: return "bold \(text)"
      case .italic: return "italic \(text)"
      case .strike: return "strike \(text)"
      case .highlight: return "highlight \(text)"
      case .code: return "code \(text)"
      }
    }
  }

  private func cells(in line: LineContent) -> [String] {
    TableSyntax.cellRanges(line.text).map { String(decoding: line.text[$0], as: UTF16.self) }
  }
}
