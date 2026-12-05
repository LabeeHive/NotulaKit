import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct SuspiciousEdgeCaseTests {
  // MARK: Emphasis and inline styles

  @Test func exportMarkdown_OverlappingBoldAndHighlightIntraword_RoundTripsBothSpans() {
    // Arrange
    let line = LineContent(
      "abcdefghi",
      spans: [
        InlineSpan(0..<6, .bold),
        InlineSpan(3..<9, .highlight),
      ])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test func exportMarkdown_AdjacentBoldAndItalicIntraword_RoundTripsBothSpans() {
    // Arrange
    let line = LineContent(
      "abcdef",
      spans: [
        InlineSpan(0..<3, .bold),
        InlineSpan(3..<6, .italic),
      ])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test func exportMarkdown_AllNonCodeStylesCombined_RoundTripsAllSpans() {
    // Arrange
    let line = LineContent(
      "all styles",
      spans: [
        InlineSpan(0..<10, .link("https://example.com")),
        InlineSpan(0..<10, .bold),
        InlineSpan(0..<10, .italic),
        InlineSpan(0..<10, .strike),
        InlineSpan(0..<10, .highlight),
      ])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test func toggle_IntrawordItalic_ExportsWithAsteriskNotUnderscore() {
    // Arrange
    let model = EditorModel(markdown: "foobarbaz")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 3),
      head: TextPosition(paragraph: 0, offset: 6))

    // Act
    model.toggle(.italic)
    let exported = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(exported == "foo*bar*baz")
    #expect(reparsed == [model.document.paragraphs[0].content])
  }

  @Test func importMarkdown_IntrawordUnderscore_RemainsLiteral() {
    // Arrange
    let source = "foo_bar_baz and a__b__c"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.count == 1)
    #expect(imported.lines[0].string == source)
    #expect(imported.lines[0].spans.isEmpty)
  }

  @Test func exportMarkdown_EmojiAndCombiningCharactersWithEmphasis_RoundTrips() {
    // Arrange
    let text = "😀e\u{0301}🎉"
    let line = LineContent(
      text,
      spans: [
        InlineSpan(0..<text.utf16.count, .bold),
        InlineSpan(2..<4, .italic),
      ])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test func exportMarkdown_CJKAroundPunctuationEmphasis_RoundTrips() {
    // Arrange
    let source = "日本語**「重要」**です。"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(RoundTrip.stripped(imported.lines))
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(imported.lines[0].string == "日本語「重要」です。")
    #expect(imported.lines[0].spans == [InlineSpan(3..<7, .bold)])
    #expect(reparsed == imported.lines)
  }

  @Test func canonicalSpans_SurrogatePairSplitBoundary_ExpandsToFullScalar() {
    // Arrange
    let text = Array("a😀b".utf16)

    // Act
    let spans = InlinePrinter.canonicalSpans([InlineSpan(2..<3, .bold)], text: text)

    // Assert
    #expect(spans == [InlineSpan(1..<3, .bold)])
  }

  @Test func canonicalSpans_EdgeWhitespace_TrimsEmphasisButPreservesCodeAndLink() {
    // Arrange
    let text = Array("  hello  ".utf16)

    // Act
    let bold = InlinePrinter.canonicalSpans([InlineSpan(0..<9, .bold)], text: text)
    let code = InlinePrinter.canonicalSpans([InlineSpan(0..<9, .code)], text: text)
    let link = InlinePrinter.canonicalSpans(
      [InlineSpan(0..<9, .link("https://example.com"))], text: text)

    // Assert
    #expect(bold == [InlineSpan(2..<7, .bold)])
    #expect(code == [InlineSpan(0..<9, .code)])
    #expect(link == [InlineSpan(0..<9, .link("https://example.com"))])
  }

  // MARK: Links and special characters

  @Test(arguments: [
    "a[b]c",
    "a(b)c",
    "a*b*c",
    "a`b`c",
    #"a\b\c"#,
    "a~~b~~c",
    "a==b==c",
  ])
  func exportMarkdown_LinkTextWithSpecialCharacters_RoundTrips(label: String) {
    // Arrange
    let line = LineContent(
      label,
      spans: [InlineSpan(0..<label.utf16.count, .link("https://example.com"))])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test(arguments: [
    "https://example.com/a(b)c",
    "https://example.com/a)b",
    "https://example.com/a b",
    "https://example.com/a<b>c",
    #"https://example.com/a\b"#,
  ])
  func exportMarkdown_LinkDestinationWithSpecialCharacters_RoundTrips(url: String) {
    // Arrange
    let line = LineContent("click", spans: [InlineSpan(0..<5, .link(url))])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test(arguments: [
    #"say "hi""#,
    "it's ok",
    #"back\slash"#,
  ])
  func exportMarkdown_LinkTitleWithSpecialCharacters_RoundTrips(title: String) {
    // Arrange
    let line = LineContent(
      "click",
      spans: [InlineSpan(0..<5, .link("https://example.com", title: title))])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  // MARK: Inline code

  @Test(arguments: [
    "`",
    "``",
    " ` ",
    " `",
    "` ",
    "a`",
    "`a",
    " ",
    "  ",
    " a ",
  ])
  func exportMarkdown_CodeSpanWithBackticksAndSpaces_RoundTrips(code: String) {
    // Arrange
    let line = LineContent(code, spans: [InlineSpan(0..<code.utf16.count, .code)])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test func exportMarkdown_CodeSpanWithBacktickInsideLink_RoundTrips() {
    // Arrange
    let line = LineContent(
      "use `x` now",
      spans: [
        InlineSpan(0..<11, .link("https://example.com")),
        InlineSpan(4..<7, .code),
      ])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  // MARK: Link boundaries and editing

  @Test func exportMarkdown_AdjacentLinksWithDifferentDestinations_RoundTrips() {
    // Arrange
    let line = LineContent(
      "ab",
      spans: [
        InlineSpan(0..<1, .link("https://a.example")),
        InlineSpan(1..<2, .link("https://b.example")),
      ])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test func insert_AtLinkStartMiddleAndEnd_ExtendsOnlyInsideLink() {
    // Arrange
    let model = EditorModel(markdown: "[ab](https://example.com)")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.insert("Z")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("A")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.insert("M")
    let content = model.document.paragraphs[0].content

    // Assert
    #expect(content.string == "AaMbZ")
    #expect(content.spans == [InlineSpan(1..<4, .link("https://example.com"))])
  }

  @Test func newlineAndUndo_InsideLink_SplitsJoinsAndRestoresCleanly() {
    // Arrange
    let source = "[hello world](https://example.com)"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    model.newline()
    let afterSplit = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(afterSplit == "[hello](https://example.com)\n[ world](https://example.com)")
    #expect(afterUndo == source)
    #expect(afterRedo == afterSplit)
  }

  @Test func undoAndRedo_ToggleStyleAndUpdateLinkURL_RestoresEachStep() {
    // Arrange
    let source = "[docs](https://first.example)"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 4))

    // Act
    model.toggle(.bold)
    let afterBold = model.document.exportMarkdown()
    model.setLink("https://second.example")
    let afterRelink = model.document.exportMarkdown()
    model.undo()
    let afterFirstUndo = model.document.exportMarkdown()
    model.undo()
    let afterSecondUndo = model.document.exportMarkdown()
    model.redo()
    model.redo()
    let afterRedos = model.document.exportMarkdown()

    // Assert
    #expect(afterBold == "[**docs**](https://first.example)")
    #expect(afterRelink == "[**docs**](https://second.example)")
    #expect(afterFirstUndo == afterBold)
    #expect(afterSecondUndo == source)
    #expect(afterRedos == afterRelink)
  }

  @Test func inputRule_TypingBareEmailFollowedBySpace_CreatesMailtoLink() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.insert("user@example.com")
    model.insert(" ")

    // Assert
    #expect(
      model.document.paragraphs[0].content.spans == [
        InlineSpan(0..<16, .link("mailto:user@example.com"))
      ])
  }

  // MARK: Tables and block transitions

  @Test func exportMarkdown_TableCellWithCodeContainingPipe_RoundTrips() {
    // Arrange
    let header = LineContent("H1\tH2", block: BlockStyle(kind: .tableHeader))
    let delimiter = LineContent(
      "",
      block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none])))
    let row = LineContent(
      "a|b\tplain",
      spans: [InlineSpan(0..<3, .code)],
      block: BlockStyle(kind: .tableRow))
    let lines = [header, delimiter, row]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == lines)
  }

  @Test func exportMarkdown_TableCellWithLinkAndPipeInText_RoundTrips() {
    // Arrange
    let header = LineContent("Col", block: BlockStyle(kind: .tableHeader))
    let delimiter = LineContent("", block: BlockStyle(kind: .tableDelimiter(alignments: [.none])))
    let row = LineContent(
      "a|b",
      spans: [InlineSpan(0..<3, .link("https://example.com"))],
      block: BlockStyle(kind: .tableRow))
    let lines = [header, delimiter, row]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == lines)
  }

  @Test func exportMarkdown_FencedCodeEditedToContainStandaloneTripleBackticks_WidensFence() {
    // Arrange
    let model = EditorModel(markdown: "```swift\nlet x = 1\n```")
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    model.insert("```")
    model.newline()
    let exported = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(exported.hasPrefix("````swift\n"))
    #expect(reparsed.count == 4)
    #expect(reparsed[1].string == "```")
    #expect(reparsed[1].block.kind == .code)
  }

  @Test func exportMarkdown_TildeFenceEditedToContainStandaloneTildes_WidensFence() {
    // Arrange
    let model = EditorModel(markdown: "~~~\nhello\n~~~")
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    model.insert("~~~")
    model.newline()
    let exported = model.document.exportMarkdown()
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(exported.hasPrefix("~~~~\n"))
    #expect(reparsed.count == 4)
    #expect(reparsed[1].string == "~~~")
    #expect(reparsed[1].block.kind == .code)
  }

  @Test func exportMarkdown_HeadingWithTrailingHashesAndInlineStyles_RoundTrips() {
    // Arrange
    let line = LineContent(
      "title ###",
      spans: [
        InlineSpan(0..<5, .bold),
        InlineSpan(0..<5, .link("https://example.com")),
      ],
      block: BlockStyle(kind: .heading(level: 2)))

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test func exportMarkdown_BlockquoteParagraphWithObsidianCalloutText_DoesNotBecomeAlert() {
    // Arrange
    let line = LineContent(
      "[!note] Custom",
      block: BlockStyle(kind: .paragraph, quote: 1))

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == [line])
  }

  @Test func exportMarkdown_ParagraphFollowedByDashesOrEquals_DoesNotBecomeSetextHeading() {
    // Arrange
    let lines = [
      LineContent("first"),
      LineContent("==="),
      LineContent("second"),
      LineContent("---"),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == lines)
  }

  @Test func exportMarkdown_BlockquoteContainingTaskListAndContinuation_RoundTrips() {
    // Arrange
    let source = """
      > - [x] done item
      >   continued paragraph
      > - [ ] open item
      """

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(RoundTrip.stripped(imported.lines))
    let reparsed = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reparsed == imported.lines)
  }

  // MARK: Reference links

  @Test func selectedMarkdown_CopyingReferenceLinkWithoutDefinition_InlinesURL() {
    // Arrange
    let source = """
      see [docs][ref] here

      [ref]: https://example.com/docs "Docs"
      """
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 4),
      head: TextPosition(paragraph: 0, offset: 8))

    // Act
    let copied = model.selectedMarkdown()

    // Assert
    #expect(copied == #"[docs](https://example.com/docs "Docs")"#)
  }

  @Test func importMarkdown_UnusedAndDuplicateDefinitions_PreservesDefinitionsAndFirstWins() {
    // Arrange
    let source = """
      [link][A   B]

      [a b]: https://first.example
      [A B]: https://second.example
      [unused]: https://unused.example
      """

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines)

    // Assert
    #expect(imported.lines[0].spans == [InlineSpan(0..<4, .link("https://first.example"))])
    #expect(exported == source)
  }

  @Test func undo_EditingShortcutReferenceLinkText_RestoresShortcutForm() {
    // Arrange
    let source = """
      [docs]

      [docs]: https://example.com/docs
      """
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    model.insert("!")
    let afterEdit = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(afterEdit == "[do!cs][docs]\n\n[docs]: https://example.com/docs")
    #expect(afterUndo == source)
  }
}
