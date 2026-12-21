import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorBoundaryPreservationTests {
  // MARK: - Tests

  @Test func deleteTable_SurroundedByBlankSeparators_RemovesOnlyTableAndUndoes() {
    // Arrange
    let source = "Intro\n\n| A |\n| - |\n| 1 |\n\nOutro"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))

    // Act
    let outcome = EditorTableOperations.deleteTable(in: model)
    let afterDelete = model.document.exportMarkdown()
    let caretAfterDelete = model.caret
    let roundTripProblems = RoundTrip.problems(
      model: model.document.contents, exported: afterDelete)
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterDelete == "Intro\n\n\nOutro")
    #expect(caretAfterDelete == TextPosition(paragraph: 2, offset: 0))
    #expect(roundTripProblems.isEmpty)
    #expect(afterUndo == source)
    #expect(afterRedo == afterDelete)
  }

  @Test func deleteTable_AtStartWithTrailingBlankAndBOM_PreservesTrailingBlankAndTransfersBOM() {
    // Arrange
    let source = "\u{FEFF}| A |\n| - |\n| 1 |\n\nOutro"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorTableOperations.deleteTable(in: model)
    let afterDelete = model.document.exportMarkdown()
    let caretAfterDelete = model.caret
    let hasLeadingBOMOnFirst = model.document.paragraphs[0].content.hasLeadingBOM
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterDelete == "\u{FEFF}\nOutro")
    #expect(hasLeadingBOMOnFirst)
    #expect(caretAfterDelete == TextPosition(paragraph: 0, offset: 0))
    #expect(afterUndo == source)
    #expect(afterRedo == afterDelete)
  }

  @Test func deleteTable_AtEndWithPrecedingBlank_PreservesPrecedingBlankAndPlacesCaretOnBlank() {
    // Arrange
    let source = "Intro\n\n| A |\n| - |\n| 1 |"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 4, offset: 0))

    // Act
    let outcome = EditorTableOperations.deleteTable(in: model)
    let afterDelete = model.document.exportMarkdown()
    let caretAfterDelete = model.caret
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterDelete == "Intro\n")
    #expect(caretAfterDelete == TextPosition(paragraph: 1, offset: 0))
    #expect(afterUndo == source)
    #expect(afterRedo == afterDelete)
  }

  @Test func deleteTable_WithoutBlankSeparators_PreservesAdjacentBlocksAndSeparatesQuotes() {
    // Arrange
    let headingSource = "Intro\n| A |\n| - |\n| 1 |\n# Outro"
    let headingModel = EditorModel(markdown: headingSource)
    headingModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let paragraphContents = [
      LineContent("Intro"),
      LineContent("A", block: BlockStyle(kind: .tableHeader)),
      LineContent(block: BlockStyle(kind: .tableDelimiter(alignments: [.none]))),
      LineContent("1", block: BlockStyle(kind: .tableRow)),
      LineContent("Outro"),
    ]
    let paragraphDocument = NoteDocument(contents: paragraphContents)
    let paragraphModel = EditorModel(
      document: paragraphDocument,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    paragraphModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let quoteSource = "> Quote A\n| A |\n| - |\n| 1 |\n> Quote B"
    let quoteModel = EditorModel(markdown: quoteSource)
    quoteModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let headingOutcome = EditorTableOperations.deleteTable(in: headingModel)
    let afterHeadingDelete = headingModel.document.exportMarkdown()
    let headingCaretAfterDelete = headingModel.caret
    headingModel.undo()
    let headingAfterUndo = headingModel.document.exportMarkdown()

    let paragraphOutcome = EditorTableOperations.deleteTable(in: paragraphModel)
    let paragraphContentsAfterDelete = paragraphModel.document.contents.map(\.string)
    let paragraphCaretAfterDelete = paragraphModel.caret
    paragraphModel.undo()
    let paragraphContentsAfterUndo = paragraphModel.document.contents

    let quoteOutcome = EditorTableOperations.deleteTable(in: quoteModel)
    let quoteAfterDelete = quoteModel.document.exportMarkdown()
    let quoteCaretAfterDelete = quoteModel.caret
    let quoteRoundTripProblems = RoundTrip.problems(
      model: quoteModel.document.contents, exported: quoteAfterDelete)
    quoteModel.undo()
    let quoteAfterUndo = quoteModel.document.exportMarkdown()
    quoteModel.redo()
    let quoteAfterRedo = quoteModel.document.exportMarkdown()

    // Assert
    #expect(headingOutcome == .applied)
    #expect(afterHeadingDelete == "Intro\n# Outro")
    #expect(headingCaretAfterDelete == TextPosition(paragraph: 1, offset: 0))
    #expect(headingAfterUndo == headingSource)

    #expect(paragraphOutcome == .applied)
    #expect(paragraphContentsAfterDelete == ["Intro", "Outro"])
    #expect(paragraphCaretAfterDelete == TextPosition(paragraph: 1, offset: 0))
    #expect(paragraphContentsAfterUndo == paragraphContents)

    #expect(quoteOutcome == .applied)
    #expect(quoteAfterDelete == "> Quote A\n\n> Quote B")
    #expect(quoteCaretAfterDelete == TextPosition(paragraph: 2, offset: 0))
    #expect(quoteRoundTripProblems.isEmpty)
    #expect(quoteAfterUndo == quoteSource)
    #expect(quoteAfterRedo == quoteAfterDelete)
  }

  @Test func pasteNewTable_ReusingEmptyFirstParagraphWithBOM_PreservesLeadingBOM() {
    // Arrange
    let source = "\u{FEFF}"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorTableOperations.paste([["A", "B"], ["1", "2"]], in: model)
    let afterPaste = model.document.exportMarkdown()
    let hasLeadingBOMOnHeader = model.document.paragraphs[0].content.hasLeadingBOM
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(hasLeadingBOMOnHeader)
    #expect(afterPaste == "\u{FEFF}| A | B |\n| --- | --- |\n| 1 | 2 |")
    #expect(afterUndo == source)
    #expect(afterRedo == afterPaste)
  }

  @Test func setAlertKind_TopLevelAdjacentToQuotes_InsertsBlankSeparatorsAndRoundTrips() {
    // Arrange
    let betweenContents = [
      LineContent("Preceding quote", block: BlockStyle(quote: 1)),
      LineContent("Plain body"),
      LineContent("Following quote", block: BlockStyle(quote: 1)),
    ]
    let betweenDocument = NoteDocument(contents: betweenContents)
    let betweenModel = EditorModel(
      document: betweenDocument,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    betweenModel.setCaret(TextPosition(paragraph: 1, offset: 2))

    let markdownSource = "Plain body\n> Following quote"
    let markdownModel = EditorModel(markdown: markdownSource)
    markdownModel.setCaret(TextPosition(paragraph: 0, offset: 2))

    // Act
    let betweenOutcome = EditorAlertOperations.setAlertKind(.note, in: betweenModel)
    let betweenAfterSet = betweenModel.document.exportMarkdown()
    let betweenAlertInfo = EditorAlertOperations.currentAlert(in: betweenModel)
    let betweenRoundTripProblems = RoundTrip.problems(
      model: betweenModel.document.contents, exported: betweenAfterSet)
    betweenModel.undo()
    let betweenContentsAfterUndo = betweenModel.document.contents
    betweenModel.redo()
    let betweenAfterRedo = betweenModel.document.exportMarkdown()

    let markdownOutcome = EditorAlertOperations.setAlertKind(.note, in: markdownModel)
    let markdownAfterSet = markdownModel.document.exportMarkdown()
    let markdownAlertInfo = EditorAlertOperations.currentAlert(in: markdownModel)
    let markdownRoundTripProblems = RoundTrip.problems(
      model: markdownModel.document.contents, exported: markdownAfterSet)
    markdownModel.undo()
    let markdownAfterUndo = markdownModel.document.exportMarkdown()
    markdownModel.redo()
    let markdownAfterRedo = markdownModel.document.exportMarkdown()

    // Assert
    #expect(betweenOutcome == .applied)
    #expect(
      betweenAfterSet == "> Preceding quote\n\n> [!NOTE]\n> Plain body\n\n> Following quote")
    #expect(betweenAlertInfo?.startParagraph == 2)
    #expect(betweenAlertInfo?.endParagraph == 3)
    #expect(betweenRoundTripProblems.isEmpty)
    #expect(betweenContentsAfterUndo == betweenContents)
    #expect(betweenAfterRedo == betweenAfterSet)

    #expect(markdownOutcome == .applied)
    #expect(markdownAfterSet == "> [!NOTE]\n> Plain body\n\n> Following quote")
    #expect(markdownAlertInfo?.startParagraph == 0)
    #expect(markdownAlertInfo?.endParagraph == 1)
    #expect(markdownRoundTripProblems.isEmpty)
    #expect(markdownAfterUndo == markdownSource)
    #expect(markdownAfterRedo == markdownAfterSet)
  }

  @Test func setAlertKind_ExistingQuotedParagraph_KeepsAdjacentQuoteBehavior() {
    // Arrange
    let source = "> Line one\n> Line two"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorAlertOperations.setAlertKind(.tip, in: model)
    let afterSet = model.document.exportMarkdown()
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterSet == "> [!TIP]\n> Line one\n> Line two")
    #expect(afterUndo == source)
  }

  @Test func convertToAlert_TopLevelAdjacentToQuotes_InsertsBlankSeparatorsAndRoundTrips() {
    // Arrange
    let betweenContents = [
      LineContent("Preceding quote", block: BlockStyle(quote: 1)),
      LineContent("Plain body"),
      LineContent("Following quote", block: BlockStyle(quote: 1)),
    ]
    let betweenDocument = NoteDocument(contents: betweenContents)
    let betweenModel = EditorModel(
      document: betweenDocument,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    betweenModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let markdownSource = "Plain body\n> Following quote"
    let markdownModel = EditorModel(markdown: markdownSource)
    markdownModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let betweenOutcome = EditorBlockConverter.convert(.alert(.warning), in: betweenModel)
    let betweenAfterConvert = betweenModel.document.exportMarkdown()
    let betweenAlertInfo = EditorAlertOperations.currentAlert(in: betweenModel)
    let betweenRoundTripProblems = RoundTrip.problems(
      model: betweenModel.document.contents, exported: betweenAfterConvert)
    betweenModel.undo()
    let betweenContentsAfterUndo = betweenModel.document.contents
    betweenModel.redo()
    let betweenAfterRedo = betweenModel.document.exportMarkdown()

    let markdownOutcome = EditorBlockConverter.convert(.alert(.warning), in: markdownModel)
    let markdownAfterConvert = markdownModel.document.exportMarkdown()
    let markdownAlertInfo = EditorAlertOperations.currentAlert(in: markdownModel)
    let markdownRoundTripProblems = RoundTrip.problems(
      model: markdownModel.document.contents, exported: markdownAfterConvert)
    markdownModel.undo()
    let markdownAfterUndo = markdownModel.document.exportMarkdown()
    markdownModel.redo()
    let markdownAfterRedo = markdownModel.document.exportMarkdown()

    // Assert
    #expect(betweenOutcome == .applied)
    #expect(
      betweenAfterConvert
        == "> Preceding quote\n\n> [!WARNING]\n> Plain body\n\n> Following quote")
    #expect(betweenAlertInfo?.startParagraph == 2)
    #expect(betweenAlertInfo?.endParagraph == 3)
    #expect(betweenRoundTripProblems.isEmpty)
    #expect(betweenContentsAfterUndo == betweenContents)
    #expect(betweenAfterRedo == betweenAfterConvert)

    #expect(markdownOutcome == .applied)
    #expect(markdownAfterConvert == "> [!WARNING]\n> Plain body\n\n> Following quote")
    #expect(markdownAlertInfo?.startParagraph == 0)
    #expect(markdownAlertInfo?.endParagraph == 1)
    #expect(markdownRoundTripProblems.isEmpty)
    #expect(markdownAfterUndo == markdownSource)
    #expect(markdownAfterRedo == markdownAfterConvert)
  }

  @Test func convertToQuote_TopLevelAdjacentToAlerts_InsertsBlankSeparatorsAndRoundTrips() {
    // Arrange
    let betweenContents = [
      LineContent(block: BlockStyle(kind: .alert(.note), quote: 1)),
      LineContent("Note body", block: BlockStyle(quote: 1)),
      LineContent("Plain line"),
      LineContent(block: BlockStyle(kind: .alert(.warning), quote: 1)),
      LineContent("Warning body", block: BlockStyle(quote: 1)),
    ]
    let betweenDocument = NoteDocument(contents: betweenContents)
    let betweenModel = EditorModel(
      document: betweenDocument,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    betweenModel.setCaret(TextPosition(paragraph: 2, offset: 0))

    let markdownSource = "Plain line\n> [!WARNING]\n> Warning body"
    let markdownModel = EditorModel(markdown: markdownSource)
    markdownModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let betweenOutcome = EditorBlockConverter.convert(.quote, in: betweenModel)
    let betweenAfterConvert = betweenModel.document.exportMarkdown()
    let betweenRoundTripProblems = RoundTrip.problems(
      model: betweenModel.document.contents, exported: betweenAfterConvert)
    betweenModel.undo()
    let betweenContentsAfterUndo = betweenModel.document.contents
    betweenModel.redo()
    let betweenAfterRedo = betweenModel.document.exportMarkdown()

    let markdownOutcome = EditorBlockConverter.convert(.quote, in: markdownModel)
    let markdownAfterConvert = markdownModel.document.exportMarkdown()
    let markdownRoundTripProblems = RoundTrip.problems(
      model: markdownModel.document.contents, exported: markdownAfterConvert)
    markdownModel.undo()
    let markdownAfterUndo = markdownModel.document.exportMarkdown()
    markdownModel.redo()
    let markdownAfterRedo = markdownModel.document.exportMarkdown()

    // Assert
    #expect(betweenOutcome == .applied)
    #expect(
      betweenAfterConvert
        == "> [!NOTE]\n> Note body\n\n> Plain line\n\n> [!WARNING]\n> Warning body")
    #expect(betweenRoundTripProblems.isEmpty)
    #expect(betweenContentsAfterUndo == betweenContents)
    #expect(betweenAfterRedo == betweenAfterConvert)

    #expect(markdownOutcome == .applied)
    #expect(markdownAfterConvert == "> Plain line\n\n> [!WARNING]\n> Warning body")
    #expect(markdownRoundTripProblems.isEmpty)
    #expect(markdownAfterUndo == markdownSource)
    #expect(markdownAfterRedo == markdownAfterConvert)
  }

  @Test func convertToQuote_ExistingQuotedParagraph_NestsWithoutInsertingBlankLines() {
    // Arrange
    let source = "> First\n> Second\n> Third"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let outcome = EditorBlockConverter.convert(.quote, in: model)
    let paragraphCount = model.document.count
    let quoteLevels = model.document.paragraphs.map(\.content.block.quote)
    let afterConvert = model.document.exportMarkdown()
    let roundTripProblems = RoundTrip.problems(
      model: model.document.contents, exported: afterConvert)
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(paragraphCount == 3)
    #expect(quoteLevels == [1, 2, 1])
    #expect(afterConvert == "> First\n> > Second\n>\n> Third")
    #expect(roundTripProblems.isEmpty)
    #expect(afterUndo == source)
  }

  @Test
  func deleteFootnote_DefinitionAtStartFollowedByBlankAndBodyWithBOM_RemovesBlankAndTransfersBOM() {
    // Arrange
    let source = "\u{FEFF}[^1]: Definition\n\nBody[^1]"
    let model = EditorModel(markdown: source)

    // Act
    let outcome = EditorFootnoteOperations.deleteFootnote(label: "1", in: model)
    let afterDelete = model.document.exportMarkdown()
    let hasLeadingBOMOnFirst = model.document.paragraphs[0].content.hasLeadingBOM
    model.undo()
    let afterUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterDelete == "\u{FEFF}Body")
    #expect(hasLeadingBOMOnFirst)
    #expect(afterUndo == source)
    #expect(afterRedo == afterDelete)
  }

  @Test
  func deleteFootnote_DefinitionAtStartWithOnlyTrailingBlank_PreservesSingleEmptyParagraphWithBOM()
  {
    // Arrange
    let source = "\u{FEFF}[^1]: Definition\n"
    let model = EditorModel(markdown: source)

    // Act
    let outcome = EditorFootnoteOperations.deleteFootnote(label: "1", in: model)
    let afterDelete = model.document.exportMarkdown()
    let countAfterDelete = model.document.count
    let hasLeadingBOMOnFirst = model.document.paragraphs[0].content.hasLeadingBOM
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(countAfterDelete == 1)
    #expect(afterDelete == "\u{FEFF}")
    #expect(hasLeadingBOMOnFirst)
    #expect(afterUndo == source)
  }
}
