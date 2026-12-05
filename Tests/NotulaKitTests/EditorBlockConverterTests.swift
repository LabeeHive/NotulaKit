import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorBlockConverterTests {
  @Test func convert_ConsumingSlashCommand_ConvertsAndRestoresCompletelyOnSingleUndo() {
    // Arrange
    let model = EditorModel(markdown: "/h2 見出し")
    model.setCaret(TextPosition(paragraph: 0, offset: 4))

    // Act
    let outcome = EditorBlockConverter.convert(
      .heading(level: 2), in: model, consuming: 0..<4)
    let converted = model.document.exportMarkdown()
    let caretAfterConvert = model.caret
    model.insert("タイトル")
    let afterTyping = model.document.exportMarkdown()
    model.undo()
    model.undo()
    let restored = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(converted == "## 見出し")
    #expect(caretAfterConvert == TextPosition(paragraph: 0, offset: 0))
    #expect(afterTyping == "## タイトル見出し")
    #expect(restored == "/h2 見出し")
  }

  @Test func convert_CodeBlockTableDisplayMathRule_PlacesCaretForImmediateTyping() {
    // Arrange
    let codeModel = EditorModel(markdown: "/code")
    let tableModel = EditorModel(markdown: "/table")
    let mathModel = EditorModel(markdown: "/math")
    let ruleModel = EditorModel(markdown: "/hr")

    // Act
    let codeOutcome = EditorBlockConverter.convert(
      .codeBlock(language: "swift"), in: codeModel, consuming: 0..<5)
    codeModel.insert("let a = 1")
    let tableOutcome = EditorBlockConverter.convert(
      .table(columns: 3), in: tableModel, consuming: 0..<6)
    tableModel.insert("Col1")
    let mathOutcome = EditorBlockConverter.convert(
      .displayMath, in: mathModel, consuming: 0..<5)
    mathModel.insert("E = mc^2")
    let ruleOutcome = EditorBlockConverter.convert(
      .rule, in: ruleModel, consuming: 0..<3)
    ruleModel.insert("Next")

    // Assert
    #expect(codeOutcome == .applied)
    #expect(codeModel.document.exportMarkdown() == "```swift\nlet a = 1\n```")
    #expect(tableOutcome == .applied)
    #expect(tableModel.document.paragraphs.count == 3)
    #expect(tableModel.document.paragraphs[0].content.block.kind == .tableHeader)
    #expect(tableModel.document.paragraphs[0].content.string.hasPrefix("Col1"))
    #expect(mathOutcome == .applied)
    #expect(mathModel.document.exportMarkdown() == "$$\nE = mc^2\n$$")
    #expect(ruleOutcome == .applied)
    #expect(ruleModel.document.paragraphs.count == 2)
    #expect(ruleModel.document.paragraphs[0].content.block.kind == .rule)
    #expect(ruleModel.document.paragraphs[1].content.string == "Next")
  }

  @Test func convert_MultiLineTarget_RestoresConsumedTextWithSingleUndo() {
    // Arrange
    let model = EditorModel(markdown: "/code")
    model.setCaret(TextPosition(paragraph: 0, offset: 5))

    // Act
    let outcome = EditorBlockConverter.convert(
      .codeBlock(language: "swift"), in: model, consuming: 0..<5)
    model.undo()

    // Assert
    #expect(outcome == .applied)
    #expect(model.document.count == 1)
    #expect(model.document.exportMarkdown() == "/code")
  }

  @Test func convert_AllFiveGitHubAlerts_ConvertsAndSwitchesInSingleUndo() {
    // Arrange
    let model = EditorModel(markdown: "/note 重要なお知らせ")

    // Act
    let noteOutcome = EditorBlockConverter.convert(
      .alert(.note), in: model, consuming: 0..<6)
    let afterNote = model.document.exportMarkdown()
    let caretAfterNote = model.caret
    var switchOutcomes: [EditorCommandOutcome] = []
    for kind in [AlertKind.tip, .important, .warning, .caution] {
      switchOutcomes.append(EditorBlockConverter.convert(.alert(kind), in: model))
    }
    let afterCaution = model.document.exportMarkdown()
    for _ in 0..<5 {
      model.undo()
    }
    let restored = model.document.exportMarkdown()

    // Assert
    #expect(noteOutcome == .applied)
    #expect(afterNote == "> [!NOTE]\n> 重要なお知らせ")
    #expect(caretAfterNote == TextPosition(paragraph: 1, offset: 0))
    #expect(switchOutcomes.allSatisfy { $0 == .applied })
    #expect(afterCaution == "> [!CAUTION]\n> 重要なお知らせ")
    #expect(restored == "/note 重要なお知らせ")
  }

  @Test func convert_InsideQuoteAndNestedList_PreservesQuoteAndDepth() {
    // Arrange
    let quoteModel = EditorModel(markdown: "> /h3 Quoted")
    let listModel = EditorModel(markdown: "- Parent\n  - /task Item")
    listModel.setCaret(TextPosition(paragraph: 1, offset: 8))

    // Act
    let headingInQuote = EditorBlockConverter.convert(
      .heading(level: 3), in: quoteModel, consuming: 0..<4)
    let taskInNestedList = EditorBlockConverter.convert(
      .task, in: listModel, consuming: 0..<6)
    let orderedInNestedList = EditorBlockConverter.convert(
      .ordered, in: listModel)
    let quoteInNestedList = EditorBlockConverter.convert(
      .quote, in: listModel)

    // Assert
    #expect(headingInQuote == .applied)
    #expect(
      quoteModel.document.paragraphs[0].content.block
        == BlockStyle(kind: .heading(level: 3), quote: 1))
    #expect(quoteModel.document.exportMarkdown() == "> ### Quoted")
    #expect(taskInNestedList == .applied)
    #expect(orderedInNestedList == .applied)
    #expect(quoteInNestedList == .applied)
    #expect(listModel.document.paragraphs[1].content.block.depth == 1)
    #expect(listModel.document.paragraphs[1].content.block.quote == 1)
  }

  @Test func convert_InCodeTableReadOnlyAndComposing_RejectsWithoutMutation() {
    // Arrange
    let codeModel = EditorModel(markdown: "```swift\nlet x = 1\n```")
    codeModel.setCaret(TextPosition(paragraph: 1, offset: 2))
    let tableModel = EditorModel(markdown: "| A | B |\n| - | - |\n| 1 | 2 |")
    tableModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    let plainModel = EditorModel(markdown: "Hello")

    // Act
    let codeOutcome = EditorBlockConverter.convert(.heading(level: 1), in: codeModel)
    let tableOutcome = EditorBlockConverter.convert(.bullet, in: tableModel)
    let readOnlyOutcome = EditorBlockConverter.convert(
      .heading(level: 1), in: plainModel, isReadOnly: true)
    plainModel.setMarked("にほんご", selected: 0..<4)
    let composingOutcome = EditorBlockConverter.convert(.quote, in: plainModel)

    // Assert
    #expect(codeOutcome == .rejected(.unsupportedContext))
    #expect(tableOutcome == .rejected(.unsupportedContext))
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(composingOutcome == .rejected(.composing))
    #expect(codeModel.document.exportMarkdown() == "```swift\nlet x = 1\n```")
    #expect(tableModel.document.exportMarkdown() == "| A | B |\n| - | - |\n| 1 | 2 |")
    #expect(plainModel.document.exportMarkdown() == "Hello")
  }

  @Test func convert_ExistingTitledObsidianCallout_PreservesOriginalWithoutNormalization() {
    // Arrange
    let calloutSource = "> [!TIP]- 折りたたみコールアウトの題名\n> 本文"
    let calloutModel = EditorModel(markdown: calloutSource)
    calloutModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let customSource = "> [!ABSTRACT]- Summary\n> Body\n\n/h2 Heading"
    let customModel = EditorModel(markdown: customSource)
    customModel.setCaret(TextPosition(paragraph: 3, offset: 4))

    // Act
    let calloutOutcome = EditorBlockConverter.convert(.alert(.warning), in: calloutModel)
    let availableInCallout = EditorBlockConverter.availableTargets(in: calloutModel)
    let customOutcome = EditorBlockConverter.convert(
      .heading(level: 2), in: customModel, consuming: 0..<4)

    // Assert
    #expect(calloutOutcome == .rejected(.unsupportedContext))
    #expect(calloutModel.document.exportMarkdown() == calloutSource)
    #expect(!availableInCallout.contains(.alert(.warning)))
    #expect(customOutcome == .applied)
    #expect(customModel.document.exportMarkdown() == "> [!ABSTRACT]- Summary\n> Body\n\n## Heading")
  }

  @Test func availableTargets_ValidAndInvalidContexts_ReturnsExpectedTargets() {
    // Arrange
    let plainModel = EditorModel(markdown: "Normal")
    let codeModel = EditorModel(markdown: "```\ncode\n```")
    codeModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    let tableModel = EditorModel(markdown: "| A | B |\n| - | - |\n| 1 | 2 |")
    tableModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let plainTargets = EditorBlockConverter.availableTargets(in: plainModel)
    let readOnlyTargets = EditorBlockConverter.availableTargets(in: plainModel, isReadOnly: true)
    let codeTargets = EditorBlockConverter.availableTargets(in: codeModel)
    let tableTargets = EditorBlockConverter.availableTargets(in: tableModel)
    plainModel.setMarked("かな", selected: 0..<2)
    let composingTargets = EditorBlockConverter.availableTargets(in: plainModel)

    // Assert
    #expect(plainTargets.contains(.heading(level: 1)))
    #expect(plainTargets.contains(.bullet))
    #expect(plainTargets.contains(.ordered))
    #expect(plainTargets.contains(.task))
    #expect(plainTargets.contains(.quote))
    #expect(plainTargets.contains(.codeBlock(language: "")))
    #expect(plainTargets.contains(.table(columns: 2)))
    #expect(plainTargets.contains(.displayMath))
    #expect(plainTargets.contains(.rule))
    for kind in AlertKind.allCases {
      #expect(plainTargets.contains(.alert(kind)))
    }
    #expect(readOnlyTargets.isEmpty)
    #expect(codeTargets.isEmpty)
    #expect(tableTargets.isEmpty)
    #expect(composingTargets.isEmpty)
  }

  @Test func convert_ParagraphWithTabToTable_SanitizesTabAndPreservesColumnCount() {
    // Arrange
    let model = EditorModel(markdown: "foo\tbar")
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorBlockConverter.convert(.table(columns: 2), in: model)

    // Assert
    let header = model.document.paragraphs[0].content
    let delimiter = model.document.paragraphs[1].content
    let row = model.document.paragraphs[2].content
    let alignments: [TableAlignment]
    if case .tableDelimiter(let parsed) = delimiter.block.kind {
      alignments = parsed
    } else {
      alignments = []
    }
    #expect(outcome == .applied)
    #expect(TableCellLayout.cellRanges(header.text).count == 2)
    #expect(header.string == "foo bar\t")
    #expect(alignments.count == 2)
    #expect(TableCellLayout.cellRanges(row.text).count == 2)
  }

  @Test func convert_ToParagraphFromHeadingListsQuoteRule_ConvertsWithSingleUndo() {
    // Arrange
    let sources = [
      "## Heading",
      "  - Bullet",
      "  1. Ordered",
      "- [x] Task",
      "> Quoted",
      "---",
    ]
    let expected = [
      "Heading",
      "Bullet",
      "Ordered",
      "Task",
      "Quoted",
      "",
    ]
    var outcomes: [EditorCommandOutcome] = []
    var convertedExports: [String] = []
    var blocksAfter: [BlockStyle] = []
    var restoredExports: [String] = []
    var hasParagraphInHeadingTargets = false

    // Act
    for source in sources {
      let model = EditorModel(markdown: source)
      if source.hasPrefix("##") {
        hasParagraphInHeadingTargets = EditorBlockConverter.availableTargets(in: model)
          .contains(.paragraph)
      }
      outcomes.append(EditorBlockConverter.convert(.paragraph, in: model))
      convertedExports.append(model.document.exportMarkdown())
      blocksAfter.append(model.document.paragraphs[0].content.block)
      model.undo()
      restoredExports.append(model.document.exportMarkdown())
    }

    // Assert
    #expect(hasParagraphInHeadingTargets)
    #expect(outcomes.allSatisfy { $0 == .applied })
    #expect(convertedExports == expected)
    #expect(blocksAfter.allSatisfy { $0 == BlockStyle(kind: .paragraph, depth: 0, quote: 0) })
    #expect(restoredExports == sources)
  }

  @Test func convert_ToParagraphFromCodeBlock_UnwrapsAndRestoresOnSingleUndo() {
    // Arrange
    let source = "```swift\nlet value = 42\nprint(value)\n```"
    let model = EditorModel(markdown: source)
    model.setCaret(TextPosition(paragraph: 1, offset: 4))

    let emptySource = "```\n```"
    let emptyModel = EditorModel(markdown: emptySource)
    emptyModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    let outcome = EditorBlockConverter.convert(.paragraph, in: model)
    let afterConvert = model.document.exportMarkdown()
    let allPlain = model.document.paragraphs.allSatisfy { $0.content.block == .paragraph }
    let caretAfter = model.caret
    model.undo()
    let restored = model.document.exportMarkdown()

    let emptyOutcome = EditorBlockConverter.convert(.paragraph, in: emptyModel)
    let emptyAfter = emptyModel.document.exportMarkdown()
    emptyModel.undo()
    let emptyRestored = emptyModel.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(afterConvert == "let value = 42\nprint(value)")
    #expect(allPlain)
    #expect(caretAfter == TextPosition(paragraph: 0, offset: 4))
    #expect(restored == source)
    #expect(emptyOutcome == .applied)
    #expect(emptyAfter == "")
    #expect(emptyRestored == emptySource)
  }

  @Test func convert_ToParagraphFromAlertAndPlain_HandlesUnwrapAndNoChange() {
    // Arrange
    let alertSource = "> [!NOTE]\n> First line\n> Second line"
    let alertModel = EditorModel(markdown: alertSource)
    alertModel.setCaret(TextPosition(paragraph: 1, offset: 2))

    let plainModel = EditorModel(markdown: "Already plain")
    let plainTargets = EditorBlockConverter.availableTargets(in: plainModel)

    // Act
    let alertOutcome = EditorBlockConverter.convert(.paragraph, in: alertModel)
    let afterAlertConvert = alertModel.document.exportMarkdown()
    let alertBlocksPlain = alertModel.document.paragraphs.allSatisfy {
      $0.content.block == .paragraph
    }
    alertModel.undo()
    let restoredAlert = alertModel.document.exportMarkdown()

    let plainOutcome = EditorBlockConverter.convert(.paragraph, in: plainModel)

    // Assert
    #expect(alertOutcome == .applied)
    #expect(afterAlertConvert == "First line\nSecond line")
    #expect(alertBlocksPlain)
    #expect(restoredAlert == alertSource)
    #expect(!plainTargets.contains(.paragraph))
    #expect(plainOutcome == .rejected(.noChange))
    #expect(!plainModel.history.canUndo)
  }

  @Test func convert_ToParagraphFromInvalidContexts_RejectsWithoutMutation() {
    // Arrange
    let calloutSource = "> [!TIP]- Title\n> Body"
    let calloutModel = EditorModel(markdown: calloutSource)
    calloutModel.setCaret(TextPosition(paragraph: 1, offset: 0))

    let tableModel = EditorModel(markdown: "| A | B |\n| - | - |\n| 1 | 2 |")
    tableModel.setCaret(TextPosition(paragraph: 0, offset: 0))

    let headingModel = EditorModel(markdown: "# Title")

    // Act
    let calloutOutcome = EditorBlockConverter.convert(.paragraph, in: calloutModel)
    let tableOutcome = EditorBlockConverter.convert(.paragraph, in: tableModel)
    let readOnlyOutcome = EditorBlockConverter.convert(
      .paragraph, in: headingModel, isReadOnly: true)
    headingModel.setMarked("かな", selected: 0..<2)
    let composingOutcome = EditorBlockConverter.convert(.paragraph, in: headingModel)

    // Assert
    #expect(calloutOutcome == .rejected(.unsupportedContext))
    #expect(calloutModel.document.exportMarkdown() == calloutSource)
    #expect(tableOutcome == .rejected(.unsupportedContext))
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(composingOutcome == .rejected(.composing))
    #expect(headingModel.document.exportMarkdown() == "# Title")
  }
}
