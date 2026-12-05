import CoreGraphics
import NotulaMarkdownKit
import Testing

@testable import NotulaKit

struct EditorCodeBlockQueryTests {
  @Test func codeBlock_BacktickAndTildeWithBlankLines_ExtractsLanguageBodyAndRanges() throws {
    // Arrange
    let source = """
      前文
      ```swift title=demo
      let a = 1

      let b = 2
      ```
      本文
      ~~~~python
      def hello():
          return 1
      ~~~~
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let swiftBlock = try #require(
      EditorCodeBlockQuery.codeBlock(at: 2, model: model, layout: layout))
    let pythonBlock = try #require(
      EditorCodeBlockQuery.codeBlock(at: 8, model: model, layout: layout))

    // Assert
    #expect(swiftBlock.isFenced)
    #expect(swiftBlock.isClosed)
    #expect(swiftBlock.language == "swift")
    #expect(swiftBlock.body == "let a = 1\n\nlet b = 2")
    #expect(swiftBlock.paragraphRange == 1...5)
    #expect(swiftBlock.bodyParagraphRange == 2..<5)
    #expect(swiftBlock.fenceMarker == "```")
    #expect(swiftBlock.rect.height > 0)
    #expect(pythonBlock.isFenced)
    #expect(pythonBlock.isClosed)
    #expect(pythonBlock.language == "python")
    #expect(pythonBlock.body == "def hello():\n    return 1")
    #expect(pythonBlock.paragraphRange == 7...10)
    #expect(pythonBlock.bodyParagraphRange == 8..<10)
    #expect(pythonBlock.fenceMarker == "~~~~")
  }

  @Test func codeBlock_IdenticalContentBlocks_DistinguishesByParagraphID() throws {
    // Arrange
    let source = """
      ```swift
      print(1)
      ```

      ```swift
      print(1)
      ```
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let first = try #require(EditorCodeBlockQuery.codeBlock(at: 1, model: model, layout: layout))
    let second = try #require(EditorCodeBlockQuery.codeBlock(at: 5, model: model, layout: layout))
    let resolvedSecond = try #require(
      EditorCodeBlockQuery.codeBlock(withID: second.id, model: model, layout: layout))

