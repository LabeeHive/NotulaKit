import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorBehaviorTests {
  @Test(arguments: [
    "---", "前\n\n* * *", "~~~swift\nlet x = 1\n~~~", "~~~\n~~~",
    "> ~~~\n> code\n\n~~~swift\nbody\n~~~", "> ~~~\n> code\n~~~swift\nbody\n~~~",
    "- ~~~\n  code\n~~~swift\nbody\n~~~",
  ])
  func insert_AfterNonTextBlock_KeepsTypingOrderAndRedoCaret(source: String) {
    // Arrange
    let model = EditorModel(markdown: source)
    let last = model.document.count - 1
    model.setCaret(TextPosition(paragraph: last, offset: 0))

    // Act
    model.insert("X")
    let firstCaret = model.caret
    model.undo()
    let original = model.document.exportMarkdown()
    model.redo()
    let redone = model.caret
    model.insert("Y")
    model.insert("Z")

    // Assert
    #expect(firstCaret == TextPosition(paragraph: last + 1, offset: 1))
    #expect(original.utf8.elementsEqual(source.utf8))
    #expect(redone == firstCaret)
    #expect(model.document.exportMarkdown() == source + "\nXYZ")
    #expect(model.document.count == last + 2)
    #expect(model.caret == TextPosition(paragraph: last + 1, offset: 3))
  }

  @Test(arguments: ["***", "~~~\nx\n~~~", "> ~~~\n> code\n\n~~~swift\nbody\n~~~"])
  func insertMarkdown_AfterStructuralLine_PreservesFormattingAndUndo(source: String) {
    // Arrange
    let model = EditorModel(markdown: source)
    let last = model.document.count - 1
    model.setCaret(TextPosition(paragraph: last, offset: 0))

    // Act
    model.insertMarkdown("**XYZ**\n本文")
    let saved = model.document.exportMarkdown()
    let position = model.caret
    model.undo()

    // Assert
    #expect(saved == source + "\n**XYZ**\n本文")
    #expect(position == TextPosition(paragraph: last + 2, offset: 2))
    #expect(model.document.exportMarkdown() == source)
    #expect(model.caret == TextPosition(paragraph: last, offset: 0))
  }

  @Test func insertMarkdown_InsideIndentedCode_KeepsAllLinesLiteral() {
    // Arrange
    let model = EditorModel(markdown: "    start")
    model.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    model.insertMarkdown("**x**\r\n- text\r~~ok~~")
    let output = model.document.exportMarkdown()
    model.undo()

    // Assert
    #expect(output == "    start**x**\n    - text\n    ~~ok~~")
    #expect(model.document.exportMarkdown() == "    start")
  }

  @Test func insertMarkdown_EmptyPaste_KeepsSelectionAndHistory() {
    // Arrange
    let model = EditorModel(markdown: "keep")
    model.selectAll()

    // Act
    model.insertMarkdown("")

    // Assert
    #expect(model.selection != nil)
    #expect(model.document.exportMarkdown() == "keep")
    #expect(!model.history.canUndo)
  }

  @Test func insert_AfterQuotedFence_PreservesFollowingTextAndComposition() {
    // Arrange
    let source = "> ~~~\n> sample\n> ~~~\n\nAfter"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    model.setMarked("にほん", selected: 3..<3)
    let composing = model.document.exportMarkdown()
    model.insert("日本")
    model.insert("語")

    // Assert
    #expect(composing == source)
    #expect(model.document.exportMarkdown() == "> ~~~\n> sample\n> ~~~\n> 日本語\n\nAfter")
    #expect(model.caret == TextPosition(paragraph: 3, offset: 3))
    #expect(model.marked == nil)
  }

  @Test func insert_AdjacentCodeBlocks_EditsSecondOpeningFenceInfo() {
    // Arrange
    let model = EditorModel(markdown: "~~~\n~~~\n~~~\ncode\n~~~")
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    model.insert("swift")

    // Assert
    #expect(model.document.exportMarkdown() == "~~~\n~~~\n~~~swift\ncode\n~~~")
    #expect(model.caret == TextPosition(paragraph: 2, offset: 5))
  }

  @Test func type_DashSpace_StartsBulletAndEnterContinuesIt() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "- 牛乳")
    model.newline()
    type(model, "卵")

    // Assert
    #expect(model.document.exportMarkdown() == "- 牛乳\n- 卵")
  }

  @Test func enter_OnEmptyItem_LeavesList() {
    // Arrange
    let model = EditorModel(markdown: "- a")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    model.newline()
    model.newline()
    type(model, "b")

    // Assert
    #expect(model.document.exportMarkdown() == "- a\nb")
  }

  @Test func enter_OnOrderedItem_IncrementsAndTaskRuleConverts() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "1. one")
    model.newline()
    type(model, "[ ] two")

    // Assert
    #expect(model.document.exportMarkdown() == "1. one\n2. [ ] two")
  }

  @Test func type_ClosingDelimiterBeforeText_BecomesBold() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "a **太字** b")

    // Assert
    let line = model.document.paragraphs[0].content
    #expect(line.string == "a 太字 b")
    #expect(line.spans == [InlineSpan(2..<4, .bold)])
    #expect(model.caret.offset == 6)
  }

  @Test func undo_AfterInputRule_RestoresLiteralMarkers() {
    // Arrange
    let model = EditorModel(markdown: "")
    type(model, "`x`")
    #expect(model.document.paragraphs[0].content.spans == [InlineSpan(0..<1, .code)])

    // Act
    model.undo()

    // Assert
    #expect(model.document.paragraphs[0].content.string == "`x`")
  }

  @Test func type_AfterBold_ContinuesBoldButNotCode() {
    // Arrange
    let model = EditorModel(markdown: "**a** `c`")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    model.insert("b")
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    model.insert("d")

    // Assert
    #expect(model.document.exportMarkdown() == "**ab** `c`d")
  }

  @Test func commandB_WithoutSelection_AppliesToNextTyping() {
    // Arrange
    let model = EditorModel(markdown: "x")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    model.toggle(.bold)
    type(model, "yz")
    model.toggle(.bold)
    type(model, "w")

    // Assert
    #expect(model.document.exportMarkdown() == "x**yz**w")
  }

  @Test func backspace_AtHeadingStart_DropsHeading() {
    // Arrange
    let model = EditorModel(markdown: "# title")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.deleteBackward()

    // Assert
    #expect(model.document.exportMarkdown() == "title")
  }

  @Test func type_FenceRule_CreatesCodeBlock() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "```swift")
    model.newline()
    type(model, "let a = **1**")

    // Assert
    #expect(model.document.exportMarkdown() == "```swift\nlet a = **1**\n```")
  }

  @Test func paste_Markdown_KeepsStructure() {
    // Arrange
    let model = EditorModel(markdown: "head tail")
    model.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    model.insertMarkdown("**B** one\n- two\n- [x] three")

    // Assert
    #expect(model.document.exportMarkdown() == "head **B** one\n- two\n- [x] threetail")
    model.undo()
    #expect(model.document.exportMarkdown() == "head tail")
  }

  @Test func copy_WithSelection_ProducesMarkdown() {
    // Arrange
    let model = EditorModel(markdown: "- a **bold** z\n- next")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 2), head: TextPosition(paragraph: 1, offset: 4))

    // Assert
    #expect(model.selectedMarkdown() == "**bold** z\n- next")
  }

  @Test func compose_WhenCommitted_IsOneUndoStep() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.setMarked("に", selected: 1..<1)
    model.setMarked("にほ", selected: 2..<2)
    #expect(model.document.exportMarkdown() == "")
    #expect(model.displayedUnits(paragraph: 0) == Array("にほ".utf16))
    model.insert("日本")
    model.undo()

    // Assert
    #expect(model.document.exportMarkdown() == "")
  }

  @Test func externalChange_WithCaret_KeepsCaretParagraph() {
    // Arrange
    let model = EditorModel(markdown: "a\nb\nc")
    model.setCaret(TextPosition(paragraph: 2, offset: 1))

    // Act
    model.applyExternal(markdown: "new\na\nb\nc")

    // Assert
    #expect(model.caret == TextPosition(paragraph: 3, offset: 1))
    #expect(model.history.canUndo == false)
  }

  @Test func toggleTask_OnTaskItem_IsStructuralEdit() {
    // Arrange
    let model = EditorModel(markdown: "- [ ] buy")

    // Act
    model.toggleTask(paragraph: 0)

    // Assert
    #expect(model.document.exportMarkdown() == "- [x] buy")
  }

  @Test func export_BoldCommonMarkCannotExpress_StaysInModelAndIsAdjusted() {
    // Arrange
    let model = EditorModel(markdown: "abc!x")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0), head: TextPosition(paragraph: 0, offset: 4))

    // Act
    model.toggle(.bold)

    // Assert
    let exported = model.document.exportMarkdown()
    #expect(model.document.paragraphs[0].content.spans == [InlineSpan(0..<4, .bold)])
    #expect(exported == "**abc**!x")
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func newline_OrderedItemAtIntMax_ClampsContinuationNumberWithoutOverflow() {
    // Arrange
    let block = BlockStyle(kind: .ordered(number: Int.max, delimiter: 0x2E, task: nil))
    let expected = BlockKind.ordered(number: Int.max, delimiter: 0x2E, task: nil)
    let model = EditorModel(
      document: NoteDocument(contents: [LineContent("item", block: block)]),
      history: Live.makeHistory()
    )
    model.setCaret(TextPosition(paragraph: 0, offset: 4))
    let splitModel = EditorModel(
      document: NoteDocument(contents: [LineContent("item", block: block)]),
      history: Live.makeHistory()
    )
    splitModel.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    let continuation = block.kind.continuation
    model.newline()
    splitModel.insert("\n")

    // Assert
    #expect(continuation == expected)
    #expect(model.document.count == 2)
    #expect(model.document.paragraphs[1].content.block.kind == expected)
    #expect(splitModel.document.count == 2)
    #expect(splitModel.document.paragraphs[1].content.block.kind == expected)
  }

  @Test func deleteSelection_StartingAtRuleWithText_DeletesWithoutError() {
    // Arrange
    let document = NoteDocument(contents: [
      LineContent("foo", block: BlockStyle(kind: .rule)),
      LineContent("bar"),
    ])
    let model = EditorModel(document: document, history: Live.makeHistory())
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 0)
    )

    // Act
    let didDelete = model.deleteSelection()

    // Assert
    #expect(didDelete)
    #expect(model.lastError == nil)
    #expect(model.document.paragraphs.map(\.content.string) == ["bar"])
  }

  @Test func apply_ReplaceTextWithRawLineBreak_ThrowsWithoutMutatingParagraph() {
    // Arrange
    let document = NoteDocument(contents: [LineContent("keep")])
    let paragraphID = document.paragraphs[0].id
    let crSpec = TransactionSpecification(
      operations: [.replaceText(id: paragraphID, from: 0, to: 0, insert: [0x0D], styles: nil)],
      origin: .input
    )
    let lfSpec = TransactionSpecification(
      operations: [.replaceText(id: paragraphID, from: 0, to: 0, insert: [0x0A], styles: nil)],
      origin: .input
    )

    // Act & Assert
    #expect(throws: ModelError.self) {
      try document.apply(crSpec)
    }
    #expect(throws: ModelError.self) {
      try document.apply(lfSpec)
    }
    #expect(document.paragraphs[0].content.string == "keep")
  }

  @Test func deleteForward_OnRuleLine_RemovesRuleWhenNextExistsAndNoOpsAtEnd() {
    // Arrange
    let withNext = EditorModel(markdown: "---\nnext")
    withNext.setCaret(TextPosition(paragraph: 0, offset: 0))
    let atEnd = EditorModel(markdown: "---")
    atEnd.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    withNext.deleteForward()
    let afterDelete = withNext.document.paragraphs.map(\.content.string)
    withNext.undo()
    let afterUndoKinds = withNext.document.paragraphs.map(\.content.block.kind)
    withNext.redo()
    let afterRedo = withNext.document.paragraphs.map(\.content.string)
    atEnd.deleteForward()

    // Assert
    #expect(afterDelete == ["next"])
    #expect(afterUndoKinds == [.rule, .paragraph])
    #expect(afterRedo == ["next"])
    #expect(atEnd.document.count == 1)
    #expect(atEnd.document.paragraphs[0].content.block.kind == .rule)
    #expect(!atEnd.history.canUndo)
  }

  @Test func toggleTask_WhileComposing_CommitsMarkedTextAndTogglesTask() {
    // Arrange
    let model = EditorModel(markdown: "- [ ] buy")
    model.setCaret(TextPosition(paragraph: 0, offset: 3))
    model.setMarked("あ", selected: 1..<1)

    // Act
    model.toggleTask(paragraph: 0)

    // Assert
    #expect(model.marked == nil)
    #expect(model.document.paragraphs[0].content.string == "buyあ")
    #expect(model.document.paragraphs[0].content.block.kind.task == .done)
  }

  @Test func setMarked_OnTableDelimiter_IgnoresComposition() {
    // Arrange
    let model = EditorModel(markdown: "| a | b |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    model.setMarked("あ", selected: 1..<1)

    // Assert
    #expect(model.marked == nil)
    #expect(model.document.paragraphs[1].content.text.isEmpty)
  }

  private func type(_ model: EditorModel, _ text: String) {
    for character in text { model.insert(String(character)) }
  }
}
