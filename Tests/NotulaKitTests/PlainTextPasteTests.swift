import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct PlainTextPasteTests {
  @Test(arguments: [
    "# ",
    "- ",
    "1. ",
    "**太字** ",
    "[資料](https://example.org)",
    "`code` ",
    "==ハイライト== ",
    "~~打消~~ ",
    "> ",
  ])
  func insertPlainText_IntoEmptyParagraph_KeepsLiteralSymbolsAndUndoesInOneStep(pasted: String) {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.insertPlainText(pasted)
    let paragraph = model.document.paragraphs[0].content
    let depthAfterPaste = model.history.depth
    model.undo()

    // Assert
    #expect(paragraph.block == .paragraph)
    #expect(paragraph.string == pasted)
    #expect(paragraph.spans.isEmpty)
    #expect(depthAfterPaste == 1)
    #expect(model.document.exportMarkdown() == "")
  }

  @Test(arguments: [true, false])
  func insertPlainText_ReplacingSelection_PreservesLiteralTextAndUndoesInOneStep(
    isForward: Bool
  ) {
    // Arrange
    let source = "前**旧文**後"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 0, offset: 3)
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)

    // Act
    model.insertPlainText("**太字** ")
    let content = model.document.paragraphs[0].content
    let depthAfterPaste = model.history.depth
    model.undo()

    // Assert
    #expect(content.string == "前**太字** 後")
    #expect(content.spans.isEmpty)
    #expect(depthAfterPaste == 1)
    #expect(model.document.exportMarkdown() == source)
    #expect(model.selection?.start == start)
    #expect(model.selection?.end == end)
  }

  @Test func insertPlainText_ReplacingMultiParagraphSelection_UndoesInOneStep() {
    // Arrange
    let source = "一行目旧\n文二行目"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 3), head: TextPosition(paragraph: 1, offset: 1))

    // Act
    model.insertPlainText("# 見出し\n- 項目\n1. 番号")
    let lines = model.document.paragraphs.map(\.content)
    let depthAfterPaste = model.history.depth
    model.undo()

    // Assert
    #expect(lines.count == 3)
    #expect(lines.allSatisfy { $0.block == .paragraph && $0.spans.isEmpty })
    #expect(lines.map(\.string) == ["一行目# 見出し", "- 項目", "1. 番号二行目"])
    #expect(depthAfterPaste == 1)
    #expect(model.document.exportMarkdown() == source)
  }

  @Test func insertPlainText_WhileMarked_CommitsMarkedThenInsertsPlainText() {
    // Arrange
    let model = EditorModel(markdown: "前")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    model.setMarked("仮", selected: 1..<1)

    // Act
    model.insertPlainText("**生**")

    // Assert
    #expect(model.marked == nil)
    #expect(model.document.paragraphs[0].content.string == "前仮**生**")
    #expect(model.document.paragraphs[0].content.spans.isEmpty)
  }

  @Test func insertPlainText_EmptyString_IsNoOp() {
    // Arrange
    let model = EditorModel(markdown: "keep")
    model.selectAll()

    // Act
    model.insertPlainText("")

    // Assert
    #expect(model.selection != nil)
    #expect(model.document.exportMarkdown() == "keep")
    #expect(!model.history.canUndo)
  }

  @Test func insertAndInsertMarkdown_WithMarkdownSyntax_StillFormatNormally() {
    // Arrange
    let typed = EditorModel(markdown: "")
    let pastedMarkdown = EditorModel(markdown: "")

    // Act
    typed.insert("#")
    typed.insert(" ")
    pastedMarkdown.insertMarkdown("**太字**")

    // Assert
    #expect(typed.document.paragraphs[0].content.block.kind == .heading(level: 1))
    #expect(pastedMarkdown.document.paragraphs[0].content.spans == [InlineSpan(0..<2, .bold)])
  }
}
