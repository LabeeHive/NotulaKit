import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct SetextHeadingTests {
  @Test func import_SetextH1AndH2_ProducesHeadingLinesWithoutNewlinesInText() {
    // Arrange
    let source = "Heading One\n===\n\nHeading Two\n---\n\nShort H1\n=\n\nShort H2\n-"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines

    // Assert
    #expect(lines.count == 7)
    #expect(lines[0].block == BlockStyle(kind: .heading(level: 1)))
    #expect(lines[0].string == "Heading One")
    #expect(lines[2].block == BlockStyle(kind: .heading(level: 2)))
    #expect(lines[2].string == "Heading Two")
    #expect(lines[4].block == BlockStyle(kind: .heading(level: 1)))
    #expect(lines[4].string == "Short H1")
    #expect(lines[6].block == BlockStyle(kind: .heading(level: 2)))
    #expect(lines[6].string == "Short H2")
    for line in lines {
      #expect(!line.text.contains(0x0A))
      #expect(!line.text.contains(0x0D))
    }
    #expect(MarkdownCodec.exportMarkdown(lines, lineEnding: imported.lineEnding) == source)
  }

  @Test func import_QuotedSetextHeadings_PreservesQuoteDepthAndBytes() {
    // Arrange
    let source = "> Quoted H1\n> ===\n>\n> > Nested H2\n> > ---"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let lines = imported.lines

    // Assert
    #expect(lines.count == 3)
    #expect(lines[0].block == BlockStyle(kind: .heading(level: 1), depth: 0, quote: 1))
    #expect(lines[0].string == "Quoted H1")
    #expect(lines[1].block == BlockStyle(kind: .paragraph, depth: 0, quote: 1))
    #expect(lines[2].block == BlockStyle(kind: .heading(level: 2), depth: 0, quote: 2))
    #expect(lines[2].string == "Nested H2")
    #expect(MarkdownCodec.exportMarkdown(lines, lineEnding: imported.lineEnding) == source)
  }

  @Test func import_QuoteDepthMismatch_DoesNotPromoteToSetextHeading() {
    // Arrange
    let ruleAfterQuote = "> Foo\n---"
    let lazyContinuation = "> foo\nbar\n==="

    // Act
    let ruleImported = MarkdownCodec.importMarkdown(ruleAfterQuote)
    let lazyImported = MarkdownCodec.importMarkdown(lazyContinuation)

    // Assert
    #expect(ruleImported.lines.map(\.block.kind) == [.paragraph, .rule])
    #expect(ruleImported.lines.map(\.block.quote) == [1, 0])
    #expect(MarkdownCodec.exportMarkdown(ruleImported.lines) == ruleAfterQuote)

    #expect(lazyImported.lines.map(\.block.kind) == [.paragraph, .paragraph, .paragraph])
    #expect(lazyImported.lines.map(\.block.quote) == [1, 1, 1])
    #expect(MarkdownCodec.exportMarkdown(lazyImported.lines) == lazyContinuation)
  }

  @Test func import_InlineFormattedSetext_ParsesSpansAndTrimsOuterWhitespace() {
    // Arrange
    let source = "  Foo *bar* **baz** `code` [link](https://example.com)  \n   ===   "

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.count == 1)
    let line = imported.lines[0]
    #expect(line.block == BlockStyle(kind: .heading(level: 1)))
    #expect(line.string == "Foo bar baz code link")
    #expect(
      line.spans == [
        InlineSpan(4..<7, .italic),
        InlineSpan(8..<11, .bold),
        InlineSpan(12..<16, .code),
        InlineSpan(17..<21, .link("https://example.com")),
      ])
    #expect(!line.text.contains(0x0A))
    #expect(MarkdownCodec.exportMarkdown(imported.lines) == source)
  }

  @Test func import_BlankLineBeforeDashes_ParsesAsRuleNotSetextHeading() {
    // Arrange
    let source = "Paragraph\n\n---\n\nAfter"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(
      imported.lines.map(\.block.kind) == [
        .paragraph, .paragraph, .rule, .paragraph, .paragraph,
      ])
    #expect(MarkdownCodec.exportMarkdown(imported.lines) == source)
  }

  @Test func import_InvalidUnderlinesAndNonParagraphPreceders_DoNotCreateSetextHeadings() {
    // Act
    let fourSpaceIndent = MarkdownCodec.importMarkdown("Foo\n    ---")
    let spacedEquals = MarkdownCodec.importMarkdown("Foo\n= =")
    let spacedDashes = MarkdownCodec.importMarkdown("Foo\n--- -")
    let afterBullet = MarkdownCodec.importMarkdown("- Foo\n---")
    let afterCode = MarkdownCodec.importMarkdown("    Foo\n---")
    let afterLinkRef = MarkdownCodec.importMarkdown("[foo]: /url\n===")
    let afterHTMLComment = MarkdownCodec.importMarkdown("<!-- comment -->\n---")
    let afterBlankEquals = MarkdownCodec.importMarkdown("\n====")

    // Assert
    #expect(fourSpaceIndent.lines.map(\.block.kind) == [.paragraph, .paragraph])
    #expect(spacedEquals.lines.map(\.block.kind) == [.paragraph, .paragraph])
    #expect(spacedDashes.lines.map(\.block.kind) == [.paragraph, .rule])
    #expect(afterBullet.lines.map(\.block.kind) == [.bullet(marker: 0x2D, task: nil), .rule])
    #expect(afterCode.lines.map(\.block.kind) == [.code, .rule])
    #expect(afterLinkRef.lines.map(\.block.kind) == [.paragraph, .paragraph])
    #expect(afterHTMLComment.lines.map(\.block.kind) == [.paragraph, .rule])
    #expect(afterBlankEquals.lines.map(\.block.kind) == [.paragraph, .paragraph])
  }

  @Test func editAndUndo_SetextHeading_NormalizesToATXAndRestoresOriginalBytes() {
    // Arrange
    let source = "Title\n===\n\nSubtitle\n---\n\nBody"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    model.insert("!")
    let editedH1 = model.document.exportMarkdown()
    let problemsAfterH1 = RoundTrip.problems(model: model.document.contents, exported: editedH1)

    model.setCaret(TextPosition(paragraph: 2, offset: 8))
    model.insert("?")
    let editedBoth = model.document.exportMarkdown()
    let problemsAfterBoth = RoundTrip.problems(model: model.document.contents, exported: editedBoth)

    while model.history.canUndo { model.undo() }
    let restored = model.document.exportMarkdown()

    // Assert
    #expect(editedH1 == "# Title!\n\nSubtitle\n---\n\nBody")
    #expect(problemsAfterH1.isEmpty)
    #expect(editedBoth == "# Title!\n\n## Subtitle?\n\nBody")
    #expect(problemsAfterBoth.isEmpty)
    #expect(restored == source)
  }

  @Test func roundTrip_CRLFAndBOMSetextHeadings_PreservesBytesAndNoCRInText() {
    // Arrange
    let source = "\u{FEFF}Title\r\n===\r\n\r\nSubtitle\r\n---\r\nBody"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)

    // Assert
    #expect(imported.lineEnding == .crlf)
    #expect(
      imported.lines.map(\.block.kind) == [
        .heading(level: 1), .paragraph, .heading(level: 2), .paragraph,
      ])
    for line in imported.lines {
      #expect(!line.text.contains(0x0A))
      #expect(!line.text.contains(0x0D))
    }
    #expect(exported.utf8.elementsEqual(source.utf8))
  }

  @Test func export_RuleOrEqualsAfterEditedParagraph_DoesNotBecomeSetextHeading() {
    // Arrange
    let ruleDoc = EditorModel(markdown: "Foo\n\n---")
    ruleDoc.setCaret(TextPosition(paragraph: 1, offset: 0))
    ruleDoc.deleteBackward()

    let equalsDoc = EditorModel(markdown: "\n====")
    equalsDoc.setCaret(TextPosition(paragraph: 0, offset: 0))
    equalsDoc.insert("Foo")

    // Act
    let exportedRule = ruleDoc.document.exportMarkdown()
    let exportedEquals = equalsDoc.document.exportMarkdown()

    // Assert
    #expect(RoundTrip.problems(model: ruleDoc.document.contents, exported: exportedRule).isEmpty)
    #expect(
      MarkdownCodec.importMarkdown(exportedRule).lines.map(\.block.kind) == [.paragraph, .rule])

    #expect(
      RoundTrip.problems(model: equalsDoc.document.contents, exported: exportedEquals).isEmpty)
    #expect(
      MarkdownCodec.importMarkdown(exportedEquals).lines.map(\.block.kind) == [
        .paragraph, .paragraph,
      ])
    #expect(MarkdownCodec.importMarkdown(exportedEquals).lines[1].string == "====")
  }

  @Test func spec_SetextHeadingsSection_MeetsComplianceFloor() {
    // Arrange
    let setextExamples = GFMSpec.examples.filter { $0.section == "Setext headings" }
    var passed = 0

    // Act
    for example in setextExamples {
      let imported = MarkdownCodec.importMarkdown(example.markdown)
      let rendered = SpecHTMLRenderer.render(imported.lines)
      let expected = example.html.replacingOccurrences(of: "→", with: "\t")
      if rendered == expected { passed += 1 }
    }

    // Assert
    #expect(setextExamples.count == 27)
    #expect(passed >= 24, "Setext headings passed \(passed)/\(setextExamples.count)")
  }

  @Test func export_RuleAfterCodeFenceWithLinkReferenceDefinition_PreservesFenceAndRule() {
    // Arrange
    let insideFence = "```\n[a]: b\n---\n```"
    let afterClosedFence = "```\n[a]: b\n```\n[a]: b\n---"
    let afterQuotedFence = "> ```\n> [a]: b\n[c]: d\n---"

    // Act
    let insideImported = MarkdownCodec.importMarkdown(insideFence)
    let afterClosedImported = MarkdownCodec.importMarkdown(afterClosedFence)
    let afterQuotedImported = MarkdownCodec.importMarkdown(afterQuotedFence)

    // Assert
    #expect(
      insideImported.lines.map(\.block.kind) == [
        .fence(marker: "```"), .code, .code, .fence(marker: "```"),
      ])
    #expect(MarkdownCodec.exportMarkdown(insideImported.lines) == insideFence)
    #expect(
      afterClosedImported.lines.map(\.block.kind) == [
        .fence(marker: "```"), .code, .fence(marker: "```"), .paragraph, .rule,
      ])
    #expect(MarkdownCodec.exportMarkdown(afterClosedImported.lines) == afterClosedFence)
    #expect(
      afterQuotedImported.lines.map(\.block.kind) == [
        .fence(marker: "```"), .code, .paragraph, .rule,
      ])
    #expect(MarkdownCodec.exportMarkdown(afterQuotedImported.lines) == afterQuotedFence)
  }

  @Test func export_RuleAfterListContinuationLinkReferenceDefinition_RespectsListParagraphContext()
  {
    // Arrange
    let tightLines = [
      LineContent("item", block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil))),
      LineContent(
        "[a]: b", block: BlockStyle(kind: .paragraph, depth: 0, isListContinuation: true)),
      LineContent("", block: BlockStyle(kind: .rule)),
    ]
    let looseSource = "- item\n\n  [a]: b\n---"

    // Act
    let tightExported = MarkdownCodec.exportMarkdown(tightLines)
    let tightReimported = MarkdownCodec.importMarkdown(tightExported).lines
    let looseImported = MarkdownCodec.importMarkdown(looseSource)
    let looseExported = MarkdownCodec.exportMarkdown(looseImported.lines)

    // Assert
    #expect(tightExported == "- item\n  [a]: b\n***")
    #expect(tightReimported == tightLines)
    #expect(
      looseImported.lines.map(\.block.kind) == [
        .bullet(marker: 0x2D, task: nil), .paragraph, .paragraph, .rule,
      ])
    #expect(looseExported == looseSource)
  }

  @Test func export_RuleAfterMultilineLinkReferenceSyntax_EscapesRuleWhenNotSingleLineDefinition() {
    // Arrange
    let source = "[a]:\n  https://example.com\n---"
    let ruleLines = [
      LineContent("[a]:"),
      LineContent("  https://example.com"),
      LineContent("", block: BlockStyle(kind: .rule)),
    ]

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exportedSource = MarkdownCodec.exportMarkdown(imported.lines)
    let exportedRule = MarkdownCodec.exportMarkdown(ruleLines)
    let reimportedRule = MarkdownCodec.importMarkdown(exportedRule).lines

    // Assert
    #expect(imported.lines.map(\.block.kind) == [.paragraph, .heading(level: 2)])
    #expect(exportedSource == source)
    #expect(exportedRule.hasSuffix("\n***"))
    #expect(reimportedRule == ruleLines)
  }

  @Test func export_SetextUnderlineAfterLinkReference_DistinguishesDefinitionFromParagraph() {
    // Arrange
    let defBeforeRule = "[a]: https://example.com\n---"
    let defBeforeEquals = "[a]: https://example.com\n==="
    let nonDefBeforeRule = [
      LineContent("para"),
      LineContent("[a]: https://example.com"),
      LineContent("", block: BlockStyle(kind: .rule)),
    ]
    let nonDefBeforeEquals = [
      LineContent("para"),
      LineContent("[a]: https://example.com"),
      LineContent("==="),
    ]

    // Act
    let defRuleImported = MarkdownCodec.importMarkdown(defBeforeRule)
    let defEqualsImported = MarkdownCodec.importMarkdown(defBeforeEquals)
    let nonDefRuleExported = MarkdownCodec.exportMarkdown(nonDefBeforeRule)
    let nonDefEqualsExported = MarkdownCodec.exportMarkdown(nonDefBeforeEquals)

    // Assert
    #expect(defRuleImported.lines.map(\.block.kind) == [.paragraph, .rule])
    #expect(MarkdownCodec.exportMarkdown(defRuleImported.lines) == defBeforeRule)
    #expect(defEqualsImported.lines.map(\.block.kind) == [.paragraph, .paragraph])
    #expect(MarkdownCodec.exportMarkdown(defEqualsImported.lines) == defBeforeEquals)
    #expect(nonDefRuleExported.hasSuffix("\n***"))
    #expect(MarkdownCodec.importMarkdown(nonDefRuleExported).lines == nonDefBeforeRule)
    #expect(nonDefEqualsExported.hasSuffix("\n\\==="))
    #expect(MarkdownCodec.importMarkdown(nonDefEqualsExported).lines == nonDefBeforeEquals)
  }
}
