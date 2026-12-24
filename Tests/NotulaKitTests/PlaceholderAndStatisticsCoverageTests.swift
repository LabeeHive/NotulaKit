import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit

struct PlaceholderAndStatisticsCoverageTests {
  // MARK: - Nested types

  struct ShapeCase: Sendable {
    let markdown: String
    let paragraphs: Int
    let nonEmpty: Int
    let words: Int
  }

  // MARK: - Tests

  @Test(
    arguments: [
      ("", true),
      ("\u{FEFF}", true),
      ("\n", false),
      ("\r\n", false),
      ("   ", false),
      ("# ", false),
      ("> ", false),
      ("- ", false),
      ("text", false),
    ] as [(String, Bool)])
  func placeholder_DocumentShape_ShowsOnlyForSingleEmptyParagraph(markdown: String, expected: Bool)
  {
    // Arrange
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.placeholder = "Write a note..."

    // Act
    layout.update(model)
    let showing = layout.isShowingPlaceholder

    // Assert
    #expect(showing == expected)
  }

  @Test func placeholder_SwitchingModels_FollowsTheAttachedDocument() {
    // Arrange
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.placeholder = "Write a note..."
    let firstEmpty = EditorModel(markdown: "")
    let filled = EditorModel(markdown: "Hello")
    let secondEmpty = EditorModel(markdown: "")

    // Act
    layout.update(firstEmpty)
    let showingFirstEmpty = layout.isShowingPlaceholder
    layout.update(filled)
    let showingFilled = layout.isShowingPlaceholder
    layout.update(secondEmpty)
    let showingSecondEmpty = layout.isShowingPlaceholder

    // Assert
    #expect(showingFirstEmpty)
    #expect(!showingFilled)
    #expect(showingSecondEmpty)
  }

  @Test func placeholder_TypedThenUndone_ReturnsToVisible() {
    // Arrange
    let model = EditorModel(markdown: "")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.placeholder = "Write a note..."
    layout.update(model)

    // Act
    model.insert("x")
    layout.update(model)
    let showingAfterTyping = layout.isShowingPlaceholder
    model.undo()
    layout.update(model)
    let showingAfterUndo = layout.isShowingPlaceholder
    model.redo()
    layout.update(model)
    let showingAfterRedo = layout.isShowingPlaceholder

    // Assert
    #expect(!showingAfterTyping)
    #expect(showingAfterUndo)
    #expect(!showingAfterRedo)
  }

  @Test func placeholder_ComposingThenCommitted_StaysHiddenAndExportsCommittedText() {
    // Arrange
    let model = EditorModel(markdown: "")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.placeholder = "Write a note..."
    layout.update(model)

    // Act
    model.setMarked("にほん", selected: 3..<3)
    layout.update(model)
    let showingWhileComposing = layout.isShowingPlaceholder
    model.commitMarked()
    layout.update(model)
    let showingAfterCommit = layout.isShowingPlaceholder

    // Assert
    #expect(!showingWhileComposing)
    #expect(!showingAfterCommit)
    #expect(model.document.exportMarkdown() == "にほん")
  }

  @Test func placeholder_RemovedUnderFixedBlankLine_RestoresFixedFirstLineHeight() {
    // Arrange
    let model = EditorModel(markdown: "")
    let theme = NoteTheme.standard(dark: false, bodySize: 15).with(blankLineDisplayMode: .fixed(8))
    let layout = NoteLayout(width: 320, theme: theme)
    layout.placeholder = "Write here..."
    layout.update(model)

    // Act
    let heightWithPlaceholder = layout.layout(0).height
    layout.placeholder = nil
    layout.update(model)
    let heightAfterRemoval = layout.layout(0).height

    // Assert
    #expect(heightWithPlaceholder > 12)
    #expect(heightAfterRemoval == 8)
  }