    // Assert
    #expect(first.body == second.body)
    #expect(first.id != second.id)
    #expect(first.id == model.document.paragraphs[0].id)
    #expect(second.id == model.document.paragraphs[4].id)
    #expect(resolvedSecond == second)
  }

  @Test func codeBlock_QuotedLongFenceAndUnclosed_ResolvesCorrectly() throws {
    // Arrange
    let source = """
      > ````markdown
      > ```
      > inner
      > ```
      > ````

      ```ruby
      puts "open"
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let quoted = try #require(EditorCodeBlockQuery.codeBlock(at: 2, model: model, layout: layout))
    let unclosed = try #require(EditorCodeBlockQuery.codeBlock(at: 7, model: model, layout: layout))

    // Assert
    #expect(quoted.isFenced)
    #expect(quoted.isClosed)
    #expect(quoted.quoteDepth == 1)
    #expect(quoted.language == "markdown")
    #expect(quoted.fenceMarker == "````")
    #expect(quoted.body == "```\ninner\n```")
    #expect(unclosed.isFenced)
    #expect(!unclosed.isClosed)
    #expect(unclosed.language == "ruby")
    #expect(unclosed.body == "puts \"open\"")
    #expect(unclosed.paragraphRange == 6...7)
    #expect(unclosed.bodyParagraphRange == 7..<8)
  }

  @Test func codeBlock_IndentedCodeWithBlankLine_ResolvesAsNonFenced() throws {
    // Arrange
    let source = """
      見出し

          let first = 1

          let second = 2

      後文
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let block = try #require(EditorCodeBlockQuery.codeBlock(at: 2, model: model, layout: layout))

    // Assert
    #expect(!block.isFenced)
    #expect(block.isClosed)
    #expect(block.language.isEmpty)
    #expect(block.fenceMarker == nil)
    #expect(block.paragraphRange == 2...4)
    #expect(block.bodyParagraphRange == 2..<5)
    #expect(block.body == "let first = 1\n\nlet second = 2")
  }

  @Test func codeBlocks_LongDocumentVisibleRect_ResolvesLocallyWithoutMutatingHistory() throws {
    // Arrange
    var lines: [String] = []
    lines.append("```swift")
    lines.append("let topBlock = 0")
    lines.append("```")
    for index in 0..<800 {
      lines.append("段落 \(index)")
    }
    lines.append("```rust")
    lines.append("fn tail() -> i32 { 42 }")
    lines.append("```")
    let model = EditorModel(markdown: lines.joined(separator: "\n"))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let tailStartIndex = 803
    let visibleTop = layout.top(of: tailStartIndex) - 20
    let visibleRect = CGRect(x: 0, y: visibleTop, width: 480, height: 240)
    let revisionBefore = model.revision

    // Act
    let visibleBlocks = EditorCodeBlockQuery.codeBlocks(
      in: visibleRect, model: model, layout: layout)

    // Assert
    #expect(visibleBlocks.count == 1)
    let tailBlock = try #require(visibleBlocks.first)
    #expect(tailBlock.language == "rust")
    #expect(tailBlock.body == "fn tail() -> i32 { 42 }")
    #expect(tailBlock.paragraphRange == 803...805)
    #expect(model.revision == revisionBefore)
    #expect(!model.history.canUndo)
    #expect(!model.history.canRedo)
  }

  @Test func indent_SingleCodeLine_InsertsTwoSpacesTracksCaretAndSupportsUndoRedo() {
    // Arrange
    let source = """
      ```swift
      let value = 1
      ```
      """
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: 4))

    // Act
    model.indent(by: 1)
    let afterIndent = model.document.paragraphs[1].content.string
    let caretAfterIndent = model.caret
    let historyDepthAfterIndent = model.history.depth
    model.undo()
    let afterUndo = model.document.paragraphs[1].content.string
    let caretAfterUndo = model.caret
    model.redo()
    let afterRedo = model.document.paragraphs[1].content.string
    let caretAfterRedo = model.caret
    let revisionBeforeFenceIndent = model.revision
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.indent(by: 1)

    // Assert
    #expect(afterIndent == "  let value = 1")
    #expect(caretAfterIndent == TextPosition(paragraph: 1, offset: 6))
    #expect(historyDepthAfterIndent == 1)
    #expect(afterUndo == "let value = 1")
    #expect(caretAfterUndo == TextPosition(paragraph: 1, offset: 4))
    #expect(afterRedo == "  let value = 1")
    #expect(caretAfterRedo == TextPosition(paragraph: 1, offset: 6))
    #expect(model.document.paragraphs[0].content.string == "swift")
    #expect(model.revision == revisionBeforeFenceIndent)
  }

  @Test func indent_MultiLineCodeSelection_IndentsAndOutdentsCodeLinesOnlyInSingleUndoStep() {
    // Arrange
    let source = """
      前文
      ```swift
      let a = 1
      let b = 2
      let c = 3
      ```
      後文
      """
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 4, offset: 0))

    // Act
    model.indent(by: 1)
    let indentedMarkdown = model.document.exportMarkdown()
    let selectionAfterIndent = model.selection
    let historyAfterIndent = model.history.depth
    model.indent(by: -1)
    let outdentedMarkdown = model.document.exportMarkdown()
    let selectionAfterOutdent = model.selection
    let historyAfterOutdent = model.history.depth
    model.undo()
    let afterUndoOutdent = model.document.exportMarkdown()
    model.undo()
    let afterUndoIndent = model.document.exportMarkdown()
    model.redo()
    let afterRedoIndent = model.document.exportMarkdown()

    // Assert
    #expect(
      indentedMarkdown == """
        前文
        ```swift
          let a = 1
          let b = 2
        let c = 3
        ```
        後文
        """)
    #expect(selectionAfterIndent?.start == TextPosition(paragraph: 0, offset: 0))
    #expect(selectionAfterIndent?.end == TextPosition(paragraph: 4, offset: 0))
    #expect(historyAfterIndent == 1)
    #expect(outdentedMarkdown == source)
    #expect(selectionAfterOutdent?.start == TextPosition(paragraph: 0, offset: 0))
    #expect(selectionAfterOutdent?.end == TextPosition(paragraph: 4, offset: 0))
    #expect(historyAfterOutdent == 2)
    #expect(afterUndoOutdent == indentedMarkdown)
    #expect(afterUndoIndent == source)
    #expect(afterRedoIndent == indentedMarkdown)
  }

  @Test func outdent_CodeLineEdgeCases_HandlesTabSingleSpaceZeroIndentAndIndentedCode() {
    // Arrange
    let source = """
      ```swift
      \tlet tab = 1
       let one = 2
      let none = 3
        let clamped = 4
      ```
      """
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 5))
    model.indent(by: -1)
    let afterTabOutdent = model.document.paragraphs[1].content.string
    let caretAfterTab = model.caret

    model.setCaret(TextPosition(paragraph: 2, offset: 4))
    model.indent(by: -1)
    let afterSingleSpaceOutdent = model.document.paragraphs[2].content.string
    let caretAfterSingleSpace = model.caret

    let revisionBeforeNoOp = model.revision
    let depthBeforeNoOp = model.history.depth
    model.setCaret(TextPosition(paragraph: 3, offset: 2))
    model.indent(by: -1)
    let revisionAfterNoOp = model.revision
    let depthAfterNoOp = model.history.depth

    model.setCaret(TextPosition(paragraph: 4, offset: 1))
    model.indent(by: -1)
    let afterClampedOutdent = model.document.paragraphs[4].content.string
    let caretAfterClamped = model.caret

    let indentedModel = EditorModel(markdown: "    let indented = 1")
    indentedModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    indentedModel.indent(by: 1)
    let indentedBlockAfterTab = indentedModel.document.paragraphs[0].content.string
    let indentedBlockCaretAfterTab = indentedModel.caret
    indentedModel.indent(by: -1)
    let indentedBlockAfterShiftTab = indentedModel.document.paragraphs[0].content.string

    // Assert
    #expect(afterTabOutdent == "let tab = 1")
    #expect(caretAfterTab == TextPosition(paragraph: 1, offset: 4))
    #expect(afterSingleSpaceOutdent == "let one = 2")
    #expect(caretAfterSingleSpace == TextPosition(paragraph: 2, offset: 3))
    #expect(revisionAfterNoOp == revisionBeforeNoOp)
    #expect(depthAfterNoOp == depthBeforeNoOp)
    #expect(afterClampedOutdent == "let clamped = 4")
    #expect(caretAfterClamped == TextPosition(paragraph: 4, offset: 0))
    #expect(indentedBlockAfterTab == "  let indented = 1")
    #expect(indentedBlockCaretAfterTab == TextPosition(paragraph: 0, offset: 2))
    #expect(indentedBlockAfterShiftTab == "let indented = 1")
  }

  @Test func newline_IndentedCodeLines_InheritsSpacesTabsAndPrefixBeforeCaretWithUndoRedo() {
    // Arrange
    let spaceSource = """
      ```swift
          let x = 1
      ```
      """
    let spaceModel = EditorModel(markdown: spaceSource)
    let tabSource = """
      ```swift
      \t\treturn x
      ```
      """
    let tabModel = EditorModel(markdown: tabSource)
    let midIndentModel = EditorModel(markdown: spaceSource)
    let midCodeModel = EditorModel(markdown: spaceSource)

    // Act
    spaceModel.setCaret(TextPosition(paragraph: 1, offset: 13))
    spaceModel.newline()
    let spaceNewLine = spaceModel.document.paragraphs[2].content.string
    let spaceCaret = spaceModel.caret
    let spaceDepth = spaceModel.history.depth
    spaceModel.undo()
    let spaceAfterUndo = spaceModel.document.exportMarkdown()
    spaceModel.redo()
    let spaceAfterRedoLine = spaceModel.document.paragraphs[2].content.string
    let spaceAfterRedoCaret = spaceModel.caret

    tabModel.setCaret(TextPosition(paragraph: 1, offset: 10))
    tabModel.newline()
    let tabNewLine = tabModel.document.paragraphs[2].content.string
    let tabCaret = tabModel.caret
    tabModel.undo()
    let tabAfterUndo = tabModel.document.exportMarkdown()

    midIndentModel.setCaret(TextPosition(paragraph: 1, offset: 2))
    midIndentModel.newline()
    let midIndentHead = midIndentModel.document.paragraphs[1].content.string
    let midIndentTail = midIndentModel.document.paragraphs[2].content.string
    let midIndentCaret = midIndentModel.caret

    midCodeModel.setCaret(TextPosition(paragraph: 1, offset: 8))
    midCodeModel.newline()
    let midCodeHead = midCodeModel.document.paragraphs[1].content.string
    let midCodeTail = midCodeModel.document.paragraphs[2].content.string
    let midCodeCaret = midCodeModel.caret

    // Assert
    #expect(spaceNewLine == "    ")
    #expect(spaceCaret == TextPosition(paragraph: 2, offset: 4))
    #expect(spaceDepth == 1)
    #expect(spaceAfterUndo == spaceSource)
    #expect(spaceAfterRedoLine == "    ")
    #expect(spaceAfterRedoCaret == TextPosition(paragraph: 2, offset: 4))
    #expect(tabNewLine == "\t\t")
    #expect(tabCaret == TextPosition(paragraph: 2, offset: 2))
    #expect(tabAfterUndo == tabSource)
    #expect(midIndentHead == "  ")
    #expect(midIndentTail == "    let x = 1")
    #expect(midIndentCaret == TextPosition(paragraph: 2, offset: 2))
    #expect(midCodeHead == "    let ")
    #expect(midCodeTail == "    x = 1")
    #expect(midCodeCaret == TextPosition(paragraph: 2, offset: 4))
  }

  @Test func setLanguage_FencedCodeBlock_UpdatesClearsSanitizesRoundTripsAndSupportsUndoRedo()
    throws
  {
    // Arrange
    let source = """
      ```
      print(1)
      ```
      """
    let model = EditorModel(markdown: source)
    let block = try #require(EditorCodeBlockQuery.codeBlock(at: 1, model: model))

    // Act
    let setSwift = EditorCodeBlockQuery.setLanguage("swift", for: block.id, in: model)
    let afterSwift = EditorCodeBlockQuery.codeBlock(at: 1, model: model)
    let setPython = EditorCodeBlockQuery.setLanguage("  python\r\n", for: block.id, in: model)
    let afterPython = EditorCodeBlockQuery.codeBlock(at: 1, model: model)
    let setMultiline = EditorCodeBlockQuery.setLanguage(
      "rust\ntitle=demo", for: block.id, in: model)
    let afterMultiline = EditorCodeBlockQuery.codeBlock(at: 1, model: model)
    let rawFenceText = model.document.paragraphs[0].content.string
    let exportedMultiline = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exportedMultiline)
    let reloadedBlock = try #require(EditorCodeBlockQuery.codeBlock(at: 1, model: reloaded))
    let clearLanguage = EditorCodeBlockQuery.setLanguage("  \n ", for: block.id, in: model)
    let afterClear = EditorCodeBlockQuery.codeBlock(at: 1, model: model)
    let depthBeforeUndo = model.history.depth
    model.undo()
    let languageAfterUndoClear = EditorCodeBlockQuery.codeBlock(at: 1, model: model)?.language
    model.redo()
    let languageAfterRedoClear = EditorCodeBlockQuery.codeBlock(at: 1, model: model)?.language

    // Assert
    #expect(setSwift == .applied)
    #expect(afterSwift?.language == "swift")
    #expect(setPython == .applied)
    #expect(afterPython?.language == "python")
    #expect(setMultiline == .applied)
    #expect(afterMultiline?.language == "rust")
    #expect(rawFenceText == "rust title=demo")
    #expect(!rawFenceText.contains("\n"))
    #expect(!rawFenceText.contains("\r"))
    #expect(reloadedBlock.language == "rust")
    #expect(reloadedBlock.body == "print(1)")
    #expect(clearLanguage == .applied)
    #expect(afterClear?.language == "")
    #expect(model.document.exportMarkdown() == source)
    #expect(depthBeforeUndo == 4)
    #expect(languageAfterUndoClear == "rust")
    #expect(languageAfterRedoClear == "")
  }

  @Test func setLanguage_InvalidTargetsAndNoChange_RejectsWithoutMutatingModel() throws {
    // Arrange
    let source = """
      通常段落

      ```swift
      let x = 1
      ```

          let indented = 2
      """
    let model = EditorModel(markdown: source)
    let fenced = try #require(EditorCodeBlockQuery.codeBlock(at: 3, model: model))
    let indented = try #require(EditorCodeBlockQuery.codeBlock(at: 6, model: model))
    let paragraphID = model.document.paragraphs[0].id
    let bodyID = model.document.paragraphs[3].id
    let closingFenceID = model.document.paragraphs[4].id
    let revisionBefore = model.revision
    let depthBefore = model.history.depth

    // Act
    let missingID = EditorCodeBlockQuery.setLanguage("python", for: 999_999, in: model)
    let normalParagraph = EditorCodeBlockQuery.setLanguage("python", for: paragraphID, in: model)
    let indentedBlock = EditorCodeBlockQuery.setLanguage("python", for: indented.id, in: model)
    let bodyLine = EditorCodeBlockQuery.setLanguage("python", for: bodyID, in: model)
    let closingFence = EditorCodeBlockQuery.setLanguage("python", for: closingFenceID, in: model)
    let noChange = EditorCodeBlockQuery.setLanguage("  swift\n", for: fenced.id, in: model)
    let readOnly = EditorCodeBlockQuery.setLanguage(
      "python", for: fenced.id, in: model, isReadOnly: true)
    model.setMarked("あ", selected: 1..<1)
    let composing = EditorCodeBlockQuery.setLanguage("python", for: fenced.id, in: model)
    model.cancelComposition()

    // Assert
    #expect(missingID == .rejected(.invalidRange))
    #expect(normalParagraph == .rejected(.unsupportedContext))
    #expect(indentedBlock == .rejected(.unsupportedContext))
    #expect(bodyLine == .rejected(.unsupportedContext))
    #expect(closingFence == .rejected(.unsupportedContext))
    #expect(noChange == .rejected(.noChange))
    #expect(readOnly == .rejected(.readOnly))
    #expect(composing == .rejected(.composing))
    #expect(model.revision == revisionBefore)
    #expect(model.history.depth == depthBefore)
  }

  @Test func summary_FencedIndentedQuotedAndUnclosed_MatchesCodeBlockInfoAndBody() {
    // Arrange
    let source = """
      前文
      ```swift title=demo
      let a = 1

      let b = 2
      ```
      > ````markdown
      > ```
      > inner
      > ```
      > ````

          let indented = 1

      ```ruby
      puts "open"
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let sampleParagraphs = [2, 8, 12, 15]

    // Act
    let results = sampleParagraphs.compactMap {
      index -> (EditorCodeBlockInfo, EditorCodeBlockSummary, String)? in
      guard let info = EditorCodeBlockQuery.codeBlock(at: index, model: model, layout: layout),
        let summary = EditorCodeBlockQuery.summary(at: index, model: model, layout: layout),
        let body = EditorCodeBlockQuery.body(forCodeBlockID: summary.id, in: model)
      else { return nil }
      return (info, summary, body)
    }
    let visibleRect = CGRect(x: 0, y: 0, width: 480, height: 1000)
    let allSummaries = EditorCodeBlockQuery.allSummaries(model: model, layout: layout)
    let allSummariesNoLayout = EditorCodeBlockQuery.allSummaries(model: model)
    let visibleSummaries = EditorCodeBlockQuery.summaries(
      in: visibleRect, model: model, layout: layout)
    let visibleInfos = EditorCodeBlockQuery.codeBlocks(
      in: visibleRect, model: model, layout: layout)

    // Assert
    #expect(results.count == 4)
    for (info, summary, body) in results {
      #expect(summary.id == info.id)
      #expect(summary.revision == info.revision)
      #expect(summary.language == info.language)
      #expect(summary.paragraphRange == info.paragraphRange)
      #expect(summary.bodyParagraphRange == info.bodyParagraphRange)
      #expect(summary.rect == info.rect)
      #expect(summary.isFenced == info.isFenced)
      #expect(summary.isClosed == info.isClosed)
      #expect(summary.fenceMarker == info.fenceMarker)
      #expect(summary.quoteDepth == info.quoteDepth)
      #expect(body == info.body)
    }
    #expect(allSummaries.count == 4)
    #expect(allSummariesNoLayout.map(\.id) == allSummaries.map(\.id))
    #expect(allSummariesNoLayout.allSatisfy { $0.rect == .zero })
    #expect(visibleSummaries.map(\.id) == visibleInfos.map(\.id))
  }

  @Test func summaryAndBody_InvalidOrNonOpenerIDs_ReturnsNil() {
    // Arrange
    let source = """
      通常段落
      ```swift
      let x = 1
      ```
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let paragraphID = model.document.paragraphs[0].id
    let bodyLineID = model.document.paragraphs[2].id
    let closingID = model.document.paragraphs[3].id
    let openerID = model.document.paragraphs[1].id

    // Act
    let missingSummary = EditorCodeBlockQuery.summary(withID: 999_999, model: model, layout: layout)
    let bodyLineSummary = EditorCodeBlockQuery.summary(
      withID: bodyLineID, model: model, layout: layout)
    let missingBody = EditorCodeBlockQuery.body(forCodeBlockID: 999_999, in: model)
    let paragraphBody = EditorCodeBlockQuery.body(forCodeBlockID: paragraphID, in: model)
    let bodyLineBody = EditorCodeBlockQuery.body(forCodeBlockID: bodyLineID, in: model)
    let closingBody = EditorCodeBlockQuery.body(forCodeBlockID: closingID, in: model)
    let validBody = EditorCodeBlockQuery.body(forCodeBlockID: openerID, in: model)

    // Assert
    #expect(missingSummary == nil)
    #expect(bodyLineSummary == nil)
    #expect(missingBody == nil)
    #expect(paragraphBody == nil)
    #expect(bodyLineBody == nil)
    #expect(closingBody == nil)
    #expect(validBody == "let x = 1")
  }

  @Test func summary_CollapsedBlock_ReturnsZeroRect() throws {
    // Arrange
    let source = """
      # Section
      ```swift
      let a = 1
      let b = 2
      ```
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let headingID = model.document.paragraphs[0].id
    outline.setCollapsed(true, headingID: headingID)

    // Act
    let summary = try #require(
      EditorCodeBlockQuery.summary(at: 2, model: model, layout: layout))

    // Assert
    #expect(summary.rect == .zero)
    #expect(summary.language == "swift")
  }

  @Test func summary_LargeCodeBlock_ReturnsMetadataWithoutMutatingHistory() throws {
    // Arrange
    let lineCount = 20_000
    var lines: [String] = []
    lines.reserveCapacity(lineCount + 2)
    lines.append("```swift")
    for index in 0..<lineCount {
      lines.append("let value\(index) = \(index)")
    }
    lines.append("```")
    let model = EditorModel(markdown: lines.joined(separator: "\n"))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let revisionBefore = model.revision

    // Act
    let summary = try #require(
      EditorCodeBlockQuery.summary(at: lineCount / 2, model: model, layout: layout))
    let resolvedByID = try #require(
      EditorCodeBlockQuery.summary(withID: summary.id, model: model, layout: layout))

    // Assert
    #expect(summary.language == "swift")
    #expect(summary.isFenced)
    #expect(summary.isClosed)
    #expect(summary.paragraphRange == 0...(lineCount + 1))
    #expect(summary.bodyParagraphRange == 1..<(lineCount + 1))
    #expect(summary.rect.height > 0)
    #expect(resolvedByID == summary)
    #expect(model.revision == revisionBefore)
    #expect(!model.history.canUndo)
  }
}
