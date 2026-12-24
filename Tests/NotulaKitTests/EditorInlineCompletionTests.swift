import Foundation
import Testing

@testable import NotulaKit

struct EditorInlineCompletionTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0E, 0x01))
  private static let otherDocID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0E, 0x02))

  // MARK: - Tests

  @Test func match_SlashMentionWikiLinkAndBoundaryRules_ResolvesExpectedTriggerAndQuery() throws {
    // Arrange
    let triggers: [EditorInlineTrigger] = [.slashCommand, .mention, .wikiLink, .tag]

    let slashStart = EditorModel(markdown: "/head")
    slashStart.setCaret(TextPosition(paragraph: 0, offset: 5))

    let slashMidLine = EditorModel(markdown: "hello /head")
    slashMidLine.setCaret(TextPosition(paragraph: 0, offset: 11))

    let mentionValid = EditorModel(markdown: "Hi (@alice")
    mentionValid.setCaret(TextPosition(paragraph: 0, offset: 10))

    let emailNoBoundary = EditorModel(markdown: "user@example")
    emailNoBoundary.setCaret(TextPosition(paragraph: 0, offset: 12))

    let wikiWithSpace = EditorModel(markdown: "See [[My Note")
    wikiWithSpace.setCaret(TextPosition(paragraph: 0, offset: 13))

    let mentionWithSpace = EditorModel(markdown: "Hi @alice bob")
    mentionWithSpace.setCaret(TextPosition(paragraph: 0, offset: 13))

    let tieTriggers = [
      EditorInlineTrigger(prefix: "[", requiresLeadingBoundary: false),
      EditorInlineTrigger(prefix: "[[", requiresLeadingBoundary: false),
    ]
    let doubleBracket = EditorModel(markdown: "[[doc")
    doubleBracket.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    let slashMatch = try #require(
      EditorInlineCompletionOperations.match(for: triggers, in: slashStart, documentID: Self.docID))
    let slashMidMatch = EditorInlineCompletionOperations.match(
      for: triggers, in: slashMidLine, documentID: Self.docID)
    let mentionMatch = try #require(
      EditorInlineCompletionOperations.match(
        for: triggers, in: mentionValid, documentID: Self.docID))
    let emailMatch = EditorInlineCompletionOperations.match(
      for: triggers, in: emailNoBoundary, documentID: Self.docID)
    let wikiMatch = try #require(
      EditorInlineCompletionOperations.match(
        for: triggers, in: wikiWithSpace, documentID: Self.docID))
    let mentionSpaceMatch = EditorInlineCompletionOperations.match(
      for: triggers, in: mentionWithSpace, documentID: Self.docID)
    let longestPrefixMatch = try #require(
      EditorInlineCompletionOperations.match(
        for: tieTriggers, in: doubleBracket, documentID: Self.docID))

    // Assert
    #expect(slashMatch.trigger == .slashCommand)
    #expect(slashMatch.triggerRange == 0..<5)
    #expect(slashMatch.queryRange == 1..<5)
    #expect(slashMatch.query == "head")
    #expect(slashMidMatch == nil)
    #expect(mentionMatch.trigger == .mention)
    #expect(mentionMatch.triggerRange == 4..<10)
    #expect(mentionMatch.query == "alice")
    #expect(emailMatch == nil)
    #expect(wikiMatch.trigger == .wikiLink)
    #expect(wikiMatch.query == "My Note")
    #expect(mentionSpaceMatch == nil)
    #expect(longestPrefixMatch.trigger.prefix == "[[")
    #expect(longestPrefixMatch.query == "doc")
  }

  @Test func match_IMECodeBlocksTablesSurrogatesAndMaxLength_RespectsSafetyGuards() throws {
    // Arrange
    let codeModel = EditorModel(markdown: "```swift\n@var\n```")
    codeModel.setCaret(TextPosition(paragraph: 1, offset: 4))

    let tableModel = EditorModel(markdown: "| A | B |\n| --- | --- |\n| @col0 | /col1 |")
    let col1End = tableModel.document.paragraphs[2].length
    tableModel.setCaret(TextPosition(paragraph: 2, offset: col1End))

    let tableCol1NoTrigger = EditorModel(markdown: "| A | B |\n| --- | --- |\n| @col0 | plain |")
    tableCol1NoTrigger.setCaret(
      TextPosition(paragraph: 2, offset: tableCol1NoTrigger.document.paragraphs[2].length))

    let emojiModel = EditorModel(markdown: "😀 @名前")
    emojiModel.setCaret(
      TextPosition(paragraph: 0, offset: emojiModel.document.paragraphs[0].length))

    let shortTrigger = EditorInlineTrigger(prefix: "@", maxQueryLength: 3)
    let longQueryModel = EditorModel(markdown: "@abcd")
    longQueryModel.setCaret(TextPosition(paragraph: 0, offset: 5))

    let imeModel = EditorModel(markdown: "@a")
    imeModel.setCaret(TextPosition(paragraph: 0, offset: 2))
    imeModel.setMarked("い", selected: 1..<1)

    let selModel = EditorModel(markdown: "@alice")
    selModel.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 6))

    let inlineCodeModel = EditorModel(
      document: NoteDocument(contents: [
        LineContent("see @alice", spans: [InlineSpan(4..<10, .code)])
      ]),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    inlineCodeModel.setCaret(TextPosition(paragraph: 0, offset: 10))

    let alertModel = EditorModel(
      document: NoteDocument(contents: [
        LineContent("@note", block: BlockStyle(kind: .alert(.note), quote: 1)),
        LineContent("body", block: BlockStyle(kind: .paragraph, quote: 1)),
      ]),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    alertModel.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    let codeDisallowed = EditorInlineCompletionOperations.match(
      for: [.mention], in: codeModel, documentID: Self.docID)
    let codeAllowed = EditorInlineCompletionOperations.match(
      for: [EditorInlineTrigger(prefix: "@", allowsInsideCode: true)],
      in: codeModel,
      documentID: Self.docID)
    let inlineCodeDisallowed = EditorInlineCompletionOperations.match(
      for: [.mention], in: inlineCodeModel, documentID: Self.docID)
    let inlineCodeAllowed = EditorInlineCompletionOperations.match(
      for: [EditorInlineTrigger(prefix: "@", allowsInsideCode: true)],
      in: inlineCodeModel,
      documentID: Self.docID)
    let alertDisallowed = EditorInlineCompletionOperations.match(
      for: [.mention], in: alertModel, documentID: Self.docID)
    let slashInTableCellStart = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: tableModel, documentID: Self.docID))
    let bleedAcrossTableCells = EditorInlineCompletionOperations.match(
      for: [.mention], in: tableCol1NoTrigger, documentID: Self.docID)
    let emojiMatch = try #require(
      EditorInlineCompletionOperations.match(
        for: [.mention], in: emojiModel, documentID: Self.docID))
    let tooLongMatch = EditorInlineCompletionOperations.match(
      for: [shortTrigger], in: longQueryModel, documentID: Self.docID)
    let imeMatch = EditorInlineCompletionOperations.match(
      for: [.mention], in: imeModel, documentID: Self.docID)
    let selectionMatch = EditorInlineCompletionOperations.match(
      for: [.mention], in: selModel, documentID: Self.docID)

    // Assert
    #expect(codeDisallowed == nil)
    #expect(codeAllowed?.query == "var")
    #expect(inlineCodeDisallowed == nil)
    #expect(inlineCodeAllowed?.query == "alice")
    #expect(inlineCodeAllowed?.anchor.isInCodeContext == true)
    #expect(alertDisallowed == nil)
    #expect(slashInTableCellStart.query == "col1")
    #expect(bleedAcrossTableCells == nil)
    #expect(emojiMatch.triggerRange == 3..<6)
    #expect(emojiMatch.query == "名前")
    #expect(tooLongMatch == nil)
    #expect(imeMatch == nil)
    #expect(selectionMatch == nil)
  }

  @Test func apply_ValidStaleWrongDocAndReadOnly_ReplacesAtomicallyWithSingleUndoRedo() throws {
    // Arrange
    let source = "Hello @ali world"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 10))
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Act
    let readOnlyOutcome = EditorInlineCompletionOperations.apply(
      .text("@alice"), replacing: match, in: model, documentID: Self.docID, isReadOnly: true)
    let wrongDocOutcome = EditorInlineCompletionOperations.apply(
      .text("@alice"), replacing: match, in: model, documentID: Self.otherDocID)
    let appliedOutcome = EditorInlineCompletionOperations.apply(
      .link(title: "@Alice", url: "https://example.com/alice"),
      replacing: match,
      in: model,
      documentID: Self.docID)
    let afterApply = model.document.exportMarkdown()
    let staleOutcome = EditorInlineCompletionOperations.apply(
      .text("stale"), replacing: match, in: model, documentID: Self.docID)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(wrongDocOutcome == .rejected(.inactiveDocument))
    #expect(appliedOutcome == .applied)
    #expect(afterApply == "Hello [@Alice](https://example.com/alice) world")
    #expect(staleOutcome == .rejected(.staleRevision))
    #expect(afterUndo == source)
    #expect(afterRedo == afterApply)
  }
}
