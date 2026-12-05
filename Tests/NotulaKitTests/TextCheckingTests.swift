import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct TextCheckingTests {
  @Test func replace_MisspelledWord_KeepsStyleAndOtherLines() {
    // Arrange
    let markdown = "# Title\n\nSome **mispeled** word\n\n- [ ] keep this\n"
    let model = EditorModel(markdown: markdown)
    let lineStart = model.linearStart(of: 2)
    let word = (model.plainText() as NSString).range(of: "mispeled")

    // Act
    model.replaceText(linear: word.location..<(word.location + word.length), with: "misspelled")

    // Assert
    let exported = model.document.exportMarkdown()
    #expect(exported == "# Title\n\nSome **misspelled** word\n\n- [ ] keep this\n")
    #expect(lineStart == model.linearStart(of: 2))
  }

  @Test func replace_Text_DoesNotRunInputRules() {
    // Arrange
    let model = EditorModel(markdown: "word\n")
    let range = 0..<4

    // Act
    model.replaceText(linear: range, with: "**bold**")

    // Assert
    #expect(model.document.paragraphs[0].content.string == "**bold**")
    #expect(model.document.paragraphs[0].content.spans.isEmpty)
  }

  @Test func undo_AfterReplace_RestoresOriginalBytes() {
    // Arrange
    let markdown = "* star bullet\n\nAn eror here\n"
    let model = EditorModel(markdown: markdown)
    let word = (model.plainText() as NSString).range(of: "eror")
    model.replaceText(linear: word.location..<(word.location + word.length), with: "error")

    // Act
    model.undo()

    // Assert
    #expect(model.document.exportMarkdown() == markdown)
  }

  @Test func replace_AcrossParagraphsWithMultilineText_SplitsParagraphs() {
    // Arrange
    let model = EditorModel(markdown: "first line\n\nsecond line\n")
    let total = model.linearLength

    // Act
    model.replaceText(linear: 0..<total, with: "one\ntwo")

    // Assert
    #expect(model.plainText() == "one\ntwo")
  }

  @Test func annotate_OnParagraph_FollowsAndShiftsWhenTextChanges() {
    // Arrange
    let model = EditorModel(markdown: "alpha\n\nbeta gamma\n")
    var annotations = TextAnnotations()
    let start = model.linearStart(of: 2)
    annotations.set(["NSSpellingState": "1"], in: (start + 5)..<(start + 10), model: model)

    // Act
    let before = annotations.runs(paragraph: 2, model: model)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("x")
    let afterOtherEdit = annotations.runs(paragraph: 2, model: model)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    model.insert("y")
    let afterOwnEdit = annotations.runs(paragraph: 2, model: model)

    // Assert
    #expect(
      before == [AnnotationRun(paragraph: 2, range: 5..<10, values: ["NSSpellingState": "1"])])
    #expect(afterOtherEdit == before)
    #expect(
      afterOwnEdit == [
        AnnotationRun(paragraph: 2, range: 6..<11, values: ["NSSpellingState": "1"])
      ])
  }

  @Test func annotate_AddingAndRemoving_SplitsRuns() {
    // Arrange
    let model = EditorModel(markdown: "abcdefgh\n")
    var annotations = TextAnnotations()
    annotations.set(["state": "1"], in: 0..<8, model: model)

    // Act
    annotations.remove("state", in: 2..<4, model: model)
    annotations.add(["other": "x"], in: 6..<8, model: model)

    // Assert
    #expect(
      annotations.runs(paragraph: 0, model: model) == [
        AnnotationRun(paragraph: 0, range: 0..<2, values: ["state": "1"]),
        AnnotationRun(paragraph: 0, range: 4..<6, values: ["state": "1"]),
        AnnotationRun(paragraph: 0, range: 6..<8, values: ["state": "1", "other": "x"]),
      ])
  }
}
