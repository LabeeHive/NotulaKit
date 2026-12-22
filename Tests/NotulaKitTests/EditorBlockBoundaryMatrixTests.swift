import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorBlockBoundaryMatrixTests {
  // MARK: - Nested types

  private enum BlockFixture: String, CaseIterable {
    case paragraph
    case heading
    case bulletList
    case orderedList
    case taskList
    case looseNestedList
    case blockquote
    case githubAlert
    case obsidianCallout
    case fencedCode
    case table
    case rule
    case attachment
    case htmlBlock
    case mathBlock

    var isQuoteBased: Bool {
      switch self {
      case .blockquote, .githubAlert, .obsidianCallout:
        true
      default:
        false
      }
    }

    var isAttachment: Bool {
      self == .attachment
    }

    func markdown(tag: String) -> String {
      switch self {
      case .paragraph:
        return "Paragraph \(tag) line"
      case .heading:
        return "## Heading \(tag)"
      case .bulletList:
        return "- Bullet \(tag)"
      case .orderedList:
        return "1. Ordered \(tag)"
      case .taskList:
        return "- [ ] Task \(tag)"
      case .looseNestedList:
        return "- Parent \(tag)\n\n  - Child \(tag)"
      case .blockquote:
        return "> Quote \(tag) 1\n> Quote \(tag) 2"
      case .githubAlert:
        return "> [!NOTE]\n> Alert \(tag)"
      case .obsidianCallout:
        return "> [!TIP]- Callout \(tag)\n> Body \(tag)"
      case .fencedCode:
        return "```swift\nlet value\(tag) = 1\n```"
      case .table:
        return "| Col \(tag) | Val |\n| --- | --- |\n| R\(tag) | 1 |"
      case .rule:
        return tag == "Alpha" ? "---" : "***"
      case .attachment:
        return "![Alt \(tag)](image-\(tag).png)"
      case .htmlBlock:
        return "<div>\nHTML \(tag)\n</div>"
      case .mathBlock:
        return "$$\nx_\(tag) + 1\n$$"
      }
    }
  }

  // MARK: - Properties

  private static let attachmentCodec = GFMMarkdownCodec(
    attachmentAdapters: [GFMAttachmentSyntaxAdapter()])

  // MARK: - Tests

  @Test(arguments: [1, 2])
  func moveDown_AllPairwiseBlockCombinationsWithBlankSeparators_SwapsCleanlyAndUndoes(
    blankLineCount: Int
  ) {
    // Arrange
    let separator = String(repeating: "\n", count: blankLineCount + 1)
    let fixtures = BlockFixture.allCases

    // Act & Assert
    for first in fixtures {
      for second in fixtures {
        let firstMarkdown = first.markdown(tag: "Alpha")
        let secondMarkdown = second.markdown(tag: "Beta")
        let source = firstMarkdown + separator + secondMarkdown
        let hasAttachment = first.isAttachment || second.isAttachment
        let model = makeModel(markdown: source, hasAttachment: hasAttachment)
        model.setCaret(TextPosition(paragraph: 0, offset: 0))

        let outcome = EditorBlockOperations.moveDown(in: model)
        let afterMove = exportMarkdown(from: model, hasAttachment: hasAttachment)
        let problems = roundTripProblems(
          in: model, exported: afterMove, hasAttachment: hasAttachment)
        model.undo()
        let afterUndo = exportMarkdown(from: model, hasAttachment: hasAttachment)
        model.redo()
        let afterRedo = exportMarkdown(from: model, hasAttachment: hasAttachment)

        let expectedSwapped = secondMarkdown + separator + firstMarkdown
        let pairLabel = "\(first.rawValue)->\(second.rawValue) (\(blankLineCount) blanks)"
        #expect(outcome == .applied, Comment(rawValue: pairLabel))
        #expect(afterMove == expectedSwapped, Comment(rawValue: pairLabel))
        #expect(problems.isEmpty, Comment(rawValue: "\(pairLabel): \(problems)"))
        #expect(afterUndo.utf8.elementsEqual(source.utf8), Comment(rawValue: pairLabel))
        #expect(afterRedo.utf8.elementsEqual(afterMove.utf8), Comment(rawValue: pairLabel))
      }
    }
  }

  @Test(arguments: [1, 2])
  func moveUp_AllPairwiseBlockCombinationsWithBlankSeparators_SwapsCleanlyAndUndoes(
    blankLineCount: Int
  ) throws {
    // Arrange
    let separator = String(repeating: "\n", count: blankLineCount + 1)
    let fixtures = BlockFixture.allCases

    // Act & Assert
    for first in fixtures {
      for second in fixtures {
        let firstMarkdown = first.markdown(tag: "Alpha")
        let secondMarkdown = second.markdown(tag: "Beta")
        let source = firstMarkdown + separator + secondMarkdown
        let hasAttachment = first.isAttachment || second.isAttachment
        let model = makeModel(markdown: source, hasAttachment: hasAttachment)
        let firstBlockRange = try resolveBlockRange(at: 0, in: model)
        let secondBlockIndex = firstBlockRange.upperBound + blankLineCount + 1
        model.setCaret(TextPosition(paragraph: secondBlockIndex, offset: 0))

        let outcome = EditorBlockOperations.moveUp(in: model)
        let afterMove = exportMarkdown(from: model, hasAttachment: hasAttachment)
        let problems = roundTripProblems(
          in: model, exported: afterMove, hasAttachment: hasAttachment)
        model.undo()
        let afterUndo = exportMarkdown(from: model, hasAttachment: hasAttachment)
        model.redo()
        let afterRedo = exportMarkdown(from: model, hasAttachment: hasAttachment)

        let expectedSwapped = secondMarkdown + separator + firstMarkdown
        let pairLabel = "\(first.rawValue)<-\(second.rawValue) (\(blankLineCount) blanks)"
        #expect(outcome == .applied, Comment(rawValue: pairLabel))
        #expect(afterMove == expectedSwapped, Comment(rawValue: pairLabel))
        #expect(problems.isEmpty, Comment(rawValue: "\(pairLabel): \(problems)"))
        #expect(afterUndo.utf8.elementsEqual(source.utf8), Comment(rawValue: pairLabel))
        #expect(afterRedo.utf8.elementsEqual(afterMove.utf8), Comment(rawValue: pairLabel))
      }
    }
  }

  @Test(arguments: [
    (hasBOM: false, lineEnding: "\n"),
    (hasBOM: true, lineEnding: "\n"),
    (hasBOM: true, lineEnding: "\r\n"),
  ])
  func duplicate_AllBlockTypesWithSurroundingBlanksBOMAndCRLF_ProducesDistinctBlocksAndUndoes(
    hasBOM: Bool,
    lineEnding: String
  ) throws {
    // Arrange
    let bom = hasBOM ? "\u{FEFF}" : ""
    let blank = lineEnding + lineEnding

    // Act & Assert
    for fixture in BlockFixture.allCases {
      let blockText = fixture.markdown(tag: "Alpha").replacingOccurrences(
        of: "\n", with: lineEnding)
      let source = bom + blockText + blank + "Tail"
      let hasAttachment = fixture.isAttachment
      let model = makeModel(markdown: source, hasAttachment: hasAttachment)
      let originalBlockRange = try resolveBlockRange(at: 0, in: model)
      let originalBlockLength = originalBlockRange.count

      model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let outcome = EditorBlockOperations.duplicate(in: model)
      let afterDuplicate = exportMarkdown(from: model, hasAttachment: hasAttachment)
      let problems = roundTripProblems(
        in: model, exported: afterDuplicate, hasAttachment: hasAttachment)

      let reimportedModel = makeModel(markdown: afterDuplicate, hasAttachment: hasAttachment)
      let firstReimportedRange = try resolveBlockRange(at: 0, in: reimportedModel)
      let secondStartIndex = nextNonBlankIndex(
        after: firstReimportedRange.upperBound, in: reimportedModel)
      let secondReimportedRange = try resolveBlockRange(at: secondStartIndex, in: reimportedModel)
      let hasExpectedBOMCount =
        !hasBOM || afterDuplicate.components(separatedBy: "\u{FEFF}").count == 2
      let hasLeadingBOMOnFirst =
        !hasBOM || reimportedModel.document.paragraphs[0].content.hasLeadingBOM
      let hasNoBOMOnSecond =
        !reimportedModel.document.paragraphs[secondReimportedRange.lowerBound].content.hasLeadingBOM

      model.undo()
      let afterUndo = exportMarkdown(from: model, hasAttachment: hasAttachment)
      model.redo()
      let afterRedo = exportMarkdown(from: model, hasAttachment: hasAttachment)

      let label = "\(fixture.rawValue) bom=\(hasBOM) crlf=\(lineEnding == "\r\n")"
      #expect(outcome == .applied, Comment(rawValue: label))
      #expect(firstReimportedRange.count == originalBlockLength, Comment(rawValue: label))
      #expect(secondReimportedRange.count == originalBlockLength, Comment(rawValue: label))
      #expect(
        secondReimportedRange.lowerBound > firstReimportedRange.upperBound,
        Comment(rawValue: label))
      #expect(problems.isEmpty, Comment(rawValue: "\(label): \(problems)"))
      #expect(hasExpectedBOMCount, Comment(rawValue: label))
      #expect(hasLeadingBOMOnFirst, Comment(rawValue: label))
      #expect(hasNoBOMOnSecond, Comment(rawValue: label))
      #expect(afterUndo.utf8.elementsEqual(source.utf8), Comment(rawValue: label))
      #expect(afterRedo.utf8.elementsEqual(afterDuplicate.utf8), Comment(rawValue: label))
    }
  }

  @Test(arguments: ["\n", "\r\n"])
  func delete_AllBlockTypesAtStartMiddleAndEndWithBOMAndCRLF_PreservesBlanksAndUndoes(
    lineEnding: String
  ) {
    // Arrange
    let blank = lineEnding + lineEnding

    // Act & Assert
    for fixture in BlockFixture.allCases {
      let blockText = fixture.markdown(tag: "Alpha").replacingOccurrences(
        of: "\n", with: lineEnding)
      let hasAttachment = fixture.isAttachment

      let startSource = "\u{FEFF}" + blockText + blank + "After"
      let startModel = makeModel(markdown: startSource, hasAttachment: hasAttachment)
      startModel.setCaret(TextPosition(paragraph: 0, offset: 0))
      let startOutcome = EditorBlockOperations.delete(in: startModel)
      let startAfter = exportMarkdown(from: startModel, hasAttachment: hasAttachment)
      let hasLeadingBOMAfterStartDelete = startModel.document.paragraphs[0].content.hasLeadingBOM
      let startProblems = roundTripProblems(
        in: startModel, exported: startAfter, hasAttachment: hasAttachment)
      startModel.undo()
      let startUndo = exportMarkdown(from: startModel, hasAttachment: hasAttachment)
      startModel.redo()
      let startRedo = exportMarkdown(from: startModel, hasAttachment: hasAttachment)

      let middleSource = "Before" + blank + blockText + blank + "After"
      let middleModel = makeModel(markdown: middleSource, hasAttachment: hasAttachment)
      middleModel.setCaret(TextPosition(paragraph: 2, offset: 0))
      let middleOutcome = EditorBlockOperations.delete(in: middleModel)
      let middleAfter = exportMarkdown(from: middleModel, hasAttachment: hasAttachment)
      let middleProblems = roundTripProblems(
        in: middleModel, exported: middleAfter, hasAttachment: hasAttachment)
      middleModel.undo()
      let middleUndo = exportMarkdown(from: middleModel, hasAttachment: hasAttachment)
      middleModel.redo()
      let middleRedo = exportMarkdown(from: middleModel, hasAttachment: hasAttachment)

      let endSource = "Before" + blank + blockText
      let endModel = makeModel(markdown: endSource, hasAttachment: hasAttachment)
      endModel.setCaret(TextPosition(paragraph: 2, offset: 0))
      let endOutcome = EditorBlockOperations.delete(in: endModel)
      let endAfter = exportMarkdown(from: endModel, hasAttachment: hasAttachment)
      let endProblems = roundTripProblems(
        in: endModel, exported: endAfter, hasAttachment: hasAttachment)
      endModel.undo()
      let endUndo = exportMarkdown(from: endModel, hasAttachment: hasAttachment)
      endModel.redo()
      let endRedo = exportMarkdown(from: endModel, hasAttachment: hasAttachment)

      let label = "\(fixture.rawValue) crlf=\(lineEnding == "\r\n")"
      #expect(startOutcome == .applied, Comment(rawValue: "start \(label)"))
      #expect(startAfter == "\u{FEFF}" + lineEnding + "After", Comment(rawValue: "start \(label)"))
      #expect(hasLeadingBOMAfterStartDelete, Comment(rawValue: "start BOM \(label)"))
      #expect(startProblems.isEmpty, Comment(rawValue: "start \(label): \(startProblems)"))
      #expect(startUndo.utf8.elementsEqual(startSource.utf8), Comment(rawValue: "start \(label)"))
      #expect(startRedo.utf8.elementsEqual(startAfter.utf8), Comment(rawValue: "start \(label)"))

      #expect(middleOutcome == .applied, Comment(rawValue: "middle \(label)"))
      #expect(
        middleAfter == "Before" + blank + lineEnding + "After", Comment(rawValue: "middle \(label)")
      )
      #expect(middleProblems.isEmpty, Comment(rawValue: "middle \(label): \(middleProblems)"))
      #expect(
        middleUndo.utf8.elementsEqual(middleSource.utf8), Comment(rawValue: "middle \(label)"))
      #expect(
        middleRedo.utf8.elementsEqual(middleAfter.utf8), Comment(rawValue: "middle \(label)"))

      #expect(endOutcome == .applied, Comment(rawValue: "end \(label)"))
      #expect(endAfter == "Before" + lineEnding, Comment(rawValue: "end \(label)"))
      #expect(endProblems.isEmpty, Comment(rawValue: "end \(label): \(endProblems)"))
      #expect(endUndo.utf8.elementsEqual(endSource.utf8), Comment(rawValue: "end \(label)"))
      #expect(endRedo.utf8.elementsEqual(endAfter.utf8), Comment(rawValue: "end \(label)"))
    }
  }

  @Test func delete_AllBlockTypesBetweenQuotes_PreventsQuoteMergingAndUndoes() throws {
    // Arrange
    let fixtures = BlockFixture.allCases

    // Act & Assert
    for fixture in fixtures {
      let hasAttachment = fixture.isAttachment
      let blockText = fixture.markdown(tag: "Alpha")
      let blankSeparatedSource = "> Quote A\n\n" + blockText + "\n\n> Quote B"
      let blankSeparatedModel = makeModel(
        markdown: blankSeparatedSource, hasAttachment: hasAttachment)
      blankSeparatedModel.setCaret(TextPosition(paragraph: 2, offset: 0))

      let blankOutcome = EditorBlockOperations.delete(in: blankSeparatedModel)
      let blankAfter = exportMarkdown(from: blankSeparatedModel, hasAttachment: hasAttachment)
      let blankProblems = roundTripProblems(
        in: blankSeparatedModel, exported: blankAfter, hasAttachment: hasAttachment)
      let firstQuoteRange = try resolveBlockRange(at: 0, in: blankSeparatedModel)
      let secondQuoteRange = try resolveBlockRange(at: 3, in: blankSeparatedModel)
      blankSeparatedModel.undo()
      let blankUndo = exportMarkdown(from: blankSeparatedModel, hasAttachment: hasAttachment)

      let label = fixture.rawValue
      #expect(blankOutcome == .applied, Comment(rawValue: "blank \(label)"))
      #expect(blankAfter == "> Quote A\n\n\n> Quote B", Comment(rawValue: "blank \(label)"))
      #expect(firstQuoteRange == 0...0, Comment(rawValue: "blank \(label)"))
      #expect(secondQuoteRange == 3...3, Comment(rawValue: "blank \(label)"))
      #expect(blankProblems.isEmpty, Comment(rawValue: "blank \(label): \(blankProblems)"))
      #expect(
        blankUndo.utf8.elementsEqual(blankSeparatedSource.utf8),
        Comment(rawValue: "blank \(label)"))

      guard !fixture.isQuoteBased else { continue }
      let tightModel: EditorModel
      let expectedUndoContents: [LineContent]
      if fixture == .paragraph {
        let contents = [
          LineContent("Quote A", block: BlockStyle(quote: 1)),
          LineContent("Paragraph Alpha line"),
          LineContent("Quote B", block: BlockStyle(quote: 1)),
        ]
        tightModel = EditorModel(
          document: NoteDocument(contents: contents),
          history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
        expectedUndoContents = contents
      } else {
        let tightBlockText = fixture == .htmlBlock ? "<pre>\nHTML Alpha\n</pre>" : blockText
        let tightSource = "> Quote A\n" + tightBlockText + "\n> Quote B"
        tightModel = makeModel(markdown: tightSource, hasAttachment: hasAttachment)
        expectedUndoContents = tightModel.document.contents
      }
      tightModel.setCaret(TextPosition(paragraph: 1, offset: 0))

      let tightOutcome = EditorBlockOperations.delete(in: tightModel)
      let tightAfter = exportMarkdown(from: tightModel, hasAttachment: hasAttachment)
      let tightProblems = roundTripProblems(
        in: tightModel, exported: tightAfter, hasAttachment: hasAttachment)
      let tightFirstRange = try resolveBlockRange(at: 0, in: tightModel)
      let tightSecondRange = try resolveBlockRange(at: 2, in: tightModel)
      tightModel.undo()
      let tightUndoContents = tightModel.document.contents

      #expect(tightOutcome == .applied, Comment(rawValue: "tight \(label)"))
      #expect(tightAfter == "> Quote A\n\n> Quote B", Comment(rawValue: "tight \(label)"))
      #expect(tightFirstRange == 0...0, Comment(rawValue: "tight \(label)"))
      #expect(tightSecondRange == 2...2, Comment(rawValue: "tight \(label)"))
      #expect(tightProblems.isEmpty, Comment(rawValue: "tight \(label): \(tightProblems)"))
      #expect(tightUndoContents == expectedUndoContents, Comment(rawValue: "tight \(label)"))
    }
  }

  @Test func delete_AllNonQuoteBlockTypesBetweenQuoteAndAlert_InsertsSeparatorAndUndoes() throws {
    // Arrange
    let fixtures = BlockFixture.allCases.filter { !$0.isQuoteBased }

    // Act & Assert
    for fixture in fixtures {
      let hasAttachment = fixture.isAttachment
      let blockText = fixture.markdown(tag: "Alpha")
      let model: EditorModel
      let expectedUndoContents: [LineContent]
      if fixture == .paragraph {
        let contents = [
          LineContent("Quote A", block: BlockStyle(quote: 1)),
          LineContent("Paragraph Alpha line"),
          LineContent(block: BlockStyle(kind: .alert(.note), quote: 1)),
          LineContent("Alert body", block: BlockStyle(quote: 1)),
        ]
        model = EditorModel(
          document: NoteDocument(contents: contents),
          history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
        expectedUndoContents = contents
      } else {
        let tightBlockText = fixture == .htmlBlock ? "<pre>\nHTML Alpha\n</pre>" : blockText
        let tightSource = "> Quote A\n" + tightBlockText + "\n> [!NOTE]\n> Alert body"
        model = makeModel(markdown: tightSource, hasAttachment: hasAttachment)
        expectedUndoContents = model.document.contents
      }
      model.setCaret(TextPosition(paragraph: 1, offset: 0))

      let outcome = EditorBlockOperations.delete(in: model)
      let afterDelete = exportMarkdown(from: model, hasAttachment: hasAttachment)
      let problems = roundTripProblems(
        in: model, exported: afterDelete, hasAttachment: hasAttachment)
      let quoteRange = try resolveBlockRange(at: 0, in: model)
      let alertRange = try resolveBlockRange(at: 2, in: model)
      model.undo()
      let undoContents = model.document.contents

      let label = fixture.rawValue
      #expect(outcome == .applied, Comment(rawValue: label))
      #expect(afterDelete == "> Quote A\n\n> [!NOTE]\n> Alert body", Comment(rawValue: label))
      #expect(quoteRange == 0...0, Comment(rawValue: label))
      #expect(alertRange == 2...3, Comment(rawValue: label))
      #expect(problems.isEmpty, Comment(rawValue: "\(label): \(problems)"))
      #expect(undoContents == expectedUndoContents, Comment(rawValue: label))
    }
  }

  @Test func duplicate_MultiBlockSelectionsAcrossCollidingPairs_RoundTripsAndUndoes() {
    // Arrange
    let fixtures: [BlockFixture] = [
      .paragraph, .heading, .blockquote, .githubAlert, .table, .attachment, .htmlBlock, .mathBlock,
    ]

    // Act & Assert
    for first in fixtures {
      for second in fixtures {
        let source = first.markdown(tag: "Alpha") + "\n\n" + second.markdown(tag: "Beta")
        let hasAttachment = first.isAttachment || second.isAttachment
        let model = makeModel(markdown: source, hasAttachment: hasAttachment)
        let lastIndex = model.document.count - 1
        model.select(
          anchor: TextPosition(paragraph: 0, offset: 0),
          head: TextPosition(
            paragraph: lastIndex, offset: model.document.paragraphs[lastIndex].length))

        let outcome = EditorBlockOperations.duplicate(in: model)
        let afterDuplicate = exportMarkdown(from: model, hasAttachment: hasAttachment)
        let problems = roundTripProblems(
          in: model, exported: afterDuplicate, hasAttachment: hasAttachment)
        model.undo()
        let afterUndo = exportMarkdown(from: model, hasAttachment: hasAttachment)
        model.redo()
        let afterRedo = exportMarkdown(from: model, hasAttachment: hasAttachment)

        let label = "\(first.rawValue)+\(second.rawValue)"
        #expect(outcome == .applied, Comment(rawValue: label))
        #expect(problems.isEmpty, Comment(rawValue: "\(label): \(problems)"))
        #expect(afterUndo.utf8.elementsEqual(source.utf8), Comment(rawValue: label))
        #expect(afterRedo.utf8.elementsEqual(afterDuplicate.utf8), Comment(rawValue: label))
      }
    }
  }

  // MARK: - Private methods

  private func makeModel(markdown: String, hasAttachment: Bool) -> EditorModel {
    guard hasAttachment else {
      return EditorModel(markdown: markdown)
    }
    let document = NoteDocument(source: markdown, codec: Self.attachmentCodec)
    return EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
  }

  private func exportMarkdown(from model: EditorModel, hasAttachment: Bool) -> String {
    guard hasAttachment else {
      return model.document.exportMarkdown()
    }
    return model.document.export(using: Self.attachmentCodec)
  }

  private func roundTripProblems(
    in model: EditorModel,
    exported: String,
    hasAttachment: Bool
  ) -> [String] {
    guard hasAttachment else {
      return RoundTrip.problems(model: model.document.contents, exported: exported)
    }
    var problems: [String] = []
    let reopened = NoteDocument(source: exported, codec: Self.attachmentCodec)
    let reexported = reopened.export(using: Self.attachmentCodec)
    if reexported != exported {
      problems.append(
        "reopening attachment document changed export:\n\(exported)\n---\n\(reexported)")
    }
    if reopened.contents != model.document.contents {
      problems.append("reopening attachment document changed model contents")
    }
    return problems
  }

  private func resolveBlockRange(at paragraph: Int, in model: EditorModel) throws -> ClosedRange<
    Int
  > {
    model.setCaret(TextPosition(paragraph: paragraph, offset: 0))
    let resolved = try EditorBlockOperations.resolveRange(in: model).get()
    return resolved.paragraphRange
  }

  private func nextNonBlankIndex(after index: Int, in model: EditorModel) -> Int {
    var cursor = index + 1
    while cursor < model.document.count,
      EditorBlockBoundary.isPlainTopLevelBlankLine(model.document.paragraphs[cursor].content)
    {
      cursor += 1
    }
    return cursor
  }
}