  @Test func placeholder_TextReplacedWhileVisible_RendersNewText() throws {
    // Arrange
    let model = EditorModel(markdown: "")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.placeholder = "First"
    layout.update(model)

    // Act
    let firstBytes = try renderRGBA(layout: layout, width: 320, height: 60)
    layout.placeholder = "Second placeholder"
    layout.update(model)
    let secondBytes = try renderRGBA(layout: layout, width: 320, height: 60)

    // Assert
    #expect(firstBytes != secondBytes)
    #expect(!secondBytes.allSatisfy { $0 == 0 })
  }

  @Test func placeholder_SecondaryColorChange_InvalidatesCachedLayout() throws {
    // Arrange
    let model = EditorModel(markdown: "")
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
    let layout = NoteLayout(width: 320, theme: base)
    layout.placeholder = "Write a note..."
    layout.update(model)

    // Act
    let baseBytes = try renderRGBA(layout: layout, width: 320, height: 60)
    _ = layout.setTheme(base.with(textColor: red))
    layout.update(model)
    let textColorChangedBytes = try renderRGBA(layout: layout, width: 320, height: 60)
    _ = layout.setTheme(base.with(secondaryColor: red))
    layout.update(model)
    let secondaryChangedBytes = try renderRGBA(layout: layout, width: 320, height: 60)

    // Assert
    #expect(textColorChangedBytes == baseBytes)
    #expect(secondaryChangedBytes != baseBytes)
  }

  @Test func placeholder_DirtyRectAwayFromFirstLine_DrawsNothing() throws {
    // Arrange
    let model = EditorModel(markdown: "")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.placeholder = "Write a note..."
    layout.update(model)

    // Act
    let bytes = try renderRGBA(
      layout: layout, width: 320, height: 400, rect: CGRect(x: 0, y: 300, width: 320, height: 60))

    // Assert
    #expect(bytes.allSatisfy { $0 == 0 })
  }

  @Test(
    arguments: [
      "日本語のプレースホルダー",
      "👨‍👩‍👧‍👦 emoji",
      "e\u{0301}e\u{0301}e\u{0301}",
      "line one\nline two",
      String(repeating: "very long placeholder ", count: 40),
    ])
  func placeholder_VariedText_RendersInk(text: String) throws {
    // Arrange
    let model = EditorModel(markdown: "")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.placeholder = text
    layout.update(model)

    // Act
    let bytes = try renderRGBA(layout: layout, width: 320, height: 400)

    // Assert
    #expect(layout.isShowingPlaceholder)
    #expect(!bytes.allSatisfy { $0 == 0 })
  }

  @Test func placeholder_VeryNarrowWidth_StillDrawsWithoutFailing() throws {
    // Arrange
    let model = EditorModel(markdown: "")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.placeholder = "Write a note..."
    layout.update(model)

    // Act
    layout.setWidth(1)
    layout.update(model)
    let bytes = try renderRGBA(layout: layout, width: 4, height: 60)

    // Assert
    #expect(layout.isShowingPlaceholder)
    #expect(bytes.count == 4 * 60 * 4)
  }

  @Test(
    arguments: [
      ("", 0),
      ("   ", 0),
      ("hello", 1),
      ("hello world", 2),
      ("don't", 1),
      ("don\u{2019}t", 1),
      ("'quoted'", 1),
      ("dogs'", 1),
      ("rock'n'roll", 1),
      ("well-known", 2),
      ("3.14", 2),
      ("foo_bar", 2),
      ("日本語", 3),
      ("ひらがなカタカナ", 8),
      ("한국어", 3),
      ("Hello世界", 3),
      ("世界Hello", 3),
      ("ｱｲｳ", 3),
      ("ー", 1),
      ("😀😀", 0),
      ("café", 1),
      ("ＡＢＣ", 1),
      ("١٢٣", 1),
      ("Привет мир", 2),
      ("𠮷野家", 3),
      ("人々", 2),
      ("a\tb\u{00A0}c", 3),
    ] as [(String, Int)])
  func measure_WordCount_MatchesCjkAndLatinRules(text: String, expected: Int) {
    // Arrange
    let units = Array(text.utf16)

    // Act
    let measured = EditorDocumentStatisticsTracker.measure(units: units)

    // Assert
    #expect(measured.wordCount == expected)
  }

