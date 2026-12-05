import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorAlertOperationsTests {
  @Test func currentAlert_AllFiveGitHubKinds_ReturnsStandardAlertInfo() {
    // Arrange
    let markdown = """
      > [!NOTE]
      > Note line 1
      > Note line 2

      > [!TIP]
      > Tip body

      > [!IMPORTANT]
      > Important body

      > [!WARNING]
      > Warning body

      > [!CAUTION]
      > Caution body
      > > Nested quote

      After text
      """
    let model = EditorModel(markdown: markdown)
    let probes: [(Int, AlertKind, ClosedRange<Int>)] = [
      (0, .note, 0...2),
      (2, .note, 0...2),
      (4, .tip, 4...5),
      (8, .important, 7...8),
      (11, .warning, 10...11),
      (15, .caution, 13...15),
    ]

    // Act
    let results = probes.map { index, _, _ -> EditorAlertInfo? in
      model.setCaret(TextPosition(paragraph: index, offset: 0))
      return EditorAlertOperations.currentAlert(in: model)
    }
    model.setCaret(TextPosition(paragraph: model.document.count - 1, offset: 0))
    let outsideResult = EditorAlertOperations.currentAlert(in: model)

    // Assert
    for (idx, probe) in probes.enumerated() {
      #expect(
        results[idx]
          == EditorAlertInfo(
            kind: probe.1,
            startParagraph: probe.2.lowerBound,
            endParagraph: probe.2.upperBound,
            hasCustomTitle: false,
            foldState: nil,
            isStandardGitHubAlert: true
          ))
    }
    #expect(outsideResult == nil)
  }

  @Test func currentAlert_ObsidianCalloutsAndUnknownKinds_ReportsMetadataCorrectly() {
    // Arrange
    let titledCollapsedModel = EditorModel(
      markdown: "> [!TIP]- 折りたたみ題名\n> 本文")
    titledCollapsedModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let expandedOnlyModel = EditorModel(
      markdown: "> [!WARNING]+\n> 注意本文")
    expandedOnlyModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let titledOnlyModel = EditorModel(
      markdown: "> [!NOTE] Custom Title\n> Body")
    titledOnlyModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let unknownModel = EditorModel(
      markdown: "> [!ABSTRACT]- Summary\n> Body")
    unknownModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let titledCollapsed = EditorAlertOperations.currentAlert(in: titledCollapsedModel)
    let expandedOnly = EditorAlertOperations.currentAlert(in: expandedOnlyModel)
    let titledOnly = EditorAlertOperations.currentAlert(in: titledOnlyModel)
    let unknown = EditorAlertOperations.currentAlert(in: unknownModel)

    // Assert
    #expect(
      titledCollapsed
        == EditorAlertInfo(
          kind: .tip,
          startParagraph: 0,
          endParagraph: 1,
          hasCustomTitle: true,
          foldState: .collapsed,
          isStandardGitHubAlert: false
        ))
    #expect(
      expandedOnly
        == EditorAlertInfo(
          kind: .warning,
          startParagraph: 0,
          endParagraph: 1,
          hasCustomTitle: false,
          foldState: .expanded,
          isStandardGitHubAlert: false
        ))
    #expect(
      titledOnly
        == EditorAlertInfo(
          kind: .note,
          startParagraph: 0,
          endParagraph: 1,
          hasCustomTitle: true,
          foldState: nil,
          isStandardGitHubAlert: false
        ))
    #expect(unknown == nil)
  }

  @Test func setAlertKind_MultiParagraphAndNestedAlert_SwitchesKindAndUndoesInSingleStep() {
    // Arrange
    let original = """
      Before

      > [!NOTE]
      > First body
      > Second body
      > > Nested quote

      After
      """
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 4, offset: 3))

    // Act
    let sameKindOutcome = EditorAlertOperations.setAlertKind(.note, in: model)
    var outcomes: [EditorCommandOutcome] = []
    for kind in [AlertKind.tip, .important, .warning, .caution] {
      outcomes.append(EditorAlertOperations.setAlertKind(kind, in: model))
    }
    let afterCaution = model.document.exportMarkdown()
    let caretAfterSwitch = model.caret
    model.undo()
    let afterOneUndo = model.document.exportMarkdown()
    model.redo()
    let afterRedo = model.document.exportMarkdown()
    for _ in 0..<4 {
      model.undo()
    }
    let afterAllUndos = model.document.exportMarkdown()

    // Assert
    #expect(sameKindOutcome == .rejected(.noChange))
    #expect(outcomes.allSatisfy { $0 == .applied })
    #expect(
      afterCaution == """
        Before

        > [!CAUTION]
        > First body
        > Second body
        > > Nested quote

        After
        """)
    #expect(caretAfterSwitch == TextPosition(paragraph: 4, offset: 3))
    #expect(afterOneUndo.contains("> [!WARNING]\n> First body"))
    #expect(afterRedo == afterCaution)
    #expect(afterAllUndos == original)
  }

  @Test func setAlertKind_ObsidianCalloutsAndUnknownKinds_RejectsWithoutMutation() {
    // Arrange
    let titledSource = "> [!TIP]- 折りたたみ題名\n> 本文"
    let titledModel = EditorModel(markdown: titledSource)
    titledModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let foldOnlySource = "> [!WARNING]+\n> 本文"
    let foldOnlyModel = EditorModel(markdown: foldOnlySource)
    foldOnlyModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let customTitleSource = "> [!NOTE] Custom Title\n> Body"
    let customTitleModel = EditorModel(markdown: customTitleSource)
    customTitleModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let unknownSource = "> [!ABSTRACT]- Summary\n> Body"
    let unknownModel = EditorModel(markdown: unknownSource)
    unknownModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let unknownPlainSource = "> [!CUSTOM]\n> Body"
    let unknownPlainModel = EditorModel(markdown: unknownPlainSource)
    unknownPlainModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let titledOutcome = EditorAlertOperations.setAlertKind(.caution, in: titledModel)
    let foldOnlyOutcome = EditorAlertOperations.setAlertKind(.note, in: foldOnlyModel)
    let customTitleOutcome = EditorAlertOperations.setAlertKind(.tip, in: customTitleModel)
    let unknownOutcome = EditorAlertOperations.setAlertKind(.note, in: unknownModel)
    let unknownPlainOutcome = EditorAlertOperations.setAlertKind(.warning, in: unknownPlainModel)

    // Assert
    #expect(titledOutcome == .rejected(.unsupportedContext))
    #expect(titledModel.document.exportMarkdown() == titledSource)
    #expect(foldOnlyOutcome == .rejected(.unsupportedContext))
    #expect(foldOnlyModel.document.exportMarkdown() == foldOnlySource)
    #expect(customTitleOutcome == .rejected(.unsupportedContext))
    #expect(customTitleModel.document.exportMarkdown() == customTitleSource)
    #expect(unknownOutcome == .rejected(.unsupportedContext))
    #expect(unknownModel.document.exportMarkdown() == unknownSource)
    #expect(unknownPlainOutcome == .rejected(.unsupportedContext))
    #expect(unknownPlainModel.document.exportMarkdown() == unknownPlainSource)
  }

  @Test func setAlertKind_PlainParagraph_WrapsIntoAlertAndUndoesCleanly() {
    // Arrange
    let original = "Intro\n\nWatch out\n\nAfter"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 2, offset: 3))

    // Act
    let outcome = EditorAlertOperations.setAlertKind(.important, in: model)
    let wrapped = model.document.exportMarkdown()
    model.undo()
    let restored = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(wrapped == "Intro\n\n> [!IMPORTANT]\n> Watch out\n\nAfter")
    #expect(restored == original)
  }

  @Test func revertToQuote_MultiParagraphAndNestedAlert_RemovesHeaderAndUndoesInSingleStep() {
    // Arrange
    let original = """
      Intro

      > [!WARNING]
      > Line one
      > Line two
      > > Nested quote

      After
      """
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 3, offset: 4))

    // Act
    let outcome = EditorAlertOperations.revertToQuote(in: model)
    let reverted = model.document.exportMarkdown()
    let alertAfterRevert = EditorAlertOperations.currentAlert(in: model)
    let caretAfterRevert = model.caret
    model.undo()
    let restored = model.document.exportMarkdown()
    model.redo()
    let redone = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(
      reverted == """
        Intro

        > Line one
        > Line two
        > > Nested quote

        After
        """)
    #expect(alertAfterRevert == nil)
    #expect(caretAfterRevert == TextPosition(paragraph: 2, offset: 4))
    #expect(restored == original)
    #expect(redone == reverted)
  }

  @Test func revertToQuote_StandaloneHeaderOnlyAlert_ConvertsToQuoteParagraph() {
    // Arrange
    let original = "> [!NOTE]"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorAlertOperations.revertToQuote(in: model)
    let blockAfter = model.document.paragraphs[0].content.block
    let alertAfter = EditorAlertOperations.currentAlert(in: model)
    model.undo()
    let restored = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(blockAfter == BlockStyle(kind: .paragraph, quote: 1))
    #expect(alertAfter == nil)
    #expect(restored == original)
  }

  @Test func revertToQuote_NonAlertAndObsidianCallout_RejectsWithoutMutation() {
    // Arrange
    let plainModel = EditorModel(markdown: "Plain text")
    let quoteModel = EditorModel(markdown: "> Regular quote")
    let unknownModel = EditorModel(markdown: "> [!ABSTRACT]- Summary\n> Body")
    unknownModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    let obsidianSource = "> [!TIP]- 折りたたみ題名\n> 本文"
    let obsidianModel = EditorModel(markdown: obsidianSource)
    obsidianModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let plainOutcome = EditorAlertOperations.revertToQuote(in: plainModel)
    let quoteOutcome = EditorAlertOperations.revertToQuote(in: quoteModel)
    let unknownOutcome = EditorAlertOperations.revertToQuote(in: unknownModel)
    let obsidianOutcome = EditorAlertOperations.revertToQuote(in: obsidianModel)

    // Assert
    #expect(plainOutcome == .rejected(.noChange))
    #expect(quoteOutcome == .rejected(.noChange))
    #expect(unknownOutcome == .rejected(.noChange))
    #expect(obsidianOutcome == .rejected(.unsupportedContext))
    #expect(obsidianModel.document.exportMarkdown() == obsidianSource)
  }

  @Test func operations_ReadOnlyAndComposing_RejectWithoutMutation() {
    // Arrange
    let original = "> [!NOTE]\n> Body"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 1, offset: 2))

    // Act
    let readOnlySet = EditorAlertOperations.setAlertKind(.tip, in: model, isReadOnly: true)
    let readOnlyRevert = EditorAlertOperations.revertToQuote(in: model, isReadOnly: true)
    model.setMarked("へんかん", selected: 0..<4)
    let composingSet = EditorAlertOperations.setAlertKind(.tip, in: model)
    let composingRevert = EditorAlertOperations.revertToQuote(in: model)

    // Assert
    #expect(readOnlySet == .rejected(.readOnly))
    #expect(readOnlyRevert == .rejected(.readOnly))
    #expect(composingSet == .rejected(.composing))
    #expect(composingRevert == .rejected(.composing))
    #expect(model.document.exportMarkdown() == original)
  }

  @Test func operations_LeadingBOM_PreservesBOMAcrossKindChangeAndRevert() {
    // Arrange
    let original = "\u{FEFF}> [!NOTE]\n> Body"
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 1, offset: 0))

    // Act
    let setOutcome = EditorAlertOperations.setAlertKind(.warning, in: model)
    let afterSet = model.document.exportMarkdown()
    let revertOutcome = EditorAlertOperations.revertToQuote(in: model)
    let afterRevert = model.document.exportMarkdown()
    model.undo()
    model.undo()
    let afterUndo = model.document.exportMarkdown()

    // Assert
    #expect(setOutcome == .applied)
    #expect(afterSet == "\u{FEFF}> [!WARNING]\n> Body")
    #expect(revertOutcome == .applied)
    #expect(afterRevert == "\u{FEFF}> Body")
    #expect(afterUndo == original)
  }
}
