import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorFootnoteQueryTests {
  @Test func resolve_SingleAndMultilineDefinitions_ReturnsDefinitionRangeAndAllReferences() throws {
    // Arrange
    let source = """
      最初の参照[^1]と二番目の参照[^1]です。
      別の段落[^multi]。

      [^1]: 単一行の定義
      [^multi]: 複数段落の1行目

          複数段落の2行目
      """
    let model = EditorModel(markdown: source)
    let all = EditorFootnoteQuery.allReferences(in: model)
    let firstRef = try #require(all.first { $0.identifier == "1" })
    let multiRef = try #require(all.first { $0.identifier == "multi" })

    // Act
    let info1 = try #require(
      EditorFootnoteQuery.resolve(at: firstRef.referencePosition, in: model))
    let infoMulti = try #require(
      EditorFootnoteQuery.resolve(at: multiRef.referencePosition, in: model))

    // Assert
    #expect(info1.identifier == "1")
    #expect(info1.isDefined)
    #expect(!info1.isDuplicateDefinition)
    #expect(info1.definitionParagraphRange == 3...3)
    #expect(info1.definitionBody == ["単一行の定義"])
    #expect(info1.allReferencePositions.count == 2)
    #expect(infoMulti.identifier == "multi")
    #expect(infoMulti.isDefined)
    #expect(infoMulti.definitionParagraphRange == 4...6)
    #expect(infoMulti.definitionBody == ["複数段落の1行目", "", "複数段落の2行目"])
  }

  @Test func allReferences_UndefinedAndDuplicateDefinitions_ReportsStatusCorrectly() throws {
    // Arrange
    let source = """
      未定義[^missing]と重複[^dup]。

      [^dup]: 最初の定義
      [^dup]: 二番目の定義
      """
    let model = EditorModel(markdown: source)

    // Act
    let refs = EditorFootnoteQuery.allReferences(in: model)

    // Assert
    #expect(refs.count == 2)
    let missing = try #require(refs.first { $0.identifier == "missing" })
    let duplicate = try #require(refs.first { $0.identifier == "dup" })
    #expect(!missing.isDefined)
    #expect(missing.definitionParagraphRange == nil)
    #expect(!missing.isDuplicateDefinition)
    #expect(duplicate.isDefined)
    #expect(duplicate.isDuplicateDefinition)
    #expect(duplicate.definitionParagraphRange == 2...2)
    #expect(duplicate.duplicateDefinitionRanges == [2...2, 3...3])
  }

  @Test func allReferences_CodeBlocksInlineCodeAndEscapedBrackets_ExcludesNonReferences() {
    // Arrange
    let source = #"""
      本文の\[^escaped]と`[^inline]`と有効な[^real]です。
      同じ行に\[^same]と[^same]が混在。

      ```
      [^fenced]
      ```

          [^indented]

      [^real]: 本物の定義
      [^same]: 同名定義
      """#
    let model = EditorModel(markdown: source)

    // Act
    let refs = EditorFootnoteQuery.allReferences(in: model)

    // Assert
    #expect(refs.count == 2)
    #expect(refs[0].identifier == "real")
    #expect(refs[0].referencePosition.paragraph == 0)
    #expect(refs[1].identifier == "same")
    #expect(refs[1].referencePosition.paragraph == 1)
  }

  @Test
  func jumpAndReturn_AfterInsertingParagraphsAbove_ReturnsToOriginalReferenceWithoutMutatingOnMove()
    throws
  {
    // Arrange
    let source = """
      最初の参照[^a]
      二番目の参照[^a]

      [^a]: 定義本体
      """
    let model = EditorModel(markdown: source)
    let refs = EditorFootnoteQuery.references(for: "a", in: model)
    let secondRef = try #require(refs.last)
    let revisionBeforeJump = model.revision
    let markdownBeforeJump = model.document.exportMarkdown()

    // Act
    let definitionPos = try #require(
      EditorFootnoteQuery.jumpToDefinition(from: secondRef, in: model))
    let revisionAfterJump = model.revision
    let canUndoAfterJump = model.history.canUndo

    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("先頭追加1\n先頭追加2\n")
    let revisionBeforeReturn = model.revision
    let returnedPos = try #require(EditorFootnoteQuery.returnToReference(secondRef, in: model))

    // Assert
    #expect(definitionPos.paragraph == 3)
    #expect(revisionAfterJump == revisionBeforeJump)
    #expect(!canUndoAfterJump)
    #expect(model.revision == revisionBeforeReturn)
    #expect(returnedPos.paragraph == 3)
    #expect(model.caret == returnedPos)
    #expect(model.document.paragraphs[returnedPos.paragraph].id == secondRef.referenceParagraphID)
    #expect(markdownBeforeJump == source)
  }
}