  @Test func measure_DecomposedAccents_CountsAsOneWord() {
    // Arrange
    let units = Array("re\u{0301}sume\u{0301}".utf16)

    // Act
    let measured = EditorDocumentStatisticsTracker.measure(units: units)

    // Assert
    #expect(measured.characterCount == 6)
    #expect(measured.utf16Count == 8)
    #expect(measured.wordCount == 1)
  }

  @Test(
    arguments: [
      ("a\u{0301} b\u{0301}", 2),
      ("\u{0301}", 0),
      ("\u{0301}word", 1),
      ("a\u{20DD}", 1),
      ("na\u{0308}i\u{0308}ve", 1),
      ("漢\u{0301}字", 2),
      ("e\u{0301}-mail", 2),
    ]
  )
  func measure_CombiningMarks_StayInsideTheWordTheyFollow(text: String, words: Int) {
    // Act
    let measured = EditorDocumentStatisticsTracker.measure(units: Array(text.utf16))

    // Assert
    #expect(measured.wordCount == words)
  }

  @Test(
    arguments: [
      ("e\u{0301}", 1, 2),
      ("🇯🇵", 1, 4),
      ("👍🏽", 1, 4),
      ("👨‍👩‍👧‍👦", 1, 11),
      ("😀", 1, 2),
      ("\r\n", 1, 2),
    ] as [(String, Int, Int)])
  func measure_GraphemeClusters_CountOneCharacterPerCluster(
    text: String, characters: Int, utf16: Int
  ) {
    // Arrange
    let units = Array(text.utf16)

    // Act
    let measured = EditorDocumentStatisticsTracker.measure(units: units)

    // Assert
    #expect(measured.characterCount == characters)
    #expect(measured.utf16Count == utf16)
  }

  @Test func measure_LoneSurrogate_CountsReplacementCharacterWithoutFailing() {
    // Arrange
    let units: [UInt16] = [0xD800]

    // Act
    let measured = EditorDocumentStatisticsTracker.measure(units: units)

    // Assert
    #expect(measured.characterCount == 1)
    #expect(measured.utf16Count == 1)
    #expect(measured.wordCount == 0)
  }

  @Test func measure_EmptyUnits_ReturnsZeros() {
    // Arrange
    let units: [UInt16] = []

    // Act
    let measured = EditorDocumentStatisticsTracker.measure(units: units)

    // Assert
    #expect(measured.characterCount == 0)
    #expect(measured.utf16Count == 0)
    #expect(measured.wordCount == 0)
  }

  @Test func statisticsInit_NegativeInputs_ClampsToZero() {
    // Arrange
    let offset = -1

    // Act
    let stats = EditorDocumentStatistics(
      characterCount: offset,
      utf16Count: offset * 2,
      wordCount: offset * 3,
      paragraphCount: offset * 4,
      nonEmptyParagraphCount: offset * 5,
      selectionCharacterCount: offset * 6,
      selectionUTF16Count: offset * 7,
      selectionWordCount: offset * 8)

    // Assert
    #expect(stats.characterCount == 0)
    #expect(stats.utf16Count == 0)
    #expect(stats.wordCount == 0)
    #expect(stats.paragraphCount == 0)
    #expect(stats.nonEmptyParagraphCount == 0)
    #expect(stats.selectionCharacterCount == 0)
    #expect(stats.selectionUTF16Count == 0)
    #expect(stats.selectionWordCount == 0)
    #expect(!stats.hasSelection)
  }

  @Test func statistics_SelectionUTF16Count_DrivesHasSelection() {
    // Arrange
    let none = EditorDocumentStatistics(
      characterCount: 5, utf16Count: 5, wordCount: 1, paragraphCount: 1,
      nonEmptyParagraphCount: 1)
    let some = EditorDocumentStatistics(
      characterCount: 5, utf16Count: 5, wordCount: 1, paragraphCount: 1,
      nonEmptyParagraphCount: 1, selectionCharacterCount: 1, selectionUTF16Count: 1)

    // Act
    let noneHas = none.hasSelection
    let someHas = some.hasSelection

    // Assert
    #expect(!noneHas)
    #expect(someHas)
    #expect(none != some)
  }

