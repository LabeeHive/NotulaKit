public struct EditorDocumentStatistics: Equatable, Sendable {
  // MARK: - Properties

  public let characterCount: Int
  public let utf16Count: Int
  public let wordCount: Int
  public let paragraphCount: Int
  public let nonEmptyParagraphCount: Int
  public let selectionCharacterCount: Int
  public let selectionUTF16Count: Int
  public let selectionWordCount: Int

  public var hasSelection: Bool { selectionUTF16Count > 0 }

  // MARK: - Initialization

  public init(
    characterCount: Int,
    utf16Count: Int,
    wordCount: Int,
    paragraphCount: Int,
    nonEmptyParagraphCount: Int,
    selectionCharacterCount: Int = 0,
    selectionUTF16Count: Int = 0,
    selectionWordCount: Int = 0
  ) {
    self.characterCount = max(0, characterCount)
    self.utf16Count = max(0, utf16Count)
    self.wordCount = max(0, wordCount)
    self.paragraphCount = max(0, paragraphCount)
    self.nonEmptyParagraphCount = max(0, nonEmptyParagraphCount)
    self.selectionCharacterCount = max(0, selectionCharacterCount)
    self.selectionUTF16Count = max(0, selectionUTF16Count)
    self.selectionWordCount = max(0, selectionWordCount)
  }

  // MARK: - Public methods

  public func estimatedReadingSeconds(wordsPerMinute: Int = 200) -> Int {
    guard wordCount > 0 else { return 0 }
    let rate = max(1, wordsPerMinute)
    let (scaled, isOverflow) = wordCount.multipliedReportingOverflow(by: 60)
    if !isOverflow {
      let (numerator, isAddOverflow) = scaled.addingReportingOverflow(rate - 1)
      if !isAddOverflow {
        return max(1, numerator / rate)
      }
    }
    let rounded = (Double(wordCount) * 60.0 / Double(rate)).rounded(.up)
    guard rounded.isFinite, rounded < Double(Int.max) else { return Int.max }
    return max(1, Int(rounded))
  }
}
