import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorClipboardQuoteTests {
  @Test(arguments: [true, false])
  func paste_WholeQuotedParagraphsIntoEmptyDocument_KeepsEveryQuoteDepth(isForward: Bool) {
    // Arrange
    let source = EditorModel(markdown: "> 甲\n> 乙")
    let destination = EditorModel(markdown: "")
    let end = TextPosition(paragraph: 1, offset: 1)
    let start = TextPosition(paragraph: 0, offset: 0)
    source.select(anchor: isForward ? start : end, head: isForward ? end : start)

    // Act
    let copied = source.selectedMarkdown() ?? ""
    destination.insertMarkdown(copied)
    let pasted = destination.document.paragraphs.map { $0.content.block.quote }
    let saved = destination.document.exportMarkdown()
    let reopened = NoteDocument(markdown: saved).paragraphs.map { $0.content.block.quote }
    destination.undo()
    let undone = destination.document.exportMarkdown()
    destination.redo()

    // Assert
    #expect(copied == "> 甲\n> 乙")
    #expect(pasted == [1, 1])
    #expect(destination.document.paragraphs.map { $0.content.string } == ["甲", "乙"])
    #expect(reopened == [1, 1])
    #expect(undone == "")
    #expect(destination.document.exportMarkdown() == saved)
  }
}
