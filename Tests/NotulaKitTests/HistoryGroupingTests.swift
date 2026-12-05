import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct HistoryGroupingTests {
  @Test func undo_LongTypingGroupOnUntouchedLine_RestoresOriginalBytes() {
    // Arrange
    let source = "__keep__ 本文\n二行目"
    let model = EditorModel(
      markdown: source, history: History(groupDelay: 1e9, maxEntries: 200, now: { 0 }))
    model.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    for index in 0..<300 { model.insert(index % 2 == 0 ? "あ" : "b") }
    let typed = model.document.exportMarkdown()
    model.undo()

    // Assert
    #expect(model.history.depth == 0)
    #expect(model.document.exportMarkdown() == source)
    model.redo()
    #expect(model.document.exportMarkdown() == typed)
  }

  @Test func undo_PasteOverSelection_RestoresBothStepsInOrder() {
    // Arrange
    let source = "一行目 **太字**\n二行目"
    let model = EditorModel(markdown: source)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1), head: TextPosition(paragraph: 1, offset: 1))

    // Act
    model.insertMarkdown("x\n- y")
    model.undo()

    // Assert
    #expect(model.document.exportMarkdown() == source)
  }
}
