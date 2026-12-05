import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct MarkdownCodecTests {
  static let corpus: [String] = [
    "",
    "plain",
    "# 見出し\n本文です。**太字**と*斜体*と`code`と~~取消~~。",
    "- a\n  - b\n    - c\n- d",
    "1. one\n2. two\n   1. nested\n10) ten",
    "- [ ] todo\n- [x] done\n* [X] star done",
    "> quote\n> > nested\n>\n> - list in quote",
    "```swift\nlet x = \"**not bold**\"\n```\n\nafter",
    "~~~\n```\n~~~",
    "```\nunclosed fence\nstill code",
    "---\n***\n___",
    "Setext\n===",
    "<div>html</div>\n[link](https://example.com \"title\")\n<https://auto.link>",
    "a\\*b\\_c \\# not heading",
    "  leading spaces\n\ttab start\ntrailing spaces  ",
    "line1\r\nline2\r\n",
    "| a | b |\n|---|---|\n| 1 | 2 |",
    "**「強調」**です。日本語の*斜体*も。",
    "emoji 👍🏽 and 家族👨‍👩‍👧",
    "# heading with closing ###",
    "* * *",
    "1.\n-\n- [ ]",
    "| 項目 | 状態 |\n| :-- | :-: |\n| 見積もり | **済** |\n| a \\| b | `x\\|y` |\n|1|\nafter",
    "see https://example.com/a). and www.apple.com ~single~ ~~double~~",
    "x\n| a |\n| - |\n> | q |\n> | - |\n> | r |",
    "> [!NOTE]\n> 補足 **太字**\n> - 箇条\n\n> [!WARNING]\n> 注意\n> [!TIP]",
  ]

  @Test(arguments: corpus)
  func export_AfterImport_IsByteIdentical(source: String) {
    // Act
    let document = NoteDocument(markdown: source)

    // Assert
    #expect(document.exportMarkdown() == source)
  }

  @Test(arguments: corpus)
  func export_Normalized_ReimportsToSameContents(source: String) {
    // Arrange
    let imported = MarkdownCodec.importMarkdown(source).lines
    let normalized = imported.map { LineContent(text: $0.text, spans: $0.spans, block: $0.block) }

    // Act
    let printed = MarkdownCodec.exportMarkdown(normalized)
    let reimported = MarkdownCodec.importMarkdown(printed).lines

    // Assert
    let report = RoundTrip.mismatches(normalized, reimported, printed: printed)
    #expect(report.isEmpty, "\(report.joined(separator: "\n"))")
  }

  @Test(arguments: [
    ("a@example.org", "a@example.org"),
    ("user%tag@example.org", "user%25tag@example.org"),
    ("a?#@example.org", "a%3F%23@example.org"),
    ("me@localhost", "me@localhost"),
  ])
  func parse_AngleEmailAutolink_UsesTheAddressAsTheLabel(address: String, target: String) {
    // Arrange
    let source = "<\(address)>"

    // Act
    let document = MarkdownCodec.importMarkdown(source)
    let line = document.lines[0]

    // Assert
    #expect(line.string == address)
    #expect(line.spans == [InlineSpan(0..<address.utf16.count, .link("mailto:" + target))])
    #expect(Array(MarkdownCodec.exportMarkdown(document.lines).utf8) == Array(source.utf8))
  }

  @Test func parse_AutolinkInsideLinkLabel_KeepsOnlyTheInnerLink() {
    // Act
    let line = MarkdownCodec.importMarkdown("[Contact <a@example.org>](/note)").lines[0]

    // Assert
    #expect(line.string == "[Contact a@example.org](/note)")
    #expect(line.spans == [InlineSpan(9..<22, .link("mailto:a@example.org"))])
  }

  @Test(arguments: ["<a@-example.org>", "<a@example..org>", "<a b@example.org>"])
  func parse_InvalidAngleEmailAutolink_KeepsTheBrackets(source: String) {
    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == source)
  }

  @Test(arguments: [1, 2, 32, 33])
  func parse_AngleURIAutolink_RequiresAValidSchemeLength(length: Int) {
    // Arrange
    let url = String(repeating: "a", count: length) + ":path"

    // Act
    let line = MarkdownCodec.importMarkdown("<\(url)>").lines[0]

    // Assert
    if (2...32).contains(length) {
      #expect(line.string == url)
      #expect(line.spans == [InlineSpan(0..<url.utf16.count, .link(url))])
    } else {
      #expect(line.string == "<\(url)>")
      #expect(line.spans.isEmpty)
    }
  }

  @Test func export_EmailOutsideBareGFMGrammar_UsesAnAngleAutolink() {
    // Arrange
    let address = "user%tag@example.org"
    let label = "Contact " + address
    let range = 8..<label.utf16.count
    let line = LineContent(
      text: Array(label.utf16), spans: [InlineSpan(range, .link("mailto:user%25tag@example.org"))])

    // Act
    let output = MarkdownCodec.exportMarkdown([line])
    let reimported = MarkdownCodec.importMarkdown(output).lines[0]

    // Assert
    #expect(output == "Contact <\(address)>")
    #expect(reimported.string == label)
    #expect(reimported.spans == line.spans)
  }

  @Test(arguments: [
    ("[Open]( notes/a(b).md \t)", "notes/a(b).md"),
    ("[Open](\t<notes/file name.md> )", "notes/file name.md"),
    ("[Open]( \t)", ""),
  ])
  func parse_InlineLinkWithDestinationPadding_UsesTheUnpaddedTarget(source: String, target: String)
  {
    // Act
    let document = MarkdownCodec.importMarkdown(source)
    let line = document.lines[0]

    // Assert
    #expect(line.string == "Open")
    #expect(line.spans == [InlineSpan(0..<4, .link(target))])
    #expect(Array(MarkdownCodec.exportMarkdown(document.lines).utf8) == Array(source.utf8))
  }

  @Test func parse_InlineLinkWithPaddedTitle_UsesTheTargetAndTitle() {
    // Arrange
    let source = "[Open]( /note \"title\" )"

    // Act
    let document = MarkdownCodec.importMarkdown(source)
    let line = document.lines[0]

    // Assert
    #expect(line.string == "Open")
    #expect(line.spans == [InlineSpan(0..<4, .link("/note", title: "title"))])
    #expect(Array(MarkdownCodec.exportMarkdown(document.lines).utf8) == Array(source.utf8))
  }

  @Test(arguments: ["[Open]( notes/file name.md )", "[Open](/note invalid)"])
  func parse_InlineLinkWithContentAfterDestination_KeepsTheUnsupportedSyntax(source: String) {
    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == source)
    #expect(line.spans.isEmpty)
  }

  @Test func parse_Blocks_BuildsStructure() {
    // Act
    let lines = MarkdownCodec.importMarkdown("- a\n  - [x] b\n3. c\n> # q").lines

    // Assert
    #expect(lines[0].block == BlockStyle(kind: .bullet(marker: 0x2D, task: nil), depth: 0))
    #expect(lines[1].block == BlockStyle(kind: .bullet(marker: 0x2D, task: .done), depth: 1))
    #expect(lines[1].string == "b")
    #expect(lines[2].block.kind == .ordered(number: 3, delimiter: 0x2E, task: nil))
    #expect(lines[3].block == BlockStyle(kind: .heading(level: 1), quote: 1))
  }

  @Test func parse_CJKEmphasisAroundPunctuation_FindsEmphasis() {
    // Act
    let line = MarkdownCodec.importMarkdown("**「強調」**です").lines[0]

    // Assert
    #expect(line.string == "「強調」です")
    #expect(line.spans == [InlineSpan(0..<4, .bold)])
  }

  @Test(arguments: ["```", "~~~"])
  func parse_FenceWithTrailingTab_ClosesAndPreservesBytes(marker: String) {
    // Arrange
    let source = "\(marker)\ncode\n\(marker) \t\nafter"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let output = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(
      imported.lines.map(\.block.kind) == [
        .fence(marker: marker), .code, .fence(marker: marker), .paragraph,
      ])
    #expect(output.utf8.elementsEqual(source.utf8))
  }

  @Test func parse_NestedInlineStyles_KeepsAllStyles() {
    // Act
    let line = MarkdownCodec.importMarkdown("a **b *c* d** [`e` f](https://x.y/(z)) ~~g~~").lines[0]

    // Assert
    #expect(line.string == "a b c d e f g")
    #expect(line.spans.contains(InlineSpan(2..<7, .bold)))
    #expect(line.spans.contains(InlineSpan(4..<5, .italic)))
    #expect(line.spans.contains(InlineSpan(8..<11, .link("https://x.y/(z)"))))
    #expect(line.spans.contains(InlineSpan(8..<9, .code)))
    #expect(line.spans.contains(InlineSpan(12..<13, .strike)))
  }

  @Test func export_TextThatWouldBecomeSyntax_IsEscaped() {
    // Arrange
    let lines = [
      LineContent("# not a heading"),
      LineContent("1. not a list"),
      LineContent("*not italic*"),
      LineContent("[not](link)"),
      LineContent("- [ ] literal", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil))),
      LineContent("trailing #", block: BlockStyle(kind: .heading(level: 2))),
    ]

    // Act
    let printed = MarkdownCodec.exportMarkdown(lines)

    // Assert
    #expect(MarkdownCodec.importMarkdown(printed).lines == lines, "printed:\n\(printed)")
  }

  @Test func export_CodeContainingFence_UpgradesFence() {
    // Arrange
    let lines = [
      LineContent("", block: BlockStyle(kind: .fence(marker: "```"))),
      LineContent("```", block: BlockStyle(kind: .code)),
      LineContent("", block: BlockStyle(kind: .fence(marker: "```"))),
    ]

    // Act
    let printed = MarkdownCodec.exportMarkdown(lines)

    // Assert
    #expect(printed == "````\n```\n````")
    #expect(
      MarkdownCodec.importMarkdown(printed).lines.map(\.block.kind) == [
        .fence(marker: "````"), .code, .fence(marker: "````"),
      ])
    #expect(MarkdownCodec.importMarkdown(printed).lines[1].string == "```")
  }

  @Test func export_NestedList_KeepsIndentFromParentMarker() {
    // Arrange
    let lines = [
      LineContent(
        "parent", block: BlockStyle(kind: .ordered(number: 10, delimiter: 0x2E, task: nil))),
      LineContent("child", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil), depth: 1)),
    ]

    // Act
    let printed = MarkdownCodec.exportMarkdown(lines)

    // Assert
    #expect(printed == "10. parent\n    - child")
    #expect(MarkdownCodec.importMarkdown(printed).lines == lines)
  }

  @Test(arguments: [
    "<!--\na | b\n--- | ---\n-->",
    "<div>\na | b\n--- | ---\n</div>",
    "$$\na | b\n--- | ---\n$$",
    "%%\na | b\n--- | ---\n%%",
  ])
  func export_ProtectedBlockWithTableLikeLines_IsByteIdentical(source: String) {
    // Arrange
    let imported = MarkdownCodec.importMarkdown(source)

    // Act
    let output = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(output == source)
    #expect(output.utf8.elementsEqual(source.utf8))
  }

  @Test func export_UnprotectedParagraphsWithTableLikeLines_EscapesPipeToAvoidTable() {
    // Arrange
    let lines = [
      LineContent("a | b"),
      LineContent("--- | ---"),
    ]

    // Act
    let output = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(output).lines

    // Assert
    #expect(output == "a | b\n--- \\| ---")
    #expect(reimported == lines)
  }

  @Test func export_ManyLinkReferenceDefinitionsBeforeRules_PreservesBytesInLinearTime() {
    // Arrange
    let source = String(repeating: "[a]: b\n---\n", count: 4_000)
    let imported = MarkdownCodec.importMarkdown(source)
    let clock = ContinuousClock()

    // Act
    let start = clock.now
    let output = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let elapsed = clock.now - start

    // Assert
    #expect(output.utf8.elementsEqual(source.utf8))
    #expect(elapsed < .seconds(1.5), "elapsed: \(elapsed)")
  }

  @Test(arguments: ["foo ## ", "foo ##\t"])
  func export_HeadingWithClosingHashesAndTrailingWhitespace_PreservesContent(text: String) {
    // Arrange
    let line = LineContent(text, block: BlockStyle(kind: .heading(level: 1)))

    // Act
    let printed = MarkdownCodec.exportMarkdown([line])
    let reimported = MarkdownCodec.importMarkdown(printed).lines

    // Assert
    #expect(reimported == [line], "printed: \(printed)")
    #expect(reimported.first?.string == text)
  }
}