  @Test(
    arguments: [
      (0, 200, 0),
      (1, 200, 1),
      (200, 200, 60),
      (201, 200, 61),
      (1, 0, 60),
      (1, -50, 60),
      (3, 1, 180),
      (100, Int.max, 1),
    ] as [(Int, Int, Int)])
  func estimatedReadingSeconds_WordsAndRate_RoundsUpWithMinimumOneSecond(
    words: Int, rate: Int, expected: Int
  ) {
    // Arrange
    let stats = EditorDocumentStatistics(
      characterCount: 0, utf16Count: 0, wordCount: words, paragraphCount: 1,
      nonEmptyParagraphCount: 1)

    // Act
    let seconds = stats.estimatedReadingSeconds(wordsPerMinute: rate)

    // Assert
    #expect(seconds == expected)
  }

  @Test func estimatedReadingSeconds_NearOverflow_UsesFloatingPathWithinTolerance() {
    // Arrange
    let words = Int.max / 60
    let stats = EditorDocumentStatistics(
      characterCount: 0, utf16Count: 0, wordCount: words, paragraphCount: 1,
      nonEmptyParagraphCount: 1)
    let expected = 92_233_720_368_547_758

    // Act
    let atRate100 = stats.estimatedReadingSeconds(wordsPerMinute: 100)
    let atRate1 = stats.estimatedReadingSeconds(wordsPerMinute: 1)
    let maxWords = EditorDocumentStatistics(
      characterCount: 0, utf16Count: 0, wordCount: Int.max, paragraphCount: 1,
      nonEmptyParagraphCount: 1
    ).estimatedReadingSeconds(wordsPerMinute: Int.max)

    // Assert
    #expect(abs(atRate100 - expected) < 1_000)
    #expect(atRate1 > 0)
    #expect(maxWords == 60)
  }

  @Test(
    arguments: [
      ShapeCase(markdown: "", paragraphs: 1, nonEmpty: 0, words: 0),
      ShapeCase(markdown: "\n", paragraphs: 2, nonEmpty: 0, words: 0),
      ShapeCase(markdown: "\r\n", paragraphs: 2, nonEmpty: 0, words: 0),
      ShapeCase(markdown: "\n\n\n", paragraphs: 4, nonEmpty: 0, words: 0),
      ShapeCase(markdown: "   ", paragraphs: 1, nonEmpty: 1, words: 0),
      ShapeCase(markdown: "a\r\nb", paragraphs: 2, nonEmpty: 2, words: 2),
      ShapeCase(markdown: "\u{FEFF}hello", paragraphs: 1, nonEmpty: 1, words: 1),
      ShapeCase(markdown: "\u{FEFF}", paragraphs: 1, nonEmpty: 0, words: 0),
      ShapeCase(markdown: "```\ncode here\n```", paragraphs: 3, nonEmpty: 1, words: 2),
      ShapeCase(markdown: "- item one\n- two", paragraphs: 2, nonEmpty: 2, words: 3),
      ShapeCase(markdown: "# Title here", paragraphs: 1, nonEmpty: 1, words: 2),
      ShapeCase(
        markdown: "| a | b |\n|---|---|\n| c | d |", paragraphs: 3, nonEmpty: 2, words: 4),
    ])
  func statistics_DocumentShapes_CountParagraphsAndWords(shape: ShapeCase) {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: shape.markdown)

    // Act
    let stats = tracker.statistics(for: model)

