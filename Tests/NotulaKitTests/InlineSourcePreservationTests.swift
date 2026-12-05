import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct InlineSourcePreservationTests {
  @Test(arguments: [
    ("&copy; を読む", "&copy; を読む。"),
    ("\\. を読む", "\\. を読む。"),
    ("[x](<foo> 'doc') を読む", "[x](<foo> 'doc') を読む。"),
  ])
  func exportMarkdown_AppendingPeriodOnSameLine_PreservesUneditedInlineSource(
    source: String, expected: String
  ) {
    // Arrange
    let model = EditorModel(markdown: source)
    let lineLength = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: lineLength))

    // Act
    model.insert("。")
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(Array(exported.utf8) == Array(expected.utf8))
    let reloaded = EditorModel(markdown: exported)
    #expect(
      reloaded.document.paragraphs[0].content.string == model.document.paragraphs[0].content.string)
    #expect(
      reloaded.document.paragraphs[0].content.spans == model.document.paragraphs[0].content.spans)
    #expect(reloaded.document.exportMarkdown() == expected)
  }

  @Test(arguments: [
    ("&copy; と © と &#169; と &#xA9;", "&copy; と © と &#169; と &#xA9;。"),
    ("&#x1F600; と 😀 と &#128512;", "&#x1F600; と 😀 と &#128512;。"),
    ("&amp; &lt; &gt; &nbsp;", "&amp; &lt; &gt; &nbsp;。"),
    ("\\. と . と \\* と \\_ と \\[ と \\\\ と \\-", "\\. と . と \\* と \\_ と \\[ と \\\\ と \\-。"),
    (
      "[a](<foo>) [b](foo 't') [c](foo (t)) [d](<foo> 'doc') [e](foo \"std\")",
      "[a](<foo>) [b](foo 't') [c](foo (t)) [d](<foo> 'doc') [e](foo \"std\")。"
    ),
    ("__&copy;__ と [&copy;](<foo> 'doc') と \\.", "__&copy;__ と [&copy;](<foo> 'doc') と \\.。"),
  ])
  func exportMarkdown_MixedEntitiesEscapesAndLinkFormats_PreservesOnlyOriginalForms(
    source: String, expected: String
  ) {
    // Arrange
    let model = EditorModel(markdown: source)
    let len = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: len))

    // Act
    model.insert("。")
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(Array(exported.utf8) == Array(expected.utf8))
    let reloaded = EditorModel(markdown: exported)
    #expect(
      reloaded.document.paragraphs[0].content.string == model.document.paragraphs[0].content.string)
    #expect(
      reloaded.document.paragraphs[0].content.spans == model.document.paragraphs[0].content.spans)
    #expect(reloaded.document.exportMarkdown() == expected)
  }

  @Test func exportMarkdown_InsertDeleteReplaceAroundUnicodeEmojiAndCombiningChars_NoOffsetDrift() {
    // Arrange
    let source = "e\u{0301}😀 &copy; か\u{3099} \\. 👨‍👩‍👧‍👦 [x](<foo> 'doc') 末尾"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.insert("先頭")
    let afterPrepend = model.document.exportMarkdown()

    let text = model.document.paragraphs[0].content.string as NSString
    let targetRange = text.range(of: "か\u{3099}")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: targetRange.location),
      head: TextPosition(paragraph: 0, offset: targetRange.location + targetRange.length))
    model.insert("🌟ガ")
    let afterMiddleReplace = model.document.exportMarkdown()

    let tailLen = model.document.paragraphs[0].content.length
    model.select(
      anchor: TextPosition(paragraph: 0, offset: tailLen - 2),
      head: TextPosition(paragraph: 0, offset: tailLen))
    model.insert("終。")
    let afterEdits = model.document.exportMarkdown()

    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    let expected = "先頭e\u{0301}😀 &copy; 🌟ガ \\. 👨‍👩‍👧‍👦 [x](<foo> 'doc') 終。"
    #expect(
      afterPrepend == "先頭e\u{0301}😀 &copy; か\u{3099} \\. 👨‍👩‍👧‍👦 [x](<foo> 'doc') 末尾")
    #expect(
      afterMiddleReplace
        == "先頭e\u{0301}😀 &copy; 🌟ガ \\. 👨‍👩‍👧‍👦 [x](<foo> 'doc') 末尾")
    #expect(Array(afterEdits.utf8) == Array(expected.utf8))
    #expect(afterUndo == afterMiddleReplace)
    #expect(afterRedo == expected)
  }

  @Test func exportMarkdown_SplitJoinUndoRedoOnLineWithInlineSources_PreservesAllForms() {
    // Arrange
    let source = "&copy; と \\. と [x](<foo> 'doc')"
    let model = EditorModel(markdown: source)
    let splitOffset = (model.document.paragraphs[0].content.string as NSString).range(of: ".")
      .location
    model.setCaret(TextPosition(paragraph: 0, offset: splitOffset))

    // Act
    model.newline()
    let afterSplit = model.document.exportMarkdown()
    model.deleteBackward()
    let afterJoin = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(afterSplit == "&copy; と \n\\. と [x](<foo> 'doc')")
    #expect(afterJoin == source)
    #expect(afterUndo == "&copy; と \n\\. と [x](<foo> 'doc')")
    #expect(afterRedo == source)
  }

  @Test func exportMarkdown_EditingOrDeletingTargetItself_DoesNotResurrectStaleSource() {
    // Arrange
    let entityModel = EditorModel(markdown: "&copy; を読む")
    let escapeModel = EditorModel(markdown: "\\. を読む")
    let linkModel = EditorModel(markdown: "[x](<foo> 'doc') を読む")

    // Act
    entityModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))
    entityModel.insert("©")
    let entityReplaced = entityModel.document.exportMarkdown()
    entityModel.undo()
    let entityUndone = entityModel.document.exportMarkdown()
    let len = entityModel.document.paragraphs[0].content.length
    entityModel.setCaret(TextPosition(paragraph: 0, offset: len))
    entityModel.insert("。")
    entityModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))
    entityModel.deleteBackward()
    let entityDeletedAfterEdit = entityModel.document.exportMarkdown()
    entityModel.undo()
    let entityRestoredAfterEdit = entityModel.document.exportMarkdown()

    escapeModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))
    escapeModel.insert(".")
    let escapeReplaced = escapeModel.document.exportMarkdown()

    linkModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))
    linkModel.setLink("bar")
    let linkUpdated = linkModel.document.exportMarkdown()
    linkModel.undo()
    let linkUndone = linkModel.document.exportMarkdown()
    linkModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))
    linkModel.setLink(nil)
    let linkRemoved = linkModel.document.exportMarkdown()

    // Assert
    #expect(entityReplaced == "© を読む")
    #expect(entityUndone == "&copy; を読む")
    #expect(entityDeletedAfterEdit == " を読む。")
    #expect(entityRestoredAfterEdit == "&copy; を読む。")
    #expect(escapeReplaced == ". を読む")
    #expect(linkUpdated == "[x](bar) を読む")
    #expect(linkUndone == "[x](<foo> 'doc') を読む")
    #expect(linkRemoved == "x を読む")
  }

  @Test func exportMarkdown_ContextChangeRequiringConversion_SafelyRoundTrips() {
    // Arrange
    let codeModel = EditorModel(markdown: "&copy; を読む")
    let backslashModel = EditorModel(markdown: "\\\\ を読む")
    let listGuardModel = EditorModel(markdown: "\\. を読む")

    // Act
    codeModel.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 1))
    codeModel.toggle(.code)
    let codeExported = codeModel.document.exportMarkdown()
    let reloadedCode = EditorModel(markdown: codeExported)

    backslashModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    backslashModel.insert("\\")
    let bsExported = backslashModel.document.exportMarkdown()
    let reloadedBS = EditorModel(markdown: bsExported)

    listGuardModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    listGuardModel.insert("1")
    let listGuardExported = listGuardModel.document.exportMarkdown()
    let reloadedListGuard = EditorModel(markdown: listGuardExported)

    // Assert
    #expect(codeExported == "`©` を読む")
    #expect(reloadedCode.document.paragraphs[0].content.string == "© を読む")
    #expect(reloadedCode.document.paragraphs[0].content.spans == [InlineSpan(0..<1, .code)])
    #expect(reloadedBS.document.paragraphs[0].content.string == "\\\\ を読む")
    #expect(reloadedBS.document.paragraphs[0].content.spans.isEmpty)
    #expect(listGuardExported == "1\\. を読む")
    #expect(reloadedListGuard.document.paragraphs[0].content.block.kind == .paragraph)
    #expect(reloadedListGuard.document.paragraphs[0].content.string == "1. を読む")
  }

  @Test func exportMarkdown_WithDelimitersReferenceLinksTablesBOMAndLineEndings_PreservesAll() {
    // Arrange
    let source =
      "\u{FEFF}__重要__ _大事_ ``code`` [資料][a] &copy; \\. [x](<foo> 'doc')\r\n"
      + "| &copy; | \\. | [x](<foo> 'doc') | 未編集 |\r\n"
      + "| --- | --- | --- | --- |\n"
      + "| 値 | 値 | 値 | 値 |\r\n"
      + "\r\n"
      + "[a]: https://example.org/"
    let model = EditorModel(markdown: source)

    // Act
    let firstLen = model.document.paragraphs[0].content.length
    model.setCaret(TextPosition(paragraph: 0, offset: firstLen))
    model.insert("。")
    let tableLen = model.document.paragraphs[1].content.length
    model.setCaret(TextPosition(paragraph: 1, offset: tableLen))
    model.insert("済")
    let exported = model.document.exportMarkdown()

    // Assert
    let expected =
      "\u{FEFF}__重要__ _大事_ ``code`` [資料][a] &copy; \\. [x](<foo> 'doc')。\r\n"
      + "| &copy; | \\. | [x](<foo> 'doc') | 未編集済 |\r\n"
      + "| --- | --- | --- | --- |\n"
      + "| 値 | 値 | 値 | 値 |\r\n"
      + "\r\n"
      + "[a]: https://example.org/"
    #expect(Array(exported.utf8) == Array(expected.utf8))
  }

  @Test
  func exportMarkdown_InsertMarkdownAndInputRules_PreservesUneditedInlineSourcesAndDelimiters() {
    // Arrange
    let source = "&copy; \\. [x](<foo> 'doc') __重要__"
    let pasteSingle = EditorModel(markdown: source)
    let pasteMulti = EditorModel(markdown: source)
    let inputRuleModel = EditorModel(markdown: source)

    // Act
    pasteSingle.setCaret(
      TextPosition(paragraph: 0, offset: pasteSingle.document.paragraphs[0].content.length))
    pasteSingle.insertMarkdown("。")
    let singleExported = pasteSingle.document.exportMarkdown()

    pasteMulti.setCaret(
      TextPosition(paragraph: 0, offset: pasteMulti.document.paragraphs[0].content.length))
    pasteMulti.insertMarkdown("。\nNext")
    let multiExported = pasteMulti.document.exportMarkdown()

    inputRuleModel.setCaret(
      TextPosition(paragraph: 0, offset: inputRuleModel.document.paragraphs[0].content.length))
    inputRuleModel.insert(" ")
    for ch in "**追加** https://example.com [続き](/add) " {
      inputRuleModel.insert(String(ch))
    }
    let inputRuleExported = inputRuleModel.document.exportMarkdown()

    // Assert
    #expect(singleExported == "&copy; \\. [x](<foo> 'doc') __重要__。")
    #expect(multiExported == "&copy; \\. [x](<foo> 'doc') __重要__。\nNext")
    #expect(
      inputRuleExported
        == "&copy; \\. [x](<foo> 'doc') __重要__ **追加** https://example.com [続き](/add) ")
  }
}
