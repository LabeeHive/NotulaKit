import Foundation
import Testing

@testable import NotulaKit

struct EditorCaretParagraphContextTests {
  @Test func caretParagraphContext_EmptyDocument_ReturnsZeroedParagraphContext() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    let context = model.caretParagraphContext()

    // Assert
    #expect(context.paragraphIndex == 0)
    #expect(context.paragraphID == model.document.paragraphs[0].id)
    #expect(context.text.isEmpty)
    #expect(context.caretOffset == 0)
    #expect(!context.hasSelection)
    #expect(context.blockKind == .paragraph)
    #expect(context.quoteDepth == 0)
    #expect(!context.isInCodeContext)
    #expect(!context.isInMathContext)
    #expect(!context.isInTableCell)
    #expect(!context.isComposing)
    #expect(context.markedText == nil)
    #expect(context.markedRange == nil)
  }

  @Test func caretParagraphContext_EmptyParagraphSlashInput_ReportsSlashAndOffsetOne() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.insert("/")
    let context = model.caretParagraphContext()

    // Assert
    #expect(context.paragraphIndex == 0)
    #expect(context.text == "/")
    #expect(context.caretOffset == 1)
    #expect(!context.hasSelection)
    #expect(!context.isComposing)
    #expect(context.markedText == nil)
    #expect(context.markedRange == nil)
  }

  @Test func caretParagraphContext_JapaneseAndEmojiInput_ReportsUTF16CaretOffset() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.insert("🎉日本語/")
    let atEnd = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let afterEmoji = model.caretParagraphContext()

    // Assert
    #expect(atEnd.text == "🎉日本語/")
    #expect(atEnd.caretOffset == 6)
    #expect(afterEmoji.text == "🎉日本語/")
    #expect(afterEmoji.caretOffset == 2)
  }

  @Test func caretParagraphContext_JapaneseIMEAndCommit_SeparatesCommittedAndMarkedText() {
    // Arrange
    let model = EditorModel(markdown: "")
    model.insert("前/")

    // Act
    model.setMarked("かんじ", selected: 0..<3)
    let whileHiragana = model.caretParagraphContext()
    model.setMarked("漢字", selected: 0..<2)
    let whileKanji = model.caretParagraphContext()
    model.commitMarked()
    let afterCommit = model.caretParagraphContext()

    // Assert
    #expect(whileHiragana.isComposing)
    #expect(whileHiragana.text == "前/")
    #expect(whileHiragana.caretOffset == 2)
    #expect(whileHiragana.markedText == "かんじ")
    #expect(whileHiragana.markedRange == 2..<5)
    #expect(!whileHiragana.hasSelection)

    #expect(whileKanji.isComposing)
    #expect(whileKanji.text == "前/")
    #expect(whileKanji.caretOffset == 2)
    #expect(whileKanji.markedText == "漢字")
    #expect(whileKanji.markedRange == 2..<4)

    #expect(!afterCommit.isComposing)
    #expect(afterCommit.text == "前/漢字")
    #expect(afterCommit.caretOffset == 4)
    #expect(afterCommit.markedText == nil)
    #expect(afterCommit.markedRange == nil)
  }

  @Test func caretParagraphContext_CancelComposition_RestoresSelectionAndClearsMarked() {
    // Arrange
    let model = EditorModel(markdown: "hello world")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 6),
      head: TextPosition(paragraph: 0, offset: 11))

    // Act
    model.setMarked("にっぽん", selected: 0..<4)
    let whileComposing = model.caretParagraphContext()
    model.cancelComposition()
    let afterCancel = model.caretParagraphContext()

    // Assert
    #expect(whileComposing.isComposing)
    #expect(whileComposing.text == "hello world")
    #expect(whileComposing.caretOffset == 6)
    #expect(whileComposing.markedText == "にっぽん")
    #expect(whileComposing.markedRange == 6..<10)
    #expect(!whileComposing.hasSelection)

    #expect(!afterCancel.isComposing)
    #expect(afterCancel.text == "hello world")
    #expect(afterCancel.caretOffset == 11)
    #expect(afterCancel.hasSelection)
    #expect(afterCancel.markedText == nil)
    #expect(afterCancel.markedRange == nil)
  }

  @Test func caretParagraphContext_FencedAndIndentedCodeBlocks_MarksCodeContextTrue() {
    // Arrange
    let source = """
      ```swift
      let x = 1
      ```

          indented()

      plain
      """
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let openingFence = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 1, offset: 4))
    let fencedBody = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    let closingFence = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 4, offset: 3))
    let indentedCode = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 6, offset: 2))
    let plainParagraph = model.caretParagraphContext()

    // Assert
    #expect(openingFence.isInCodeContext)
    #expect(openingFence.blockKind == .fence(marker: "```"))
    #expect(fencedBody.isInCodeContext)
    #expect(fencedBody.blockKind == .code)
    #expect(closingFence.isInCodeContext)
    #expect(closingFence.blockKind == .fence(marker: "```"))
    #expect(indentedCode.isInCodeContext)
    #expect(indentedCode.blockKind == .code)
    #expect(!plainParagraph.isInCodeContext)
    #expect(plainParagraph.blockKind == .paragraph)
  }

  @Test func caretParagraphContext_InlineCodeSpan_DetectsInsideVsOutsideBoundaries() {
    // Arrange
    let model = EditorModel(markdown: "hello `code` world")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    let beforeSpan = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 0, offset: 6))
    let atStartBoundary = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 0, offset: 8))
    let insideSpan = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 0, offset: 10))
    let atEndBoundary = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 0, offset: 12))
    let afterSpan = model.caretParagraphContext()
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 6),
      head: TextPosition(paragraph: 0, offset: 10))
    let selectedSpan = model.caretParagraphContext()

    // Assert
    #expect(!beforeSpan.isInCodeContext)
    #expect(!atStartBoundary.isInCodeContext)
    #expect(insideSpan.isInCodeContext)
    #expect(!atEndBoundary.isInCodeContext)
    #expect(!afterSpan.isInCodeContext)
    #expect(selectedSpan.isInCodeContext)
    #expect(selectedSpan.hasSelection)
  }

  @Test func caretParagraphContext_InlineMathAndCurrencyAndEscapes_DetectsOnlyMathTokens() throws {
    // Arrange
    let source = #"""
      式 $x+y$ です
      価格 $10 〜 $20 です
      エスケープ \$a\$ です
      コード `$b$` です
      二重 $$z^2$$ です
      """#
    let model = EditorModel(markdown: source)
    let line0 = model.document.paragraphs[0].content.string as NSString
    let line1 = model.document.paragraphs[1].content.string as NSString
    let line2 = model.document.paragraphs[2].content.string as NSString
    let line3 = model.document.paragraphs[3].content.string as NSString
    let line4 = model.document.paragraphs[4].content.string as NSString
    let inlineMathRange = line0.range(of: "$x+y$")
    let currencyRange = line1.range(of: "10")
    let escapedRange = line2.range(of: "$a$")
    let codeMathRange = line3.range(of: "$b$")
    let doubleMathRange = line4.range(of: "$$z^2$$")
    try #require(inlineMathRange.location != NSNotFound)
    try #require(currencyRange.location != NSNotFound)
    try #require(escapedRange.location != NSNotFound)
    try #require(codeMathRange.location != NSNotFound)
    try #require(doubleMathRange.location != NSNotFound)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: inlineMathRange.location))
    let atMathStart = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 0, offset: inlineMathRange.location + 2))
    let insideInlineMath = model.caretParagraphContext()
    model.setCaret(
      TextPosition(paragraph: 0, offset: inlineMathRange.location + inlineMathRange.length))
    let atMathEnd = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 1, offset: currencyRange.location))
    let insideCurrency = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 2, offset: escapedRange.location + 1))
    let insideEscaped = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 3, offset: codeMathRange.location + 1))
    let insideCodeMath = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 4, offset: doubleMathRange.location + 3))
    let insideDoubleMath = model.caretParagraphContext()

    // Assert
    #expect(!atMathStart.isInMathContext)
    #expect(insideInlineMath.isInMathContext)
    #expect(!insideInlineMath.isInCodeContext)
    #expect(!atMathEnd.isInMathContext)
    #expect(!insideCurrency.isInMathContext)
    #expect(!insideEscaped.isInMathContext)
    #expect(!insideCodeMath.isInMathContext)
    #expect(insideCodeMath.isInCodeContext)
    #expect(insideDoubleMath.isInMathContext)
  }

  @Test func caretParagraphContext_DisplayMathFenceBlock_MarksMathTrueAndCodeFalse() {
    // Arrange
    let source = """
      before
      $$
      \\alpha + \\beta
      $$
      after
      """
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let beforeContext = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 1, offset: 1))
    let openFenceContext = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 2, offset: 5))
    let bodyContext = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 3, offset: 1))
    let closeFenceContext = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 4, offset: 2))
    let afterContext = model.caretParagraphContext()

    // Assert
    #expect(!beforeContext.isInMathContext)
    #expect(openFenceContext.isInMathContext)
    #expect(!openFenceContext.isInCodeContext)
    #expect(bodyContext.isInMathContext)
    #expect(!bodyContext.isInCodeContext)
    #expect(closeFenceContext.isInMathContext)
    #expect(!closeFenceContext.isInCodeContext)
    #expect(!afterContext.isInMathContext)
  }

  @Test func caretParagraphContext_EmptyDisplayMathBlock_MarksBodyInMathContext() {
    // Arrange
    let source = """
      $$

      $$
      """
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    let bodyContext = model.caretParagraphContext()

    // Assert
    #expect(bodyContext.isInMathContext)
    #expect(!bodyContext.isInCodeContext)
    #expect(bodyContext.text.isEmpty)
  }

  @Test func caretParagraphContext_TableHeaderAndRow_MarksTableCellTrue() {
    // Arrange
    let source = """
      | Col1 | Col2 |
      | ---- | ---- |
      | Val1 | Val2 |

      outside
      """
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let headerContext = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 2, offset: 2))
    let rowContext = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 4, offset: 1))
    let outsideContext = model.caretParagraphContext()

    // Assert
    #expect(headerContext.blockKind == .tableHeader)
    #expect(headerContext.isInTableCell)
    #expect(rowContext.blockKind == .tableRow)
    #expect(rowContext.isInTableCell)
    #expect(outsideContext.blockKind == .paragraph)
    #expect(!outsideContext.isInTableCell)
  }

  @Test func caretParagraphContext_QuotesListsHeadingsAndAlerts_ReportsBlockMetadata() {
    // Arrange
    let source = """
      # Heading 1
      > Quote depth 1
      > > Quote depth 2
      - Bullet item
      - [ ] Open task
      1. Ordered item

      > [!NOTE]
      > Alert body
      """
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 3))
    let heading = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 1, offset: 2))
    let quote1 = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 2, offset: 2))
    let quote2 = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 3, offset: 2))
    let bullet = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 4, offset: 2))
    let task = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 5, offset: 2))
    let ordered = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 7, offset: 0))
    let alertHeader = model.caretParagraphContext()
    model.setCaret(TextPosition(paragraph: 8, offset: 3))
    let alertBody = model.caretParagraphContext()

    // Assert
    #expect(heading.blockKind == .heading(level: 1))
    #expect(heading.quoteDepth == 0)

    #expect(quote1.blockKind == .paragraph)
    #expect(quote1.quoteDepth == 1)

    #expect(quote2.blockKind == .paragraph)
    #expect(quote2.quoteDepth == 2)

    #expect(bullet.blockKind == .bullet(marker: 0x2D, task: nil))
    #expect(task.blockKind == .bullet(marker: 0x2D, task: .open))
    #expect(ordered.blockKind == .ordered(number: 1, delimiter: 0x2E, task: nil))

    #expect(alertHeader.blockKind == .alert(.note))
    #expect(alertHeader.quoteDepth == 1)
    #expect(alertBody.blockKind == .paragraph)
    #expect(alertBody.quoteDepth == 1)
  }

  @Test func caretParagraphContext_NonCollapsedSelection_ReportsHasSelectionAndHeadParagraph() {
    // Arrange
    let model = EditorModel(markdown: "first line\nsecond line")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 1, offset: 4))
    let context = model.caretParagraphContext()

    // Assert
    #expect(context.hasSelection)
    #expect(context.paragraphIndex == 1)
    #expect(context.paragraphID == model.document.paragraphs[1].id)
    #expect(context.text == "second line")
    #expect(context.caretOffset == 4)
  }

  @Test func editorInterceptedKey_AllCases_AreDistinctAndHashable() {
    // Arrange
    let keys: Set<EditorInterceptedKey> = [
      .upArrow,
      .downArrow,
      .leftArrow,
      .rightArrow,
      .returnKey,
      .escape,
      .tab,
      .shiftTab,
    ]

    // Act & Assert
    #expect(keys.count == 8)
  }
}
