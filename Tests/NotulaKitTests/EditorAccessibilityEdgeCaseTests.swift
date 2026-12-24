import Foundation
import Testing

@testable import NotulaKit

struct EditorAccessibilityEdgeCaseTests {
  // MARK: - Tests

  @Test func listItemCursor_MidListSeedRewindSkipQuoteAndContinuation_ComputesExactMetadata() {
    // Arrange
    let paragraphs = [
      LineContent("one", block: BlockStyle(kind: .ordered(number: 5, delimiter: 0x29, task: nil))),
      LineContent("two", block: BlockStyle(kind: .ordered(number: 6, delimiter: 0x29, task: nil))),
      LineContent(
        "cont", block: BlockStyle(kind: .paragraph, depth: 0, quote: 0, isListContinuation: true)),
      LineContent(
        "nested",
        block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil), depth: 1, quote: 0)),
      LineContent(
        "deep",
        block: BlockStyle(kind: .bullet(marker: 0x2D, task: nil), depth: 3, quote: 0)),
      LineContent(
        "quoted",
        block: BlockStyle(kind: .ordered(number: 1, delimiter: 0x2E, task: nil), depth: 0, quote: 1)
      ),
    ]
    let document = NoteDocument(contents: paragraphs)
    var cursor = EditorAccessibilityNavigator.ListItemCursor(startingAt: 0, in: document)

    // Act
    let skippedToDeep = cursor.metadata(for: 4, in: document)
    let rewoundToSecond = cursor.metadata(for: 1, in: document)
    let continuationMeta = cursor.metadata(for: 2, in: document)
    let quotedMeta = cursor.metadata(for: 5, in: document)
    let negativeMeta = cursor.metadata(for: -1, in: document)
    let outOfBoundsMeta = cursor.metadata(for: 99, in: document)

    // Assert
    #expect(skippedToDeep?.prefix == "•")
    #expect(skippedToDeep?.level == 3)
    #expect(rewoundToSecond?.prefix == "6)")
    #expect(rewoundToSecond?.index == 1)
    #expect(continuationMeta == nil)
    #expect(quotedMeta?.prefix == "1.")
    #expect(quotedMeta?.index == 0)
    #expect(negativeMeta == nil)
    #expect(outOfBoundsMeta == nil)
  }

  @Test func listItemMetadata_MaxOrderedNumber_SaturatesWithoutOverflow() {
    // Arrange
    let lines = [
      LineContent(
        "max", block: BlockStyle(kind: .ordered(number: Int.max, delimiter: 0x2E, task: nil))),
      LineContent(
        "next", block: BlockStyle(kind: .ordered(number: 1, delimiter: 0x2E, task: nil))),
    ]
    let document = NoteDocument(contents: lines)

    // Act
    let first = EditorAccessibilityNavigator.listItemMetadata(for: 0, in: document)
    let second = EditorAccessibilityNavigator.listItemMetadata(for: 1, in: document)

    // Assert
    #expect(first?.prefix == "\(Int.max).")
    #expect(second?.prefix == "\(Int.max).")
  }

  @Test func inlineStyleSegments_OverlappingDuplicateOutOfRangeAndEmpty_ProducesExactSegments() {
    // Arrange
    let spans: [InlineSpan] = [
      InlineSpan(-2..<4, .bold),
      InlineSpan(2..<6, .bold),
      InlineSpan(3..<5, .italic),
      InlineSpan(4..<8, .code),
      InlineSpan(0..<10, .strike),
      InlineSpan(5..<5, .bold),
      InlineSpan(8..<20, .italic),
    ]

    // Act
    let emptySegments = EditorAccessibilityNavigator.inlineStyleSegments(in: spans, length: 0)
    let negativeSegments = EditorAccessibilityNavigator.inlineStyleSegments(in: spans, length: -3)
    let nonFontOnly = EditorAccessibilityNavigator.inlineStyleSegments(
      in: [InlineSpan(0..<5, .strike), InlineSpan(1..<4, .link("https://example.com"))],
      length: 5)
    let merged = EditorAccessibilityNavigator.inlineStyleSegments(in: spans, length: 12)

    // Assert
    #expect(emptySegments.isEmpty)
    #expect(negativeSegments.isEmpty)
    #expect(
      nonFontOnly
        == [
          EditorAccessibilityNavigator.StyleSegment(
            range: 0..<5, isBold: false, isItalic: false, isCode: false)
        ])
    #expect(
      merged
        == [
          EditorAccessibilityNavigator.StyleSegment(
            range: 0..<2, isBold: true, isItalic: false, isCode: false),
          EditorAccessibilityNavigator.StyleSegment(
            range: 2..<3, isBold: true, isItalic: false, isCode: false),
          EditorAccessibilityNavigator.StyleSegment(
            range: 3..<4, isBold: true, isItalic: true, isCode: false),
          EditorAccessibilityNavigator.StyleSegment(
            range: 4..<5, isBold: true, isItalic: true, isCode: true),
          EditorAccessibilityNavigator.StyleSegment(
            range: 5..<6, isBold: true, isItalic: false, isCode: true),
          EditorAccessibilityNavigator.StyleSegment(
            range: 6..<8, isBold: false, isItalic: false, isCode: true),
          EditorAccessibilityNavigator.StyleSegment(
            range: 8..<12, isBold: false, isItalic: true, isCode: false),
        ])
  }

  @Test func tableCellInfoAndRotor_MalformedTablesAndBounds_HandlesSafely() {
    // Arrange
    let malformedLines = [
      LineContent("A\tB", block: BlockStyle(kind: .tableHeader)),
      LineContent("orphan row", block: BlockStyle(kind: .tableRow)),
      LineContent("Q1\tQ2", block: BlockStyle(kind: .tableHeader, quote: 1)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]), quote: 0)),
      LineContent("H1\tH2", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
      LineContent("C1\tC2\tExtra", block: BlockStyle(kind: .tableRow)),
    ]
    let model = EditorModel(
      document: NoteDocument(contents: malformedLines),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let headerOnlyLines = [
      LineContent("Only1\tOnly2", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none, .none]))),
    ]
    let headerOnlyDocument = NoteDocument(contents: headerOnlyLines)

    // Act
    let orphanHeader = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 0, offset: 0), in: model.document)
    let orphanRow = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 1, offset: 0), in: model.document)
    let quoteMismatch = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 2, offset: 0), in: model.document)
    let extraColumnClamped = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 6, offset: 9), in: model.document)
    let negativePosition = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: -1, offset: 0), in: model.document)
    let headerOnlyInfo = EditorAccessibilityNavigator.tableCellInfo(
      at: TextPosition(paragraph: 0, offset: 0), in: headerOnlyDocument)
    let validTables = EditorAccessibilityNavigator.items(in: model, matching: .tables)

    // Assert
    #expect(orphanHeader == nil)
    #expect(orphanRow == nil)
    #expect(quoteMismatch == nil)
    #expect(extraColumnClamped?.column == 1)
    #expect(extraColumnClamped?.columnCount == 2)
    #expect(negativePosition == nil)
    #expect(headerOnlyInfo?.rowCount == 1)
    #expect(validTables.count == 1)
  }

  @Test func rotorItems_DuringMultiParagraphMarkedText_ExcludesElidedAndActiveLinks() {
    // Arrange
    let markdown =
      "# H1 [Active](https://active.example)\n\n[Elided](https://example.com)\n\n- [ ] Task\n\n## H2"
    let model = EditorModel(markdown: markdown)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 4, offset: 2))
    model.setMarked("変換中", selected: 0..<3)

    // Act
    let headings = EditorAccessibilityNavigator.items(in: model, matching: .headings)
    let links = EditorAccessibilityNavigator.items(in: model, matching: .links)
    let tasks = EditorAccessibilityNavigator.items(in: model, matching: .tasks)

    // Assert
    #expect(headings.count == 2)
    #expect(links.isEmpty)
    #expect(tasks.isEmpty)
  }

  @Test func rotorAndNextItem_EmptyDocumentMisspelledTieBreakAndBoundaries_BehaveDeterministically()
  {
    // Arrange
    let emptyModel = EditorModel(markdown: "")
    let textModel = EditorModel(markdown: "hello world")
    let misspelledInput: [Range<Int>] = [
      -5..<2,
      50..<60,
      0..<5,
      0..<3,
      6..<11,
    ]
    let items = [
      EditorAccessibilityElementInfo(
        paragraphIndex: 0, linearRange: 0..<5, kind: .heading(level: 1), label: "Alpha"),
      EditorAccessibilityElementInfo(
        paragraphIndex: 1, linearRange: 10..<15, kind: .heading(level: 2), label: "Beta"),
      EditorAccessibilityElementInfo(
        paragraphIndex: 2, linearRange: 10..<18, kind: .heading(level: 2), label: "BetaTwo"),
    ]

    // Act
    let emptyHeadings = EditorAccessibilityNavigator.items(in: emptyModel, matching: .headings)
    let emptyLists = EditorAccessibilityNavigator.items(in: emptyModel, matching: .lists)
    let misspelled = EditorAccessibilityNavigator.items(
      in: textModel, matching: .misspelledWords, misspelledRanges: misspelledInput)
    let prevBeforeFirst = EditorAccessibilityNavigator.nextItem(
      in: items, from: 0..<0, forward: false)
    let forwardBetween = EditorAccessibilityNavigator.nextItem(
      in: items, from: 6..<7, forward: true)
    let backwardBetween = EditorAccessibilityNavigator.nextItem(
      in: items, from: 6..<7, forward: false)
    let filteredBackward = EditorAccessibilityNavigator.nextItem(
      in: items, from: 20..<20, forward: false, filter: "alpha")
    let tieBreakBackward = EditorAccessibilityNavigator.nextItem(
      in: items, from: 20..<20, forward: false)
    let emptyNext = EditorAccessibilityNavigator.nextItem(in: [], from: 0..<0, forward: true)

    // Assert
    #expect(emptyHeadings.isEmpty)
    #expect(emptyLists.isEmpty)
    #expect(misspelled.map(\.linearRange) == [0..<2, 0..<3, 0..<5, 6..<11])
    #expect(prevBeforeFirst == nil)
    #expect(forwardBetween?.label == "Beta")
    #expect(backwardBetween?.label == "Alpha")
    #expect(filteredBackward?.label == "Alpha")
    #expect(tieBreakBackward?.label == "BetaTwo")
    #expect(emptyNext == nil)
  }
}
