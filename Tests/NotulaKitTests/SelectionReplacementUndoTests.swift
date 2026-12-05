import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct SelectionReplacementUndoTests {
  @Test(arguments: [true, false])
  func imeReplace_SingleParagraphAfterDelay_DoesNotMutateUntilCommitAndUndoesInOneStep(
    isForward: Bool
  ) {
    // Arrange
    var now = 0.0
    let history = History(groupDelay: 0.5, maxEntries: 200, now: { now })
    let model = EditorModel(markdown: "前旧文後", history: history)
    var editCount = 0
    model.onEdit = { editCount += 1 }
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 0, offset: 3)
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)
    let initialRevision = model.revision

    // Act
    model.setMarked("に", selected: 1..<1)
    model.setMarked("にほ", selected: 2..<2)
    let markdownDuringComposition = model.document.exportMarkdown()
    let plainDuringComposition = model.plainText()
    let revisionDuringComposition = model.revision
    let editCountDuringComposition = editCount
    let historyDepthDuringComposition = model.history.depth

    now += 0.7
    model.insert("日本")
    let afterCommit = model.document.exportMarkdown()
    let editCountAfterCommit = editCount

    model.undo()
    let afterUndo = model.document.exportMarkdown()
    let selectionAfterUndo = model.selection
    let anchorAfterUndo = model.anchor
    let caretAfterUndo = model.caret
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(markdownDuringComposition == "前旧文後")
    #expect(plainDuringComposition == "前にほ後")
    #expect(revisionDuringComposition == initialRevision)
    #expect(editCountDuringComposition == 0)
    #expect(historyDepthDuringComposition == 0)
    #expect(afterCommit == "前日本後")
    #expect(editCountAfterCommit == 1)
    #expect(afterUndo == "前旧文後")
    #expect(selectionAfterUndo?.start == start)
    #expect(selectionAfterUndo?.end == end)
    #expect(anchorAfterUndo == (isForward ? start : end))
    #expect(caretAfterUndo == (isForward ? end : start))
    #expect(afterRedo == "前日本後")
  }

  @Test func imeReplace_CommitMarkedOverBoldAndLinkAfterDelay_UndoesInOneStep() {
    // Arrange
    var now = 0.0
    let boldModel = EditorModel(
      markdown: "前**旧文**後",
      history: History(groupDelay: 0.5, maxEntries: 200, now: { now }))
    boldModel.select(
      anchor: TextPosition(paragraph: 0, offset: 1), head: TextPosition(paragraph: 0, offset: 3))

    let linkModel = EditorModel(
      markdown: "前[旧文](https://example.org)後",
      history: History(groupDelay: 0.5, maxEntries: 200, now: { now }))
    linkModel.select(
      anchor: TextPosition(paragraph: 0, offset: 3), head: TextPosition(paragraph: 0, offset: 1))

    // Act
    boldModel.setMarked("にほん", selected: 3..<3)
    linkModel.setMarked("にほん", selected: 3..<3)
    let boldWhileComposing = boldModel.document.exportMarkdown()
    let linkWhileComposing = linkModel.document.exportMarkdown()
    now += 0.7
    boldModel.commitMarked()
    linkModel.commitMarked()
    boldModel.undo()
    linkModel.undo()

    // Assert
    #expect(boldWhileComposing == "前**旧文**後")
    #expect(linkWhileComposing == "前[旧文](https://example.org)後")
    #expect(boldModel.document.exportMarkdown() == "前**旧文**後")
    #expect(linkModel.document.exportMarkdown() == "前[旧文](https://example.org)後")
    #expect(boldModel.selection?.start == TextPosition(paragraph: 0, offset: 1))
    #expect(boldModel.selection?.end == TextPosition(paragraph: 0, offset: 3))
    #expect(linkModel.selection?.start == TextPosition(paragraph: 0, offset: 1))
    #expect(linkModel.selection?.end == TextPosition(paragraph: 0, offset: 3))
  }

  @Test(arguments: [true, false])
  func imeReplace_MultiParagraphSelectionAfterDelay_UpdatesDisplayAndUndoesInOneStep(
    isForward: Bool
  ) {
    // Arrange
    var now = 0.0
    let source = "前**旧**\n中\n[文](https://example.org)後\n次行"
    let model = EditorModel(
      markdown: source, history: History(groupDelay: 0.5, maxEntries: 200, now: { now }))
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    var editCount = 0
    model.onEdit = { editCount += 1 }
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 2, offset: 1)
    model.select(anchor: isForward ? start : end, head: isForward ? end : start)

    // Act
    model.setMarked("に", selected: 1..<1)
    layout.update(model)
    model.setMarked("にほ", selected: 2..<2)
    layout.update(model)
    let markdownDuringComposition = model.document.exportMarkdown()
    let plainDuringComposition = model.plainText()
    let linearLenDuringComposition = model.linearLength
    let linearMarkedDuringComposition = model.linearMarked
    let editCountDuringComposition = editCount
    now += 0.7
    model.insert("日本")
    layout.update(model)
    let afterCommit = model.document.exportMarkdown()
    model.undo()
    layout.update(model)

    // Assert
    #expect(markdownDuringComposition == source)
    #expect(plainDuringComposition == "前にほ後\n次行")
    #expect(linearLenDuringComposition == 7)
    #expect(linearMarkedDuringComposition == 1..<3)
    #expect(editCountDuringComposition == 0)
    #expect(afterCommit == "前日本後\n次行")
    #expect(model.document.exportMarkdown() == source)
    #expect(model.selection?.start == start)
    #expect(model.selection?.end == end)
  }

  @Test func cancelComposition_OverMultiParagraphSelection_RestoresSelectionWithoutEdit() {
    // Arrange
    let source = "前旧\n文後"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    let heightBefore = layout.totalHeight
    var editCount = 0
    model.onEdit = { editCount += 1 }
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 1, offset: 1)
    model.select(anchor: start, head: end)

    // Act
    model.setMarked("にほ", selected: 2..<2)
    layout.update(model)
    model.cancelComposition()
    layout.update(model)

    // Assert
    #expect(model.marked == nil)
    #expect(model.document.exportMarkdown() == source)
    #expect(model.selection?.start == start)
    #expect(model.selection?.end == end)
    #expect(editCount == 0)
    #expect(!model.history.canUndo)
    #expect(layout.totalHeight == heightBefore)
  }

  @Test(arguments: [true, false])
  func newline_ReplacingSingleAndMultiParagraphSelection_UndoesInOneStep(isForward: Bool) {
    // Arrange
    let singleSource = "前**旧文**後"
    let single = EditorModel(markdown: singleSource)
    var singleEdits = 0
    single.onEdit = { singleEdits += 1 }
    let sStart = TextPosition(paragraph: 0, offset: 1)
    let sEnd = TextPosition(paragraph: 0, offset: 3)
    single.select(anchor: isForward ? sStart : sEnd, head: isForward ? sEnd : sStart)

    let multiSource = "前[旧](https://example.org)\n文後"
    let multi = EditorModel(markdown: multiSource)
    var multiEdits = 0
    multi.onEdit = { multiEdits += 1 }
    let mStart = TextPosition(paragraph: 0, offset: 1)
    let mEnd = TextPosition(paragraph: 1, offset: 1)
    multi.select(anchor: isForward ? mStart : mEnd, head: isForward ? mEnd : mStart)

    // Act
    single.newline()
    let singleEditsAfterReturn = singleEdits
    let singleAfterReturn = single.document.exportMarkdown()
    single.undo()

    multi.newline()
    let multiEditsAfterReturn = multiEdits
    let multiAfterReturn = multi.document.exportMarkdown()
    multi.undo()

    // Assert
    #expect(singleEditsAfterReturn == 1)
    #expect(singleAfterReturn == "前\n後")
    #expect(single.document.exportMarkdown() == singleSource)
    #expect(single.selection?.start == sStart)
    #expect(single.selection?.end == sEnd)

    #expect(multiEditsAfterReturn == 1)
    #expect(multiAfterReturn == "前\n後")
    #expect(multi.document.exportMarkdown() == multiSource)
    #expect(multi.selection?.start == mStart)
    #expect(multi.selection?.end == mEnd)
  }

  @Test func newlineAndIMEReplace_RightAfterTyping_DoesNotMergeWithPriorTyping() {
    // Arrange
    var now = 0.0
    let model = EditorModel(
      markdown: "x", history: History(groupDelay: 0.5, maxEntries: 200, now: { now }))
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("a")
    now += 0.1
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1), head: TextPosition(paragraph: 0, offset: 2))

    // Act
    model.newline()
    let afterNewline = model.document.exportMarkdown()
    model.undo()
    let afterFirstUndo = model.document.exportMarkdown()
    model.undo()
    let afterSecondUndo = model.document.exportMarkdown()

    // Assert
    #expect(afterNewline == "a\n")
    #expect(afterFirstUndo == "ax")
    #expect(afterSecondUndo == "x")
  }
}
