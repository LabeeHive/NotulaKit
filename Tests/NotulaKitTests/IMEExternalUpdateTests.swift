import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct IMEExternalUpdateTests {
  @Test func applyExternal_WhileMarked_ReturnsFalseAndPreservesMarkedText() {
    // Arrange
    let model = EditorModel(markdown: "本文")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.setMarked("にほ", selected: 2..<2)

    // Act
    let applied = model.applyExternal(markdown: "本文\n\n![photo](image.png)")

    // Assert
    #expect(!applied)
    #expect(model.marked != nil)
    #expect(model.plainText() == "本文にほ")
    #expect(model.document.exportMarkdown() == "本文")
  }

  @Test func applyExternal_GenericCodecWhileMarked_ReturnsFalseAndPreservesMarkedText() {
    // Arrange
    let model = EditorModel(markdown: "line 1")
    model.setCaret(TextPosition(paragraph: 0, offset: 6))
    model.setMarked("へんかん", selected: 4..<4)

    // Act
    let applied = model.applyExternal(
      source: "line 1\nexternal line", codec: PlainTextCodec())

    // Assert
    #expect(!applied)
    #expect(model.marked != nil)
    #expect(model.plainText() == "line 1へんかん")
    #expect(model.document.export(using: PlainTextCodec()) == "line 1")
  }

  @Test func applyExternal_AfterCancelComposition_PreservesExternalImageLinkAcrossIMECommit() {
    // Arrange
    let model = EditorModel(markdown: "本文")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.setMarked("にほ", selected: 2..<2)
    let external = "本文\n\n![photo](image.png)"

    // Act
    model.cancelComposition()
    let applied = model.applyExternal(markdown: external)
    model.setMarked("ついか", selected: 3..<3)
    model.insert("追加")

    // Assert
    #expect(applied)
    #expect(model.marked == nil)
    #expect(model.document.exportMarkdown() == "本文追加\n\n![photo](image.png)")
  }

  @Test func applyExternalCancelingMarked_WhileMarked_AppliesAndPreservesUpdateAcrossIMECommit() {
    // Arrange
    let model = EditorModel(markdown: "本文")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.setMarked("にほ", selected: 2..<2)
    let external = "本文\n\n![photo](image.png)"

    // Act
    let applied = model.applyExternalCancelingMarked(markdown: external)
    model.setMarked("かくてい", selected: 4..<4)
    model.insert("確定")

    // Assert
    #expect(applied)
    #expect(model.marked == nil)
    #expect(model.document.exportMarkdown() == "本文確定\n\n![photo](image.png)")
  }

  @Test func applyExternalCancelingMarked_WithGenericCodecWhileMarked_AppliesAndPreservesUpdate() {
    // Arrange
    let codec = PlainTextCodec()
    let model = EditorModel(markdown: "alpha")
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    model.setMarked("にゅうりょく", selected: 6..<6)

    // Act
    let applied = model.applyExternalCancelingMarked(
      source: "alpha\nexternal", codec: codec)
    model.setMarked("あと", selected: 2..<2)
    model.insert("後")

    // Assert
    #expect(applied)
    #expect(model.marked == nil)
    #expect(model.document.export(using: codec) == "alpha後\nexternal")
  }

  @Test func undo_AfterExternalUpdateDuringIME_DoesNotReintroduceCanceledMarkedText() {
    // Arrange
    let model = EditorModel(markdown: "初期")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.insert("追記")
    model.setMarked("未確定", selected: 3..<3)
    let external = "初期追記\n\n![photo](image.png)"

    // Act
    let applied = model.applyExternalCancelingMarked(markdown: external)
    model.undo()

    // Assert
    #expect(applied)
    #expect(model.marked == nil)
    #expect(!model.history.canUndo)
    #expect(model.document.exportMarkdown() == external)
  }

  @Test func undo_AfterPostExternalIMECommit_RestoresExternalUpdateWithoutStaleMarkedText() {
    // Arrange
    let model = EditorModel(markdown: "本文")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.setMarked("古い変換", selected: 4..<4)
    let external = "本文\n\n![photo](image.png)"

    // Act
    let applied = model.applyExternalCancelingMarked(markdown: external)
    model.setMarked("あたらしい", selected: 5..<5)
    model.insert("新しい")
    model.undo()

    // Assert
    #expect(applied)
    #expect(model.marked == nil)
    #expect(model.document.exportMarkdown() == external)
    #expect(!model.plainText().contains("古い変換"))
  }
}
