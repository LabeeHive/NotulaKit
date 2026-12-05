import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EmojiShortcodeInputRuleTests {
  @Test(arguments: [
    (":smile:", "😄"),
    (":rocket:", "🚀"),
    (":+1:", "👍"),
    (":thumbsup:", "👍"),
    (":-1:", "👎"),
    (":white_check_mark:", "✅"),
    (":heart:", "❤️"),
    (":100:", "💯"),
  ])
  func type_CommonShortcode_ReplacesWithEmojiAndAdvancesCaret(shortcode: String, emoji: String) {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, shortcode)

    // Assert
    #expect(model.document.paragraphs[0].content.string == emoji)
    #expect(model.caret == TextPosition(paragraph: 0, offset: emoji.utf16.count))
  }

  @Test func type_ShortcodeInsideJapaneseSentence_ReplacesOnlyShortcode() {
    // Arrange
    let model = EditorModel(markdown: "今日はです")
    model.setCaret(TextPosition(paragraph: 0, offset: 3))

    // Act
    type(model, ":smile:")

    // Assert
    #expect(model.document.paragraphs[0].content.string == "今日は😄です")
    #expect(model.caret == TextPosition(paragraph: 0, offset: 3 + "😄".utf16.count))
    #expect(model.document.exportMarkdown() == "今日は😄です")
  }

  @Test func type_UppercaseAndMixedCaseShortcode_MatchesCaseInsensitively() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, ":SMILE: :ThumbsUp:")

    // Assert
    #expect(model.document.paragraphs[0].content.string == "😄 👍")
  }

  @Test func type_OpeningPunctuationAndChainedShortcodes_ReplacesEachShortcode() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "(:smile:) 「:rocket:」 :heart::fire:")

    // Assert
    #expect(model.document.paragraphs[0].content.string == "(😄) 「🚀」 ❤️🔥")
  }

  @Test func type_ShortcodeInsideBoldText_PreservesBoldStyle() {
    // Arrange
    let model = EditorModel(markdown: "**hello  world**")
    model.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    type(model, ":smile:")

    // Assert
    let content = model.document.paragraphs[0].content
    #expect(content.string == "hello 😄 world")
    #expect(content.spans == [InlineSpan(0..<content.length, .bold)])
    #expect(model.document.exportMarkdown() == "**hello 😄 world**")
  }

  @Test func type_ShortcodeAsEntireBoldSpan_PreservesBoldStyle() {
    // Arrange
    let model = EditorModel(markdown: "")
    model.toggle(.bold)

    // Act
    type(model, ":smile:")

    // Assert
    let content = model.document.paragraphs[0].content
    #expect(content.string == "😄")
    #expect(content.spans == [InlineSpan(0..<content.length, .bold)])
  }

  @Test(arguments: [
    ":not_a_real_emoji:",
    ":unknown_xyz:",
    "::",
    ":smile world:",
    ":" + String(repeating: "a", count: 41) + ":",
  ])
  func type_UnknownOrMalformedShortcode_RemainsLiteral(input: String) {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, input)

    // Assert
    #expect(model.document.paragraphs[0].content.string == input)
  }

  @Test func type_InsideExistingInlineCodeSpan_DoesNotConvertShortcode() {
    // Arrange
    let model = EditorModel(markdown: "`a  b`")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    type(model, ":smile:")

    // Assert
    #expect(model.document.paragraphs[0].content.string == "a :smile: b")
    #expect(model.document.exportMarkdown() == "`a :smile: b`")
  }

  @Test func type_WhileTypingInlineCode_DoesNotConvertShortcode() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, "`foo :smile:`")

    // Assert
    #expect(model.document.paragraphs[0].content.string == "foo :smile:")
    #expect(model.document.paragraphs[0].content.spans == [InlineSpan(0..<11, .code)])
  }

  @Test func type_InsideFencedCodeBlock_DoesNotConvertShortcode() {
    // Arrange
    let model = EditorModel(markdown: "```swift\n\n```")
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    type(model, ":smile:")

    // Assert
    #expect(model.document.paragraphs[1].content.string == ":smile:")
    #expect(model.document.exportMarkdown() == "```swift\n:smile:\n```")
  }

  @Test func type_InsideIndentedCodeBlock_DoesNotConvertShortcode() {
    // Arrange
    let model = EditorModel(markdown: "    code")
    model.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    type(model, " :smile:")

    // Assert
    #expect(model.document.paragraphs[0].content.string == "code :smile:")
    #expect(model.document.exportMarkdown() == "    code :smile:")
  }

  @Test func type_InsideLinkSpan_DoesNotConvertShortcode() {
    // Arrange
    let model = EditorModel(markdown: "[a  b](https://example.com)")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    type(model, ":smile:")

    // Assert
    #expect(model.document.paragraphs[0].content.string == "a :smile: b")
    #expect(model.document.exportMarkdown() == "[a :smile: b](https://example.com)")
  }

  @Test(arguments: [
    "https://example.com:8080:",
    "https://example.com/:smile:",
    "http://:smile:",
    "a:smile:",
    "12:100:",
    "::smile:",
  ])
  func type_URLOrInvalidBoundary_DoesNotConvertShortcode(input: String) {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    type(model, input)

    // Assert
    #expect(model.document.paragraphs[0].content.string == input)
  }

  @Test func inline_AutomaticFormattingDisabledLine_ReturnsNil() {
    // Arrange
    let lines = MarkdownCodec.importMarkdown("<div>\n:smile:\n</div>").lines
    let line = lines[1]

    // Act
    let result = InputRules.inline(line, typedAt: line.length)

    // Assert
    #expect(line.isAutomaticFormattingDisabled)
    #expect(result == nil)
  }

  @Test func undoAndRedo_AfterShortcodeConversion_RestoresLiteralAndEmoji() {
    // Arrange
    let model = EditorModel(markdown: "hello ")
    model.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    type(model, ":smile:")
    let converted = model.document.paragraphs[0].content.string
    model.undo()
    let afterUndo = model.document.paragraphs[0].content.string
    let caretAfterUndo = model.caret
    model.redo()
    let afterRedo = model.document.paragraphs[0].content.string
    let caretAfterRedo = model.caret

    // Assert
    #expect(converted == "hello 😄")
    #expect(afterUndo == "hello :smile:")
    #expect(caretAfterUndo == TextPosition(paragraph: 0, offset: 13))
    #expect(afterRedo == "hello 😄")
    #expect(caretAfterRedo == TextPosition(paragraph: 0, offset: 6 + "😄".utf16.count))
  }

  @Test func exportMarkdown_EditedShortcodeLine_KeepsUntouchedLinesByteIdenticalAndRoundTrips() {
    // Arrange
    let untouchedFirst = "Keep _this_ :smile: untouched  "
    let untouchedLast = "*   list item with   spacing"
    let source = "\(untouchedFirst)\nEdit: \n\(untouchedLast)"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: 6))

    // Act
    type(model, ":rocket:")
    let exported = model.document.exportMarkdown()
    let exportedLines = exported.split(separator: "\n", omittingEmptySubsequences: false)

    // Assert
    #expect(exportedLines.count == 3)
    #expect(Array(exportedLines[0].utf8) == Array(untouchedFirst.utf8))
    #expect(String(exportedLines[1]) == "Edit: 🚀")
    #expect(Array(exportedLines[2].utf8) == Array(untouchedLast.utf8))
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func emojiShortcodeTable_CustomDictionaryAndMerging_ResolvesOverridesAndCustomKeys() {
    // Arrange
    let custom = EmojiShortcodeTable(entries: ["Party_Parrot": "🦜"])
    let merged = EmojiShortcodeTable.standard.merging([
      "shipit": "🐿️",
      "SMILE": "🙂",
    ])
    let line = LineContent("go :shipit:")

    // Act
    let customLookup = custom.emoji(for: "party_parrot")
    let mergedAdded = merged.emoji(for: "SHIPIT")
    let mergedOverridden = merged.emoji(for: "smile")
    let mergedPreserved = merged.emoji(for: "rocket")
    let ruleResult = InputRules.inline(line, typedAt: line.length, emojiTable: merged)

    // Assert
    #expect(customLookup == "🦜")
    #expect(custom.emoji(for: "smile") == nil)
    #expect(mergedAdded == "🐿️")
    #expect(mergedOverridden == "🙂")
    #expect(mergedPreserved == "🚀")
    #expect(ruleResult?.content.string == "go 🐿️")
    #expect(ruleResult?.caretOffset == 3 + "🐿️".utf16.count)
  }

  private func type(_ model: EditorModel, _ text: String) {
    for character in text { model.insert(String(character)) }
  }
}
