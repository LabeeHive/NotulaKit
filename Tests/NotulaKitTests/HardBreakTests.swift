import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct HardBreakTests {
  @Test func import_TwoTrailingSpacesBeforeParagraph_SetsSpacesHardBreak() {
    // Arrange
    let source = "foo  \nbar"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines.count == 2)
    #expect(lines[0].string == "foo")
    #expect(lines[0].block.hardBreak == .spaces)
    #expect(lines[1].string == "bar")
    #expect(lines[1].block.hardBreak == .none)
  }

  @Test func import_ThreeOrMoreTrailingSpaces_StripsAllAndSetsSpacesHardBreak() {
    // Arrange
    let source = "foo     \nbar"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines.count == 2)
    #expect(lines[0].string == "foo")
    #expect(lines[0].block.hardBreak == .spaces)
  }

  @Test func import_SingleTrailingSpace_DoesNotSetHardBreak() {
    // Arrange
    let source = "foo \nbar"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines.count == 2)
    #expect(lines[0].string == "foo ")
    #expect(lines[0].block.hardBreak == .none)
  }

  @Test func import_TrailingBackslashBeforeParagraph_SetsBackslashHardBreak() {
    // Arrange
    let source = "foo\\\nbar"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines.count == 2)
    #expect(lines[0].string == "foo")
    #expect(lines[0].block.hardBreak == .backslash)
    #expect(lines[1].string == "bar")
    #expect(lines[1].block.hardBreak == .none)
  }

  @Test func import_EscapedTrailingBackslash_DoesNotSetHardBreak() {
    // Arrange
    let source = "foo\\\\\nbar"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines.count == 2)
    #expect(lines[0].string == "foo\\")
    #expect(lines[0].block.hardBreak == .none)
  }

  @Test func import_ThreeTrailingBackslashes_PreservesLiteralBackslashAndSetsHardBreak() {
    // Arrange
    let source = "foo\\\\\\\nbar"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines.count == 2)
    #expect(lines[0].string == "foo\\")
    #expect(lines[0].block.hardBreak == .backslash)
  }

  @Test func import_LastLineOfParagraph_NeverSetsHardBreak() {
    // Arrange
    let sources = [
      "foo  ",
      "foo\\",
      "foo  \n\nbar",
      "foo\\\n\nbar",
      "foo  \n# heading",
      "foo\\\n# heading",
      "foo  \n> quoted",
      "foo\\\n> quoted",
    ]

    // Act & Assert
    for source in sources {
      let lines = MarkdownCodec.importMarkdown(source).lines
      #expect(
        lines[0].block.hardBreak == .none,
        "unexpected hardBreak for \(source.debugDescription)")
    }
  }

  @Test func import_HeadingCodeSpanCodeBlockAndList_DoNotSetHardBreak() {
    // Arrange
    let sources = (
      headingSpaces: "### foo  \nbar",
      headingBackslash: "### foo\\\nbar",
      codeSpanSpaces: "`foo  `\nbar",
      codeSpanBackslash: "`foo\\`\nbar",
      fencedCode: "```\nfoo  \nbar\\\nbaz\n```",
      listItem: "- item  \n\nbar"
    )

    // Act
    let headingSpaces = MarkdownCodec.importMarkdown(sources.headingSpaces).lines
    let headingBackslash = MarkdownCodec.importMarkdown(sources.headingBackslash).lines
    let codeSpanSpaces = MarkdownCodec.importMarkdown(sources.codeSpanSpaces).lines
    let codeSpanBackslash = MarkdownCodec.importMarkdown(sources.codeSpanBackslash).lines
    let fencedCode = MarkdownCodec.importMarkdown(sources.fencedCode).lines
    let listItem = MarkdownCodec.importMarkdown(sources.listItem).lines

    // Assert
    #expect(headingSpaces[0].block.hardBreak == .none)
    #expect(headingBackslash[0].block.hardBreak == .none)
    #expect(codeSpanSpaces[0].block.hardBreak == .none)
    #expect(codeSpanSpaces[0].string == "foo  ")
    #expect(codeSpanBackslash[0].block.hardBreak == .none)
    #expect(codeSpanBackslash[0].string == "foo\\")
    #expect(fencedCode[1].block.hardBreak == .none)
    #expect(fencedCode[2].block.hardBreak == .none)
    #expect(listItem[0].block.hardBreak == .none)
  }

  @Test func import_TrailingSpacesAfterCodeSpan_SetsSpacesHardBreak() {
    // Arrange
    let source = "`code`  \nnext"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines[0].string == "code")
    #expect(lines[0].spans == [InlineSpan(0..<4, .code)])
    #expect(lines[0].block.hardBreak == .spaces)
  }

  @Test func export_UneditedHardBreaks_RoundTripByteIdentical() {
    // Arrange
    let sources = [
      "foo  \nbar",
      "foo     \nbar",
      "foo\\\nbar",
      "foo\\\\\nbar",
      "foo\\\\\\\nbar",
      "> foo  \n> bar",
      "> foo\\\n> bar",
      "foo  ",
      "foo\\",
    ]

    // Act & Assert
    for source in sources {
      let exported = NoteDocument(markdown: source).exportMarkdown()
      #expect(exported == source, "mismatch for \(source.debugDescription)")
    }
  }

  @Test func export_EditedHardBreaks_NormalizesSyntaxAndRoundTrips() {
    // Arrange
    let spacesModel = EditorModel(markdown: "foo     \nbar")
    let backslashModel = EditorModel(markdown: "foo\\\nbar")

    // Act
    spacesModel.setCaret(TextPosition(paragraph: 0, offset: 3))
    spacesModel.insert("!")
    let exportedSpaces = spacesModel.document.exportMarkdown()

    backslashModel.setCaret(TextPosition(paragraph: 0, offset: 3))
    backslashModel.insert("!")
    let exportedBackslash = backslashModel.document.exportMarkdown()

    // Assert
    #expect(exportedSpaces == "foo!  \nbar")
    #expect(exportedBackslash == "foo!\\\nbar")
    #expect(
      RoundTrip.problems(model: spacesModel.document.contents, exported: exportedSpaces).isEmpty)
    #expect(
      RoundTrip.problems(model: backslashModel.document.contents, exported: exportedBackslash)
        .isEmpty)
  }

  @Test func export_HardBreakLineWhenNextLineRemoved_OmitsHardBreakMarker() {
    // Arrange
    let lines = [
      LineContent("foo", block: BlockStyle(kind: .paragraph, hardBreak: .spaces)),
      LineContent("bar", block: BlockStyle(kind: .paragraph, hardBreak: .backslash)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)

    // Assert
    #expect(exported == "foo  \nbar")
    #expect(RoundTrip.problems(model: lines, exported: exported).isEmpty)
  }

  @Test func export_UneditedBackslashHardBreakWhenNextLineDeleted_DropsTrailingBackslash() {
    // Arrange
    let model = EditorModel(markdown: "foo\\\nbar")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 3),
      head: TextPosition(paragraph: 1, offset: 3))
    model.deleteBackward()
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == "foo")
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func export_LiteralTrailingBackslashFollowedByParagraph_EscapesBackslash() {
    // Arrange
    let lines = [
      LineContent("foo\\"),
      LineContent("bar"),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(exported == "foo\\\\\nbar")
    #expect(reimported[0].string == "foo\\")
    #expect(reimported[0].block.hardBreak == .none)
  }

  @Test func htmlCodec_HardBreaks_RendersBrOnlyBetweenContinuingParagraphLines() {
    // Arrange
    let source = "one  \ntwo\\\nthree  \n\nfour\\"
    let document = NoteDocument(source: source, codec: GFMMarkdownCodec())

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(
      html == """
        <p>one<br />
        two<br />
        three  </p>
        <p>four\\</p>
        """)
  }

  @Test func htmlCodec_TrailingLineWithManualHardBreak_DoesNotEmitTrailingBr() {
    // Arrange
    let document = NoteDocument(contents: [
      LineContent("only", block: BlockStyle(kind: .paragraph, hardBreak: .spaces))
    ])

    // Act
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(html == "<p>only</p>")
  }

  @Test func specHTMLRenderer_HardLineBreaksSection_PassesSingleLineExamples() {
    // Arrange
    let examples = GFMSpec.examples.filter { $0.section == "Hard line breaks" }

    // Act
    let passed = examples.filter { example in
      let imported = MarkdownCodec.importMarkdown(example.markdown)
      let rendered = SpecHTMLRenderer.render(imported.lines)
      let expected = example.html.replacingOccurrences(of: "→", with: "\t")
      return rendered == expected
    }

    // Assert
    #expect(examples.count == 15)
    #expect(passed.count >= 11)
  }
}