    // Assert
    #expect(stats.paragraphCount == shape.paragraphs)
    #expect(stats.nonEmptyParagraphCount == shape.nonEmpty)
    #expect(stats.wordCount == shape.words)
  }

  @Test func statistics_BomPrefixedText_ExcludesBomFromCounts() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "\u{FEFF}hello")

    // Act
    let stats = tracker.statistics(for: model)

    // Assert
    #expect(stats.characterCount == 5)
    #expect(stats.utf16Count == 5)
  }

  @Test func statistics_RepeatedQueriesWithoutEdits_ReturnIdenticalValues() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "One two\n\nthree")

    // Act
    let first = tracker.statistics(for: model)
    let second = tracker.statistics(for: model)

    // Assert
    #expect(first == second)
    #expect(first.wordCount == 3)
  }

  @Test func statistics_ResetThenQuery_MatchesFreshTracker() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "One two\n\nthree")
    _ = tracker.statistics(for: model)

    // Act
    tracker.reset()
    model.setCaret(TextPosition(paragraph: 2, offset: 5))
    model.insert(" four")
    let afterReset = tracker.statistics(for: model)
    let fresh = EditorDocumentStatisticsTracker().statistics(for: model)

    // Assert
    #expect(afterReset == fresh)
    #expect(afterReset.wordCount == 4)
  }

  @Test func statistics_UndoRedoAndParagraphMerge_MatchFreshCalculation() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "Alpha beta\nGamma")
    _ = tracker.statistics(for: model)

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    model.deleteBackward()
    let afterMerge = tracker.statistics(for: model)
    let freshAfterMerge = EditorDocumentStatisticsTracker().statistics(for: model)
    model.undo()
    let afterUndo = tracker.statistics(for: model)
    let freshAfterUndo = EditorDocumentStatisticsTracker().statistics(for: model)
    model.redo()
    let afterRedo = tracker.statistics(for: model)
    let freshAfterRedo = EditorDocumentStatisticsTracker().statistics(for: model)

    // Assert
    #expect(afterMerge == freshAfterMerge)
    #expect(afterMerge.paragraphCount == 1)
    #expect(afterUndo == freshAfterUndo)
    #expect(afterUndo.paragraphCount == 2)
    #expect(afterRedo == freshAfterRedo)
    #expect(afterRedo.paragraphCount == 1)
  }

  @Test func statistics_UndoBetweenQueriesThenTypingAgain_MatchesFreshCalculation() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "base")
    _ = tracker.statistics(for: model)
    model.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    model.insert(" one two")
    let afterFirstEdit = tracker.statistics(for: model)
    model.undo()
    model.insert("!")
    let afterUndoAndRetype = tracker.statistics(for: model)
    let fresh = EditorDocumentStatisticsTracker().statistics(for: model)

    // Assert
    #expect(afterFirstEdit.wordCount == 3)
    #expect(afterUndoAndRetype == fresh)
    #expect(afterUndoAndRetype.characterCount == 5)
  }

  @Test func statistics_SelectAllThenReplace_MatchesFreshCalculation() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "One two\n\nthree four five")
    _ = tracker.statistics(for: model)

    // Act
    model.selectAll()
    let selected = tracker.statistics(for: model)
    model.insert("x")
    let replaced = tracker.statistics(for: model)
    let fresh = EditorDocumentStatisticsTracker().statistics(for: model)

    // Assert
    #expect(selected.selectionWordCount == selected.wordCount)
    #expect(selected.selectionCharacterCount == selected.characterCount)
    #expect(selected.selectionUTF16Count == selected.utf16Count)
    #expect(replaced == fresh)
    #expect(replaced.paragraphCount == 1)
    #expect(replaced.wordCount == 1)
    #expect(!replaced.hasSelection)
  }

  @Test func statistics_ComposingText_ExcludesMarkedTextUntilCommit() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "abc def")
    model.setCaret(TextPosition(paragraph: 0, offset: 7))
    let before = tracker.statistics(for: model)

    // Act
    model.setMarked("にほん", selected: 3..<3)
    let whileComposing = tracker.statistics(for: model)
    model.commitMarked()
    let afterCommit = tracker.statistics(for: model)

    // Assert
    #expect(whileComposing == before)
    #expect(afterCommit.characterCount == 10)
    #expect(afterCommit.wordCount == 2 + 3)
  }

  @Test func statistics_BackwardSelection_MatchesForwardSelection() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "Alpha beta\n\nGamma delta")
    let start = TextPosition(paragraph: 0, offset: 6)
    let end = TextPosition(paragraph: 2, offset: 5)

    // Act
    model.select(anchor: start, head: end)
    let forward = tracker.statistics(for: model)
    model.select(anchor: end, head: start)
    let backward = tracker.statistics(for: model)

    // Assert
    #expect(forward == backward)
    #expect(forward.selectionCharacterCount == 4 + 5)
    #expect(forward.selectionWordCount == 2)
  }

  @Test func statistics_PartialWordSelection_CountsFragmentsAsWords() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "Alpha beta")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 0, offset: 8))
    let stats = tracker.statistics(for: model)

    // Assert
    #expect(stats.selectionCharacterCount == 6)
    #expect(stats.selectionWordCount == 2)
    #expect(stats.hasSelection)
  }

  @Test func statistics_SelectionAcrossLineBreakOnly_ReportsNoSelectedCharacters() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "abc\ndef")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 3),
      head: TextPosition(paragraph: 1, offset: 0))
    let stats = tracker.statistics(for: model)

    // Assert
    #expect(stats.selectionCharacterCount == 0)
    #expect(stats.selectionUTF16Count == 0)
    #expect(stats.selectionWordCount == 0)
  }

  @Test func statistics_SelectionEndInsideSurrogatePair_ExcludesSplitCharacter() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "a😀b")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 2))
    let stats = tracker.statistics(for: model)

    // Assert
    #expect(stats.selectionCharacterCount == 1)
    #expect(stats.selectionUTF16Count == 1)
  }

  @Test func statistics_SelectionOverCjkAndEmoji_CountsClustersAndWords() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "日本語 👨‍👩‍👧‍👦 text")

    // Act
    model.selectAll()
    let stats = tracker.statistics(for: model)

    // Assert
    #expect(stats.selectionCharacterCount == 3 + 1 + 1 + 1 + 4)
    #expect(stats.selectionUTF16Count == 3 + 1 + 11 + 1 + 4)
    #expect(stats.selectionWordCount == 3 + 1)
  }

  @Test func statistics_SelectionCollapsedAfterSelecting_ClearsSelectionCounts() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "Alpha beta")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 5))
    let selected = tracker.statistics(for: model)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    let collapsed = tracker.statistics(for: model)

    // Assert
    #expect(selected.hasSelection)
    #expect(!collapsed.hasSelection)
    #expect(collapsed.selectionWordCount == 0)
    #expect(collapsed.characterCount == selected.characterCount)
  }

  @Test func statistics_LargeDocumentSelectAll_MatchesTotalsWithoutNewlines() {
    // Arrange
    let lines = (0..<2_000).map { "Line \($0) word" }
    let model = EditorModel(markdown: lines.joined(separator: "\n"))
    let tracker = EditorDocumentStatisticsTracker()

    // Act
    model.selectAll()
    let stats = tracker.statistics(for: model)

    // Assert
    #expect(stats.paragraphCount == 2_000)
    #expect(stats.selectionCharacterCount == stats.characterCount)
    #expect(stats.selectionWordCount == 6_000)
  }

  @Test func statistics_SeparateDocumentsWithEqualVersions_DoNotShareCache() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let first = EditorModel(markdown: "one two three")
    let second = EditorModel(markdown: "four")

    // Act
    let firstStats = tracker.statistics(for: first)
    let secondStats = tracker.statistics(for: second)
    let firstAgain = tracker.statistics(for: first)

    // Assert
    #expect(firstStats.wordCount == 3)
    #expect(secondStats.wordCount == 1)
    #expect(firstAgain == firstStats)
  }

  // MARK: - Private methods

  private func renderRGBA(
    layout: NoteLayout, width: Int, height: Int, rect: CGRect? = nil
  ) throws -> [UInt8] {
    var buffer = [UInt8](repeating: 0, count: width * height * 4)
    let context = try #require(
      buffer.withUnsafeMutableBytes { raw in
        CGContext(
          data: raw.baseAddress,
          width: width,
          height: height,
          bitsPerComponent: 8,
          bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      })
    layout.draw(
      in: context, rect: rect ?? CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
  }
}
