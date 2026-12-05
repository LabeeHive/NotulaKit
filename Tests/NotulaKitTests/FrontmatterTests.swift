import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct FrontmatterTests {
  @Test func parse_DashClosingDelimiter_ExtractsRangeBodyAndProperties() throws {
    // Arrange
    let lines = [
      "---",
      "title: Project Plan",
      "author: \"Alice Smith\"",
      "# comment line",
      "nested:",
      "  child: ignored",
      "---",
      "# Body Heading",
    ]

    // Act
    let block = try #require(FrontmatterBlock.parse(lines: lines))

    // Assert
    #expect(block.lineRange == 0..<7)
    #expect(
      block.rawBody
        == [
          "title: Project Plan",
          "author: \"Alice Smith\"",
          "# comment line",
          "nested:",
          "  child: ignored",
        ].joined(separator: "\n"))
    #expect(block.properties["title"] == "Project Plan")
    #expect(block.properties["author"] == "Alice Smith")
    #expect(block.properties["child"] == nil)
    #expect(block.properties["nested"] == nil)
    #expect(block.tags.isEmpty)
  }

  @Test func parse_DotClosingDelimiterAndTrailingSpaces_ReturnsFrontmatterBlock() throws {
    // Arrange
    let lines = [
      "---   ",
      "status: draft",
      "...  ",
      "Body text",
    ]

    // Act
    let block = try #require(FrontmatterBlock.parse(lines: lines))

    // Assert
    #expect(block.lineRange == 0..<3)
    #expect(block.rawBody == "status: draft")
    #expect(block.properties == ["status": "draft"])
  }

  @Test func parse_LeadingBOM_AcceptsOpeningDelimiter() throws {
    // Arrange
    let lines = [
      "\u{FEFF}---",
      "title: BOM Note",
      "---",
    ]

    // Act
    let block = try #require(FrontmatterBlock.parse(lines: lines))

    // Assert
    #expect(block.lineRange == 0..<3)
    #expect(block.properties["title"] == "BOM Note")
  }

  @Test func parse_InlineArrayTags_ExtractsTags() throws {
    // Arrange
    let lines = [
      "---",
      "tags: [swift, obsidian/notes, \"#日本語\"]",
      "---",
    ]

    // Act
    let block = try #require(FrontmatterBlock.parse(lines: lines))

    // Assert
    #expect(block.tags == ["swift", "obsidian/notes", "日本語"])
  }

  @Test func parse_BlockListTags_ExtractsTags() throws {
    // Arrange
    let lines = [
      "---",
      "title: Weekly Log",
      "tags:",
      "  - work/project",
      "  - 'journal'",
      "  - #レビュー",
      "status: active",
      "---",
    ]

    // Act
    let block = try #require(FrontmatterBlock.parse(lines: lines))

    // Assert
    #expect(block.tags == ["work/project", "journal", "レビュー"])
    #expect(block.properties["title"] == "Weekly Log")
    #expect(block.properties["status"] == "active")
  }

  @Test func parse_UnclosedOrNonFirstLine_ReturnsNil() {
    // Arrange
    let unclosed = [
      "---",
      "title: Missing End",
    ]
    let secondLineStart = [
      "",
      "---",
      "title: Late Start",
      "---",
    ]
    let leadingSpaceStart = [
      " ---",
      "title: Indented Start",
      "---",
    ]

    // Act
    let unclosedResult = FrontmatterBlock.parse(lines: unclosed)
    let secondLineResult = FrontmatterBlock.parse(lines: secondLineStart)
    let leadingSpaceResult = FrontmatterBlock.parse(lines: leadingSpaceStart)

    // Assert
    #expect(unclosedResult == nil)
    #expect(secondLineResult == nil)
    #expect(leadingSpaceResult == nil)
  }

  @Test func extractInlineTags_ValidTags_ExtractsSimpleNestedAndJapanese() {
    // Arrange
    let text = "#tag と #nested/tag そして #日本語タグ #プロジェクト/進行中。"

    // Act
    let tags = FrontmatterBlock.extractInlineTags(from: text)

    // Assert
    #expect(tags == ["tag", "nested/tag", "日本語タグ", "プロジェクト/進行中"])
  }

  @Test func extractInlineTags_ExcludedPatterns_IgnoresHeadingsURLsNumbersAndMidWord() {
    // Arrange
    let text = [
      "# Heading One",
      "## Heading Two",
      "See https://example.com/docs#anchor and https://example.com/#top",
      "Internal [link](#section)",
      "Issue #123 and #456789",
      "Midword foo#bar and C# language",
      "Valid #real_tag and #nested/2026",
    ].joined(separator: "\n")

    // Act
    let tags = FrontmatterBlock.extractInlineTags(from: text)

    // Assert
    #expect(tags == ["real_tag", "nested/2026"])
  }

  @Test func parse_ThematicBreakPatternsWithoutYAMLKey_ReturnsNil() {
    // Arrange
    let emptyRules = ["---", "---"]
    let plainTextBetweenRules = ["---", "Foo", "---", "Bar", "---", "Baz"]
    let commentOnly = ["---", "# comment", "---"]

    // Act & Assert
    #expect(FrontmatterBlock.parse(lines: emptyRules) == nil)
    #expect(FrontmatterBlock.parse(lines: plainTextBetweenRules) == nil)
    #expect(FrontmatterBlock.parse(lines: commentOnly) == nil)

    let emptyImported = MarkdownCodec.importMarkdown("---\n---")
    #expect(emptyImported.lines.map(\.block.kind) == [.rule, .rule])

    let plainImported = MarkdownCodec.importMarkdown("---\nFoo\n---")
    #expect(plainImported.lines.map(\.block.kind) == [.rule, .heading(level: 2)])
    #expect(plainImported.lines[1].string == "Foo")

    let spacedRulesImported = MarkdownCodec.importMarkdown("---\n\nFoo\n\n---")
    #expect(
      spacedRulesImported.lines.map(\.block.kind) == [
        .rule, .paragraph, .paragraph, .paragraph, .rule,
      ])
  }

  @Test func importAndExport_DashTerminatedFrontmatter_PreservesRawLinesAndBytes() {
    // Arrange
    let source = """
      ---
      title: *Project* _Plan_ [v1](https://example.com)
      tags:
        - work/project
        - #review_notes
      aliases: [plan, roadmap]
      # yaml comment is not heading
      meta:
        owner: alice_smith
        nested:
          flag: true
      ---
      # Real Heading
      - Real item
      *real italic*
      """

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines
    let exported = MarkdownCodec.exportMarkdown(lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(lines.count == 15)
    let expectedFrontmatterLines = [
      "---",
      "title: *Project* _Plan_ [v1](https://example.com)",
      "tags:",
      "  - work/project",
      "  - #review_notes",
      "aliases: [plan, roadmap]",
      "# yaml comment is not heading",
      "meta:",
      "  owner: alice_smith",
      "  nested:",
      "    flag: true",
      "---",
    ]
    for (index, expectedText) in expectedFrontmatterLines.enumerated() {
      #expect(lines[index].block == BlockStyle(kind: .paragraph, depth: 0, quote: 0))
      #expect(lines[index].spans.isEmpty)
      #expect(lines[index].string == expectedText)
      #expect(lines[index].original == expectedText)
    }
    #expect(lines[12].block.kind == .heading(level: 1))
    #expect(lines[12].string == "Real Heading")
    #expect(lines[13].block.kind == .bullet(marker: 0x2D, task: nil))
    #expect(lines[13].string == "Real item")
    #expect(lines[14].block.kind == .paragraph)
    #expect(lines[14].string == "real italic")
    #expect(lines[14].spans == [InlineSpan(0..<11, .italic)])
    #expect(exported == source)
  }

  @Test func importAndExport_DotTerminatedFrontmatterWithBOMAndCRLF_PreservesRawLinesAndBytes() {
    // Arrange
    let source =
      "\u{FEFF}---  \r\n"
      + "status: draft\r\n"
      + "tags: [swift, obsidian/notes]\r\n"
      + "...  \r\n"
      + "Body *text*"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines
    let exported = MarkdownCodec.exportMarkdown(lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lineEnding == .crlf)
    #expect(lines.count == 5)
    #expect(
      lines[0..<4].allSatisfy { $0.block == BlockStyle(kind: .paragraph) && $0.spans.isEmpty })
    #expect(lines[0].hasLeadingBOM)
    #expect(lines[0].string == "---  ")
    #expect(lines[3].string == "...  ")
    #expect(lines[4].string == "Body text")
    #expect(lines[4].spans == [InlineSpan(5..<9, .italic)])
    #expect(exported.utf8.elementsEqual(source.utf8))
  }

  @Test func importAndExport_BodyInlineTags_NotMisinterpretedAsHeadingsOrFormatting() {
    // Arrange
    let source = """
      ---
      title: Tag Note
      ---
      #tag
      #parent/child
      #project/sub_tag_name and #日本語/進行中
      # Real Heading
      """

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines
    let exported = MarkdownCodec.exportMarkdown(lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(lines.count == 7)
    #expect(lines[3].block.kind == .paragraph)
    #expect(lines[3].spans.isEmpty)
    #expect(lines[3].string == "#tag")
    #expect(lines[4].block.kind == .paragraph)
    #expect(lines[4].spans.isEmpty)
    #expect(lines[4].string == "#parent/child")
    #expect(lines[5].block.kind == .paragraph)
    #expect(lines[5].spans.isEmpty)
    #expect(lines[5].string == "#project/sub_tag_name and #日本語/進行中")
    #expect(lines[6].block.kind == .heading(level: 1))
    #expect(lines[6].string == "Real Heading")
    #expect(exported == source)
  }

  @Test func export_EditedFrontmatter_PreservesRawContentWithoutEscaping() {
    // Arrange
    let source = """
      ---
      title: Old Title
      tags:
        - alpha
      ---
      Body
      """
    var editedLines = MarkdownCodec.importMarkdown(source).lines
    editedLines[1] = LineContent(text: Array("title: *New* Title".utf16))

    // Act
    let editedExport = MarkdownCodec.exportMarkdown(editedLines)
    let editedReimported = MarkdownCodec.importMarkdown(editedExport).lines

    // Assert
    #expect(editedExport.contains("title: *New* Title"))
    #expect(
      editedReimported[0..<5].allSatisfy { $0.block.kind == .paragraph && $0.spans.isEmpty })
    #expect(editedReimported[1].string == "title: *New* Title")
  }

  @Test(arguments: ["\n", "\r\n", "\r"])
  func edit_OpeningDelimiter_PreservesLiteralParagraphsAndUndoBytes(ending: String) {
    // Arrange
    let header = "title: 日本語\(ending)tags: [one, two]\(ending)"
    let body = "\(ending)\(ending)# Body\(ending)"
    let source = "\u{FEFF}---\(ending)\(header)---\(body)"
    let model = EditorModel(markdown: source)
    let unescaped = "\u{FEFF}---!\(ending)\(header)---\(body)"
    let expected = "\u{FEFF}---!\(ending)\(header)\\---\(body)"

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 3))
    model.insert("!")
    let edited = model.document.exportMarkdown()
    let contents = model.document.contents
    let reopened = NoteDocument(markdown: edited)
    model.undo()
    let restored = model.document.exportMarkdown()
    model.redo()

    // Assert
    #expect(
      NoteDocument(markdown: unescaped).contents.contains { $0.block.kind == .heading(level: 2) })
    #expect(edited.utf8.elementsEqual(expected.utf8))
    #expect(reopened.contents == contents)
    #expect(reopened.exportMarkdown().utf8.elementsEqual(edited.utf8))
    #expect(restored.utf8.elementsEqual(source.utf8))
    #expect(model.document.exportMarkdown().utf8.elementsEqual(expected.utf8))
  }

  @Test(arguments: ["---", "..."])
  func edit_InsideFrontmatter_ChangesOnlyTheTitleAndRestoresMixedEndings(closer: String) {
    // Arrange
    let prefix = "\u{FEFF}---\r\ntitle: Cafe\u{301}"
    let suffix = "\rtags: [one, two]\n\(closer)\r\n\n__body__  \r\nnext"
    let source = prefix + suffix
    let model = EditorModel(markdown: source)
    let expected = prefix + "!" + suffix

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: "title: Cafe\u{301}".utf16.count))
    model.insert("!")
    let edited = model.document.exportMarkdown()
    let contents = model.document.contents
    model.undo()
    let restored = model.document.exportMarkdown()
    model.redo()

    // Assert
    #expect(edited.utf8.elementsEqual(expected.utf8))
    #expect(NoteDocument(markdown: edited).contents == contents)
    #expect(restored.utf8.elementsEqual(source.utf8))
    #expect(model.document.exportMarkdown().utf8.elementsEqual(expected.utf8))
  }

  @Test func edit_OpeningDelimiterWithDotCloser_DoesNotEscapeTheCloser() {
    // Arrange
    let model = EditorModel(markdown: "---\ntitle: draft\n...\n\nBody")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 3))
    model.insert("!")
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(edited == "---!\ntitle: draft\n...\n\nBody")
    #expect(NoteDocument(markdown: edited).contents == model.document.contents)
  }

  @Test func export_UnclosedFrontmatter_RoundTripsWithoutTurningIntoRule() {
    // Arrange
    let source = """
      ---
      title: Old Title
      tags:
        - alpha
      ---
      Body
      """
    var unclosedLines = MarkdownCodec.importMarkdown(source).lines
    unclosedLines.remove(at: 4)

    // Act
    let unclosedExport = MarkdownCodec.exportMarkdown(unclosedLines)
    let problems = RoundTrip.problems(model: unclosedLines, exported: unclosedExport)

    // Assert
    #expect(problems.isEmpty, "round-trip problems: \(problems)")
  }
}
