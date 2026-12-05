import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct IndentedCodeBlankLineTests {
  @Test func import_Ex80_KeepsInteriorBlankLineInIndentedCodeBlock() {
    // Arrange
    let source = "    <a/>\n    *hi*\n\n    - one"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let html = SpecHTMLRenderer.render(imported.lines)

    // Assert
    #expect(imported.lines.map(\.block.kind) == [.code, .code, .code, .code])
    #expect(imported.lines.map(\.string) == ["<a/>", "*hi*", "", "- one"])
    #expect(exported.utf8.elementsEqual(source.utf8))
    #expect(html == "<pre><code>&lt;a/&gt;\n*hi*\n\n- one\n</code></pre>")
  }

  @Test func import_Ex81_KeepsMultipleShortBlankLinesAsEmptyCodeLines() {
    // Arrange
    let source = "    chunk1\n\n    chunk2\n  \n \n \n    chunk3"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let html = SpecHTMLRenderer.render(imported.lines)

    // Assert
    #expect(
      imported.lines.map(\.block.kind) == [.code, .code, .code, .code, .code, .code, .code])
    #expect(imported.lines.map(\.string) == ["chunk1", "", "chunk2", "", "", "", "chunk3"])
    #expect(exported.utf8.elementsEqual(source.utf8))
    #expect(html == "<pre><code>chunk1\n\nchunk2\n\n\n\nchunk3\n</code></pre>")
  }

  @Test func import_Ex82_StripsFourColumnsFromOverIndentedBlankLine() {
    // Arrange
    let source = "    chunk1\n      \n      chunk2"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let html = SpecHTMLRenderer.render(imported.lines)

    // Assert
    #expect(imported.lines.map(\.block.kind) == [.code, .code, .code])
    #expect(imported.lines.map(\.string) == ["chunk1", "  ", "  chunk2"])
    #expect(exported.utf8.elementsEqual(source.utf8))
    #expect(html == "<pre><code>chunk1\n  \n  chunk2\n</code></pre>")
  }

  @Test func import_Ex55_KeepsInteriorBlankLineBeforeRule() {
    // Arrange
    let source = "    Foo\n    ---\n\n    Foo\n---"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let html = SpecHTMLRenderer.render(imported.lines)

    // Assert
    #expect(imported.lines.map(\.block.kind) == [.code, .code, .code, .code, .rule])
    #expect(imported.lines.map(\.string) == ["Foo", "---", "", "Foo", ""])
    #expect(exported.utf8.elementsEqual(source.utf8))
    #expect(html == "<pre><code>Foo\n---\n\nFoo\n</code></pre>\n<hr />")
  }

  @Test func import_Ex268_KeepsInteriorBlankLineAndStaysConsistentAfterEdit() {
    // Arrange
    let source =
      "  1.  A paragraph\nwith two lines.\n\n          indented code\n\n      > A block quote."

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: model.document.paragraphs[0].length))
    model.insert("x")
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(
      imported.lines.map(\.block.kind) == [
        .ordered(number: 1, delimiter: 0x2E, task: nil), .paragraph, .paragraph, .code, .code,
        .code,
      ])
    #expect(imported.lines[4].string.isEmpty)
    #expect(exported.utf8.elementsEqual(source.utf8))
    #expect(StructureRules.fixups(model.document).isEmpty)
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)
  }

  @Test func import_LeadingAndTrailingBlankLines_RemainParagraphs() {
    // Arrange
    let source = "\n    \n    foo\n    \n"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)
    let exported = MarkdownCodec.exportMarkdown(imported.lines, lineEnding: imported.lineEnding)
    let html = SpecHTMLRenderer.render(imported.lines)

    // Assert
    #expect(
      imported.lines.map(\.block.kind) == [
        .paragraph, .paragraph, .code, .paragraph, .paragraph,
      ])
    #expect(exported.utf8.elementsEqual(source.utf8))
    #expect(html == "<pre><code>foo\n</code></pre>")
  }

  @Test func import_TabsAndQuotesInBlankLines_MatchQuoteDepthAndStripFourColumns() {
    // Arrange
    let tabbed = "\tfoo\n\t\n\t  \n\tbar"
    let quotedSame = ">     foo\n>\n>       \n>     bar"
    let quotedBroken = ">     foo\n\n>     bar"

    // Act
    let tabbedImport = MarkdownCodec.importMarkdown(tabbed)
    let quotedSameImport = MarkdownCodec.importMarkdown(quotedSame)
    let quotedBrokenImport = MarkdownCodec.importMarkdown(quotedBroken)

    // Assert
    #expect(tabbedImport.lines.map(\.block.kind) == [.code, .code, .code, .code])
    #expect(tabbedImport.lines.map(\.string) == ["foo", "", "  ", "bar"])
    #expect(MarkdownCodec.exportMarkdown(tabbedImport.lines).utf8.elementsEqual(tabbed.utf8))

    #expect(quotedSameImport.lines.map(\.block.kind) == [.code, .code, .code, .code])
    #expect(quotedSameImport.lines.map(\.block.quote) == [1, 1, 1, 1])
    #expect(quotedSameImport.lines.map(\.string) == ["foo", "", "  ", "bar"])
    #expect(
      MarkdownCodec.exportMarkdown(quotedSameImport.lines).utf8.elementsEqual(quotedSame.utf8))

    #expect(quotedBrokenImport.lines.map(\.block.kind) == [.code, .paragraph, .code])
    #expect(quotedBrokenImport.lines.map(\.block.quote) == [1, 0, 1])
    #expect(
      MarkdownCodec.exportMarkdown(quotedBrokenImport.lines).utf8.elementsEqual(quotedBroken.utf8))
  }

  @Test(arguments: [
    "    <a/>\n    *hi*\n\n    - one",
    "    chunk1\n\n    chunk2\n  \n \n \n    chunk3",
    "    chunk1\n      \n      chunk2",
    "    Foo\n    ---\n\n    Foo\n---",
    "  1.  A paragraph\nwith two lines.\n\n          indented code\n\n      > A block quote.",
  ])
  func edit_ExamplesWithInteriorBlankCodeLines_StayConsistentAndUndoRestoresBytes(source: String) {
    // Arrange
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: model.document.paragraphs[0].length))
    model.insert("x")
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(StructureRules.fixups(model.document).isEmpty)
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)

    while model.history.canUndo { model.undo() }
    #expect(StructureRules.fixups(model.document).isEmpty)
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }

  @Test func export_EditedInteriorBlankCodeLines_PreservesEmptyAndExtraSpaces() {
    // Arrange
    let lines = [
      LineContent("foo", block: BlockStyle(kind: .code)),
      LineContent("", block: BlockStyle(kind: .code)),
      LineContent("  ", block: BlockStyle(kind: .code)),
      LineContent("bar", block: BlockStyle(kind: .code)),
    ]
    let quotedLines = [
      LineContent("foo", block: BlockStyle(kind: .code, quote: 1)),
      LineContent("", block: BlockStyle(kind: .code, quote: 1)),
      LineContent("bar", block: BlockStyle(kind: .code, quote: 1)),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reimported = MarkdownCodec.importMarkdown(exported).lines
    let quotedExported = MarkdownCodec.exportMarkdown(quotedLines)
    let quotedReimported = MarkdownCodec.importMarkdown(quotedExported).lines

    // Assert
    #expect(exported == "    foo\n\n      \n    bar")
    #expect(reimported == lines)
    #expect(quotedExported == ">     foo\n>\n>     bar")
    #expect(quotedReimported == quotedLines)
  }

  @Test func fixups_IndentedCodeBlankLines_KeepInteriorAndDemoteEdgesInOnePass() throws {
    // Arrange
    let document = NoteDocument(contents: [
      LineContent("", block: BlockStyle(kind: .code)),
      LineContent("foo", block: BlockStyle(kind: .code)),
      LineContent("", block: BlockStyle(kind: .code)),
      LineContent("  ", block: BlockStyle(kind: .code)),
      LineContent("bar", block: BlockStyle(kind: .code)),
      LineContent("", block: BlockStyle(kind: .code)),
    ])

    // Act
    let fixups = StructureRules.fixups(document)
    try document.apply(TransactionSpecification(operations: fixups, origin: .command))

    // Assert
    #expect(StructureRules.fixups(document).isEmpty)
    #expect(
      document.contents.map(\.block.kind) == [
        .paragraph, .code, .code, .code, .code, .paragraph,
      ])
    #expect(document.contents.map(\.string) == ["", "foo", "", "  ", "bar", ""])
  }

  @Test func edit_DeletingTrailingCodeLine_DemotesNowTrailingBlankCodeLine() {
    // Arrange
    let source = "    foo\n\n    bar"
    let model = EditorModel(markdown: source)

    // Act
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: 3))
    model.deleteSelection()
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(StructureRules.fixups(model.document).isEmpty)
    #expect(model.document.contents.map(\.block.kind) == [.code, .paragraph, .paragraph])
    #expect(RoundTrip.problems(model: model.document.contents, exported: edited).isEmpty)

    while model.history.canUndo { model.undo() }
    #expect(model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
  }
}
