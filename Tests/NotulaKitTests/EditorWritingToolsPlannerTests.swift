import Foundation
import Testing

@testable import NotulaKit

struct EditorWritingToolsPlannerTests {
  // MARK: - Tests

  @Test func applyReplacement_MultiParagraphMergeAndMultiLineSplit_SupportsSingleUndoRedo() {
    // Arrange
    let source = "> First line\n> Second line"
    let model = EditorModel(markdown: source)
    let mergeRange = 0..<model.linearLength
    let mergedLine = EditorWritingToolsPlanner.StyledLine(
      units: Array("Merged bold".utf16), spans: [InlineSpan(7..<11, .bold)])

    // Act
    let didMerge = EditorWritingToolsPlanner.applyReplacement(
      plainText: "Merged bold",
      styledLines: [mergedLine],
      to: mergeRange,
      in: model,
      isReadOnly: false)
    let countAfterMerge = model.document.count
    let quoteAfterMerge = model.document.paragraphs[0].content.block.quote
    let spansAfterMerge = model.document.paragraphs[0].content.spans
    model.undo()
    let markdownAfterMergeUndo = model.document.exportMarkdown()
    model.redo()
    let markdownAfterMergeRedo = model.document.exportMarkdown()

    let splitLines = [
      EditorWritingToolsPlanner.StyledLine(units: Array("Line 1".utf16), spans: []),
      EditorWritingToolsPlanner.StyledLine(
        units: Array("Line 2".utf16), spans: [InlineSpan(0..<6, .italic)]),
      EditorWritingToolsPlanner.StyledLine(units: Array("Line 3".utf16), spans: []),
    ]
    let didSplit = EditorWritingToolsPlanner.applyReplacement(
      plainText: "Line 1\nLine 2\nLine 3",
      styledLines: splitLines,
      to: 0..<model.linearLength,
      in: model,
      isReadOnly: false)
    let countAfterSplit = model.document.count
    let middleQuote = model.document.paragraphs[1].content.block.quote
    let middleSpans = model.document.paragraphs[1].content.spans
    let markdownAfterSplit = model.document.exportMarkdown()
    model.undo()
    let markdownAfterSplitUndo = model.document.exportMarkdown()
    model.redo()
    let markdownAfterSplitRedo = model.document.exportMarkdown()

    // Assert
    #expect(didMerge)
    #expect(countAfterMerge == 1)
    #expect(quoteAfterMerge == 1)
    #expect(spansAfterMerge.contains(InlineSpan(7..<11, .bold)))
    #expect(markdownAfterMergeUndo == source)
    #expect(markdownAfterMergeRedo == "> Merged **bold**")
    #expect(didSplit)
    #expect(countAfterSplit == 3)
    #expect(middleQuote == 1)
    #expect(middleSpans.contains(InlineSpan(0..<6, .italic)))
    #expect(markdownAfterSplitUndo == "> Merged **bold**")
    #expect(markdownAfterSplitRedo == markdownAfterSplit)
  }

