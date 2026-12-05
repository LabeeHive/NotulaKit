import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ClipboardFragmentAndQuotePasteTests {
  @Test(arguments: [
    ("> 甲\n> 乙", ["甲", "乙"], [1, 1]),
    ("> 甲", ["甲"], [1]),
    (">> 甲", ["甲"], [2]),
    (">> 甲\n>\n> 乙", ["甲", "", "乙"], [2, 1, 1]),
  ])
  func paste_QuotedParagraphsIntoEmptyDocument_PreservesQuoteDepthViaMarkdownAndFragment(
    source: String, expectedTexts: [String], expectedQuotes: [Int]
  ) throws {
    // Arrange
    let origin = EditorModel(markdown: source)
    origin.selectAll()
    let copiedMarkdown = try #require(origin.selectedMarkdown())
    let copiedFragment = try #require(origin.selectedFragmentData())
    let viaMarkdown = EditorModel(markdown: "")
    let viaFragment = EditorModel(markdown: "")

    // Act
    viaMarkdown.insertMarkdown(copiedMarkdown)
    let inserted = viaFragment.insertFragmentData(copiedFragment)
    let mdQuotes = viaMarkdown.document.paragraphs.map(\.content.block.quote)
    let fragQuotes = viaFragment.document.paragraphs.map(\.content.block.quote)
    viaMarkdown.undo()
    let mdUndone = viaMarkdown.document.exportMarkdown()
    viaMarkdown.redo()
    viaFragment.undo()
    let fragUndone = viaFragment.document.exportMarkdown()
    viaFragment.redo()

    // Assert
    #expect(inserted)
    #expect(mdQuotes == expectedQuotes)
    #expect(fragQuotes == expectedQuotes)
    #expect(viaMarkdown.document.paragraphs.map(\.content.string) == expectedTexts)
    #expect(viaFragment.document.paragraphs.map(\.content.string) == expectedTexts)
    #expect(mdUndone == "")
    #expect(fragUndone == "")
    #expect(viaMarkdown.document.paragraphs.map(\.content.block.quote) == expectedQuotes)
    #expect(viaFragment.document.paragraphs.map(\.content.block.quote) == expectedQuotes)
  }

  @Test func paste_PlainTextIntoEmptyStyledParagraph_KeepsDestinationBlockStyle() throws {
    // Arrange
    let source = EditorModel(markdown: "本文")
    source.selectAll()
    let fragment = try #require(source.selectedFragmentData())

    let headingDest = EditorModel(markdown: "# ")
    let quoteDest = EditorModel(markdown: "> ")
    let listDest = EditorModel(markdown: "- ")

    // Act
    #expect(headingDest.insertFragmentData(fragment))
    #expect(quoteDest.insertFragmentData(fragment))
    #expect(listDest.insertFragmentData(fragment))

    // Assert
    #expect(headingDest.document.paragraphs[0].content.block.kind == .heading(level: 1))
    #expect(headingDest.document.paragraphs[0].content.string == "本文")
    #expect(quoteDest.document.paragraphs[0].content.block.quote == 1)
    #expect(quoteDest.document.paragraphs[0].content.string == "本文")
    #expect(listDest.document.paragraphs[0].content.block.kind.isList)
    #expect(listDest.document.paragraphs[0].content.string == "本文")
  }

  @Test func paste_QuotedLinesIntoEmptyQuotedParagraph_CombinesQuoteDepth() throws {
    // Arrange
    let source = EditorModel(markdown: "> 甲\n> 乙")
    source.selectAll()
    let fragment = try #require(source.selectedFragmentData())
    let destination = EditorModel(markdown: "> ")

    // Act
    #expect(destination.insertFragmentData(fragment))

    // Assert
    #expect(destination.document.paragraphs.map(\.content.string) == ["甲", "乙"])
    #expect(destination.document.paragraphs.map(\.content.block.quote) == [2, 2])
  }

  @Test func paste_HardBreakAndListContinuationIntoEmptyParagraph_AdoptsBlockStyle() throws {
    // Arrange
    let hardBreakLine = LineContent(
      "行末", block: BlockStyle(kind: .paragraph, hardBreak: .spaces))
    let continuationLine = LineContent(
      "続き", block: BlockStyle(kind: .paragraph, depth: 1, isListContinuation: true))
    let hbData = try #require(RichTextFragment(lines: [hardBreakLine]).encodedData())
    let contData = try #require(RichTextFragment(lines: [continuationLine]).encodedData())
    let hbDest = EditorModel(markdown: "")
    let contDest = EditorModel(markdown: "- 親\n  - 子\n")
    contDest.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    #expect(hbDest.insertFragmentData(hbData))
    #expect(contDest.insertFragmentData(contData))

    // Assert
    #expect(hbDest.document.paragraphs[0].content.block.hardBreak == .spaces)
    #expect(contDest.document.paragraphs[2].content.block.isListContinuation)
    #expect(contDest.document.paragraphs[2].content.block.depth == 1)
  }

  @Test(arguments: [("abc!x", 0, 4), ("abc.x", 0, 4), ("abc?x", 0, 4), ("a!bcx", 1, 4)])
  func fragmentCopyPaste_BoldIncludingPunctuation_PreservesExactRangeAcrossDocuments(
    source: String, from: Int, to: Int
  ) throws {
    // Arrange
    let origin = EditorModel(markdown: source)
    origin.select(
      anchor: TextPosition(paragraph: 0, offset: from),
      head: TextPosition(paragraph: 0, offset: to))
    origin.toggle(.bold)
    let expectedSpans = [InlineSpan(from..<to, .bold)]
    origin.selectAll()
    let fragmentData = try #require(origin.selectedFragmentData())
    let destination = EditorModel(markdown: "前後")
    destination.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 2))

    // Act
    let didInsert = destination.insertFragmentData(fragmentData)
    let pastedSpans = destination.document.paragraphs[0].content.spans
    let depth = destination.history.depth
    destination.undo()
    let undone = destination.document.exportMarkdown()
    destination.redo()

    // Assert
    #expect(didInsert)
    #expect(depth == 1)
    #expect(origin.document.paragraphs[0].content.spans == expectedSpans)
    #expect(destination.document.paragraphs[0].content.string == "前\(source)")
    #expect(pastedSpans == [InlineSpan((from + 1)..<(to + 1), .bold)])
    #expect(undone == "前後")
    #expect(destination.document.paragraphs[0].content.spans == pastedSpans)
  }

  @Test func fragmentCopyPaste_ReferenceLinkWithoutDefinition_KeepsResolvedURLAndTitle() throws {
    // Arrange
    let origin = EditorModel(markdown: "[資料][a]\n\n[a]: /target \"題名\"")
    origin.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 2))
    let data = try #require(origin.selectedFragmentData())
    let destination = EditorModel(markdown: "前後")
    destination.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    #expect(destination.insertFragmentData(data))

    // Assert
    let line = destination.document.paragraphs[0].content
    #expect(line.string == "前資料後")
    #expect(line.spans == [InlineSpan(1..<3, .link("/target", title: "題名"))])
    #expect(line.linkReferences.isEmpty)
  }

  @Test func cutFragmentData_WhenSelected_RemovesSelectionAndRestoresOnUndo() throws {
    // Arrange
    let origin = EditorModel(markdown: "abc!x")
    origin.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 4))
    origin.toggle(.bold)
    origin.selectAll()

    // Act
    let data = try #require(origin.cutFragmentData())
    let afterCut = origin.document.paragraphs[0].content.string
    origin.undo()
    let destination = EditorModel(markdown: "")
    #expect(destination.insertFragmentData(data))

    // Assert
    #expect(afterCut == "")
    #expect(origin.document.paragraphs[0].content.string == "abc!x")
    #expect(origin.document.paragraphs[0].content.spans == [InlineSpan(0..<4, .bold)])
    #expect(destination.document.paragraphs[0].content.spans == [InlineSpan(0..<4, .bold)])
  }

  @Test func insertFragmentData_InvalidOrEmptyPayload_ReturnsFalseWithoutModifyingDocument() throws
  {
    // Arrange
    let model = EditorModel(markdown: "keep")
    model.selectAll()
    let emptyData = try #require(RichTextFragment(lines: []).encodedData())

    // Act & Assert
    #expect(!model.insertFragmentData(Data("not json".utf8)))
    #expect(!model.insertFragmentData(emptyData))
    #expect(model.document.exportMarkdown() == "keep")
    #expect(model.selection != nil)
    #expect(!model.history.canUndo)
  }

  @Test func richTextFragment_AllBlockKindsAndAttachments_RoundTripsLosslessly() throws {
    // Arrange
    let attachment = AttachmentReference(
      source: "photo.png", alt: "写真", title: "説明",
      sizeHint: AttachmentSizeHint(width: 320, height: 240),
      syntaxID: "obsidian", rawOptions: "320x240")
    let lines: [LineContent] = [
      LineContent("見出し", block: BlockStyle(kind: .heading(level: 2), quote: 1)),
      LineContent(
        "タスク", block: BlockStyle(kind: .bullet(marker: 0x2D, task: .done), depth: 1)),
      LineContent(
        "番号", block: BlockStyle(kind: .ordered(number: 3, delimiter: 0x2E, task: .open))),
      LineContent("注意", block: BlockStyle(kind: .alert(.warning), quote: 1)),
      LineContent(
        "", block: BlockStyle(kind: .tableDelimiter(alignments: [.left, .center, .right]))),
      LineContent("", block: BlockStyle(kind: .attachment(attachment))),
    ]

    // Act
    let data = try #require(RichTextFragment(lines: lines).encodedData())
    let decoded = try #require(RichTextFragment(data: data)).toLineContents()

    // Assert
    #expect(decoded == lines)
  }

  @Test func insertFragmentData_RawLineBreakInJSON_NeverInsertsLineBreakIntoParagraph() throws {
    // Arrange
    var lfFragment = RichTextFragment(lines: [LineContent("ab")])
    lfFragment.lines[0].text = Array("a\nb".utf16)
    var crFragment = RichTextFragment(lines: [LineContent("ab")])
    crFragment.lines[0].text = Array("a\rb".utf16)
    let lfData = try #require(lfFragment.encodedData())
    let crData = try #require(crFragment.encodedData())
    let lfModel = EditorModel(markdown: "")
    let crModel = EditorModel(markdown: "")

    // Act
    lfModel.insertFragmentData(lfData)
    crModel.insertFragmentData(crData)

    // Assert
    #expect(
      lfModel.document.paragraphs.allSatisfy {
        !$0.content.text.contains(0x0A) && !$0.content.text.contains(0x0D)
      })
    #expect(
      crModel.document.paragraphs.allSatisfy {
        !$0.content.text.contains(0x0A) && !$0.content.text.contains(0x0D)
      })
  }

  @Test func insertFragmentData_TabOrMultiLineIntoTableCell_PreservesTableStructure() throws {
    // Arrange
    let table = "| a | b |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
    let tabData = try #require(RichTextFragment(lines: [LineContent("x\ty")]).encodedData())
    let multiData = try #require(
      RichTextFragment(lines: [LineContent("x"), LineContent("y")]).encodedData())
    let tabModel = EditorModel(markdown: table)
    tabModel.setCaret(TextPosition(paragraph: 2, offset: 1))
    let multiModel = EditorModel(markdown: table)
    multiModel.setCaret(TextPosition(paragraph: 2, offset: 1))

    // Act
    tabModel.insertFragmentData(tabData)
    multiModel.insertFragmentData(multiData)

    // Assert
    let tabRow = tabModel.document.paragraphs[2].content
    let tabNextRow = tabModel.document.paragraphs[3].content
    #expect(tabRow.block.kind == .tableRow)
    #expect(TableCellLayout.cellRanges(tabRow.text).count == 2)
    #expect(tabRow.string == "1x y\t2")
    #expect(tabNextRow.block.kind == .tableRow)
    #expect(tabNextRow.string == "3\t4")
    #expect(
      multiModel.document.paragraphs.dropFirst(2).allSatisfy { $0.content.block.kind == .tableRow })
    #expect(
      multiModel.document.paragraphs.dropFirst(2).allSatisfy {
        TableCellLayout.cellRanges($0.content.text).count == 2
      })
  }

  @Test func insertFragmentData_CaretOnAlertTitle_MovesToBodyWithoutCorruptingTitle() throws {
    // Arrange
    let model = EditorModel(markdown: "> [!NOTE]\n> ")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let data = try #require(RichTextFragment(lines: [LineContent("inserted")]).encodedData())

    // Act
    let inserted = model.insertFragmentData(data)

    // Assert
    #expect(inserted)
    #expect(model.document.count == 2)
    #expect(model.document.paragraphs[0].content.block.kind == .alert(.note))
    #expect(model.document.paragraphs[0].content.text.isEmpty)
    #expect(model.document.paragraphs[1].content.block.quote == 1)
    #expect(model.document.paragraphs[1].content.string == "inserted")
  }
}
