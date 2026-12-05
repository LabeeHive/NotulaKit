import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct TrailingSpaceAndInputRuleTests {
  @Test(arguments: [2, 3, 4])
  func insertPlainText_TrailingSpacesIntoEmptyParagraph_PreservesSpacesAcrossReloadAndUndoRedo(
    spaceCount: Int
  ) {
    // Arrange
    let trailing = String(repeating: " ", count: spaceCount)
    let pasted = "a\(trailing)\nb"
    let model = EditorModel(markdown: "")

    // Act
    model.insertPlainText(pasted)
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.selectAll()
    let copiedAfterReload = reloaded.selectedPlainText()

    model.undo()
    model.redo()
    let exportedAfterRedo = model.document.exportMarkdown()
    let reloadedAfterRedo = EditorModel(markdown: exportedAfterRedo)
    reloadedAfterRedo.selectAll()
    let copiedAfterRedoReload = reloadedAfterRedo.selectedPlainText()

    // Assert
    #expect(reloaded.document.paragraphs.count == 2)
    #expect(reloaded.document.paragraphs[0].content.string == "a\(trailing)")
    #expect(reloaded.document.paragraphs[0].content.block.hardBreak == .none)
    #expect(reloaded.document.paragraphs[1].content.string == "b")
    #expect(copiedAfterReload == pasted)
    #expect(copiedAfterRedoReload == pasted)
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func insertPlainText_TrailingSpacesMidline_PreservesSpacesAcrossReload() {
    // Arrange
    let model = EditorModel(markdown: "xy")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    model.insertPlainText("a   \nb")
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.selectAll()

    // Assert
    #expect(reloaded.document.paragraphs.count == 2)
    #expect(reloaded.document.paragraphs[0].content.string == "xa   ")
    #expect(reloaded.document.paragraphs[0].content.block.hardBreak == .none)
    #expect(reloaded.document.paragraphs[1].content.string == "by")
    #expect(reloaded.selectedPlainText() == "xa   \nby")
  }

  @Test func insertPlainText_TrailingSpacesReplacingMultiParagraphSelection_PreservesSpaces() {
    // Arrange
    let model = EditorModel(markdown: "前旧\n旧後")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 1, offset: 1))

    // Act
    model.insertPlainText("a    \nb")
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.selectAll()

    model.undo()
    model.redo()
    let reloadedAfterRedo = EditorModel(markdown: model.document.exportMarkdown())
    reloadedAfterRedo.selectAll()

    // Assert
    #expect(reloaded.document.paragraphs[0].content.string == "前a    ")
    #expect(reloaded.document.paragraphs[0].content.block.hardBreak == .none)
    #expect(reloaded.document.paragraphs[1].content.string == "b後")
    #expect(reloaded.selectedPlainText() == "前a    \nb後")
    #expect(reloadedAfterRedo.selectedPlainText() == "前a    \nb後")
  }

  @Test(arguments: [2, 3, 4])
  func insertPlainText_SpacesOnlyLineFollowedByParagraph_PreservesExactSpacesAcrossReload(
    spaceCount: Int
  ) {
    // Arrange
    let spaces = String(repeating: " ", count: spaceCount)
    let pasted = "\(spaces)\nb"
    let model = EditorModel(markdown: "")

    // Act
    model.insertPlainText(pasted)
    let exported = model.document.exportMarkdown()
    let reloaded = EditorModel(markdown: exported)
    reloaded.selectAll()

    // Assert
    #expect(reloaded.document.paragraphs[0].content.string == spaces)
    #expect(reloaded.document.paragraphs[0].content.block.hardBreak == .none)
    #expect(reloaded.selectedPlainText() == pasted)
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func export_StyledLineWithLiteralTrailingSpaces_PreservesSpacesAndSpans() {
    // Arrange
    let lines = [
      LineContent("a  ", spans: [InlineSpan(0..<1, .bold)]),
      LineContent("b"),
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)
    let reloaded = MarkdownCodec.importMarkdown(exported).lines

    // Assert
    #expect(reloaded.count == 2)
    #expect(reloaded[0].string == "a  ")
    #expect(reloaded[0].spans == [InlineSpan(0..<1, .bold)])
    #expect(reloaded[0].block.hardBreak == .none)
    #expect(RoundTrip.problems(model: lines, exported: exported).isEmpty)
  }

  @Test func linkify_MailtoAutolink_DoesNotDuplicateMailtoScheme() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.insert("mailto:user@example.com")
    model.insert(" ")
    let content = model.document.paragraphs[0].content
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(content.string == "mailto:user@example.com ")
    #expect(content.spans == [InlineSpan(0..<23, .link("mailto:user@example.com"))])
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func linkify_XmppAutolink_PreservesXmppScheme() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.insert("xmpp:user@example.com/res")
    model.insert(" ")
    let content = model.document.paragraphs[0].content
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(content.string == "xmpp:user@example.com/res ")
    #expect(content.spans == [InlineSpan(0..<25, .link("xmpp:user@example.com/res"))])
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func linkify_PlainEmailAutolink_AddsMailtoScheme() {
    // Arrange
    let model = EditorModel(markdown: "")

    // Act
    model.insert("user@example.com")
    model.insert(" ")
    let content = model.document.paragraphs[0].content

    // Assert
    #expect(content.string == "user@example.com ")
    #expect(content.spans == [InlineSpan(0..<16, .link("mailto:user@example.com"))])
  }

  @Test func pending_MailtoAndXmppAutolinks_UseParsedURL() {
    // Arrange
    let mailtoLine = LineContent("mailto:user@example.com")
    let xmppLine = LineContent("xmpp:user@example.com/res")

    // Act
    let mailtoResult = InputRules.pending(mailtoLine, at: mailtoLine.length)
    let xmppResult = InputRules.pending(xmppLine, at: xmppLine.length)

    // Assert
    #expect(
      mailtoResult?.content.spans == [InlineSpan(0..<23, .link("mailto:user@example.com"))])
    #expect(
      xmppResult?.content.spans == [InlineSpan(0..<25, .link("xmpp:user@example.com/res"))])
  }

  @Test(arguments: ["-1. ", "+1. ", "0000000001. "])
  func blockPrefix_InvalidOrderedListNumber_ReturnsNil(text: String) {
    // Arrange
    let line = LineContent(text)

    // Act
    let result = InputRules.blockPrefix(line, caret: line.length)

    // Assert
    #expect(result == nil)
  }

  @Test func blockPrefix_NineDigitOrderedListNumber_ConvertsToOrderedList() throws {
    // Arrange
    let line = LineContent("123456789. ")

    // Act
    let result = try #require(InputRules.blockPrefix(line, caret: line.length))

    // Assert
    #expect(
      result.content.block.kind == .ordered(number: 123_456_789, delimiter: 0x2E, task: nil))
    #expect(result.content.string.isEmpty)
    #expect(result.caretOffset == 0)
  }

  @Test(arguments: [
    ("*a*😀", InlineStyle.italic),
    ("_a_😀", InlineStyle.italic),
    ("~~a~~😀", InlineStyle.strike),
  ])
  func inline_SurrogatePairAfterClosingDelimiter_AppliesFormattingAndKeepsEmoji(
    text: String, style: InlineStyle
  ) throws {
    // Arrange
    let line = LineContent(text)

    // Act
    let result = try #require(InputRules.inline(line, typedAt: line.length))

    // Assert
    #expect(result.content.string == "a😀")
    #expect(result.content.spans == [InlineSpan(0..<1, style)])
    #expect(result.caretOffset == "a😀".utf16.count)
  }

  @Test(arguments: [
    ("*a*", InlineStyle.italic),
    ("_a_", InlineStyle.italic),
    ("~~a~~", InlineStyle.strike),
  ])
  func insert_SurrogatePairAfterClosingDelimiter_AppliesFormattingAndKeepsEmoji(
    prefix: String, style: InlineStyle
  ) {
    // Arrange
    let model = EditorModel(markdown: "")
    model.insert(prefix)

    // Act
    model.insert("😀")
    let content = model.document.paragraphs[0].content

    // Assert
    #expect(content.string == "a😀")
    #expect(content.spans == [InlineSpan(0..<1, style)])
    #expect(model.caret == TextPosition(paragraph: 0, offset: "a😀".utf16.count))
  }
}
