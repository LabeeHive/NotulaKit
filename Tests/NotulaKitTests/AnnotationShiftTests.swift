import Testing

@testable import NotulaKit

struct AnnotationShiftTests {
  @Test func insert_BeforeAnnotatedWord_ShiftsTheRun() {
    // Arrange
    let model = EditorModel(markdown: "ab wrng cd")
    var annotations = TextAnnotations()
    annotations.set(["NSSpellingState": "1"], in: 3..<7, model: model)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    model.insert("xy")
    let runs = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(runs.map(\.range) == [5..<9])
  }

  @Test func insert_InsideAnnotatedWord_LeavesOnlyTheNewTextUnmarked() {
    // Arrange
    let model = EditorModel(markdown: "ab wrng cd")
    var annotations = TextAnnotations()
    annotations.set(["NSTextEdited": "1"], in: 3..<7, model: model)
    model.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    model.insert("o")
    let runs = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(runs.map(\.range) == [3..<4, 5..<8])
  }

  @Test func deleteBackward_InsideAnnotatedWord_ClipsTheRun() {
    // Arrange
    let model = EditorModel(markdown: "ab wrng cd")
    var annotations = TextAnnotations()
    annotations.set(["NSSpellingState": "1"], in: 3..<7, model: model)
    model.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    model.deleteBackward()
    let runs = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(model.document.paragraphs[0].content.string == "ab wng cd")
    #expect(runs.map(\.range) == [3..<6])
  }
}
