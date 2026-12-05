import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorSearchSessionTests {
  @Test func search_JapaneseEmojiCombiningAndRepeatedWords_FindsAllWithoutMutatingModel() {
    // Arrange
    let combining = "cafe\u{0301}"
    let markdown = "こんにちは😀こんにちは\n\(combining) と \(combining)\naaaa"
    let model = EditorModel(markdown: markdown)
    let session = EditorSearchSession(model: model)
    let initialMarkdown = model.document.exportMarkdown()
    let initialRevision = model.revision
    let initialDepth = model.history.depth

    // Act
    let japaneseMatches = session.search("こんにちは")
    let emojiMatches = session.search("😀")
    let combiningMatches = session.search(combining)
    let repeatedMatches = session.search("aa")

    // Assert
    #expect(japaneseMatches.count == 2)
    #expect(emojiMatches.count == 1)
    #expect(combiningMatches.count == 2)
    #expect(repeatedMatches.count == 2)
    #expect(session.matchCount == 2)
    #expect(session.hasMatches)
    #expect(model.document.exportMarkdown() == initialMarkdown)
    #expect(model.revision == initialRevision)
    #expect(model.history.depth == initialDepth)
    #expect(!model.history.canUndo)
  }

  @Test func search_EmptyOrNoMatches_ReturnsEmptyAndRejectsReplace() {
    // Arrange
    let model = EditorModel(markdown: "Hello world")
    let session = EditorSearchSession(model: model)

    // Act
    let emptyMatches = session.search("")
    let missingMatches = session.search("missing")
    let nextMatch = session.next()
    let previousMatch = session.previous()
    let replaceCurrentOutcome = session.replaceCurrent(with: "x", isReadOnly: false)
    let replaceAllOutcome = session.replaceAll(with: "x", isReadOnly: false)

    // Assert
    #expect(emptyMatches.isEmpty)
    #expect(missingMatches.isEmpty)
    #expect(session.currentIndex == nil)
    #expect(session.currentMatch == nil)
    #expect(!session.hasMatches)
    #expect(nextMatch == nil)
    #expect(previousMatch == nil)
    #expect(replaceCurrentOutcome == .rejected(.emptySelection))
    #expect(replaceAllOutcome == .rejected(.emptySelection))
  }

  @Test func navigate_ForwardAndBackward_WrapsAtStartAndEnd() {
    // Arrange
    let model = EditorModel(markdown: "foo bar foo baz foo")
    let session = EditorSearchSession(model: model)
    let matches = session.search("foo")

    // Act
    let first = session.next()
    let firstIndex = session.currentIndex
    let second = session.next()
    let secondIndex = session.currentIndex
    let third = session.next()
    let thirdIndex = session.currentIndex
    let wrappedForward = session.next()
    let wrappedForwardIndex = session.currentIndex
    let wrappedBackward = session.previous()
    let wrappedBackwardIndex = session.currentIndex

    // Assert
    #expect(matches.count == 3)
    #expect(first == matches[0])
    #expect(firstIndex == 0)
    #expect(second == matches[1])
    #expect(secondIndex == 1)
    #expect(third == matches[2])
    #expect(thirdIndex == 2)
    #expect(wrappedForward == matches[0])
    #expect(wrappedForwardIndex == 0)
    #expect(wrappedBackward == matches[2])
    #expect(wrappedBackwardIndex == 2)
    #expect(model.selection?.start == matches[2].start)
    #expect(model.selection?.end == matches[2].end)
  }

  @Test func replaceCurrent_AndReplaceAtIndex_ReplacesSingleMatchAndUndoes() {
    // Arrange
    let model = EditorModel(markdown: "alpha beta alpha gamma alpha")
    let session = EditorSearchSession(model: model)
    session.search("alpha")
    session.next()

    // Act
    let currentOutcome = session.replaceCurrent(with: "ONE", isReadOnly: false)
    let afterFirst = model.document.exportMarkdown()
    let indexedOutcome = session.replace(at: 1, with: "LAST", isReadOnly: false)
    let afterSecond = model.document.exportMarkdown()
    model.undo()
    let afterFirstUndo = model.document.exportMarkdown()
    model.undo()
    let afterSecondUndo = model.document.exportMarkdown()

    // Assert
    #expect(currentOutcome == .applied)
    #expect(afterFirst == "ONE beta alpha gamma alpha")
    #expect(indexedOutcome == .applied)
    #expect(afterSecond == "ONE beta alpha gamma LAST")
    #expect(afterFirstUndo == "ONE beta alpha gamma alpha")
    #expect(afterSecondUndo == "alpha beta alpha gamma alpha")
  }

  @Test func replaceAll_MultipleParagraphsAndSameParagraphRepeats_UndoesInSingleStep() {
    // Arrange
    let original = "ねこ と ねこ\n😀ねこ😀\nねこの家"
    let model = EditorModel(markdown: original)
    let session = EditorSearchSession(model: model)
    session.search("ねこ")
    let revisionBefore = model.revision
    let depthBefore = model.history.depth

    // Act
    let outcome = session.replaceAll(with: "いぬ", isReadOnly: false)
    let replacedMarkdown = model.document.exportMarkdown()
    let revisionAfter = model.revision
    let depthAfter = model.history.depth
    let replacedCount = session.lastReplacedCount
    model.undo()
    let restoredMarkdown = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(replacedCount == 4)
    #expect(replacedMarkdown == "いぬ と いぬ\n😀いぬ😀\nいぬの家")
    #expect(revisionAfter == revisionBefore + 1)
    #expect(depthAfter == depthBefore + 1)
    #expect(restoredMarkdown == original)
  }

  @Test func replaceAll_FormattedTextLinkLabelAndTableCell_PreservesLinkURLAndAttachmentPath() {
    // Arrange
    let original = """
      **target** and *target*
      See [target](https://example.com/target) now
      | target | value |
      | --- | --- |
      | cell target | ok |

      ![preview](assets/target.png)
      """
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let document = NoteDocument(source: original, codec: codec)
    let model = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
    )
    let session = EditorSearchSession(model: model)
    session.search("target")

    // Act
    let outcome = session.replaceAll(with: "updated", isReadOnly: false)
    let replacedMarkdown = document.export(using: codec)
    model.undo()
    let restoredMarkdown = document.export(using: codec)

    // Assert
    #expect(outcome == .applied)
    #expect(replacedMarkdown.contains("**updated** and *updated*"))
    #expect(replacedMarkdown.contains("[updated](https://example.com/target)"))
    #expect(replacedMarkdown.contains("| updated | value |"))
    #expect(replacedMarkdown.contains("| cell updated | ok |"))
    #expect(replacedMarkdown.contains("![preview](assets/target.png)"))
    #expect(restoredMarkdown == original)
  }

  @Test func replace_WhenStaleReadOnlyOrComposing_ReturnsExpectedRejections() {
    // Arrange
    let model = EditorModel(markdown: "hello world hello")
    let session = EditorSearchSession(model: model)
    session.search("hello")

    // Act
    let readOnlyCurrent = session.replaceCurrent(with: "hi", isReadOnly: true)
    let readOnlyAll = session.replaceAll(with: "hi", isReadOnly: true)
    model.setMarked("へんかん", selected: 0..<4)
    let composingCurrent = session.replaceCurrent(with: "hi", isReadOnly: false)
    let composingAll = session.replaceAll(with: "hi", isReadOnly: false)
    model.cancelComposition()
    model.insert("!")
    let isStaleAfterEdit = session.isStale
    let staleCurrent = session.replaceCurrent(with: "hi", isReadOnly: false)
    let staleAt = session.replace(at: 0, with: "hi", isReadOnly: false)
    let staleAll = session.replaceAll(with: "hi", isReadOnly: false)

    // Assert
    #expect(readOnlyCurrent == .rejected(.readOnly))
    #expect(readOnlyAll == .rejected(.readOnly))
    #expect(composingCurrent == .rejected(.composing))
    #expect(composingAll == .rejected(.composing))
    #expect(isStaleAfterEdit)
    #expect(staleCurrent == .rejected(.staleRevision))
    #expect(staleAt == .rejected(.staleRevision))
    #expect(staleAll == .rejected(.staleRevision))
  }

  @Test func replace_TabInTable_PreservesColumnsAndCellData() {
    // Arrange
    let source = "| a | b | c |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
    let singleModel = EditorModel(markdown: source)
    let singleSession = EditorSearchSession(model: singleModel)
    singleSession.search("\t")

    let allModel = EditorModel(markdown: source)
    let allSession = EditorSearchSession(model: allModel)
    allSession.search("\t")

    // Act
    let singleOutcome = singleSession.replace(at: 0, with: "-", isReadOnly: false)
    let allOutcome = allSession.replaceAll(with: "-", isReadOnly: false)

    // Assert
    let singleHeader = singleModel.document.paragraphs[0].content
    let singleRow = singleModel.document.paragraphs[2].content
    let allHeader = allModel.document.paragraphs[0].content
    let allRow = allModel.document.paragraphs[2].content
    #expect(singleOutcome != .applied)
    #expect(singleHeader.string == "a\tb\tc")
    #expect(TableCellLayout.cellRanges(singleHeader.text).count == 3)
    #expect(singleRow.string == "1\t2\t3")
    #expect(TableCellLayout.cellRanges(singleRow.text).count == 3)
    #expect(allOutcome != .applied)
    #expect(allHeader.string == "a\tb\tc")
    #expect(TableCellLayout.cellRanges(allHeader.text).count == 3)
    #expect(allRow.string == "1\t2\t3")
    #expect(TableCellLayout.cellRanges(allRow.text).count == 3)
  }

  @Test func search_CaseSensitiveTrueAndFalse_MatchesAccordingToOption() {
    // Arrange
    let model = EditorModel(markdown: "Apple apple APPLE café Café")
    let session = EditorSearchSession(model: model)

    // Act
    let insensitiveASCII = session.search("apple", options: FindOptions(isCaseSensitive: false))
    let sensitiveLower = session.search("apple", options: FindOptions(isCaseSensitive: true))
    let sensitiveCapitalized = session.search("Apple", options: FindOptions(isCaseSensitive: true))
    let nextCapitalized = session.next()
    let insensitiveAccented = session.search("café", options: FindOptions(isCaseSensitive: false))
    let sensitiveAccented = session.search("Café", options: FindOptions(isCaseSensitive: true))
    let activeOptions = session.options

    // Assert
    #expect(insensitiveASCII.count == 3)
    #expect(
      sensitiveLower == [
        FindMatch(
          start: TextPosition(paragraph: 0, offset: 6), end: TextPosition(paragraph: 0, offset: 11))
      ])
    #expect(
      sensitiveCapitalized == [
        FindMatch(
          start: TextPosition(paragraph: 0, offset: 0), end: TextPosition(paragraph: 0, offset: 5))
      ])
    #expect(nextCapitalized == sensitiveCapitalized[0])
    #expect(insensitiveAccented.count == 2)
    #expect(
      sensitiveAccented == [
        FindMatch(
          start: TextPosition(paragraph: 0, offset: 23),
          end: TextPosition(paragraph: 0, offset: 27))
      ])
    #expect(activeOptions == FindOptions(isCaseSensitive: true))
  }

  @Test func search_WholeWord_ExcludesPartialMatchesAndRespectsUnicodeBoundaries() {
    // Arrange
    let combining = "cafe\u{0301} cafe"
    let markdown =
      "cat cats scatter cat_1 (cat) cat.\n日本語cat日本語 日本語、cat。 「cat」\n猫 子猫 「猫」 猫、犬\n\(combining)"
    let model = EditorModel(markdown: markdown)
    let session = EditorSearchSession(model: model)
    let wholeWord = FindOptions(isWholeWord: true)

    // Act
    let catMatches = session.search("cat", options: wholeWord)
    let japaneseWordMatches = session.search("猫", options: wholeWord)
    let combiningMatches = session.search("cafe", options: wholeWord)

    // Assert
    #expect(
      catMatches == [
        FindMatch(
          start: TextPosition(paragraph: 0, offset: 0), end: TextPosition(paragraph: 0, offset: 3)),
        FindMatch(
          start: TextPosition(paragraph: 0, offset: 24),
          end: TextPosition(paragraph: 0, offset: 27)),
        FindMatch(
          start: TextPosition(paragraph: 0, offset: 29),
          end: TextPosition(paragraph: 0, offset: 32)),
        FindMatch(
          start: TextPosition(paragraph: 1, offset: 14),
          end: TextPosition(paragraph: 1, offset: 17)),
        FindMatch(
          start: TextPosition(paragraph: 1, offset: 20),
          end: TextPosition(paragraph: 1, offset: 23)),
      ])
    #expect(
      japaneseWordMatches == [
        FindMatch(
          start: TextPosition(paragraph: 2, offset: 0), end: TextPosition(paragraph: 2, offset: 1)),
        FindMatch(
          start: TextPosition(paragraph: 2, offset: 6), end: TextPosition(paragraph: 2, offset: 7)),
        FindMatch(
          start: TextPosition(paragraph: 2, offset: 9), end: TextPosition(paragraph: 2, offset: 10)),
      ])
    #expect(
      combiningMatches == [
        FindMatch(
          start: TextPosition(paragraph: 3, offset: 6),
          end: TextPosition(paragraph: 3, offset: 10))
      ])
  }

  @Test func search_RegularExpressionValidInvalidAndCaptureReplace_HandlesAllSafely() {
    // Arrange
    let model = EditorModel(markdown: "foo-12 and bar-34\nItem-10 item-20 ITEM-30\nfoobar foo bar")
    let session = EditorSearchSession(model: model)
    let regexOptions = FindOptions(isRegularExpression: true)
    let caseSensitiveRegex = FindOptions(isCaseSensitive: true, isRegularExpression: true)
    let wholeWordRegex = FindOptions(isWholeWord: true, isRegularExpression: true)

    // Act
    let invalidBracket = session.search("[unclosed", options: regexOptions)
    let invalidQuantifier = session.search("*bad", options: regexOptions)
    let invalidReplace = session.replaceAll(with: "x", isReadOnly: false)
    let insensitiveMatches = session.search("item-\\d+", options: regexOptions)
    let sensitiveMatches = session.search("item-\\d+", options: caseSensitiveRegex)
    let wholeWordMatches = session.search("foo|bar", options: wholeWordRegex)
    let captureOptions = FindOptions(
      isCaseSensitive: true, isWholeWord: true, isRegularExpression: true)
    let captureMatches = session.search("([a-z]+)-([0-9]+)", options: captureOptions)
    let revisionBefore = model.revision
    let depthBefore = model.history.depth
    let replaceOutcome = session.replaceAll(with: "$2:$1", isReadOnly: false)
    let replacedMarkdown = model.document.exportMarkdown()
    let revisionAfter = model.revision
    let depthAfter = model.history.depth
    let replacedCount = session.lastReplacedCount
    model.undo()
    let restoredMarkdown = model.document.exportMarkdown()

    // Assert
    #expect(invalidBracket.isEmpty)
    #expect(invalidQuantifier.isEmpty)
    #expect(invalidReplace == .rejected(.emptySelection))
    #expect(insensitiveMatches.count == 3)
    #expect(sensitiveMatches.count == 1)
    #expect(
      wholeWordMatches == [
        FindMatch(
          start: TextPosition(paragraph: 0, offset: 0),
          end: TextPosition(paragraph: 0, offset: 3)),
        FindMatch(
          start: TextPosition(paragraph: 0, offset: 11),
          end: TextPosition(paragraph: 0, offset: 14)),
        FindMatch(
          start: TextPosition(paragraph: 2, offset: 7),
          end: TextPosition(paragraph: 2, offset: 10)),
        FindMatch(
          start: TextPosition(paragraph: 2, offset: 11),
          end: TextPosition(paragraph: 2, offset: 14)),
      ])
    #expect(captureMatches.count == 3)
    #expect(replaceOutcome == .applied)
    #expect(replacedCount == 3)
    #expect(replacedMarkdown == "12:foo and 34:bar\nItem-10 20:item ITEM-30\nfoobar foo bar")
    #expect(revisionAfter == revisionBefore + 1)
    #expect(depthAfter == depthBefore + 1)
    #expect(restoredMarkdown == "foo-12 and bar-34\nItem-10 item-20 ITEM-30\nfoobar foo bar")
  }

  @Test func replace_MultiParagraphLiteralAndRegexMatches_AppliesAndUndoesInSingleStep() {
    // Arrange
    let literalSource = "alpha foo\nbar beta\nalpha foo\nbar gamma"
    let literalModel = EditorModel(markdown: literalSource)
    let literalSession = EditorSearchSession(model: literalModel)

    let regexSource = "start one\ntwo\nend keep start three\nend"
    let regexModel = EditorModel(markdown: regexSource)
    let regexSession = EditorSearchSession(model: regexModel)

    let captureSource = "hello\nworld"
    let captureModel = EditorModel(markdown: captureSource)
    let captureSession = EditorSearchSession(model: captureModel)

    // Act
    let literalMatches = literalSession.search("foo\nbar")
    let selectedFirst = literalSession.next()
    let currentOutcome = literalSession.replaceCurrent(with: "JOINED", isReadOnly: false)
    let afterCurrent = literalModel.document.exportMarkdown()
    literalModel.undo()
    let afterCurrentUndo = literalModel.document.exportMarkdown()

    _ = literalSession.search("foo\nbar")
    let revisionBefore = literalModel.revision
    let depthBefore = literalModel.history.depth
    let literalAllOutcome = literalSession.replaceAll(with: "JOINED", isReadOnly: false)
    let afterLiteralAll = literalModel.document.exportMarkdown()
    let literalReplacedCount = literalSession.lastReplacedCount
    let revisionAfter = literalModel.revision
    let depthAfter = literalModel.history.depth
    literalModel.undo()
    let afterLiteralAllUndo = literalModel.document.exportMarkdown()

    let regexMatches = regexSession.search(
      "(?s)start.*?end", options: FindOptions(isRegularExpression: true))
    let regexAllOutcome = regexSession.replaceAll(with: "BLOCK", isReadOnly: false)
    let afterRegexAll = regexModel.document.exportMarkdown()
    regexModel.undo()
    let afterRegexUndo = regexModel.document.exportMarkdown()

    _ = captureSession.search(
      "(\\w+)\\n(\\w+)", options: FindOptions(isRegularExpression: true))
    let captureOutcome = captureSession.replaceCurrent(with: "$2\n$1", isReadOnly: false)
    let afterCapture = captureModel.document.exportMarkdown()
    captureModel.undo()
    let afterCaptureUndo = captureModel.document.exportMarkdown()

    // Assert
    #expect(literalMatches.count == 2)
    #expect(literalMatches[0].isMultiParagraph)
    #expect(selectedFirst == literalMatches[0])
    #expect(currentOutcome == .applied)
    #expect(afterCurrent == "alpha JOINED beta\nalpha foo\nbar gamma")
    #expect(afterCurrentUndo == literalSource)
    #expect(literalAllOutcome == .applied)
    #expect(literalReplacedCount == 2)
    #expect(afterLiteralAll == "alpha JOINED beta\nalpha JOINED gamma")
    #expect(revisionAfter == revisionBefore + 1)
    #expect(depthAfter == depthBefore + 1)
    #expect(afterLiteralAllUndo == literalSource)
    #expect(regexMatches.count == 2)
    #expect(regexAllOutcome == .applied)
    #expect(afterRegexAll == "BLOCK keep BLOCK")
    #expect(afterRegexUndo == regexSource)
    #expect(captureOutcome == .applied)
    #expect(afterCapture == "world\nhello")
    #expect(afterCaptureUndo == captureSource)
  }

  @Test func replace_WithNewlinesInReplacement_SplitsParagraphsAndUndoesInSingleStep() {
    // Arrange
    let singleModel = EditorModel(markdown: "one, two, three")
    let singleSession = EditorSearchSession(model: singleModel)

    let allModel = EditorModel(markdown: "one, two, three")
    let allSession = EditorSearchSession(model: allModel)

    let multiLineModel = EditorModel(markdown: "a,b,c")
    let multiLineSession = EditorSearchSession(model: multiLineModel)

    let tableModel = EditorModel(markdown: "| a | b |\n| --- | --- |\n| 1 | 2 |")
    let tableSession = EditorSearchSession(model: tableModel)

    // Act
    _ = singleSession.search(", ")
    let currentOutcome = singleSession.replaceCurrent(with: "\n", isReadOnly: false)
    let afterCurrent = singleModel.document.exportMarkdown()
    let caretAfterCurrent = singleModel.caret
    singleModel.undo()
    let afterCurrentUndo = singleModel.document.exportMarkdown()

    _ = allSession.search(", ")
    let revisionBefore = allModel.revision
    let depthBefore = allModel.history.depth
    let allOutcome = allSession.replaceAll(with: "\n", isReadOnly: false)
    let afterAll = allModel.document.exportMarkdown()
    let allReplacedCount = allSession.lastReplacedCount
    let revisionAfter = allModel.revision
    let depthAfter = allModel.history.depth
    allModel.undo()
    let afterAllUndo = allModel.document.exportMarkdown()

    _ = multiLineSession.search(",")
    let multiLineOutcome = multiLineSession.replaceAll(with: "X\nY\nZ", isReadOnly: false)
    let afterMultiLine = multiLineModel.document.exportMarkdown()
    multiLineModel.undo()
    let afterMultiLineUndo = multiLineModel.document.exportMarkdown()

    _ = tableSession.search("a")
    let tableOutcome = tableSession.replaceCurrent(with: "x\ny", isReadOnly: false)

    // Assert
    #expect(currentOutcome == .applied)
    #expect(afterCurrent == "one\ntwo, three")
    #expect(caretAfterCurrent == TextPosition(paragraph: 1, offset: 0))
    #expect(afterCurrentUndo == "one, two, three")
    #expect(allOutcome == .applied)
    #expect(allReplacedCount == 2)
    #expect(afterAll == "one\ntwo\nthree")
    #expect(revisionAfter == revisionBefore + 1)
    #expect(depthAfter == depthBefore + 1)
    #expect(afterAllUndo == "one, two, three")
    #expect(multiLineOutcome == .applied)
    #expect(afterMultiLine == "aX\nY\nZbX\nY\nZc")
    #expect(afterMultiLineUndo == "a,b,c")
    #expect(tableOutcome == .rejected(.unsupportedContext))
  }
}
