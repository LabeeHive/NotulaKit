import Testing

@testable import NotulaKit

struct TextAnnotationsTests {
  @Test func set_AdjacentEqualValues_MergesIntoSingleRun() {
    // Arrange
    let model = EditorModel(markdown: "abcdefgh")
    var annotations = TextAnnotations()

    // Act
    annotations.set(["state": "1"], in: 1..<3, model: model)
    annotations.set(["state": "1"], in: 5..<7, model: model)
    annotations.set(["state": "1"], in: 3..<5, model: model)
    let runs = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(runs == [AnnotationRun(paragraph: 0, range: 1..<7, values: ["state": "1"])])
    #expect(annotations.storedEntryCount == 1)
  }

  @Test func add_OverlappingKeys_SplitsAndOverridesValues() {
    // Arrange
    let model = EditorModel(markdown: "abcdefgh")
    var annotations = TextAnnotations()
    annotations.set(["a": "1"], in: 0..<4, model: model)
    annotations.set(["b": "2"], in: 5..<8, model: model)

    // Act
    annotations.add(["a": "9", "c": "3"], in: 2..<6, model: model)
    let runs = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(
      runs == [
        AnnotationRun(paragraph: 0, range: 0..<2, values: ["a": "1"]),
        AnnotationRun(paragraph: 0, range: 2..<5, values: ["a": "9", "c": "3"]),
        AnnotationRun(paragraph: 0, range: 5..<6, values: ["a": "9", "b": "2", "c": "3"]),
        AnnotationRun(paragraph: 0, range: 6..<8, values: ["b": "2"]),
      ])
  }

  @Test func remove_PartialKey_SplitsAndMergesMatchingNeighbors() {
    // Arrange
    let model = EditorModel(markdown: "abcdefgh")
    var annotations = TextAnnotations()
    annotations.set(["a": "1"], in: 0..<8, model: model)
    annotations.add(["b": "2"], in: 2..<6, model: model)

    // Act
    annotations.remove("b", in: 2..<4, model: model)
    let runs = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(
      runs == [
        AnnotationRun(paragraph: 0, range: 0..<4, values: ["a": "1"]),
        AnnotationRun(paragraph: 0, range: 4..<6, values: ["a": "1", "b": "2"]),
        AnnotationRun(paragraph: 0, range: 6..<8, values: ["a": "1"]),
      ])
  }

