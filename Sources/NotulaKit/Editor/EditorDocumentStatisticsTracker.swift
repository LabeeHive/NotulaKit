public final class EditorDocumentStatisticsTracker {
  // MARK: - Nested types

  private struct ParagraphMetrics {
    weak var paragraph: Paragraph?
    let version: Int
    let characterCount: Int
    let utf16Count: Int
    let wordCount: Int
    let isNonEmpty: Bool
  }

  // MARK: - Properties

  private weak var trackedDocument: NoteDocument?
  private var lastStructureVersion = -1
  private var lastContentVersion = -1
  private var metricsByParagraphID: [Int: ParagraphMetrics] = [:]
  private var orderedMetrics: [ParagraphMetrics] = []
  private var totalCharacterCount = 0
  private var totalUTF16Count = 0
  private var totalWordCount = 0
  private var totalNonEmptyParagraphCount = 0

  // MARK: - Initialization

  public init() {}

  // MARK: - Public methods

  public func reset() {
    trackedDocument = nil
    lastStructureVersion = -1
    lastContentVersion = -1
    metricsByParagraphID.removeAll()
    orderedMetrics.removeAll()
    totalCharacterCount = 0
    totalUTF16Count = 0
    totalWordCount = 0
    totalNonEmptyParagraphCount = 0
  }

  public func statistics(for model: EditorModel) -> EditorDocumentStatistics {
    syncDocumentTotals(for: model.document)
    let selectionCounts = selectionCounts(in: model)
    return EditorDocumentStatistics(
      characterCount: totalCharacterCount,
      utf16Count: totalUTF16Count,
      wordCount: totalWordCount,
      paragraphCount: model.document.count,
      nonEmptyParagraphCount: totalNonEmptyParagraphCount,
      selectionCharacterCount: selectionCounts.characterCount,
      selectionUTF16Count: selectionCounts.utf16Count,
      selectionWordCount: selectionCounts.wordCount
    )
  }

  public static func measure(units: [UInt16]) -> (
    characterCount: Int, utf16Count: Int, wordCount: Int
  ) {
    measure(units: units[...])
  }

  // MARK: - Private methods

  private static func measure(units: ArraySlice<UInt16>) -> (
    characterCount: Int, utf16Count: Int, wordCount: Int
  ) {
    guard !units.isEmpty else { return (0, 0, 0) }
    let text = String(decoding: units, as: UTF16.self)
    return (
      characterCount: text.count,
      utf16Count: units.count,
      wordCount: countWords(in: text)
    )
  }

  private func syncDocumentTotals(for document: NoteDocument) {
    if trackedDocument !== document {
      reset()
      trackedDocument = document
    }
    if lastStructureVersion == document.structureVersion
      && lastContentVersion == document.contentVersion
    {
      return
    }

    let paragraphs = document.paragraphs
    if lastStructureVersion != document.structureVersion
      || orderedMetrics.count != paragraphs.count
    {
      var nextCache: [Int: ParagraphMetrics] = [:]
      nextCache.reserveCapacity(paragraphs.count)
      var nextOrdered: [ParagraphMetrics] = []
      nextOrdered.reserveCapacity(paragraphs.count)
      var chars = 0
      var utf16 = 0
      var words = 0
      var nonEmpty = 0
      for paragraph in paragraphs {
        let metrics: ParagraphMetrics
        if let cached = metricsByParagraphID[paragraph.id],
          cached.paragraph === paragraph,
          cached.version == paragraph.version
        {
          metrics = cached
        } else {
          metrics = computeMetrics(for: paragraph)
        }
        nextCache[paragraph.id] = metrics
        nextOrdered.append(metrics)
        chars += metrics.characterCount
        utf16 += metrics.utf16Count
        words += metrics.wordCount
        if metrics.isNonEmpty {
          nonEmpty += 1
        }
      }
      metricsByParagraphID = nextCache
      orderedMetrics = nextOrdered
      totalCharacterCount = chars
      totalUTF16Count = utf16
      totalWordCount = words
      totalNonEmptyParagraphCount = nonEmpty
    } else {
      for position in 0..<paragraphs.count {
        let paragraph = paragraphs[position]
        let previous = orderedMetrics[position]
        if previous.paragraph === paragraph, previous.version == paragraph.version {
          continue
        }
        let updated = computeMetrics(for: paragraph)
        totalCharacterCount += updated.characterCount - previous.characterCount
        totalUTF16Count += updated.utf16Count - previous.utf16Count
        totalWordCount += updated.wordCount - previous.wordCount
        totalNonEmptyParagraphCount += (updated.isNonEmpty ? 1 : 0) - (previous.isNonEmpty ? 1 : 0)
        orderedMetrics[position] = updated
        metricsByParagraphID[paragraph.id] = updated
      }
    }

    lastStructureVersion = document.structureVersion
    lastContentVersion = document.contentVersion
  }

  private func computeMetrics(for paragraph: Paragraph) -> ParagraphMetrics {
    let measured = Self.measure(units: paragraph.content.text[...])
    return ParagraphMetrics(
      paragraph: paragraph,
      version: paragraph.version,
      characterCount: measured.characterCount,
      utf16Count: measured.utf16Count,
      wordCount: measured.wordCount,
      isNonEmpty: measured.utf16Count > 0
    )
  }

  private func selectionCounts(
    in model: EditorModel
  ) -> (characterCount: Int, utf16Count: Int, wordCount: Int) {
    guard let selection = model.selection else { return (0, 0, 0) }
    let paragraphs = model.document.paragraphs
    let lower = selection.start
    let upper = selection.end
    guard lower.paragraph >= 0, upper.paragraph < paragraphs.count,
      lower.paragraph <= upper.paragraph
    else { return (0, 0, 0) }

    var chars = 0
    var utf16 = 0
    var words = 0
    for index in lower.paragraph...upper.paragraph {
      let text = paragraphs[index].content.text
      let rawStart = index == lower.paragraph ? lower.offset : 0
      let rawEnd = index == upper.paragraph ? upper.offset : text.count
      let start = Self.clampedSurrogateBoundary(rawStart, in: text)
      let end = max(start, Self.clampedSurrogateBoundary(rawEnd, in: text))
      guard start < end else { continue }
      if start == 0, end == text.count, index < orderedMetrics.count {
        let cached = orderedMetrics[index]
        chars += cached.characterCount
        utf16 += cached.utf16Count
        words += cached.wordCount
      } else {
        let measured = Self.measure(units: text[start..<end])
        chars += measured.characterCount
        utf16 += measured.utf16Count
        words += measured.wordCount
      }
    }
    return (chars, utf16, words)
  }

  private static func clampedSurrogateBoundary(_ offset: Int, in units: [UInt16]) -> Int {
    var clamped = min(max(0, offset), units.count)
    if clamped > 0, clamped < units.count, UTF16.isTrailSurrogate(units[clamped]) {
      clamped -= 1
    }
    return clamped
  }

  private static func countWords(in text: String) -> Int {
    let scalars = text.unicodeScalars
    var count = 0
    var isInLatinWord = false
    var isInHangulSyllable = false
    var index = scalars.startIndex

    while index < scalars.endIndex {
      let scalar = scalars[index]
      if isCJKWordScalar(scalar) {
        if isInLatinWord {
          count += 1
          isInLatinWord = false
        }
        isInHangulSyllable = false
        count += 1
      } else if isHangulLeadingJamo(scalar) {
        if isInLatinWord {
          count += 1
          isInLatinWord = false
        }
        isInHangulSyllable = true
        count += 1
      } else if isInHangulSyllable, isHangulTrailingOrVowelJamo(scalar) {
        index = scalars.index(after: index)
        continue
      } else if isHalfwidthKanaVoiceMark(scalar) {
        if isInLatinWord {
          count += 1
          isInLatinWord = false
        }
        isInHangulSyllable = false
      } else if isLatinWordScalar(scalar) || (isInLatinWord && isCombiningMark(scalar)) {
        isInHangulSyllable = false
        isInLatinWord = true
      } else if isInLatinWord, isWordInternalPunctuation(scalar) {
        isInHangulSyllable = false
        let next = scalars.index(after: index)
        if next < scalars.endIndex, isLatinWordScalar(scalars[next]) {
          index = next
          continue
        }
        count += 1
        isInLatinWord = false
      } else {
        isInHangulSyllable = false
        if isInLatinWord {
          count += 1
          isInLatinWord = false
        }
      }
      index = scalars.index(after: index)
    }

    if isInLatinWord {
      count += 1
    }
    return count
  }

  private static func isCJKWordScalar(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x3005,
      0x3041...0x3096,
      0x309D...0x309E,
      0x30A1...0x30FA,
      0x30FC...0x30FE,
      0x3400...0x4DBF,
      0x4E00...0x9FFF,
      0xAC00...0xD7A3,
      0xF900...0xFAFF,
      0xFF66...0xFF9D,
      0x20000...0x2FA1F,
      0x30000...0x323AF:
      return true
    default:
      return false
    }
  }

  private static func isHangulLeadingJamo(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x1100...0x115F, 0xA960...0xA97C:
      return true
    default:
      return false
    }
  }

  private static func isHangulTrailingOrVowelJamo(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x1160...0x11FF, 0xD7B0...0xD7FF:
      return true
    default:
      return false
    }
  }

  private static func isHalfwidthKanaVoiceMark(_ scalar: Unicode.Scalar) -> Bool {
    scalar.value == 0xFF9E || scalar.value == 0xFF9F
  }

  private static func isLatinWordScalar(_ scalar: Unicode.Scalar) -> Bool {
    let value = scalar.value
    if value < 0x80 {
      return (value >= 0x41 && value <= 0x5A)
        || (value >= 0x61 && value <= 0x7A)
        || (value >= 0x30 && value <= 0x39)
    }
    return scalar.properties.isAlphabetic || scalar.properties.numericType != nil
  }

  private static func isCombiningMark(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .nonspacingMark, .spacingMark, .enclosingMark:
      return true
    default:
      return false
    }
  }

  private static func isWordInternalPunctuation(_ scalar: Unicode.Scalar) -> Bool {
    scalar == "'" || scalar == "\u{2019}"
  }
}
