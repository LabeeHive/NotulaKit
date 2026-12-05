import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorFootnoteOperationsTests {
  @Test func insertFootnote_AutoNumberingAndRoundTrip_InsertsRefAndDefinitionInSingleUndo() {
    // Arrange
    let model = EditorModel(markdown: "本文です。")
    model.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    let firstOutcome = EditorFootnoteOperations.insertFootnote(definition: "最初の脚注", in: model)
    let afterFirstMarkdown = model.document.exportMarkdown()
    let secondOutcome = EditorFootnoteOperations.insertFootnote(definition: "二番目の脚注", in: model)
    let afterSecondMarkdown = model.document.exportMarkdown()
    let reparsed = EditorModel(markdown: afterSecondMarkdown)
    let reparsedRefs = EditorFootnoteQuery.allReferences(in: reparsed)
    model.undo()
    let afterUndoOne = model.document.exportMarkdown()
    model.undo()
    let afterUndoTwo = model.document.exportMarkdown()
    model.redo()
    let afterRedoOne = model.document.exportMarkdown()

    // Assert
    #expect(firstOutcome == .applied)
    #expect(afterFirstMarkdown == "本文です[^1]。\n\n[^1]: 最初の脚注")
    #expect(secondOutcome == .applied)
    #expect(afterSecondMarkdown == "本文です[^1][^2]。\n\n[^1]: 最初の脚注\n[^2]: 二番目の脚注")
    #expect(reparsedRefs.map(\.identifier) == ["1", "2"])
    #expect(reparsedRefs.allSatisfy { $0.isDefined })
    #expect(afterUndoOne == afterFirstMarkdown)
    #expect(afterUndoTwo == "本文です。")
    #expect(afterRedoOne == afterFirstMarkdown)
  }

  @Test func insertFootnote_ExplicitAndDuplicateLabel_ValidatesAndAvoidsDuplicateDefinition() {
    // Arrange
    let model = EditorModel(markdown: "最初と次と既存[^1]")
    let initialMarkdown = model.document.exportMarkdown()

    // Act
    let invalidSpace = EditorFootnoteOperations.insertFootnote(
      label: "a b", definition: "invalid", in: model)
    let invalidBracket = EditorFootnoteOperations.insertFootnote(
      label: "a]b", definition: "invalid", in: model)
    let invalidNewline = EditorFootnoteOperations.insertFootnote(
      label: "a\nb", definition: "invalid", in: model)
    let invalidCaret = EditorFootnoteOperations.insertFootnote(
      label: "a^b", definition: "invalid", in: model)
    let markdownAfterInvalid = model.document.exportMarkdown()

    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    let firstAuto = EditorFootnoteOperations.insertFootnote(definition: "自動採番", in: model)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let explicit = EditorFootnoteOperations.insertFootnote(
      label: "note-a", definition: "明示定義", in: model)
    let duplicate = EditorFootnoteOperations.insertFootnote(
      label: "note-a", definition: "二重定義しない", in: model)
    let refs = EditorFootnoteQuery.references(for: "note-a", in: model)

    // Assert
    #expect(invalidSpace == .rejected(.invalidRange))
    #expect(invalidBracket == .rejected(.invalidRange))
    #expect(invalidNewline == .rejected(.invalidRange))
    #expect(invalidCaret == .rejected(.invalidRange))
    #expect(markdownAfterInvalid == initialMarkdown)
    #expect(firstAuto == .applied)
    #expect(EditorFootnoteQuery.definitionRange(for: "2", in: model) != nil)
    #expect(explicit == .applied)
    #expect(duplicate == .applied)
    #expect(refs.count == 2)
    #expect(refs.allSatisfy { $0.isDefined && !$0.isDuplicateDefinition })
    #expect(refs.first?.definitionBody == ["明示定義"])
  }

  @Test func insertFootnote_ReplacingSelectionAndMultilineDefinition_ProducesValidMarkdown() {
    // Arrange
    let model = EditorModel(markdown: "前置き置換対象後置き\n二行目")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 3),
      head: TextPosition(paragraph: 0, offset: 7))

    // Act
    let singleOutcome = EditorFootnoteOperations.insertFootnote(
      label: "multi", definition: "1行目\n2行目\n\n3行目", in: model)
    let singleMarkdown = model.document.exportMarkdown()
    let info = EditorFootnoteQuery.references(for: "multi", in: model).first

    let multiSelectModel = EditorModel(markdown: "開始ここ\n中間行\n終了ここ")
    multiSelectModel.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 2, offset: 2))
    let multiOutcome = EditorFootnoteOperations.insertFootnote(
      label: "span", definition: "置換後定義", in: multiSelectModel)
    let multiMarkdown = multiSelectModel.document.exportMarkdown()

    // Assert
    #expect(singleOutcome == .applied)
    #expect(singleMarkdown == "前置き[^multi]後置き\n二行目\n\n[^multi]: 1行目\n\n    2行目\n\n    3行目")
    #expect(info?.definitionBody == ["1行目", "2行目", "", "3行目"])
    #expect(multiOutcome == .applied)
    #expect(multiMarkdown == "開始[^span]ここ\n\n[^span]: 置換後定義")
  }

  @Test func insertFootnote_ReadOnlyAndComposing_RejectsWithoutMutation() {
    // Arrange
    let model = EditorModel(markdown: "本文")
    let initialMarkdown = model.document.exportMarkdown()

    // Act
    let readOnlyOutcome = EditorFootnoteOperations.insertFootnote(
      label: "1", definition: "定義", in: model, isReadOnly: true)
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.setMarked("へんかん", selected: 0..<4)
    let composingOutcome = EditorFootnoteOperations.insertFootnote(
      label: "1", definition: "定義", in: model)
    model.cancelComposition()

    // Assert
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(composingOutcome == .rejected(.composing))
    #expect(model.document.exportMarkdown() == initialMarkdown)
    #expect(!model.history.canUndo)
  }

  @Test func updateDefinition_ValidMissingAndNoChange_UpdatesInSingleUndoOrRejects() {
    // Arrange
    let source = """
      本文[^1]

      [^1]: 旧定義
      """
    let model = EditorModel(markdown: source)

    // Act
    let invalidLabel = EditorFootnoteOperations.updateDefinition(
      label: "bad label", text: "新定義", in: model)
    let missingLabel = EditorFootnoteOperations.updateDefinition(
      label: "missing", text: "新定義", in: model)
    let noChange = EditorFootnoteOperations.updateDefinition(
      label: "1", text: "旧定義", in: model)
    let updated = EditorFootnoteOperations.updateDefinition(
      label: "1", text: "新定義1行目\n新定義2行目", in: model)
    let afterUpdate = model.document.exportMarkdown()
    let collapsed = EditorFootnoteOperations.updateDefinition(
      label: "1", text: "単一行へ戻す", in: model)
    let afterCollapse = model.document.exportMarkdown()
    model.undo()
    let afterUndoCollapse = model.document.exportMarkdown()
    model.undo()
    let afterUndoUpdate = model.document.exportMarkdown()

    // Assert
    #expect(invalidLabel == .rejected(.invalidRange))
    #expect(missingLabel == .rejected(.noChange))
    #expect(noChange == .rejected(.noChange))
    #expect(updated == .applied)
    #expect(afterUpdate == "本文[^1]\n\n[^1]: 新定義1行目\n\n    新定義2行目")
    #expect(collapsed == .applied)
    #expect(afterCollapse == "本文[^1]\n\n[^1]: 単一行へ戻す")
    #expect(afterUndoCollapse == afterUpdate)
    #expect(afterUndoUpdate == source)
  }

  @Test func deleteReference_MultipleAndLastReference_PreservesOrRemovesDefinitionCleanly()
    throws
  {
    // Arrange
    let source = """
      最初[^1]と二番目[^1]です。

      [^1]: 1行目
          継続行
      """
    let model = EditorModel(markdown: source)
    let refs = EditorFootnoteQuery.references(for: "1", in: model)
    let firstRef = try #require(refs.first)

    // Act
    let firstDelete = EditorFootnoteOperations.deleteReference(firstRef, in: model)
    let afterFirstDelete = model.document.exportMarkdown()
    let remainingRef = try #require(EditorFootnoteQuery.references(for: "1", in: model).first)
    let staleDelete = EditorFootnoteOperations.deleteReference(firstRef, in: model)
    let lastDelete = EditorFootnoteOperations.deleteReference(remainingRef, in: model)
    let afterLastDelete = model.document.exportMarkdown()
    model.undo()
    let afterUndoLast = model.document.exportMarkdown()
    model.undo()
    let afterUndoFirst = model.document.exportMarkdown()

    // Assert
    #expect(firstDelete == .applied)
    #expect(afterFirstDelete == "最初と二番目[^1]です。\n\n[^1]: 1行目\n    継続行")
    #expect(staleDelete == .rejected(.staleRevision))
    #expect(lastDelete == .applied)
    #expect(afterLastDelete == "最初と二番目です。")
    #expect(afterUndoLast == afterFirstDelete)
    #expect(afterUndoFirst == source)
  }

  @Test func deleteReference_RemoveDefinitionDisabled_KeepsDefinitionParagraph() throws {
    // Arrange
    let source = """
      参照[^1]

      [^1]: 保持される定義
      """
    let model = EditorModel(markdown: source)
    let ref = try #require(EditorFootnoteQuery.references(for: "1", in: model).first)

    // Act
    let outcome = EditorFootnoteOperations.deleteReference(
      ref, removeDefinitionIfUnused: false, in: model)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.exportMarkdown() == "参照\n\n[^1]: 保持される定義")
    #expect(EditorFootnoteQuery.definitionRange(for: "1", in: model) == 2...2)
  }

  @Test func deleteFootnote_ByLabel_RemovesAllReferencesAndMultilineDefinitionInSingleUndo() {
    // Arrange
    let source = """
      前[^a] 中[^a] 後[^b]
      別段落[^a]

      [^a]: 複数行1
          複数行2
      [^b]: 残す定義
      """
    let model = EditorModel(markdown: source)

    // Act
    let missingOutcome = EditorFootnoteOperations.deleteFootnote(label: "none", in: model)
    let deleteOutcome = EditorFootnoteOperations.deleteFootnote(label: "a", in: model)
    let afterDelete = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(missingOutcome == .rejected(.noChange))
    #expect(deleteOutcome == .applied)
    #expect(afterDelete == "前 中 後[^b]\n別段落\n\n[^b]: 残す定義")
    #expect(afterUndo == source)
    #expect(afterRedo == afterDelete)
  }

  @Test func deleteFootnote_DefinitionOnlyAndGuards_RemovesOrRejectsSafely() {
    // Arrange
    let model = EditorModel(markdown: "[^orphan]: 孤立定義")
    let readOnlyModel = EditorModel(markdown: "本文[^1]\n\n[^1]: 定義")

    // Act
    let readOnlyOutcome = EditorFootnoteOperations.deleteFootnote(
      label: "1", in: readOnlyModel, isReadOnly: true)
    readOnlyModel.setMarked("へんかん", selected: 0..<4)
    let composingOutcome = EditorFootnoteOperations.deleteFootnote(label: "1", in: readOnlyModel)
    let deleteOrphan = EditorFootnoteOperations.deleteFootnote(label: "orphan", in: model)

    // Assert
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(composingOutcome == .rejected(.composing))
    #expect(deleteOrphan == .applied)
    #expect(model.document.count == 1)
    #expect(model.document.exportMarkdown() == "")
  }
}
