import Foundation
import NotulaMarkdownKit
import Testing

@testable import NotulaKit

struct CompletionAndSessionCoverageTests {
  // MARK: - Properties

  private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0C, 0x01))
  private static let otherDocID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0C, 0x04))
  private static let adapters: [any AttachmentSyntaxAdapterProtocol] = [
    GFMAttachmentSyntaxAdapter(),
    ObsidianAttachmentSyntaxAdapter(),
  ]

  // MARK: - Tests

  @Test func match_EmptyTriggerList_ReturnsNil() {
    // Arrange
    let model = Self.model("@alice")

    // Act
    let match = EditorInlineCompletionOperations.match(for: [], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_EmptyPrefixTrigger_ReturnsNil() {
    // Arrange
    let model = Self.model("abc")
    let trigger = EditorInlineTrigger(prefix: "")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [trigger], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test(arguments: ["/", "@", "[[", "#"])
  func match_CaretRightAfterPrefix_ReturnsEmptyQuery(prefix: String) throws {
    // Arrange
    let model = Self.model(lines: [LineContent(prefix)])
    let triggers: [EditorInlineTrigger] = [.slashCommand, .mention, .wikiLink, .tag]

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: triggers, in: model, documentID: Self.docID))

    // Assert
    #expect(match.trigger.prefix == prefix)
    #expect(match.query.isEmpty)
    #expect(match.queryRange == prefix.utf16.count..<prefix.utf16.count)
    #expect(match.triggerRange == 0..<prefix.utf16.count)
  }

  @Test(arguments: [
    " ", "\t", "\u{3000}", "(", "[", "{", "\u{FF08}", "\u{300C}", "\u{300E}", "\u{3010}",
  ])
  func match_MentionAfterLeadingBoundaryUnit_Matches(boundary: String) {
    // Arrange
    let model = Self.model("x\(boundary)@bob")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(match?.query == "bob")
    #expect(match?.triggerRange == 2..<6)
  }

  @Test(arguments: ["a", "あ", ".", "-", "\u{00A0}", "😀", "@"])
  func match_MentionAfterNonBoundaryUnit_ReturnsNilOrOuterTrigger(previous: String) {
    // Arrange
    let model = Self.model("\(previous)@bob")
    let trigger = EditorInlineTrigger(prefix: "@", requiresLeadingBoundary: true)

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [trigger], in: model, documentID: Self.docID)

    // Assert
    #expect(match?.query != "bob")
  }

  @Test func match_WikiLinkAfterEmoji_MatchesWithoutBoundaryAndUTF16Ranges() throws {
    // Arrange
    let model = Self.model("😀[[note")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Assert
    #expect(match.triggerRange == 2..<8)
    #expect(match.queryRange == 4..<8)
    #expect(match.query == "note")
  }

  @Test func match_CaretInsideSurrogatePair_ClampsBeforePair() throws {
    // Arrange
    let model = Self.model("@😀")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.triggerRange == 0..<1)
    #expect(match.query.isEmpty)
    #expect(match.anchor.selectionEndOffset == 1)
  }

  @Test(arguments: ["😀", "👨‍👩‍👧", "🇯🇵", "e\u{0301}", "ｶﾞ", "𠮷野家", "あいう"])
  func match_QueryWithMultiUnitCharacters_PreservesQueryAndUTF16Offsets(query: String) throws {
    // Arrange
    let model = Self.model("@\(query)")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == query)
    #expect(match.queryRange == 1..<(1 + query.utf16.count))
    #expect(match.triggerRange == 0..<(1 + query.utf16.count))
  }

  @Test func match_CustomEmojiPrefix_MatchesSurrogatePrefix() throws {
    // Arrange
    let trigger = EditorInlineTrigger(prefix: "🙂")
    let model = Self.model("hi 🙂ab")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [trigger], in: model, documentID: Self.docID))

    // Assert
    #expect(match.triggerRange == 3..<7)
    #expect(match.queryRange == 5..<7)
    #expect(match.query == "ab")
  }

  @Test func match_CustomEmojiPrefixWithOtherEmojiSharingHighSurrogate_ReturnsNil() {
    // Arrange
    let trigger = EditorInlineTrigger(prefix: "😀")
    let model = Self.model("hi 😁ab")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [trigger], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test(arguments: [(3, "abc", true), (3, "abcd", false), (0, "", true), (0, "a", false)])
  func match_MaxQueryLengthBoundary_AcceptsOnlyUpToLimit(
    limit: Int, query: String, isExpected: Bool
  ) {
    // Arrange
    let trigger = EditorInlineTrigger(prefix: "@", maxQueryLength: limit)
    let model = Self.model("@\(query)")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [trigger], in: model, documentID: Self.docID)

    // Assert
    #expect((match != nil) == isExpected)
  }

  @Test(arguments: [(3, "abc", true), (3, "abcd", false)])
  func match_MaxQueryLengthForLineStartTrigger_AcceptsOnlyUpToLimit(
    limit: Int, query: String, isExpected: Bool
  ) {
    // Arrange
    let trigger = EditorInlineTrigger(
      prefix: "/", requiresLineStart: true, maxQueryLength: limit)
    let model = Self.model("/\(query)")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [trigger], in: model, documentID: Self.docID)

    // Assert
    #expect((match != nil) == isExpected)
  }

  @Test func trigger_NegativeMaxQueryLength_ClampsToZero() {
    // Arrange
    let trigger = EditorInlineTrigger(prefix: "@", maxQueryLength: -5)

    // Act
    let length = trigger.maxQueryLength

    // Assert
    #expect(length == 0)
  }

  @Test func trigger_PresetsAndDefaults_ExposeDocumentedConfiguration() {
    // Arrange
    let custom = EditorInlineTrigger(prefix: ":")

    // Act
    let presets = [
      EditorInlineTrigger.slashCommand, .mention, .wikiLink, .tag,
    ]

    // Assert
    #expect(presets.map(\.prefix) == ["/", "@", "[[", "#"])
    #expect(presets.map(\.requiresLineStart) == [true, false, false, false])
    #expect(presets.map(\.requiresLeadingBoundary) == [true, true, false, true])
    #expect(presets.map(\.allowsWhitespaceInQuery) == [false, false, true, false])
    #expect(presets.allSatisfy { !$0.allowsInsideCode && $0.maxQueryLength == 64 })
    #expect(custom.requiresLeadingBoundary)
    #expect(!custom.requiresLineStart)
    #expect(custom.prefixUTF16 == [0x3A])
    #expect(Set(presets).count == 4)
  }

  @Test(arguments: ["a\u{3000}b", "a\tb", "a b"])
  func match_WhitespaceInsideMentionQuery_ReturnsNil(query: String) {
    // Arrange
    let model = Self.model("@\(query)")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_WikiLinkWithIdeographicSpaceAndTab_AllowsWhitespace() throws {
    // Arrange
    let model = Self.model("[[日本\u{3000}語\tメモ")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "日本\u{3000}語\tメモ")
  }

  @Test func match_WikiLinkWithTrailingSpaceAtCaret_KeepsTrailingSpaceInQuery() throws {
    // Arrange
    let model = Self.model("[[abc ")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "abc ")
  }

  @Test func match_NearestWikiLinkOfTwo_WinsOverEarlierOne() throws {
    // Arrange
    let model = Self.model("[[first [[second")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "second")
    #expect(match.triggerRange == 8..<16)
  }

  @Test func match_AlreadyClosedWikiLinkFollowedByText_DoesNotMatchClosedLink() {
    // Arrange
    let model = Self.model("[[done]] and more")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.wikiLink], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_NewWikiLinkAfterClosedOne_MatchesOnlyTheOpenLink() throws {
    // Arrange
    let model = Self.model("[[done]] [[ne")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "ne")
  }

  @Test func match_SingleClosingBracketInWikiQuery_StillMatches() throws {
    // Arrange
    let model = Self.model("[[a]b")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "a]b")
  }

  @Test func match_CustomTriggerWithTerminator_StopsAtTheTerminator() {
    // Arrange
    let trigger = EditorInlineTrigger(
      prefix: "((", requiresLeadingBoundary: false, allowsWhitespaceInQuery: true,
      terminator: "))")
    let model = Self.model("((done)) more")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [trigger], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func inlineTrigger_Terminator_IsNormalizedAndPartOfEquality() {
    // Arrange
    let withoutTerminator = EditorInlineTrigger(prefix: "[[", terminator: nil)
    let emptyTerminator = EditorInlineTrigger(prefix: "[[", terminator: "")
    let closingTerminator = EditorInlineTrigger(prefix: "[[", terminator: "]]")

    // Act
    let presetTerminator = EditorInlineTrigger.wikiLink.terminator

    // Assert
    #expect(presetTerminator == "]]")
    #expect(emptyTerminator.terminator == nil)
    #expect(emptyTerminator == withoutTerminator)
    #expect(closingTerminator != withoutTerminator)
  }

  @Test(arguments: [true, false])
  func match_TwoTriggersWithDifferentQueryStart_ClosestWinsRegardlessOfOrder(
    isReversed: Bool
  ) throws {
    // Arrange
    let model = Self.model("#tag @user")
    let triggers: [EditorInlineTrigger] = isReversed ? [.tag, .mention] : [.mention, .tag]

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: triggers, in: model, documentID: Self.docID))

    // Assert
    #expect(match.trigger == .mention)
    #expect(match.query == "user")
  }

  @Test(arguments: [true, false])
  func match_SameQueryStartWithDifferentPrefixLength_LongestPrefixWinsRegardlessOfOrder(
    isReversed: Bool
  ) throws {
    // Arrange
    let single = EditorInlineTrigger(prefix: "[", requiresLeadingBoundary: false)
    let double = EditorInlineTrigger(prefix: "[[", requiresLeadingBoundary: false)
    let triggers = isReversed ? [double, single] : [single, double]
    let model = Self.model("x[[doc")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: triggers, in: model, documentID: Self.docID))

    // Assert
    #expect(match.trigger.prefix == "[[")
    #expect(match.triggerRange == 1..<6)
  }

  @Test func match_TagWhenMentionInEarlierWord_ReturnsTagOnly() throws {
    // Arrange
    let model = Self.model("@alice #todo")

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.mention, .tag], in: model, documentID: Self.docID))

    // Assert
    #expect(match.trigger == .tag)
    #expect(match.query == "todo")
  }

  @Test(arguments: [" /head", "a /head"])
  func match_SlashNotAtParagraphStart_ReturnsNil(source: String) {
    // Arrange
    let model = Self.model(source)

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.slashCommand], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test(arguments: ["- /cmd", "1. /cmd", "> /cmd", "# /cmd", "- [ ] /cmd"])
  func match_SlashInsideBlockContent_MatchesAtContentStart(source: String) throws {
    // Arrange
    let model = Self.model(source)

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "cmd")
    #expect(match.triggerRange == 0..<4)
  }

  @Test func match_SlashWithWhitespaceInQuery_ReturnsNil() {
    // Arrange
    let model = Self.model("/he llo")

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.slashCommand], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_CaretInSecondParagraph_ReportsThatParagraphAndRevision() throws {
    // Arrange
    let model = Self.model("first\n\nsecond @bo")
    model.setCaret(TextPosition(paragraph: 2, offset: 10))
    let paragraphID = model.document.paragraphs[2].id

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.paragraphIndex == 2)
    #expect(match.paragraphID == paragraphID)
    #expect(match.anchor.paragraphID == paragraphID)
    #expect(match.anchor.documentID == Self.docID)
    #expect(match.anchor.revision == model.revision)
    #expect(match.anchor.offset == 7)
    #expect(match.anchor.selectionEndParagraphID == paragraphID)
    #expect(match.anchor.selectionEndOffset == 10)
    #expect(!match.anchor.isComposingAtCapture)
    #expect(!match.anchor.isInCodeContext)
  }

  @Test func match_AfterDocumentEdit_AnchorCarriesNewRevision() throws {
    // Arrange
    let model = Self.model("@a")
    let before = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))
    model.insert("b")

    // Act
    let after = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(after.query == "ab")
    #expect(after.anchor.revision == model.revision)
    #expect(after.anchor.revision != before.anchor.revision)
  }

  @Test func match_CaretBeyondDocument_ClampsToEndOfLastParagraph() throws {
    // Arrange
    let model = Self.model("one\n\n@two")
    model.setCaret(TextPosition(paragraph: 99, offset: 99))

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.paragraphIndex == 2)
    #expect(match.query == "two")
  }

  @Test func match_CaretOffsetNegative_ClampsToParagraphStart() {
    // Arrange
    let model = Self.model("@alice")
    model.setCaret(TextPosition(paragraph: 0, offset: -4))

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_CaretBeforeTrigger_ReturnsNil() {
    // Arrange
    let model = Self.model("ab @alice")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_CaretInMiddleOfQuery_UsesTextBeforeCaretOnly() throws {
    // Arrange
    let model = Self.model("@alice")
    model.setCaret(TextPosition(paragraph: 0, offset: 3))

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "al")
    #expect(match.triggerRange == 0..<3)
  }

  @Test func match_AfterCancellingComposition_MatchesAgain() {
    // Arrange
    let model = Self.model("@a")
    model.setMarked("い", selected: 1..<1)
    let duringComposition = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)
    model.cancelComposition()

    // Act
    let afterCancel = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(duringComposition == nil)
    #expect(afterCancel?.query == "a")
  }

  @Test func match_AfterCollapsingSelectionToCaret_MatchesAgain() {
    // Arrange
    let model = Self.model("@alice")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0), head: TextPosition(paragraph: 0, offset: 6))
    let withSelection = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)
    model.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    let collapsed = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(withSelection == nil)
    #expect(collapsed?.query == "alice")
  }

  @Test(arguments: [
    BlockKind.rule,
    BlockKind.fence(marker: "```"),
    BlockKind.tableDelimiter(alignments: [.none]),
    BlockKind.alert(.note),
  ])
  func match_DisallowedBlockKind_ReturnsNilEvenWhenTriggerAllowsCode(kind: BlockKind) {
    // Arrange
    let model = Self.model(lines: [LineContent("@abc", block: BlockStyle(kind: kind))])
    let trigger = EditorInlineTrigger(prefix: "@", allowsInsideCode: true)

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [trigger], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test(arguments: [
    BlockKind.heading(level: 2),
    BlockKind.bullet(marker: 0x2D, task: nil),
    BlockKind.ordered(number: 1, delimiter: 0x2E, task: nil),
  ])
  func match_AllowedBlockKind_Matches(kind: BlockKind) {
    // Arrange
    let model = Self.model(lines: [LineContent("see @abc", block: BlockStyle(kind: kind))])

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(match?.query == "abc")
  }

  @Test func match_CodeBlockLineWithCodeAllowedTrigger_MarksAnchorAsCodeContext() throws {
    // Arrange
    let model = Self.model(lines: [LineContent("x @abc", block: BlockStyle(kind: .code))])
    let trigger = EditorInlineTrigger(prefix: "@", allowsInsideCode: true)

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [trigger], in: model, documentID: Self.docID))

    // Assert
    #expect(match.anchor.isInCodeContext)
    #expect(match.query == "abc")
  }

  @Test(arguments: [true, false])
  func match_LiteralContextParagraph_FollowsAllowsInsideCode(allowsInsideCode: Bool) {
    // Arrange
    let content = LineContent(
      rawText: Array("see @abc".utf16), rawSpans: [], block: .paragraph, original: nil,
      literalContext: .continuing)
    let model = Self.model(lines: [content])
    let trigger = EditorInlineTrigger(prefix: "@", allowsInsideCode: allowsInsideCode)

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [trigger], in: model, documentID: Self.docID)

    // Assert
    #expect((match != nil) == allowsInsideCode)
    #expect(match?.anchor.isInCodeContext == (allowsInsideCode ? true : nil))
  }

  @Test func match_PendingCodeStyleAtCaret_ReturnsNilUnlessCodeAllowed() throws {
    // Arrange
    let model = Self.model("see @abc")
    model.toggle(.code)
    let allowing = EditorInlineTrigger(prefix: "@", allowsInsideCode: true)

    // Act
    let disallowed = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)
    let allowed = try #require(
      EditorInlineCompletionOperations.match(for: [allowing], in: model, documentID: Self.docID))

    // Assert
    #expect(disallowed == nil)
    #expect(allowed.anchor.isInCodeContext)
  }

  @Test func match_CodeSpanEndingBeforeTrigger_DoesNotCountAsCodeContext() throws {
    // Arrange
    let model = Self.model(lines: [
      LineContent("code @abc", spans: [InlineSpan(0..<4, .code)])
    ])

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "abc")
    #expect(!match.anchor.isInCodeContext)
  }

  @Test func match_CodeSpanStartingAfterCaret_DoesNotCountAsCodeContext() throws {
    // Arrange
    let model = Self.model(lines: [
      LineContent("see @acode", spans: [InlineSpan(6..<10, .code)])
    ])
    model.setCaret(TextPosition(paragraph: 0, offset: 6))

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "a")
    #expect(!match.anchor.isInCodeContext)
  }

  @Test func match_CaretAtEndOfCodeSpanContainingTrigger_ReturnsNil() {
    // Arrange
    let model = Self.model(lines: [
      LineContent("see @abc", spans: [InlineSpan(4..<8, .code)])
    ])

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_TableHeaderCellWithMention_MatchesWithinCell() throws {
    // Arrange
    let model = Self.model("| A @x | B |\n| --- | --- |\n| 1 | 2 |")
    let cellEnd = Self.cellRanges(in: model, paragraph: 0)[0].upperBound
    model.setCaret(TextPosition(paragraph: 0, offset: cellEnd))

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "x")
    #expect(match.paragraphIndex == 0)
  }

  @Test func match_TableCellStartMention_MatchesWithoutLeadingBoundary() throws {
    // Arrange
    let model = Self.model("| A | B |\n| --- | --- |\n| 1 | @2 |")
    let secondCell = Self.cellRanges(in: model, paragraph: 2)[1]
    model.setCaret(TextPosition(paragraph: 2, offset: secondCell.upperBound))

    // Act
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.mention], in: model, documentID: Self.docID))

    // Assert
    #expect(match.query == "2")
    #expect(match.triggerRange.lowerBound >= secondCell.lowerBound)
  }

  @Test func match_WikiLinkOpenedInPreviousCell_DoesNotCrossCellBoundary() {
    // Arrange
    let model = Self.model("| A | B |\n| --- | --- |\n| [[open | text |")
    let secondCell = Self.cellRanges(in: model, paragraph: 2)[1]
    model.setCaret(TextPosition(paragraph: 2, offset: secondCell.upperBound))

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.wikiLink], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_CaretInFirstCellWhenSecondCellHasTrigger_ReturnsNil() {
    // Arrange
    let model = Self.model("| A | B |\n| --- | --- |\n| 1 | @2 |")
    let firstCell = Self.cellRanges(in: model, paragraph: 2)[0]
    model.setCaret(TextPosition(paragraph: 2, offset: firstCell.upperBound))

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.mention], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func match_TableDelimiterRow_ReturnsNil() {
    // Arrange
    let model = Self.model("| A | B |\n| --- | --- |\n| 1 | 2 |")
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let match = EditorInlineCompletionOperations.match(
      for: [.slashCommand, .mention, .tag], in: model, documentID: Self.docID)

    // Assert
    #expect(match == nil)
  }

  @Test func apply_CancelledPayload_RejectsWithNoChangeAndLeavesDocument() throws {
    // Arrange
    let model = Self.model("@ali")
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .cancelled, replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.noChange))
    #expect(model.document.exportMarkdown() == "@ali")
  }

  @Test(arguments: [
    EditorInsertionPayload.text(""),
    EditorInsertionPayload.markdown(""),
    EditorInsertionPayload.declined(fallbackPlainText: nil),
    EditorInsertionPayload.declined(fallbackPlainText: ""),
    EditorInsertionPayload.items([]),
  ])
  func apply_EmptyPayload_RejectsWithNoChange(payload: EditorInsertionPayload) throws {
    // Arrange
    let model = Self.model("@ali")
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      payload, replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.noChange))
    #expect(model.document.exportMarkdown() == "@ali")
  }

  @Test func apply_LinkWithEmptyURL_RejectsWithInvalidRange() throws {
    // Arrange
    let model = Self.model("@ali")
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .link(title: "Alice", url: ""), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.invalidRange))
    #expect(model.document.exportMarkdown() == "@ali")
  }

  @Test func apply_DeclinedWithFallback_InsertsFallbackInPlaceOfTrigger() throws {
    // Arrange
    let model = Self.model("Hi @ali there")
    model.setCaret(TextPosition(paragraph: 0, offset: 7))
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .declined(fallbackPlainText: "@ali"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.exportMarkdown() == "Hi @ali there")
  }

  @Test func apply_TextMidParagraph_ReplacesTriggerAndQueryAndMovesCaretAfterInsertion() throws {
    // Arrange
    let model = Self.model("Hello @ali world")
    model.setCaret(TextPosition(paragraph: 0, offset: 10))
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("@alice"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.exportMarkdown() == "Hello @alice world")
    #expect(model.caret == TextPosition(paragraph: 0, offset: 12))
    #expect(model.selection == nil)
  }

  @Test func apply_JapaneseAndEmojiText_ReplacesWithoutSplittingSurrogates() throws {
    // Arrange
    let model = Self.model("😀 @名前")
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("@田中👨‍👩‍👧"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.exportMarkdown() == "😀 @田中👨‍👩‍👧")
  }

  @Test func apply_ReplacementWithEmptyQuery_RemovesOnlyTriggerPrefix() throws {
    // Arrange
    let model = Self.model("see @")
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("[bob]"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.exportMarkdown() == "see [bob]")
  }

  @Test func apply_WikiLinkWithWhitespaceQuery_ReplacesWholeTriggerSpan() throws {
    // Arrange
    let model = Self.model("See [[My No")
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [.wikiLink], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("[[My Note]]"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.exportMarkdown() == "See [[My Note]]")
  }

  @Test func apply_MarkdownPayloadWithMultipleParagraphs_UndoesInSingleStep() throws {
    // Arrange
    let model = Self.model("intro\n\n/ta")
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .markdown("- one\n- two"), replacing: match, in: model, documentID: Self.docID)
    let applied = model.document.exportMarkdown()
    model.undo()
    let undone = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(applied.contains("- one") && applied.contains("- two"))
    #expect(!applied.contains("/ta"))
    #expect(undone == "intro\n\n/ta")
  }

  @Test func apply_InsideTableCell_ReplacesOnlyTheCellContent() throws {
    // Arrange
    let model = Self.model("| A | B |\n| --- | --- |\n| 1 | @2 |")
    let secondCell = Self.cellRanges(in: model, paragraph: 2)[1]
    model.setCaret(TextPosition(paragraph: 2, offset: secondCell.upperBound))
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("@bob"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.exportMarkdown().hasSuffix("| 1 | @bob |"))
  }

  @Test func apply_WhileComposing_RejectsAsComposingAndKeepsMarkedText() throws {
    // Arrange
    let model = Self.model("@ali")
    let match = try Self.requireMatch(in: model)
    model.setMarked("い", selected: 1..<1)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("@alice"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.composing))
    #expect(model.marked != nil)
  }

  @Test func apply_AnchorCapturedWhileComposingFlag_RejectsAsComposing() throws {
    // Arrange
    let model = Self.model("@ali")
    var match = try Self.requireMatch(in: model)
    match = EditorInlineCompletionMatch(
      trigger: match.trigger,
      paragraphIndex: match.paragraphIndex,
      paragraphID: match.paragraphID,
      triggerRange: match.triggerRange,
      queryRange: match.queryRange,
      query: match.query,
      anchor: EditorInsertionAnchor(
        documentID: Self.docID, paragraphID: match.paragraphID, offset: 0,
        revision: model.revision, isComposingAtCapture: true))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("x"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.composing))
  }

  @Test func apply_ParagraphRemovedAfterMatch_RejectsAsInvalidRangeOrStale() throws {
    // Arrange
    let model = Self.model("keep\n\n@ali")
    model.setCaret(TextPosition(paragraph: 2, offset: 4))
    let match = try Self.requireMatch(in: model)
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0), head: TextPosition(paragraph: 2, offset: 4))
    model.deleteBackward()
    model.deleteBackward()

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("@alice"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.invalidRange) || outcome == .rejected(.staleRevision))
  }

  @Test func apply_BogusParagraphIDWithCurrentRevision_RejectsAsInvalidRange() {
    // Arrange
    let model = Self.model("@ali")
    let match = EditorInlineCompletionMatch(
      trigger: .mention,
      paragraphIndex: 0,
      paragraphID: 9_999,
      triggerRange: 0..<4,
      queryRange: 1..<4,
      query: "ali",
      anchor: EditorInsertionAnchor(
        documentID: Self.docID, paragraphID: 9_999, offset: 0, selectionEndParagraphID: 9_999,
        selectionEndOffset: 4, revision: model.revision))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("x"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.invalidRange))
    #expect(model.document.exportMarkdown() == "@ali")
  }

  @Test func apply_ReadOnlyWithStaleMatchAndOtherDocument_RejectsAsReadOnly() throws {
    // Arrange
    let model = Self.model("@ali")
    let match = try Self.requireMatch(in: model)
    model.insert("z")

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .cancelled, replacing: match, in: model, documentID: Self.otherDocID, isReadOnly: true)

    // Assert
    #expect(outcome == .rejected(.readOnly))
  }

  @Test func apply_AfterCaretMoveOnly_StillAppliesBecauseRevisionUnchanged() throws {
    // Arrange
    let model = Self.model("@ali and more")
    model.setCaret(TextPosition(paragraph: 0, offset: 4))
    let match = try Self.requireMatch(in: model)
    model.setCaret(TextPosition(paragraph: 0, offset: 13))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .text("@alice"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.exportMarkdown() == "@alice and more")
  }

  @Test func apply_RedoAfterUndo_RestoresReplacementInOneStep() throws {
    // Arrange
    let model = Self.model("Hello @ali world")
    model.setCaret(TextPosition(paragraph: 0, offset: 10))
    let match = try Self.requireMatch(in: model)
    EditorInlineCompletionOperations.apply(
      .text("@alice"), replacing: match, in: model, documentID: Self.docID)

    // Act
    model.undo()
    let undone = model.document.exportMarkdown()
    model.redo()
    let redone = model.document.exportMarkdown()
    model.undo()
    let undoneAgain = model.document.exportMarkdown()

    // Assert
    #expect(undone == "Hello @ali world")
    #expect(redone == "Hello @alice world")
    #expect(undoneAgain == "Hello @ali world")
  }

  @Test func apply_AttachmentWithAdapters_ReplacesTriggerWithAttachmentBlockAndUndoesInOneStep()
    throws
  {
    // Arrange
    let model = Self.model("/im")
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .attachment(source: "![[photo.png]]"), replacing: match, in: model, documentID: Self.docID,
      adapters: Self.adapters)
    let kinds = model.document.paragraphs.map { $0.content.block.kind }
    model.undo()
    let undone = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(kinds.contains { $0.isAttachment })
    #expect(undone == "/im")
  }

  @Test func apply_AttachmentWithoutAdapters_RejectsAsUnsupportedContextAndKeepsDocument() throws {
    // Arrange
    let model = Self.model("/im")
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .attachment(source: "![[photo.png]]"), replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.exportMarkdown() == "/im")
  }

  @Test func apply_AttachmentWithUnparsableSource_RejectsAsUnsupportedContext() throws {
    // Arrange
    let model = Self.model("/im")
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .attachment(source: "not an attachment"), replacing: match, in: model,
      documentID: Self.docID, adapters: Self.adapters)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.exportMarkdown() == "/im")
  }

  @Test func apply_AttachmentInsideCodeBlock_RejectsAsUnsupportedContext() throws {
    // Arrange
    let model = Self.model(lines: [LineContent("@im", block: BlockStyle(kind: .code))])
    let trigger = EditorInlineTrigger(prefix: "@", allowsInsideCode: true)
    let match = try #require(
      EditorInlineCompletionOperations.match(for: [trigger], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .attachment(source: "![[photo.png]]"), replacing: match, in: model, documentID: Self.docID,
      adapters: Self.adapters)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.paragraphs[0].content.block.kind == .code)
  }

  @Test func apply_AttachmentInsideTableCell_RejectsAsUnsupportedContext() throws {
    // Arrange
    let model = Self.model("| A | B |\n| --- | --- |\n| 1 | @2 |")
    let secondCell = Self.cellRanges(in: model, paragraph: 2)[1]
    model.setCaret(TextPosition(paragraph: 2, offset: secondCell.upperBound))
    let match = try Self.requireMatch(in: model)

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .attachment(source: "![[photo.png]]"), replacing: match, in: model, documentID: Self.docID,
      adapters: Self.adapters)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.paragraphs[2].content.block.kind == .tableRow)
  }

  @Test func apply_ItemsOfTwoAttachments_InsertsBothInSingleUndoStep() throws {
    // Arrange
    let model = Self.model("/im")
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .items([.attachment(source: "![[a.png]]"), .attachment(source: "![[b.png]]")]),
      replacing: match, in: model, documentID: Self.docID, adapters: Self.adapters)
    let attachmentCount = model.document.paragraphs.filter { $0.content.block.kind.isAttachment }
      .count
    model.undo()
    let undone = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(attachmentCount == 2)
    #expect(undone == "/im")
  }

  @Test func apply_ItemsWithUnparsableAttachmentLast_RejectsWithoutPartialInsertion() throws {
    // Arrange
    let model = Self.model("/im")
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .items([.text("lead"), .attachment(source: "broken")]),
      replacing: match, in: model, documentID: Self.docID, adapters: Self.adapters)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.exportMarkdown() == "/im")
  }

  @Test func apply_ItemsWithAttachmentFirstWithoutAdapters_RejectsAsUnsupportedContext() throws {
    // Arrange
    let model = Self.model("/im")
    let match = try #require(
      EditorInlineCompletionOperations.match(
        for: [.slashCommand], in: model, documentID: Self.docID))

    // Act
    let outcome = EditorInlineCompletionOperations.apply(
      .items([.attachment(source: "![[a.png]]")]),
      replacing: match, in: model, documentID: Self.docID)

    // Assert
    #expect(outcome == .rejected(.unsupportedContext))
    #expect(model.document.exportMarkdown() == "/im")
  }

  // MARK: - Private methods

  private static func model(_ markdown: String) -> EditorModel {
    let model = EditorModel(markdown: markdown)
    let last = model.document.count - 1
    model.setCaret(TextPosition(paragraph: last, offset: model.document.paragraphs[last].length))
    return model
  }

  private static func model(lines: [LineContent]) -> EditorModel {
    let model = EditorModel(
      document: NoteDocument(contents: lines),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let last = model.document.count - 1
    model.setCaret(TextPosition(paragraph: last, offset: model.document.paragraphs[last].length))
    return model
  }

  private static func cellRanges(in model: EditorModel, paragraph: Int) -> [Range<Int>] {
    TableCellLayout.cellRanges(model.document.paragraphs[paragraph].content.text)
  }

  private static func requireMatch(in model: EditorModel) throws -> EditorInlineCompletionMatch {
    try #require(
      EditorInlineCompletionOperations.match(
        for: [.mention], in: model, documentID: Self.docID))
  }
}