  @Test func canApplyFormattedReplacement_RestrictedBlocksAndTableRules_GuardsCorrectly() {
    // Arrange
    let restrictedModel = EditorModel(
      document: NoteDocument(contents: [
        LineContent("Plain"),
        LineContent(block: BlockStyle(kind: .rule)),
        LineContent(
          block: BlockStyle(kind: .attachment(AttachmentReference(source: "a.png", alt: "A")))),
        LineContent("let x = 1", block: BlockStyle(kind: .code)),
        LineContent("swift", block: BlockStyle(kind: .fence(marker: "```"))),
        LineContent("Note", block: BlockStyle(kind: .alert(.note), quote: 1)),
      ]),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let tableModel = EditorModel(markdown: "| A | B |\n| --- | --- |\n| one | two |")
    let oneStyledLine = [
      EditorWritingToolsPlanner.StyledLine(units: Array("updated".utf16), spans: [])
    ]
    let twoStyledLines = [
      EditorWritingToolsPlanner.StyledLine(units: Array("line1".utf16), spans: []),
      EditorWritingToolsPlanner.StyledLine(units: Array("line2".utf16), spans: []),
    ]
    let newlineInCell = [
      EditorWritingToolsPlanner.StyledLine(units: Array("a\nb".utf16), spans: [])
    ]

    // Act
    let onRule = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 1, offset: 0),
      upper: TextPosition(paragraph: 1, offset: 0),
      in: restrictedModel)
    let onAttachment = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 2, offset: 0),
      upper: TextPosition(paragraph: 2, offset: 0),
      in: restrictedModel)
    let onCode = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 3, offset: 0),
      upper: TextPosition(paragraph: 3, offset: 3),
      in: restrictedModel)
    let onFence = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 4, offset: 0),
      upper: TextPosition(paragraph: 4, offset: 5),
      in: restrictedModel)
    let onAlert = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 5, offset: 0),
      upper: TextPosition(paragraph: 5, offset: 4),
      in: restrictedModel)
    let onTableDelimiter = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 1, offset: 0),
      upper: TextPosition(paragraph: 1, offset: 0),
      in: tableModel)
    let crossTableCells = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 2, offset: 1),
      upper: TextPosition(paragraph: 2, offset: 6),
      in: tableModel)
    let reversedSameParagraph = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 0, offset: 4),
      upper: TextPosition(paragraph: 0, offset: 1),
      in: restrictedModel)
    let reversedPlan = EditorWritingToolsPlanner.replacementPlan(
      for: oneStyledLine,
      lower: TextPosition(paragraph: 0, offset: 4),
      upper: TextPosition(paragraph: 0, offset: 1),
      in: restrictedModel)
    let crossingPlainToRule = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 0, offset: 0),
      upper: TextPosition(paragraph: 1, offset: 0),
      in: restrictedModel)
    let singleTableCell = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: 2, offset: 0),
      upper: TextPosition(paragraph: 2, offset: 3),
      in: tableModel)
    let multiLineInTableCell = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: twoStyledLines,
      lower: TextPosition(paragraph: 2, offset: 0),
      upper: TextPosition(paragraph: 2, offset: 3),
      in: tableModel)
    let newlineInTableCell = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: newlineInCell,
      lower: TextPosition(paragraph: 2, offset: 0),
      upper: TextPosition(paragraph: 2, offset: 3),
      in: tableModel)
    let emptyLines = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: [],
      lower: TextPosition(paragraph: 2, offset: 0),
      upper: TextPosition(paragraph: 2, offset: 3),
      in: tableModel)
    let invalidParagraphs = EditorWritingToolsPlanner.canApplyFormattedReplacement(
      lines: oneStyledLine,
      lower: TextPosition(paragraph: -1, offset: 0),
      upper: TextPosition(paragraph: 99, offset: 0),
      in: tableModel)

    // Assert
    #expect(!onRule)
    #expect(!onAttachment)
    #expect(!onCode)
    #expect(!onFence)
    #expect(!onAlert)
    #expect(!onTableDelimiter)
    #expect(!crossTableCells)
    #expect(!reversedSameParagraph)
    #expect(reversedPlan.operations.isEmpty)
    #expect(!crossingPlainToRule)
    #expect(singleTableCell)
    #expect(!multiLineInTableCell)
    #expect(!newlineInTableCell)
    #expect(!emptyLines)
    #expect(!invalidParagraphs)
  }

  @Test func applyReplacement_EmptyDeletionNoOpMarkedTextAndSurrogateBounds_HandlesSafely() {
    // Arrange
    let model = EditorModel(markdown: "a😀b")

    // Act
    let noOpEmpty = EditorWritingToolsPlanner.applyReplacement(
      plainText: "",
      styledLines: [],
      to: 0..<0,
      in: model,
      isReadOnly: false)
    let didPreserveSurrogateOnSplit = EditorWritingToolsPlanner.applyReplacement(
      plainText: "X",
      styledLines: [EditorWritingToolsPlanner.StyledLine(units: Array("X".utf16), spans: [])],
      to: 0..<2,
      in: model,
      isReadOnly: false)
    let textAfterSurrogateReplace = model.document.paragraphs[0].content.string

    model.setCaret(TextPosition(paragraph: 0, offset: model.document.paragraphs[0].length))
    model.setMarked("かな", selected: 0..<2)
    let didReplaceWhileMarked = EditorWritingToolsPlanner.applyReplacement(
      plainText: "Done",
      styledLines: [EditorWritingToolsPlanner.StyledLine(units: Array("Done".utf16), spans: [])],
      to: 0..<model.linearLength,
      in: model,
      isReadOnly: false)
    let isMarkedAfterReplace = model.marked != nil

    let didClearAll = EditorWritingToolsPlanner.applyReplacement(
      plainText: "",
      styledLines: [],
      to: 0..<model.linearLength,
      in: model,
      isReadOnly: false)
    let textAfterClear = model.document.paragraphs[0].content.string

    // Assert
    #expect(!noOpEmpty)
    #expect(didPreserveSurrogateOnSplit)
    #expect(textAfterSurrogateReplace == "X😀b")
    #expect(didReplaceWhileMarked)
    #expect(!isMarkedAfterReplace)
    #expect(didClearAll)
    #expect(textAfterClear.isEmpty)
  }

  @Test func fontSegmentsAndClampedLinearRange_BoundsAndClipping_ReturnExpectedResults() {
    // Arrange
    let emptyModel = EditorModel(markdown: "")
    let textModel = EditorModel(markdown: "0123456789")
    let spans: [InlineSpan] = [
      InlineSpan(0..<6, .bold),
      InlineSpan(2..<4, .italic),
      InlineSpan(7..<9, .code),
      InlineSpan(0..<10, .strike),
    ]

    // Act
    let clampedEmpty = EditorWritingToolsPlanner.clampedLinearRange(-5..<10, in: emptyModel)
    let clampedOvershoot = EditorWritingToolsPlanner.clampedLinearRange(-3..<999, in: textModel)
    let emptyBoundsSegments = EditorWritingToolsPlanner.fontSegments(in: spans, bounds: 3..<3)
    let clippedSegments = EditorWritingToolsPlanner.fontSegments(in: spans, bounds: 1..<8)

    // Assert
    #expect(clampedEmpty == 0..<0)
    #expect(clampedOvershoot == 0..<10)
    #expect(emptyBoundsSegments.isEmpty)
    #expect(
      clippedSegments
        == [
          EditorWritingToolsPlanner.FontSegment(
            range: 1..<2, isBold: true, isItalic: false, isCode: false),
          EditorWritingToolsPlanner.FontSegment(
            range: 2..<4, isBold: true, isItalic: true, isCode: false),
          EditorWritingToolsPlanner.FontSegment(
            range: 4..<6, isBold: true, isItalic: false, isCode: false),
          EditorWritingToolsPlanner.FontSegment(
            range: 7..<8, isBold: false, isItalic: false, isCode: true),
        ])
  }

  @Test func applyReplacement_ReadOnlyDelimiterAndBOMCRLFMetadata_PreservesGuardsAndLineEndings() {
    // Arrange
    var first = LineContent("First")
    first.hasLeadingBOM = true
    first.originalLineEnding = .crlf
    var second = LineContent("Second")
    second.originalLineEnding = .crlf
    let bomModel = EditorModel(
      document: NoteDocument(contents: [first, second], lineEnding: .crlf),
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let tableModel = EditorModel(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
    let delimiterStart = tableModel.linearStart(of: 1)

    // Act
    let readOnlyApplied = EditorWritingToolsPlanner.applyReplacement(
      plainText: "Blocked",
      styledLines: [EditorWritingToolsPlanner.StyledLine(units: Array("Blocked".utf16), spans: [])],
      to: 0..<5,
      in: bomModel,
      isReadOnly: true)
    let delimiterOnlyApplied = EditorWritingToolsPlanner.applyReplacement(
      plainText: "Blocked",
      styledLines: nil,
      to: delimiterStart..<delimiterStart,
      in: tableModel,
      isReadOnly: false)
    let mergedBOM = EditorWritingToolsPlanner.applyReplacement(
      plainText: "Merged",
      styledLines: [EditorWritingToolsPlanner.StyledLine(units: Array("Merged".utf16), spans: [])],
      to: 0..<bomModel.linearLength,
      in: bomModel,
      isReadOnly: false)
    let bomAfterMerge = bomModel.document.paragraphs[0].content.hasLeadingBOM
    let endingAfterMerge = bomModel.document.paragraphs[0].content.originalLineEnding
    let splitBOM = EditorWritingToolsPlanner.applyReplacement(
      plainText: "Top\nBottom",
      styledLines: [
        EditorWritingToolsPlanner.StyledLine(units: Array("Top".utf16), spans: []),
        EditorWritingToolsPlanner.StyledLine(units: Array("Bottom".utf16), spans: []),
      ],
      to: 0..<bomModel.linearLength,
      in: bomModel,
      isReadOnly: false)
    let bomAfterSplit = bomModel.document.paragraphs[0].content.hasLeadingBOM
    let lastEndingAfterSplit = bomModel.document.paragraphs[1].content.originalLineEnding

    // Assert
    #expect(!readOnlyApplied)
    #expect(!delimiterOnlyApplied)
    #expect(mergedBOM)
    #expect(bomAfterMerge)
    #expect(endingAfterMerge == .crlf)
    #expect(splitBOM)
    #expect(bomAfterSplit)
    #expect(lastEndingAfterSplit == .crlf)
  }
}
