import Foundation
import Testing

@testable import NotulaKit

struct EditorDocumentStatisticsTests {
  // MARK: - Tests

  @Test func statistics_EmptyEnglishJapaneseMixedAndEmoji_ComputesAccurateCounts() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let emptyModel = EditorModel(markdown: "")
    let mixedModel = EditorModel(markdown: "Don't stop\n\n日本語テスト 2026\n👨‍👩‍👧‍👦 ok")

    // Act
    let emptyStats = tracker.statistics(for: emptyModel)
    let mixedStats = tracker.statistics(for: mixedModel)

    // Assert
    #expect(emptyStats.characterCount == 0)
    #expect(emptyStats.utf16Count == 0)
    #expect(emptyStats.wordCount == 0)
    #expect(emptyStats.paragraphCount == 1)
    #expect(emptyStats.nonEmptyParagraphCount == 0)
    #expect(emptyStats.estimatedReadingSeconds() == 0)
    #expect(!emptyStats.hasSelection)

    #expect(mixedStats.paragraphCount == 4)
    #expect(mixedStats.nonEmptyParagraphCount == 3)
    #expect(mixedStats.characterCount == 10 + 11 + 4)
    #expect(mixedStats.utf16Count == 10 + 11 + 14)
    #expect(mixedStats.wordCount == 2 + 6 + 1 + 1)
    #expect(mixedStats.estimatedReadingSeconds(wordsPerMinute: 200) == 3)
  }

  @Test func statistics_IncrementalEditsSelectionAndDocumentSwitch_MatchFreshCalculation() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "Alpha beta\n\nGamma delta")
    let initial = tracker.statistics(for: model)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 10))
    model.insert(" one")
    let afterInlineEdit = tracker.statistics(for: model)
    let freshAfterInline = EditorDocumentStatisticsTracker().statistics(for: model)

    model.newline()
    model.insert("Inserted line")
    let afterStructuralInsert = tracker.statistics(for: model)
    let freshAfterInsert = EditorDocumentStatisticsTracker().statistics(for: model)

    model.select(
      anchor: TextPosition(paragraph: 0, offset: 6),
      head: TextPosition(paragraph: 1, offset: 8))
    let withSelection = tracker.statistics(for: model)

    let otherModel = EditorModel(markdown: "Solo")
    let switchedStats = tracker.statistics(for: otherModel)

    // Assert
    #expect(initial.wordCount == 4)
    #expect(afterInlineEdit == freshAfterInline)
    #expect(afterInlineEdit.wordCount == 5)
    #expect(afterStructuralInsert == freshAfterInsert)
    #expect(afterStructuralInsert.paragraphCount == 4)
    #expect(afterStructuralInsert.nonEmptyParagraphCount == 3)
    #expect(withSelection.hasSelection)
    #expect(withSelection.selectionWordCount == 3)
    #expect(withSelection.selectionCharacterCount == 8 + 8)
    #expect(switchedStats.characterCount == 4)
    #expect(switchedStats.wordCount == 1)
    #expect(switchedStats.paragraphCount == 1)
  }

  @Test func statistics_LargeDocumentIncrementalEdit_StaysAccurateWithoutFullRescanDrift() {
    // Arrange
    let lines = (0..<3_000).map { "Line \($0) word" }
    let model = EditorModel(markdown: lines.joined(separator: "\n"))
    let tracker = EditorDocumentStatisticsTracker()
    let baseline = tracker.statistics(for: model)

    // Act
    model.setCaret(TextPosition(paragraph: 1_500, offset: 0))
    model.insert("Extra ")
    let updated = tracker.statistics(for: model)
    let fresh = EditorDocumentStatisticsTracker().statistics(for: model)

    // Assert
    #expect(baseline.paragraphCount == 3_000)
    #expect(baseline.wordCount == 9_000)
    #expect(updated == fresh)
    #expect(updated.wordCount == 9_001)
    #expect(updated.characterCount == baseline.characterCount + 6)
  }

  @Test func statistics_FullSelectionSurrogateBoundsAndMaxReadingTime_HandleExtremesSafely() {
    // Arrange
    let tracker = EditorDocumentStatisticsTracker()
    let model = EditorModel(markdown: "a😀b\nSecond line")
    let maxStats = EditorDocumentStatistics(
      characterCount: Int.max,
      utf16Count: Int.max,
      wordCount: Int.max,
      paragraphCount: 1,
      nonEmptyParagraphCount: 1
    )

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 11))
    let fullSelected = tracker.statistics(for: model)

    model.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 0, offset: 4))
    let surrogateSelected = tracker.statistics(for: model)

    let maxReadingSeconds = maxStats.estimatedReadingSeconds(wordsPerMinute: 1)

    // Assert
    #expect(fullSelected.selectionCharacterCount == fullSelected.characterCount)
    #expect(fullSelected.selectionWordCount == fullSelected.wordCount)
    #expect(surrogateSelected.selectionCharacterCount == 2)
    #expect(surrogateSelected.selectionUTF16Count == 3)
    #expect(maxReadingSeconds == Int.max)
  }
}
