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

  @Test func blockConverter_ProtectedLiteralContexts_RejectsAllConversions() {
    // Arrange
    struct ProtectedFixture {
      let label: String
      let source: String
      let caretParagraph: Int
    }

    let fixtures: [ProtectedFixture] = [
      ProtectedFixture(
        label: "frontmatter-open", source: "---\ntitle: Note\n---\n\nBody", caretParagraph: 0),
      ProtectedFixture(
        label: "frontmatter-body", source: "---\ntitle: Note\n---\n\nBody", caretParagraph: 1),
      ProtectedFixture(
        label: "frontmatter-close", source: "---\ntitle: Note\n---\n\nBody", caretParagraph: 2),
      ProtectedFixture(label: "display-math", source: "$$\nx + 1\n$$", caretParagraph: 1),
      ProtectedFixture(label: "html-block", source: "<div>\nhello\n</div>", caretParagraph: 1),
      ProtectedFixture(label: "obsidian-comment", source: "%%\nhidden\n%%", caretParagraph: 1),
    ]
    let targets: [EditorBlockTarget] = [
      .paragraph, .heading(level: 1), .bullet, .quote, .codeBlock(language: "swift"),
      .table(columns: 2), .displayMath, .rule, .alert(.note),
    ]

    // Act & Assert
    for fixture in fixtures {
      let model = EditorModel(markdown: fixture.source)
      model.setCaret(TextPosition(paragraph: fixture.caretParagraph, offset: 0))

      let available = EditorBlockConverter.availableTargets(in: model)
      #expect(available.isEmpty, Comment(rawValue: fixture.label))

      for target in targets {
        let outcome = EditorBlockConverter.convert(target, in: model)
        #expect(
          outcome == .rejected(.unsupportedContext),
          Comment(rawValue: "\(fixture.label) -> \(target)"))
        #expect(
          model.document.exportMarkdown() == fixture.source,
          Comment(rawValue: "\(fixture.label) mutated for \(target)"))
        #expect(!model.history.canUndo, Comment(rawValue: fixture.label))
      }
    }
  }

  @Test
  func convertAlertToParagraph_MixedBodyWithAttachmentTableRuleAndCode_PreservesBlocksAndUndoes() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let source = """
      > [!NOTE]
      > ![img](a.png)
      > | A | B |
      > | --- | --- |
      > | 1 | 2 |
      > ---
      > ```swift
      > let x = 1
      > ```
      > > Nested
      """
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorBlockConverter.convert(.paragraph, in: model)
    let blocksAfter = model.document.paragraphs.map(\.content.block)
    let exported = model.document.export(using: codec)
    let reopened = NoteDocument(source: exported, codec: codec)
    model.undo()
    let restored = model.document.export(using: codec)

    // Assert
    #expect(outcome == .applied)
    #expect(blocksAfter.count == 9)
    #expect(blocksAfter[0].kind.isAttachment)
    #expect(blocksAfter[0].quote == 0)
    #expect(blocksAfter[1].kind == .tableHeader)
    #expect(blocksAfter[1].quote == 0)
    #expect(blocksAfter[2].kind.isTable)
    #expect(blocksAfter[3].kind == .tableRow)
    #expect(blocksAfter[4].kind == .rule)
    #expect(blocksAfter[4].quote == 0)
    if case .fence = blocksAfter[5].kind {
      #expect(blocksAfter[5].quote == 0)
    } else {
      Issue.record("Expected opening fence at index 5, got \(blocksAfter[5])")
    }
    #expect(blocksAfter[6].kind == .code)
    #expect(blocksAfter[6].quote == 0)
    if case .fence = blocksAfter[7].kind {
      #expect(blocksAfter[7].quote == 0)
    } else {
      Issue.record("Expected closing fence at index 7, got \(blocksAfter[7])")
    }
    #expect(blocksAfter[8].kind == .paragraph)
    #expect(blocksAfter[8].quote == 1)
    #expect(reopened.export(using: codec) == exported)
    #expect(restored == source)
  }

  @Test func convertToDisplayMath_BodyContainingDoubleDollar_RejectsUnsupportedContext() {
    // Arrange
    let inlineModel = EditorModel(markdown: "x + $$ + y")
    inlineModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let slashWithRemainingModel = EditorModel(markdown: "/math $$")
    slashWithRemainingModel.setCaret(TextPosition(paragraph: 0, offset: 6))

    let slashConsumingAllModel = EditorModel(markdown: "/math $$")
    slashConsumingAllModel.setCaret(TextPosition(paragraph: 0, offset: 8))

    // Act
    let inlineOutcome = EditorBlockConverter.convert(.displayMath, in: inlineModel)
    let slashRemainingOutcome = EditorBlockConverter.convert(
      .displayMath, in: slashWithRemainingModel, consuming: 0..<6)
    let slashConsumingAllOutcome = EditorBlockConverter.convert(
      .displayMath, in: slashConsumingAllModel, consuming: 0..<8)

    // Assert
    #expect(inlineOutcome == .rejected(.unsupportedContext))
    #expect(inlineModel.document.exportMarkdown() == "x + $$ + y")
    #expect(slashRemainingOutcome == .rejected(.unsupportedContext))
    #expect(slashWithRemainingModel.document.exportMarkdown() == "/math $$")
    #expect(slashConsumingAllOutcome == .applied)
    #expect(slashConsumingAllModel.document.exportMarkdown() == "$$\n\n$$")
  }

  @Test
  func convertToQuoteAndAlert_FollowedByNonEmptyTopLevelParagraph_InsertsSeparatorAndRoundTrips() {
    // Arrange
    let quoteSource = "## Heading\nFollowing paragraph"
    let quoteModel = EditorModel(markdown: quoteSource)
    quoteModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let alertSource = "## Heading\nFollowing paragraph"
    let alertModel = EditorModel(markdown: alertSource)
    alertModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let setAlertSource = "Plain\nFollowing paragraph"
    let setAlertModel = EditorModel(markdown: setAlertSource)
    setAlertModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let quoteOutcome = EditorBlockConverter.convert(.quote, in: quoteModel)
    let quoteExport = quoteModel.document.exportMarkdown()
    let quoteProblems = RoundTrip.problems(
      model: quoteModel.document.contents, exported: quoteExport)
    let quoteMismatches = RoundTrip.mismatches(
      quoteModel.document.contents, MarkdownCodec.importMarkdown(quoteExport).lines,
      printed: quoteExport)
    quoteModel.undo()

    let alertOutcome = EditorBlockConverter.convert(.alert(.note), in: alertModel)
    let alertExport = alertModel.document.exportMarkdown()
    let alertProblems = RoundTrip.problems(
      model: alertModel.document.contents, exported: alertExport)
    let alertMismatches = RoundTrip.mismatches(
      alertModel.document.contents, MarkdownCodec.importMarkdown(alertExport).lines,
      printed: alertExport)
    alertModel.undo()

    let setAlertOutcome = EditorAlertOperations.setAlertKind(.note, in: setAlertModel)
    let setAlertExport = setAlertModel.document.exportMarkdown()
    let setAlertProblems = RoundTrip.problems(
      model: setAlertModel.document.contents, exported: setAlertExport)
    let setAlertMismatches = RoundTrip.mismatches(
      setAlertModel.document.contents, MarkdownCodec.importMarkdown(setAlertExport).lines,
      printed: setAlertExport)
    setAlertModel.undo()

    // Assert
    #expect(quoteOutcome == .applied)
    #expect(quoteExport == "> Heading\n\nFollowing paragraph")
    #expect(quoteProblems.isEmpty)
    #expect(quoteMismatches.isEmpty)
    #expect(quoteModel.document.exportMarkdown() == quoteSource)

    #expect(alertOutcome == .applied)
    #expect(alertExport == "> [!NOTE]\n> Heading\n\nFollowing paragraph")
    #expect(alertProblems.isEmpty)
    #expect(alertMismatches.isEmpty)
    #expect(alertModel.document.exportMarkdown() == alertSource)

    #expect(setAlertOutcome == .applied)
    #expect(setAlertExport == "> [!NOTE]\n> Plain\n\nFollowing paragraph")
    #expect(setAlertProblems.isEmpty)
    #expect(setAlertMismatches.isEmpty)
    #expect(setAlertModel.document.exportMarkdown() == setAlertSource)
  }

  @Test func convertToTable_AdjacentToParagraphOrTable_InsertsSeparatorsAndRoundTrips() {
    // Arrange
    struct TableConvertCase {
      let label: String
      let source: String
      let caretParagraph: Int
    }

    let cases: [TableConvertCase] = [
      TableConvertCase(
        label: "followed-by-paragraph", source: "Header\nFollowing", caretParagraph: 0),
      TableConvertCase(
        label: "preceded-by-table",
        source: "| A | B |\n| --- | --- |\n| 1 | 2 |\n# Header",
        caretParagraph: 3),
      TableConvertCase(
        label: "inside-quote-followed-by-paragraph",
        source: "> Header\n> Following",
        caretParagraph: 0),
    ]

    // Act & Assert
    for item in cases {
      let model = EditorModel(markdown: item.source)
      model.setCaret(TextPosition(paragraph: item.caretParagraph, offset: 0))

      let outcome = EditorBlockConverter.convert(.table(columns: 2), in: model)
      let exported = model.document.exportMarkdown()
      let problems = RoundTrip.problems(model: model.document.contents, exported: exported)
      let mismatches = RoundTrip.mismatches(
        model.document.contents, MarkdownCodec.importMarkdown(exported).lines, printed: exported)
      model.undo()
      let restored = model.document.exportMarkdown()

      #expect(outcome == .applied, Comment(rawValue: item.label))
      #expect(problems.isEmpty, Comment(rawValue: "\(item.label): \(problems)"))
      #expect(mismatches.isEmpty, Comment(rawValue: "\(item.label): \(mismatches)"))
      #expect(restored == item.source, Comment(rawValue: item.label))
    }
  }

  @Test func convertToParagraph_UnquotingMiddleLineAndQuotedCode_InsertsSeparatorAndRoundTrips() {
    // Arrange
    struct UnquoteCase {
      let label: String
      let source: String
      let caretParagraph: Int
      let expected: String
    }

    let cases: [UnquoteCase] = [
      UnquoteCase(
        label: "middle-quote-line",
        source: "> a\n> b\n> c",
        caretParagraph: 1,
        expected: "> a\n\nb\n> c"),
      UnquoteCase(
        label: "quoted-code-block",
        source: "> a\n> ```swift\n> let x = 1\n> ```\n> c",
        caretParagraph: 2,
        expected: "> a\n\nlet x = 1\n> c"),
      UnquoteCase(
        label: "heading-after-table",
        source: "| A | B |\n| --- | --- |\n| 1 | 2 |\n## Heading",
        caretParagraph: 3,
        expected: "| A | B |\n| --- | --- |\n| 1 | 2 |\n\nHeading"
      ),
    ]

    // Act & Assert
    for item in cases {
      let model = EditorModel(markdown: item.source)
      model.setCaret(TextPosition(paragraph: item.caretParagraph, offset: 0))

      let outcome = EditorBlockConverter.convert(.paragraph, in: model)
      let exported = model.document.exportMarkdown()
      let problems = RoundTrip.problems(model: model.document.contents, exported: exported)
      let mismatches = RoundTrip.mismatches(
        model.document.contents, MarkdownCodec.importMarkdown(exported).lines, printed: exported)
      model.undo()
      let restored = model.document.exportMarkdown()

      #expect(outcome == .applied, Comment(rawValue: item.label))
      #expect(exported == item.expected, Comment(rawValue: item.label))
      #expect(problems.isEmpty, Comment(rawValue: "\(item.label): \(problems)"))
      #expect(mismatches.isEmpty, Comment(rawValue: "\(item.label): \(mismatches)"))
      #expect(restored == item.source, Comment(rawValue: item.label))
    }
  }

  @Test func setAlertKind_PartialTableFenceLiteralsAndQuoteSubsets_EnforcesBoundariesAndRoundTrips()
  {
    // Arrange
    struct RejectedAlertCase {
      let label: String
      let source: String
      let setup: (EditorModel) -> Void
    }

    struct AppliedAlertCase {
      let label: String
      let source: String
      let setup: (EditorModel) -> Void
      let expected: String
    }

    let rejectedCases: [RejectedAlertCase] = [
      RejectedAlertCase(
        label: "partial-table-caret",
        source: "| A | B |\n| --- | --- |\n| 1 | 2 |",
        setup: { $0.setCaret(TextPosition(paragraph: 1, offset: 0)) }
      ),
      RejectedAlertCase(
        label: "partial-table-selection",
        source: "| A | B |\n| --- | --- |\n| 1 | 2 |",
        setup: {
          $0.select(
            anchor: TextPosition(paragraph: 0, offset: 0),
            head: TextPosition(paragraph: 1, offset: 0))
        }
      ),
      RejectedAlertCase(
        label: "partial-fence-caret",
        source: "```swift\nlet x = 1\n```",
        setup: { $0.setCaret(TextPosition(paragraph: 1, offset: 0)) }
      ),
      RejectedAlertCase(
        label: "partial-fence-selection",
        source: "```swift\nlet x = 1\n```",
        setup: {
          $0.select(
            anchor: TextPosition(paragraph: 0, offset: 0),
            head: TextPosition(paragraph: 1, offset: 3))
        }
      ),
      RejectedAlertCase(
        label: "frontmatter-caret",
        source: "---\ntitle: Note\n---\n\nBody",
        setup: { $0.setCaret(TextPosition(paragraph: 1, offset: 0)) }
      ),
      RejectedAlertCase(
        label: "frontmatter-full-selection",
        source: "---\ntitle: Note\n---\n\nBody",
        setup: {
          $0.select(
            anchor: TextPosition(paragraph: 0, offset: 0),
            head: TextPosition(paragraph: 2, offset: 3))
        }
      ),
      RejectedAlertCase(
        label: "display-math-caret",
        source: "$$\nx + 1\n$$",
        setup: { $0.setCaret(TextPosition(paragraph: 1, offset: 0)) }
      ),
      RejectedAlertCase(
        label: "html-block-caret",
        source: "<div>\nhi\n</div>",
        setup: { $0.setCaret(TextPosition(paragraph: 1, offset: 0)) }
      ),
      RejectedAlertCase(
        label: "obsidian-comment-caret",
        source: "%%\nhidden\n%%",
        setup: { $0.setCaret(TextPosition(paragraph: 1, offset: 0)) }
      ),
      RejectedAlertCase(
        label: "selection-spanning-alert",
        source: "Before\n\n> [!NOTE]\n> Body\n\nAfter",
        setup: {
          $0.select(
            anchor: TextPosition(paragraph: 0, offset: 0),
            head: TextPosition(paragraph: 5, offset: 5))
        }
      ),
    ]

    // Act & Assert
    for item in rejectedCases {
      let model = EditorModel(markdown: item.source)
      item.setup(model)
      let outcome = EditorAlertOperations.setAlertKind(.note, in: model)
      #expect(outcome == .rejected(.unsupportedContext), Comment(rawValue: item.label))
      #expect(model.document.exportMarkdown() == item.source, Comment(rawValue: item.label))
    }

    let appliedCases: [AppliedAlertCase] = [
      AppliedAlertCase(
        label: "full-table-selection",
        source: "| A | B |\n| --- | --- |\n| 1 | 2 |",
        setup: {
          $0.select(
            anchor: TextPosition(paragraph: 0, offset: 0),
            head: TextPosition(paragraph: 2, offset: $0.document.paragraphs[2].length))
        },
        expected: "> [!NOTE]\n> | A | B |\n> | --- | --- |\n> | 1 | 2 |"
      ),
      AppliedAlertCase(
        label: "full-fence-selection",
        source: "```swift\nlet x = 1\n```",
        setup: {
          $0.select(
            anchor: TextPosition(paragraph: 0, offset: 0),
            head: TextPosition(paragraph: 2, offset: $0.document.paragraphs[2].length))
        },
        expected: "> [!NOTE]\n> ```swift\n> let x = 1\n> ```"
      ),
      AppliedAlertCase(
        label: "quote-subset-middle-caret",
        source: "> first\n> second\n> third",
        setup: { $0.setCaret(TextPosition(paragraph: 1, offset: 0)) },
        expected: "> first\n\n> [!NOTE]\n> second\n\n> third"
      ),
      AppliedAlertCase(
        label: "quote-subset-last-caret",
        source: "> first\n> second\n> third",
        setup: { $0.setCaret(TextPosition(paragraph: 2, offset: 0)) },
        expected: "> first\n> second\n\n> [!NOTE]\n> third"
      ),
      AppliedAlertCase(
        label: "quote-subset-first-explicit-selection",
        source: "> first\n> second\n> third",
        setup: {
          $0.select(
            anchor: TextPosition(paragraph: 0, offset: 0),
            head: TextPosition(paragraph: 0, offset: 5))
        },
        expected: "> [!NOTE]\n> first\n\n> second\n> third"
      ),
      AppliedAlertCase(
        label: "quote-subset-first-two-selection",
        source: "> first\n> second\n> third",
        setup: {
          $0.select(
            anchor: TextPosition(paragraph: 0, offset: 0),
            head: TextPosition(paragraph: 1, offset: 6))
        },
        expected: "> [!NOTE]\n> first\n> second\n\n> third"
      ),
    ]

    for item in appliedCases {
      let model = EditorModel(markdown: item.source)
      item.setup(model)
      let outcome = EditorAlertOperations.setAlertKind(.note, in: model)
      let exported = model.document.exportMarkdown()
      let problems = RoundTrip.problems(model: model.document.contents, exported: exported)
      let mismatches = RoundTrip.mismatches(
        model.document.contents, MarkdownCodec.importMarkdown(exported).lines, printed: exported)
      model.undo()
      let restored = model.document.exportMarkdown()

      #expect(outcome == .applied, Comment(rawValue: item.label))
      #expect(exported == item.expected, Comment(rawValue: item.label))
      #expect(problems.isEmpty, Comment(rawValue: "\(item.label): \(problems)"))
      #expect(mismatches.isEmpty, Comment(rawValue: "\(item.label): \(mismatches)"))
      #expect(restored == item.source, Comment(rawValue: item.label))
    }
  }
}