  @Test func setAndRuns_MultiParagraphLinearRange_ClipsAtBoundaries() {
    // Arrange
    let model = EditorModel(markdown: "- alpha\n- beta\n- gamma")
    var annotations = TextAnnotations()
    let p0Start = model.linearStart(of: 0)
    let p2Start = model.linearStart(of: 2)

    // Act
    annotations.set(["k": "v"], in: (p0Start + 2)..<(p2Start + 3), model: model)
    let clipped = annotations.runs(linear: (p0Start + 3)..<(p2Start + 2), model: model)

    // Assert
    #expect(
      clipped == [
        AnnotationRun(paragraph: 0, range: 3..<5, values: ["k": "v"]),
        AnnotationRun(paragraph: 1, range: 0..<4, values: ["k": "v"]),
        AnnotationRun(paragraph: 2, range: 0..<2, values: ["k": "v"]),
      ])
    #expect(annotations.storedEntryCount == 3)
  }

  @Test func align_InsertAndDeleteAroundAndInsideRuns_PreservesExactSemantics() {
    // Arrange
    let model = EditorModel(markdown: "ab wrng cd")
    var annotations = TextAnnotations()
    annotations.set(["s": "1"], in: 3..<7, model: model)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 10))
    model.insert(" ef")
    let afterInsertAfter = annotations.runs(paragraph: 0, model: model)

    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("xy")
    let afterInsertBefore = annotations.runs(paragraph: 0, model: model)

    model.setCaret(TextPosition(paragraph: 0, offset: 6))
    model.insert("o")
    let afterInsertInside = annotations.runs(paragraph: 0, model: model)

    model.setCaret(TextPosition(paragraph: 0, offset: 7))
    model.deleteBackward()
    let afterDeleteInside = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(afterInsertAfter == [AnnotationRun(paragraph: 0, range: 3..<7, values: ["s": "1"])])
    #expect(afterInsertBefore == [AnnotationRun(paragraph: 0, range: 5..<9, values: ["s": "1"])])
    #expect(
      afterInsertInside == [
        AnnotationRun(paragraph: 0, range: 5..<6, values: ["s": "1"]),
        AnnotationRun(paragraph: 0, range: 7..<10, values: ["s": "1"]),
      ])
    #expect(afterDeleteInside == [AnnotationRun(paragraph: 0, range: 5..<9, values: ["s": "1"])])
  }

  @Test func align_DeleteEntireAnnotatedSpan_EvictsEmptyEntry() {
    // Arrange
    let model = EditorModel(markdown: "ab wrng cd")
    var annotations = TextAnnotations()
    annotations.set(["s": "1"], in: 3..<7, model: model)
    #expect(annotations.storedEntryCount == 1)

    // Act
    model.replaceText(linear: 3..<7, with: "")
    let runs = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(runs.isEmpty)
    #expect(annotations.storedEntryCount == 0)
  }

  @Test func remove_ClearingAllMarks_DropsStoredEntryCountToZero() {
    // Arrange
    let model = EditorModel(markdown: "alpha\n\nbeta")
    var annotations = TextAnnotations()
    annotations.set(["s": "1"], in: 0..<model.linearLength, model: model)
    #expect(annotations.storedEntryCount == 2)

    // Act
    annotations.remove("s", in: 0..<model.linearLength, model: model)

    // Assert
    #expect(annotations.storedEntryCount == 0)
    #expect(annotations.runs(paragraph: 0, model: model).isEmpty)
    #expect(annotations.runs(paragraph: 1, model: model).isEmpty)
  }

  @Test func set_EmptyValues_DropsStoredEntryCountToZero() {
    // Arrange
    let model = EditorModel(markdown: "alpha")
    var annotations = TextAnnotations()
    annotations.set(["s": "1"], in: 0..<5, model: model)
    #expect(annotations.storedEntryCount == 1)

    // Act
    annotations.set([:], in: 0..<5, model: model)

    // Assert
    #expect(annotations.storedEntryCount == 0)
    #expect(annotations.runs(paragraph: 0, model: model).isEmpty)
  }

  @Test func deleteParagraph_WhenAllParagraphsAnnotated_PrunesDeletedEntry() {
    // Arrange
    let model = EditorModel(markdown: "first\n\nsecond\n\nthird")
    var annotations = TextAnnotations()
    annotations.set(["s": "1"], in: 0..<model.linearLength, model: model)
    #expect(annotations.storedEntryCount == 3)

    // Act
    model.replaceText(linear: 0..<model.linearLength, with: "only")
    let runs = annotations.runs(paragraph: 0, model: model)

    // Assert
    #expect(runs.isEmpty)
    #expect(annotations.storedEntryCount == 0)
  }

  @Test func deleteParagraph_WhenSingleMiddleParagraphAnnotated_PrunesStaleID() {
    // Arrange
    let model = EditorModel(markdown: "- first\n- second\n- third\n- fourth")
    var annotations = TextAnnotations()
    let deletedID = model.document.paragraphs[2].id
    let secondEnd = model.linearStart(of: 1) + model.document.paragraphs[1].content.text.count
    let thirdStart = model.linearStart(of: 2)
    let thirdEnd = thirdStart + model.document.paragraphs[2].content.text.count
    annotations.set(["s": "1"], in: thirdStart..<thirdEnd, model: model)
    #expect(annotations.storedEntryCount == 1)

    // Act
    model.replaceText(linear: secondEnd..<thirdEnd, with: "")
    let remaining = annotations.runs(linear: 0..<model.linearLength, model: model)

    // Assert
    #expect(!model.document.paragraphs.contains { $0.id == deletedID })
    #expect(remaining.isEmpty)
    #expect(annotations.storedEntryCount == 0)
  }

  @Test func removeAll_WhenPopulated_ClearsAllStoredEntries() {
    // Arrange
    let model = EditorModel(markdown: "first\n\nsecond")
    var annotations = TextAnnotations()
    annotations.set(["s": "1"], in: 0..<model.linearLength, model: model)
    #expect(annotations.storedEntryCount == 2)

    // Act
    annotations.removeAll()

    // Assert
    #expect(annotations.storedEntryCount == 0)
    #expect(annotations.runs(linear: 0..<model.linearLength, model: model).isEmpty)
  }

  @Test func runs_DuringMultiParagraphMarkedText_SkipsMarkedAndElidedParagraphs() {
    // Arrange
    let model = EditorModel(
      document: NoteDocument(contents: [
        LineContent("Hello"),
        LineContent("World"),
        LineContent("Tail"),
      ]),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
    )
    var annotations = TextAnnotations()
    annotations.set(["s": "p0"], in: 0..<5, model: model)
    annotations.set(["s": "p1"], in: 6..<11, model: model)
    annotations.set(["s": "p2"], in: 12..<16, model: model)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 1, offset: 3)
    )
    model.setMarked("あ", selected: 1..<1)

    // Act
    let isP0Elided = model.isElidedByMarked(0)
    let isP1Elided = model.isElidedByMarked(1)
    let isP2Elided = model.isElidedByMarked(2)
    let plain = model.plainText()
    let rangedText = String(
      decoding: model.text(
        from: TextPosition(paragraph: 0, offset: 0),
        to: TextPosition(paragraph: 2, offset: 4)
      ),
      as: UTF16.self
    )
    let runs = annotations.runs(linear: 0..<model.linearLength, model: model)

    // Assert
    #expect(!isP0Elided)
    #expect(isP1Elided)
    #expect(!isP2Elided)
    #expect(plain == "Heあld\nTail")
    #expect(rangedText == "Heあld\nTail")
    #expect(runs == [AnnotationRun(paragraph: 2, range: 0..<4, values: ["s": "p2"])])
  }
}
