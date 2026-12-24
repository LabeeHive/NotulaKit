import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorIrregularBoundaryTests {
  // MARK: - Properties

  private static let docID = UUID(
    uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xC1, 0x01))

  // MARK: - Tests

  @Test func pasteHTML_SingleLineHeadingRuleListQuoteAtTableCellStart_PreservesTableStructure() {
    // Arrange
    let table = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let payloads = [
      "<h1>Title</h1>",
      "<hr>",
      "<ul><li>Item</li></ul>",
      "<blockquote><p>Quoted</p></blockquote>",
    ]

    for html in payloads {
      let headerModel = EditorModel(markdown: table)
      headerModel.setCaret(TextPosition(paragraph: 0, offset: 0))
      let rowModel = EditorModel(markdown: table)
      rowModel.setCaret(TextPosition(paragraph: 2, offset: 0))

      // Act
      _ = headerModel.pasteHTML(html)
      _ = rowModel.pasteHTML(html)

      // Assert
      #expect(headerModel.document.count == 3)
      #expect(headerModel.document.paragraphs[0].content.block.kind == .tableHeader)
      #expect(headerModel.document.paragraphs[2].content.block.kind == .tableRow)
      #expect(
        TableCellLayout.cellRanges(headerModel.document.paragraphs[0].content.text).count == 2)
      #expect(
        RoundTrip.problems(
          model: headerModel.document.contents, exported: headerModel.document.exportMarkdown()
        ).isEmpty)

      #expect(rowModel.document.count == 3)
      #expect(rowModel.document.paragraphs[0].content.block.kind == .tableHeader)
      #expect(rowModel.document.paragraphs[2].content.block.kind == .tableRow)
      #expect(TableCellLayout.cellRanges(rowModel.document.paragraphs[2].content.text).count == 2)
      #expect(
        RoundTrip.problems(
          model: rowModel.document.contents, exported: rowModel.document.exportMarkdown()
        ).isEmpty)
    }
  }

  @Test func insertFragmentData_SingleLineNonParagraphBlockAtTableCellStart_PreservesTable() throws
  {
    // Arrange
    let table = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let attachment = AttachmentReference(
      source: "img.png", alt: "alt", title: nil, sizeHint: nil, syntaxID: "gfm", rawOptions: nil)
    let lines: [LineContent] = [
      LineContent("Heading", block: BlockStyle(kind: .heading(level: 2))),
      LineContent(block: BlockStyle(kind: .rule)),
      LineContent("Alert", block: BlockStyle(kind: .alert(.note), quote: 1)),
      LineContent("swift", block: BlockStyle(kind: .fence(marker: "```"))),
      LineContent(block: BlockStyle(kind: .attachment(attachment))),
    ]

    for line in lines {
      let data = try #require(RichTextFragment(lines: [line]).encodedData())
      let model = EditorModel(markdown: table)
      model.setCaret(TextPosition(paragraph: 0, offset: 0))

      // Act
      let pasted = model.insertFragmentData(data)

      // Assert
      #expect(pasted)
      #expect(model.document.count == 3)
      #expect(model.document.paragraphs[0].content.block.kind == .tableHeader)
      #expect(model.document.paragraphs[2].content.block.kind == .tableRow)
      #expect(TableCellLayout.cellRanges(model.document.paragraphs[0].content.text).count == 2)
    }
  }

  @Test func insertAndInsertPlainText_NewlinesInTableCells_SanitizesToSpacesWithoutSplittingTable()
  {
    // Arrange
    let table = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let headerInsert = EditorModel(markdown: table)
    headerInsert.setCaret(TextPosition(paragraph: 0, offset: 1))
    let rowInsert = EditorModel(markdown: table)
    rowInsert.setCaret(TextPosition(paragraph: 2, offset: 1))
    let rowPlain = EditorModel(markdown: table)
    rowPlain.setCaret(TextPosition(paragraph: 2, offset: 1))

    // Act
    headerInsert.insert("x\ny")
    rowInsert.insert("x\r\ny\rz")
    rowPlain.insertPlainText("p\nq\nr")

    // Assert
    #expect(headerInsert.document.count == 3)
    #expect(headerInsert.document.paragraphs[0].content.block.kind == .tableHeader)
    #expect(headerInsert.document.paragraphs[0].content.string == "Ax y\tB")
    #expect(
      RoundTrip.problems(
        model: headerInsert.document.contents, exported: headerInsert.document.exportMarkdown()
      ).isEmpty)

    #expect(rowInsert.document.count == 3)
    #expect(rowInsert.document.paragraphs[2].content.block.kind == .tableRow)
    #expect(rowInsert.document.paragraphs[2].content.string == "1x y z\t2")
    #expect(
      RoundTrip.problems(
        model: rowInsert.document.contents, exported: rowInsert.document.exportMarkdown()
      ).isEmpty)

    #expect(rowPlain.document.count == 3)
    #expect(rowPlain.document.paragraphs[2].content.block.kind == .tableRow)
    #expect(rowPlain.document.paragraphs[2].content.string == "1p q r\t2")
    rowPlain.undo()
    #expect(rowPlain.document.exportMarkdown() == table)
  }

  @Test func insertTable_OnEmptyBlockOnlyParagraphs_DoesNotOverwriteRuleAttachmentOrAlert() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let ruleModel = EditorModel(markdown: "---")
    ruleModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let attachmentModel = EditorModel(
      document: NoteDocument(source: "![pic](a.png)", codec: codec),
      history: Live.makeHistory())
    attachmentModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let alertModel = EditorModel(markdown: "> [!NOTE]")
    alertModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    ruleModel.insertTable(columns: 2)
    attachmentModel.insertTable(columns: 2)
    alertModel.insertTable(columns: 2)

    // Assert
    #expect(ruleModel.document.paragraphs[0].content.block.kind == .rule)
    #expect(ruleModel.document.paragraphs[1].content.block.kind == .tableHeader)
    #expect(attachmentModel.document.paragraphs[0].content.block.kind.isAttachment)
    #expect(attachmentModel.document.paragraphs[1].content.block.kind == .tableHeader)
    #expect(alertModel.document.paragraphs[0].content.block.kind == .alert(.note))
    #expect(alertModel.document.paragraphs[1].content.block.kind == .tableHeader)
    #expect(alertModel.document.paragraphs[1].content.block.quote == 1)
  }

  @Test func insertTable_InUnsupportedContexts_IsNoOpWithoutCorruptingDocument() {
    // Arrange
    let tableSource = "| A | B |\n| --- | --- |\n| 1 | 2 |"
    let tableModel = EditorModel(markdown: tableSource)
    tableModel.setCaret(TextPosition(paragraph: 2, offset: 0))

    let fenceSource = "```swift\nlet x = 1\n```"
    let fenceModel = EditorModel(markdown: fenceSource)
    fenceModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let closingFenceModel = EditorModel(markdown: fenceSource)
    closingFenceModel.setCaret(TextPosition(paragraph: 2, offset: 0))

    let mathSource = "$$\nx = 1\n$$"
    let mathModel = EditorModel(markdown: mathSource)
    mathModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    tableModel.insertTable(columns: 2)
    fenceModel.insertTable(columns: 2)
    closingFenceModel.insertTable(columns: 2)
    mathModel.insertTable(columns: 2)

    // Assert
    #expect(tableModel.document.exportMarkdown() == tableSource)
    #expect(fenceModel.document.exportMarkdown() == fenceSource)
    #expect(closingFenceModel.document.exportMarkdown() == fenceSource)
    #expect(mathModel.document.exportMarkdown() == mathSource)
  }

  @Test func insertTable_ReusingEmptyParagraphWithBOMAndCRLFAndAdjacentBlocks_PreservesMetadata() {
    // Arrange
    let bomModel = EditorModel(markdown: "\u{FEFF}\r\nAfter")
    bomModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let afterTableModel = EditorModel(markdown: "| A |\n| - |\n| 1 |\n")
    afterTableModel.setCaret(TextPosition(paragraph: 3, offset: 0))

    // Act
    bomModel.insertTable(columns: 2)
    afterTableModel.insertTable(columns: 2)

    // Assert
    #expect(bomModel.document.paragraphs[0].content.hasLeadingBOM)
    #expect(bomModel.document.paragraphs[0].content.originalLineEnding == .crlf)
    #expect(bomModel.document.paragraphs[0].content.block.kind == .tableHeader)
    #expect(
      RoundTrip.problems(
        model: bomModel.document.contents, exported: bomModel.document.exportMarkdown()
      ).isEmpty)

    #expect(afterTableModel.document.paragraphs[3].content.isEmpty)
    #expect(afterTableModel.document.paragraphs[4].content.block.kind == .tableHeader)
    #expect(
      RoundTrip.problems(
        model: afterTableModel.document.contents,
        exported: afterTableModel.document.exportMarkdown()
      ).isEmpty)
  }

  @Test(arguments: [
    ("$$\n| x | y |\n$$", 1),
    ("<div>\n| x | y |\n</div>", 1),
    ("---\n| x | y |\n---\nbody", 1),
  ])
  func tableNewline_InsideProtectedLiteralBlock_DoesNotCreateTable(
    source: String, targetParagraph: Int
  ) {
    // Arrange
    let model = EditorModel(markdown: source)
    let endOffset = model.document.paragraphs[targetParagraph].length
    model.setCaret(TextPosition(paragraph: targetParagraph, offset: endOffset))

    // Act
    model.newline()

    // Assert
    #expect(!model.document.paragraphs.contains { $0.content.block.kind.isTable })
    #expect(model.document.paragraphs[targetParagraph].content.string == "| x | y |")
  }

  @Test func deleteBackward_AfterClosingFenceOrTableDelimiter_DoesNotJoinOrStripSpans() {
    // Arrange
    let fenceSource = "```swift\nlet x = 1\n```\n**bold**"
    let fenceModel = EditorModel(markdown: fenceSource)
    fenceModel.setCaret(TextPosition(paragraph: 3, offset: 0))

    let delimiterDoc = NoteDocument(contents: [
      LineContent("A\tB", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
      LineContent("bold", spans: [InlineSpan(0..<4, .bold)]),
    ])
    let delimiterModel = EditorModel(document: delimiterDoc, history: Live.makeHistory())
    delimiterModel.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    fenceModel.deleteBackward()
    delimiterModel.deleteBackward()

    // Assert
    #expect(fenceModel.document.exportMarkdown() == fenceSource)
    #expect(fenceModel.document.paragraphs[3].content.spans == [InlineSpan(0..<4, .bold)])
    #expect(fenceModel.caret == TextPosition(paragraph: 3, offset: 0))

    #expect(delimiterModel.document.count == 3)
    #expect(delimiterModel.document.paragraphs[2].content.spans == [InlineSpan(0..<4, .bold)])
    #expect(delimiterModel.caret == TextPosition(paragraph: 2, offset: 0))
  }

  @Test func deleteBackwardAndForward_OnObsidianCalloutHeader_DoesNotCorruptCallout() {
    // Arrange
    let source = "> [!TIP]- Custom Title\n> Body"
    let backStart = EditorModel(markdown: source)
    backStart.setCaret(TextPosition(paragraph: 0, offset: 0))

    let backMid = EditorModel(markdown: source)
    backMid.setCaret(TextPosition(paragraph: 0, offset: 4))

    let fwdStart = EditorModel(markdown: source)
    fwdStart.setCaret(TextPosition(paragraph: 0, offset: 0))

    let fwdEnd = EditorModel(markdown: source)
    fwdEnd.setCaret(TextPosition(paragraph: 0, offset: fwdEnd.document.paragraphs[0].length))

    // Act
    backStart.deleteBackward()
    backMid.deleteBackward()
    fwdStart.deleteForward()
    fwdEnd.deleteForward()

    // Assert
    #expect(backStart.document.exportMarkdown() == source)
    #expect(backMid.document.exportMarkdown() == source)
    #expect(fwdStart.document.exportMarkdown() == source)
    #expect(fwdEnd.document.exportMarkdown() == source)
  }

  @Test func deleteForward_BeforeTableHeaderOpeningFenceOrAlert_DoesNotDestroyFollowingBlock() {
    // Arrange
    let tableSource = "Before\n| A | B |\n| --- | --- |\n| 1 | 2 |"
    let tableModel = EditorModel(markdown: tableSource)
    tableModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    let fenceSource = "Before\n```swift\nlet x = 1\n```"
    let fenceModel = EditorModel(markdown: fenceSource)
    fenceModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    let alertSource = "Before\n> [!TIP]- Title\n> Body"
    let alertModel = EditorModel(markdown: alertSource)
    alertModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    tableModel.deleteForward()
    fenceModel.deleteForward()
    alertModel.deleteForward()

    // Assert
    #expect(tableModel.document.exportMarkdown() == tableSource)
    #expect(fenceModel.document.exportMarkdown() == fenceSource)
    #expect(alertModel.document.exportMarkdown() == alertSource)
  }

  @Test func deleteBackwardAndForward_RuleOrAttachmentBetweenQuotes_InsertsBlankSeparator() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])

    let ruleFwd = EditorModel(markdown: "> a\n---\n> b")
    ruleFwd.setCaret(TextPosition(paragraph: 1, offset: 0))

    let ruleBackOnRule = EditorModel(markdown: "> a\n---\n> b")
    ruleBackOnRule.setCaret(TextPosition(paragraph: 1, offset: 0))

    let ruleFwdFromQuote = EditorModel(markdown: "> a\n---\n> b")
    ruleFwdFromQuote.setCaret(TextPosition(paragraph: 0, offset: 1))

    let attachmentFwd = EditorModel(
      document: NoteDocument(source: "> a\n![pic](a.png)\n> b", codec: codec),
      history: Live.makeHistory())
    attachmentFwd.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    ruleFwd.deleteForward()
    ruleBackOnRule.deleteBackward()
    ruleFwdFromQuote.deleteForward()
    attachmentFwd.deleteForward()

    // Assert
    #expect(ruleFwd.document.exportMarkdown() == "> a\n\n> b")
    #expect(ruleBackOnRule.document.exportMarkdown() == "> a\n\n> b")
    #expect(ruleFwdFromQuote.document.exportMarkdown() == "> a\n\n> b")
    #expect(attachmentFwd.document.export(using: codec) == "> a\n\n> b")
  }

  @Test func setMarkedAndCancelComposition_OnAlertHeaderWithoutBody_LeavesDocumentAndHistoryClean()
  {
    // Arrange
    let gfmSource = "> [!TIP]"
    let gfmModel = EditorModel(markdown: gfmSource)
    gfmModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let calloutSource = "> [!TIP]- Custom Title"
    let calloutModel = EditorModel(markdown: calloutSource)
    calloutModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    gfmModel.setMarked("ほん", selected: 2..<2)
    let gfmDuringComposing = gfmModel.document.exportMarkdown()
    let gfmCanUndoDuring = gfmModel.history.canUndo
    gfmModel.cancelComposition()

    calloutModel.setMarked("ほん", selected: 2..<2)
    let calloutDuringComposing = calloutModel.document.exportMarkdown()
    calloutModel.cancelComposition()

    // Assert
    #expect(gfmDuringComposing == gfmSource)
    #expect(!gfmCanUndoDuring)
    #expect(gfmModel.document.exportMarkdown() == gfmSource)
    #expect(!gfmModel.history.canUndo)

    #expect(calloutDuringComposing == calloutSource)
    #expect(calloutModel.document.exportMarkdown() == calloutSource)
    #expect(!calloutModel.history.canUndo)
  }

  @Test func insertIMEPlainTextAndDecodedLines_OnAlertWithoutBody_CombinesIntoSingleUndoStep()
    throws
  {
    // Arrange
    let source = "> [!NOTE]"
    let imeModel = EditorModel(markdown: source)
    imeModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let plainModel = EditorModel(markdown: source)
    plainModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let fragmentModel = EditorModel(markdown: source)
    fragmentModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    let fragmentData = try #require(RichTextFragment(lines: [LineContent("pasted")]).encodedData())

    // Act
    imeModel.setMarked("ほん", selected: 2..<2)
    imeModel.insert("本")
    let imeDepth = imeModel.history.depth
    let imeAfter = imeModel.document.exportMarkdown()
    imeModel.undo()

    plainModel.insertPlainText("plain")
    let plainDepth = plainModel.history.depth
    let plainAfter = plainModel.document.exportMarkdown()
    plainModel.undo()

    _ = fragmentModel.insertFragmentData(fragmentData)
    let fragmentDepth = fragmentModel.history.depth
    let fragmentAfter = fragmentModel.document.exportMarkdown()
    fragmentModel.undo()

    // Assert
    #expect(imeAfter == "> [!NOTE]\n> 本")
    #expect(imeDepth == 1)
    #expect(imeModel.document.exportMarkdown() == source)

    #expect(plainAfter == "> [!NOTE]\n> plain")
    #expect(plainDepth == 1)
    #expect(plainModel.document.exportMarkdown() == source)

    #expect(fragmentAfter == "> [!NOTE]\n> pasted")
    #expect(fragmentDepth == 1)
    #expect(fragmentModel.document.exportMarkdown() == source)
  }

  @Test func insertAndInsertPlainText_ThreeLinesAfterQuotedBlockOnly_InheritsQuoteOnMiddleLines() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let ruleInsert = EditorModel(markdown: "> ---")
    ruleInsert.setCaret(TextPosition(paragraph: 0, offset: 0))

    let fencePlain = EditorModel(markdown: "> ~~~\n> code\n> ~~~")
    fencePlain.setCaret(TextPosition(paragraph: 2, offset: 0))

    let attachmentPlain = EditorModel(
      document: NoteDocument(source: "> ![pic](a.png)", codec: codec),
      history: Live.makeHistory())
    attachmentPlain.setCaret(TextPosition(paragraph: 0, offset: 0))

    let alertInsert = EditorModel(markdown: "> [!NOTE]")
    alertInsert.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    ruleInsert.insert("a\nb\nc")
    fencePlain.insertPlainText("a\nb\nc")
    attachmentPlain.insertPlainText("a\nb\nc")
    alertInsert.insert("a\nb\nc")

    // Assert
    #expect(ruleInsert.document.paragraphs.map(\.content.block.quote) == [1, 1, 1, 1])
    #expect(ruleInsert.document.paragraphs.dropFirst().map(\.content.string) == ["a", "b", "c"])

    #expect(fencePlain.document.paragraphs.map(\.content.block.quote) == [1, 1, 1, 1, 1, 1])
    #expect(fencePlain.document.paragraphs.dropFirst(3).map(\.content.string) == ["a", "b", "c"])

    #expect(attachmentPlain.document.paragraphs.map(\.content.block.quote) == [1, 1, 1, 1])
    #expect(
      attachmentPlain.document.paragraphs.dropFirst().map(\.content.string) == ["a", "b", "c"])

    #expect(alertInsert.document.paragraphs.map(\.content.block.quote) == [1, 1, 1, 1])
    #expect(alertInsert.document.paragraphs.dropFirst().map(\.content.string) == ["a", "b", "c"])
  }

  @Test func setBlock_PromotingTopLevelToQuoteBetweenQuotes_InsertsBoundarySeparators() {
    // Arrange
    let doc = NoteDocument(contents: [
      LineContent("Before", block: BlockStyle(quote: 1)),
      LineContent("Middle"),
      LineContent("After", block: BlockStyle(quote: 1)),
    ])
    let model = EditorModel(document: doc, history: Live.makeHistory())
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    model.setBlock { BlockStyle(kind: $0.kind, depth: $0.depth, quote: 1) }
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == "> Before\n\n> Middle\n\n> After")
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func setAlert_ObsidianCalloutNestedQuoteAndSelectionEndAtZero_HandlesSafely() {
    // Arrange
    let calloutSource = "> [!TIP]- Custom Title\n> Body"
    let calloutModel = EditorModel(markdown: calloutSource)
    calloutModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let nestedModel = EditorModel(markdown: "> > Nested")
    nestedModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let selectionModel = EditorModel(markdown: "First\nSecond")
    selectionModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 0))

    let betweenDoc = NoteDocument(contents: [
      LineContent("Before", block: BlockStyle(quote: 1)),
      LineContent("Middle"),
      LineContent("After", block: BlockStyle(quote: 1)),
    ])
    let betweenModel = EditorModel(document: betweenDoc, history: Live.makeHistory())
    betweenModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    calloutModel.setAlert(.warning)
    nestedModel.setAlert(.note)
    selectionModel.setAlert(.tip)
    betweenModel.setAlert(.caution)

    // Assert
    #expect(calloutModel.document.exportMarkdown() == calloutSource)
    #expect(nestedModel.document.paragraphs[1].content.block.quote == 2)
    #expect(selectionModel.document.exportMarkdown() == "> [!TIP]\n> First\n\nSecond")
    #expect(
      betweenModel.document.exportMarkdown() == "> Before\n\n> [!CAUTION]\n> Middle\n\n> After")
  }

  @Test func editorModelReplacements_MixedCRLFLineEndings_PreserveOriginalLineEnding() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let attachModel = EditorModel(
      document: NoteDocument(source: "\r\nNext", codec: codec),
      history: Live.makeHistory())
    attachModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let fenceModel = EditorModel(markdown: "```swift\r\nNext")
    fenceModel.setCaret(TextPosition(paragraph: 0, offset: 8))

    let alertBackModel = EditorModel(markdown: "> [!NOTE]\r\n> Body\nTail")
    alertBackModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let tableRuleModel = EditorModel(markdown: "| a | b |\r\nNext")
    tableRuleModel.setCaret(TextPosition(paragraph: 0, offset: 9))

    // Act
    let attached = attachModel.insertAttachment(
      "![img](a.png)", adapters: [GFMAttachmentSyntaxAdapter()])
    fenceModel.newline()
    alertBackModel.deleteBackward()
    tableRuleModel.newline()

    // Assert
    #expect(attached)
    #expect(attachModel.document.paragraphs[0].content.originalLineEnding == .crlf)
    #expect(fenceModel.document.paragraphs[0].content.originalLineEnding == .crlf)
    #expect(alertBackModel.document.paragraphs[0].content.originalLineEnding == .crlf)
    #expect(tableRuleModel.document.paragraphs[0].content.originalLineEnding == .crlf)
  }

  @Test func mathEditor_ReplaceMultilineDisplayMath_PreservesLiteralContextAndCRLFLineEnding()
    throws
  {
    // Arrange
    let source = "$$\r\nx = 1\r\n$$\nAfter"
    let model = EditorModel(markdown: source)
    let target = try #require(EditorMathEditor.targets(in: model).first)

    // Act
    let outcome = EditorMathEditor.replaceLatex(
      of: target, with: "a_1 = 1\nb_2 = 2", in: model)
    let line1 = model.document.paragraphs[1].content
    let line2 = model.document.paragraphs[2].content
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    model.insert("#")
    model.insert(" ")

    // Assert
    #expect(outcome == .applied)
    #expect(line1.literalContext == .continuing)
    #expect(line1.originalLineEnding == .crlf)
    #expect(line2.literalContext == .continuing)
    #expect(model.document.paragraphs[2].content.block.kind == .paragraph)
    #expect(model.document.paragraphs[2].content.string == "# b_2 = 2")
  }

  @Test func mathEditor_CollectTargets_IgnoresFrontmatterHTMLAndObsidianCommentsKeepsValidMath() {
    // Arrange
    let source = """
      ---
      formula: $fm_inline$
      $$
      fm_display
      $$
      ---
      <div>
      $html_inline$
      $$
      html_display
      $$
      </div>

      <!-- $comment_inline$ -->
      <pre>
      $pre_inline$
      </pre>
      %%
      $obsidian_inline$
      $$
      obsidian_display
      $$
      %%
      Real $a+b$ and $$c+d$$
      $$
      e + f
      $$
      > $$
      > g + h
      > $$
      """
    let model = EditorModel(markdown: source)

    // Act
    let targets = EditorMathEditor.targets(in: model)

    // Assert
    #expect(targets.map(\.latex) == ["a+b", "c+d", "e + f", "g + h"])
  }

  @Test func searchSession_ReplaceOnAlertFenceAndCrossFenceBoundary_RejectsWithUnsupportedContext()
  {
    // Arrange
    let calloutSource = "> [!TIP]- target title\n> target body"
    let calloutModel = EditorModel(markdown: calloutSource)
    let calloutSession = EditorSearchSession(model: calloutModel)
    _ = calloutSession.search("target")

    let fenceSource = "```swift\nlet swift = 1\n```"
    let fenceModel = EditorModel(markdown: fenceSource)
    let fenceSession = EditorSearchSession(model: fenceModel)
    _ = fenceSession.search("swift")

    let crossFenceModel = EditorModel(markdown: "```swift\nlet x = 1\n```")
    let crossFenceSession = EditorSearchSession(model: crossFenceModel)
    _ = crossFenceSession.search("swift\nlet")

    let crossAlertModel = EditorModel(markdown: "> [!TIP]- target title\n> target body")
    let crossAlertSession = EditorSearchSession(model: crossAlertModel)
    _ = crossAlertSession.search("title\ntarget")

    // Act
    let calloutHeaderOutcome = calloutSession.replace(at: 0, with: "changed", isReadOnly: false)
    let calloutBodyOutcome = calloutSession.replace(at: 1, with: "changed", isReadOnly: false)
    let fenceInfoOutcome = fenceSession.replace(at: 0, with: "rust`bad", isReadOnly: false)
    let fenceCodeOutcome = fenceSession.replace(at: 1, with: "rust", isReadOnly: false)
    let crossFenceOutcome = crossFenceSession.replaceCurrent(with: "broken", isReadOnly: false)
    let crossAlertOutcome = crossAlertSession.replaceCurrent(with: "broken", isReadOnly: false)

    // Assert
    #expect(calloutHeaderOutcome == .rejected(.unsupportedContext))
    #expect(calloutBodyOutcome == .applied)
    #expect(calloutModel.document.exportMarkdown() == "> [!TIP]- target title\n> changed body")

    #expect(fenceInfoOutcome == .rejected(.unsupportedContext))
    #expect(fenceCodeOutcome == .applied)
    #expect(fenceModel.document.exportMarkdown() == "```swift\nlet rust = 1\n```")

    #expect(crossFenceOutcome == .rejected(.unsupportedContext))
    #expect(crossFenceModel.document.exportMarkdown() == "```swift\nlet x = 1\n```")
    #expect(crossAlertOutcome == .rejected(.unsupportedContext))
    #expect(crossAlertModel.document.exportMarkdown() == "> [!TIP]- target title\n> target body")
  }

  @Test func insertFootnote_OnUnsupportedBlockOnlyTargets_RejectsWithUnsupportedContext() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let tableModel = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    tableModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let ruleModel = EditorModel(markdown: "---")
    ruleModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let attachmentModel = EditorModel(
      document: NoteDocument(source: "![img](a.png)", codec: codec),
      history: Live.makeHistory())
    attachmentModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let calloutModel = EditorModel(markdown: "> [!TIP]- Title\n> Body")
    calloutModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let delimOutcome = EditorFootnoteOperations.insertFootnote(definition: "d", in: tableModel)
    let ruleOutcome = EditorFootnoteOperations.insertFootnote(definition: "d", in: ruleModel)
    let attachOutcome = EditorFootnoteOperations.insertFootnote(
      definition: "d", in: attachmentModel)
    let calloutOutcome = EditorFootnoteOperations.insertFootnote(definition: "d", in: calloutModel)

    // Assert
    #expect(delimOutcome == .rejected(.unsupportedContext))
    #expect(ruleOutcome == .rejected(.unsupportedContext))
    #expect(attachOutcome == .rejected(.unsupportedContext))
    #expect(calloutOutcome == .rejected(.unsupportedContext))
    #expect(calloutModel.document.exportMarkdown() == "> [!TIP]- Title\n> Body")
  }

  @Test func insertFootnote_CrossParagraphSelectionFromRuleOrAttachment_ReplacesSafely() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let model = EditorModel(
      document: NoteDocument(source: "![img](a.png)\nkeep tail", codec: codec),
      history: Live.makeHistory())
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 5))

    // Act
    let outcome = EditorFootnoteOperations.insertFootnote(
      label: "1", definition: "note", in: model)
    let after = model.document.export(using: codec)
    model.undo()

    // Assert
    #expect(outcome == .applied)
    #expect(after == "[^1]tail\n\n[^1]: note")
    #expect(model.document.export(using: codec) == "![img](a.png)\nkeep tail")
  }

  @Test func updateDefinition_MixedCRLFContinuations_PreservesOriginalLineEnding() {
    // Arrange
    let source = "Body[^1]\n\n[^1]: Line 1\r\n    Line 2\r\n\nAfter"
    let model = EditorModel(markdown: source)

    // Act
    let outcome = EditorFootnoteOperations.updateDefinition(
      label: "1", text: "Updated 1\nUpdated 2", in: model)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.paragraphs[2].content.originalLineEnding == .crlf)
    #expect(model.document.paragraphs[3].content.originalLineEnding == .crlf)
  }

  @Test func attachmentResizer_ReplaceWithMultilineTextOrLink_SanitizesLineBreaks() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let textModel = EditorModel(
      document: NoteDocument(source: "![a](a.png)", codec: codec),
      history: Live.makeHistory())
    let linkModel = EditorModel(
      document: NoteDocument(source: "![a](a.png)", codec: codec),
      history: Live.makeHistory())

    // Act
    let textOutcome = EditorAttachmentResizer.replaceWithText(
      "line1\r\nline2\nline3\rline4", paragraph: 0, in: textModel)
    let linkOutcome = EditorAttachmentResizer.replaceWithLink(
      title: "part1\r\npart2\npart3", url: "https://example.com", paragraph: 0, in: linkModel)

    // Assert
    #expect(textOutcome == .applied)
    #expect(textModel.document.paragraphs[0].content.string == "line1 line2 line3 line4")
    #expect(!textModel.document.paragraphs[0].content.text.contains(0x0A))
    #expect(!textModel.document.paragraphs[0].content.text.contains(0x0D))
    #expect(
      RoundTrip.problems(
        model: textModel.document.contents, exported: textModel.document.export(using: codec)
      ).isEmpty)

    #expect(linkOutcome == .applied)
    #expect(linkModel.document.paragraphs[0].content.string == "part1 part2 part3")
    #expect(!linkModel.document.paragraphs[0].content.text.contains(0x0A))
    #expect(!linkModel.document.paragraphs[0].content.text.contains(0x0D))
    #expect(
      linkModel.document.paragraphs[0].content.spans
        == [InlineSpan(0..<17, .link("https://example.com"))])
  }

  @Test func insertionCoordinator_TextWithNewlinesInTableCell_SanitizesWithoutBreakingTable() {
    // Arrange
    let model = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    let anchor = EditorInsertionCoordinator.capture(
      from: model, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 1))

    // Act
    let outcome = EditorInsertionCoordinator.apply(
      .text("x\r\ny\nz"), at: anchor, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.count == 3)
    #expect(model.document.paragraphs[2].content.block.kind == .tableRow)
    #expect(model.document.paragraphs[2].content.string == "1x y z\t2")
  }

  @Test func insertionCoordinator_TextAndLinkOnBlockOnlyParagraphs_PreservesBlocksAndSpans() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])

    let calloutModel = EditorModel(markdown: "> [!TIP]- Custom Title")
    let calloutAnchor = EditorInsertionCoordinator.capture(
      from: calloutModel, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 0))

    let ruleModel = EditorModel(markdown: "---")
    let ruleAnchor = EditorInsertionCoordinator.capture(
      from: ruleModel, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 0))

    let attachModel = EditorModel(
      document: NoteDocument(source: "![pic](a.png)", codec: codec),
      history: Live.makeHistory())
    let attachAnchor = EditorInsertionCoordinator.capture(
      from: attachModel, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 0))

    let fenceModel = EditorModel(markdown: "```swift\nlet x = 1\n```")
    let fenceAnchor = EditorInsertionCoordinator.capture(
      from: fenceModel, documentID: Self.docID, at: TextPosition(paragraph: 2, offset: 0))

    // Act
    let calloutOutcome = EditorInsertionCoordinator.apply(
      .link(title: "Docs", url: "https://example.com"),
      at: calloutAnchor, in: calloutModel, documentID: Self.docID)
    let ruleOutcome = EditorInsertionCoordinator.apply(
      .link(title: "Link", url: "https://example.com"),
      at: ruleAnchor, in: ruleModel, documentID: Self.docID)
    let attachOutcome = EditorInsertionCoordinator.apply(
      .text("Caption"), at: attachAnchor, in: attachModel, documentID: Self.docID)
    let fenceOutcome = EditorInsertionCoordinator.apply(
      .link(title: "Ref", url: "https://example.com"),
      at: fenceAnchor, in: fenceModel, documentID: Self.docID)

    // Assert
    #expect(calloutOutcome == .applied)
    #expect(calloutModel.document.paragraphs[0].content.original == "> [!TIP]- Custom Title")
    #expect(calloutModel.document.paragraphs[1].content.block.quote == 1)
    #expect(
      calloutModel.document.paragraphs[1].content.spans
        == [InlineSpan(0..<4, .link("https://example.com"))])

    #expect(ruleOutcome == .applied)
    #expect(ruleModel.document.paragraphs[0].content.block.kind == .rule)
    #expect(
      ruleModel.document.paragraphs[1].content.spans
        == [InlineSpan(0..<4, .link("https://example.com"))])

    #expect(attachOutcome == .applied)
    #expect(attachModel.document.paragraphs[0].content.block.kind.isAttachment)
    #expect(attachModel.document.paragraphs[1].content.string == "Caption")

    #expect(fenceOutcome == .applied)
    #expect(fenceModel.document.paragraphs[2].content.block.kind == .fence(marker: "```"))
    #expect(
      fenceModel.document.paragraphs[3].content.spans
        == [InlineSpan(0..<3, .link("https://example.com"))])
  }

  @Test func insertionCoordinator_AttachmentOnAlertMetadataAndRollback_EnforcesBoundaries() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [GFMAttachmentSyntaxAdapter()]

    let alertModel = EditorModel(markdown: "> [!NOTE]\n> Body")
    let alertAnchor = EditorInsertionCoordinator.capture(
      from: alertModel, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 0))

    let bomEmptyModel = EditorModel(markdown: "\u{FEFF}\r\nNext")
    let bomEmptyAnchor = EditorInsertionCoordinator.capture(
      from: bomEmptyModel, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 0))

    let bomTextModel = EditorModel(markdown: "\u{FEFF}Hello\r\nNext")
    let bomTextAnchor = EditorInsertionCoordinator.capture(
      from: bomTextModel, documentID: Self.docID, at: TextPosition(paragraph: 0, offset: 0))

    let rollbackModel = EditorModel(markdown: "abcd", history: Live.makeHistory())
    rollbackModel.setCaret(TextPosition(paragraph: 0, offset: 2))
    let rollbackAnchor = EditorInsertionCoordinator.capture(
      from: rollbackModel, documentID: Self.docID)
    let revisionBefore = rollbackModel.revision

    // Act
    let alertOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![pic](a.png)"),
      at: alertAnchor, in: alertModel, documentID: Self.docID, adapters: adapters)
    let bomEmptyOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![pic](a.png)"),
      at: bomEmptyAnchor, in: bomEmptyModel, documentID: Self.docID, adapters: adapters)
    let bomTextOutcome = EditorInsertionCoordinator.apply(
      .attachment(source: "![pic](a.png)"),
      at: bomTextAnchor, in: bomTextModel, documentID: Self.docID, adapters: adapters)
    let failedOutcome = EditorInsertionCoordinator.apply(
      .items([
        .markdown("```swift\nlet x = 1"),
        .attachment(source: "![ok](a.png)"),
      ]),
      at: rollbackAnchor, in: rollbackModel, documentID: Self.docID, adapters: adapters)
    let revisionAfterRollback = rollbackModel.revision
    let retryOutcome = EditorInsertionCoordinator.apply(
      .text("X"), at: rollbackAnchor, in: rollbackModel, documentID: Self.docID)

    // Assert
    #expect(alertOutcome == .rejected(.unsupportedContext))
    #expect(alertModel.document.exportMarkdown() == "> [!NOTE]\n> Body")

    #expect(bomEmptyOutcome == .applied)
    #expect(bomEmptyModel.document.paragraphs[0].content.hasLeadingBOM)
    #expect(bomEmptyModel.document.paragraphs[0].content.originalLineEnding == .crlf)

    #expect(bomTextOutcome == .applied)
    #expect(bomTextModel.document.paragraphs[0].content.hasLeadingBOM)
    #expect(!bomTextModel.document.paragraphs[1].content.hasLeadingBOM)
    #expect(bomTextModel.document.paragraphs[1].content.originalLineEnding == .crlf)

    #expect(failedOutcome == .rejected(.unsupportedContext))
    #expect(revisionAfterRollback == revisionBefore)
    #expect(retryOutcome == .applied)
    #expect(rollbackModel.document.exportMarkdown() == "abXcd")
  }

  @Test func tableOperations_MixedCRLFAndBOMAndInlineAnnotations_PreservesAllMetadata() {
    // Arrange
    let source =
      "\u{FEFF}| __bold__ | [ref][id] |\r\n| --- | --- |\r\n| ``code`` | [link](<https://example.com>) |\r\n\n[id]: https://ref.example\n"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let insertCol = EditorTableOperations.insertColumnRight(in: model)
    let setAlign = EditorTableOperations.setAlignment(.center, at: 1, in: model)
    let moveCol = EditorTableOperations.moveColumnRight(in: model)
    let pasteCell = EditorTableOperations.paste(
      [["pasted"]], at: TextPosition(paragraph: 2, offset: 0), in: model)
    let col2Start = TableCellLayout.cellRanges(model.document.paragraphs[2].content.text)[2]
      .lowerBound
    model.setCaret(TextPosition(paragraph: 2, offset: col2Start))
    let deleteCol = EditorTableOperations.deleteColumn(in: model)

    let header = model.document.paragraphs[0].content
    let delimiter = model.document.paragraphs[1].content
    let row = model.document.paragraphs[2].content

    // Assert
    #expect(insertCol == .applied)
    #expect(setAlign == .applied)
    #expect(moveCol == .applied)
    #expect(pasteCell == .applied)
    #expect(deleteCol == .applied)

    #expect(header.hasLeadingBOM)
    #expect(header.originalLineEnding == .crlf)
    #expect(delimiter.originalLineEnding == .crlf)
    #expect(row.originalLineEnding == .crlf)
    #expect(!header.inlineDelimiters.isEmpty)
    #expect(!header.linkReferences.isEmpty)
    #expect(!row.inlineLinkFormats.isEmpty)
    let reuseModel = EditorModel(markdown: "\u{FEFF}\r\nAfter")
    reuseModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    let newTableOutcome = EditorTableOperations.paste(
      [["H1", "H2"], ["v1", "v2"]], in: reuseModel)
    #expect(newTableOutcome == .applied)
    #expect(reuseModel.document.paragraphs[0].content.hasLeadingBOM)
    #expect(reuseModel.document.paragraphs[0].content.originalLineEnding == .crlf)
  }
}
