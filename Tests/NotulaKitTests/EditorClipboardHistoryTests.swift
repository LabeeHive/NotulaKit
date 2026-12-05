import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorClipboardHistoryTests {
  private static let endings: [LineEnding] = [.lf, .crlf, .cr]

  private static let replacements: [(ending: LineEnding, bom: Bool, reversed: Bool)] =
    endings.flatMap { ending in
      [
        (ending, false, false), (ending, false, true),
        (ending, true, false), (ending, true, true),
      ]
    }

  @Test(arguments: endings, replacements)
  func paste_AcrossParagraphsAndUnicodeClusters_PreservesUnselectedSourceBytes(
    ending: LineEnding, options: (ending: LineEnding, bom: Bool, reversed: Bool)
  ) throws {
    // Arrange
    let eol = ending.string
    let reversed = options.reversed
    let before = (options.bom ? "\u{FEFF}" : "") + "序 &copy; __前__ "
    let after = " [後](</doc> '題名') \\."
    let source = before + "👩🏽‍💻" + eol + "削除" + eol + "か\u{3099}" + after
    let start = TextPosition(paragraph: 0, offset: "序 © 前 ".utf16.count)
    let end = TextPosition(paragraph: 2, offset: "か\u{3099}".utf16.count)
    let model = EditorModel(markdown: source)
    model.select(anchor: reversed ? end : start, head: reversed ? start : end)
    let selected = model.selectedPlainText()
    let fragment = ["**🇯🇵**", "", "*e\u{301}*"]
    let payload = fragment.joined(separator: options.ending.string)
    let preserved = before + payload + after
    let normalized = before + fragment.joined(separator: eol) + after

    // Act
    model.insertMarkdown(payload)
    let saved = model.document.exportMarkdown()
    let first = try #require(model.document.paragraphs.first).content
    let last = try #require(model.document.paragraphs.last).content
    let caret = model.caret
    model.undo()
    let restored = model.document.exportMarkdown()
    let oldAnchor = model.anchor
    let oldHead = model.caret
    model.redo()

    // Assert
    #expect(selected == "👩🏽‍💻\n削除\nか\u{3099}")
    #expect(first.hasLeadingBOM == options.bom)
    #expect(
      saved.utf8.elementsEqual(preserved.utf8) || saved.utf8.elementsEqual(normalized.utf8),
      "saved \(saved.debugDescription)"
    )
    #expect(first.string == "序 © 前 🇯🇵")
    #expect(first.spans == [InlineSpan(4..<5, .bold), InlineSpan(6..<10, .bold)])
    #expect(last.text == Array("e\u{301} 後 .".utf16))
    #expect(
      last.spans == [
        InlineSpan(0..<2, .italic), InlineSpan(3..<4, .link("/doc", title: "題名")),
      ])
    #expect(caret == TextPosition(paragraph: 2, offset: 2))
    #expect(restored.utf8.elementsEqual(source.utf8))
    #expect(oldAnchor == (reversed ? end : start))
    #expect(oldHead == (reversed ? start : end))
    #expect(model.document.exportMarkdown().utf8.elementsEqual(saved.utf8))
    #expect(model.document.paragraphs[0].content.hasLeadingBOM == options.bom)
    #expect(model.caret == caret)
    #expect(model.selection == nil)
    #expect(model.history.depth == 1)
    #expect(model.lastError == nil)
  }

  @Test(arguments: endings, endings)
  func paste_UniformLineEndings_DoesNotMixSeparatorsInsideTheFragment(
    documentEnding: LineEnding, fragmentEnding: LineEnding
  ) {
    // Arrange
    let documentBreak = documentEnding.string
    let fragmentBreak = fragmentEnding.string
    let prefix = "先頭" + documentBreak + "左"
    let suffix = "右" + documentBreak + "末尾"
    let original = prefix + suffix
    let lines = ["甲", "**乙**", "丙"]
    let fragment = lines.joined(separator: fragmentBreak)
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 1, offset: 1))

    // Act
    model.insertMarkdown(fragment)
    let saved = model.document.exportMarkdown()
    let caret = model.caret
    let pasted = model.document.contents
    model.undo()
    let undone = model.document.exportMarkdown()
    model.redo()

    // Assert
    let preserved = prefix + fragment + suffix
    let normalized = prefix + lines.joined(separator: documentBreak) + suffix
    #expect(
      saved.utf8.elementsEqual(preserved.utf8) || saved.utf8.elementsEqual(normalized.utf8),
      "saved \(saved.debugDescription)"
    )
    #expect(pasted.map(\.string) == ["先頭", "左甲", "乙", "丙右", "末尾"])
    #expect(pasted.dropFirst(2).first?.spans == [InlineSpan(0..<1, .bold)])
    #expect(caret == TextPosition(paragraph: 3, offset: 1))
    #expect(undone.utf8.elementsEqual(original.utf8))
    #expect(model.document.exportMarkdown().utf8.elementsEqual(saved.utf8))
    #expect(model.caret == caret)
  }

  @Test(arguments: endings, endings)
  func paste_MixedLineEndings_PreservesBothAdjacentSeparators(
    first: LineEnding, second: LineEnding
  ) {
    // Arrange
    let prefix = "前" + first.string + "左"
    let suffix = second.string + "右"
    let original = prefix + "後" + suffix
    let model = EditorModel(markdown: original)
    model.setCaret(TextPosition(paragraph: 1, offset: 1))
    let expected = prefix + "**中**後" + suffix

    // Act
    model.insertMarkdown("**中**")
    let saved = model.document.exportMarkdown()
    model.undo()
    let restored = model.document.exportMarkdown()
    model.redo()

    // Assert
    #expect(Array(saved.utf8) == Array(expected.utf8))
    #expect(restored.utf8.elementsEqual(original.utf8))
    #expect(Array(model.document.exportMarkdown().utf8) == Array(expected.utf8))
    #expect(model.caret == TextPosition(paragraph: 1, offset: 2))
  }

  @Test(arguments: [false, true])
  func cut_ThenPasteInSameNote_PreservesSeparateUndoBoundaries(reversed: Bool) throws {
    // Arrange
    let original = "前**資料**と[案内](/url)後\n別段落"
    let model = EditorModel(markdown: original)
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 0, offset: 6)
    model.select(anchor: reversed ? end : start, head: reversed ? start : end)
    let destination = TextPosition(paragraph: 1, offset: 1)
    let expected = "前後\n別**資料**と[案内](/url)段落"

    // Act
    let cut = try #require(model.cut())
    let afterCut = model.document.exportMarkdown()
    let cutCaret = model.caret
    model.setCaret(destination)
    model.insertMarkdown(cut)
    let moved = model.document.exportMarkdown()
    let styles = model.currentParagraph.content.spans
    let depth = model.history.depth
    model.undo()
    let undonePaste = model.document.exportMarkdown()
    let pasteCaret = model.caret
    model.undo()
    let undoneCut = model.document.exportMarkdown()
    let anchor = model.anchor
    let head = model.caret
    model.redo()
    let redoneCut = model.document.exportMarkdown()
    model.redo()

    // Assert
    #expect(cut == "**資料**と[案内](/url)")
    #expect(afterCut == "前後\n別段落")
    #expect(cutCaret == start)
    #expect(moved == expected)
    #expect(styles == [InlineSpan(1..<3, .bold), InlineSpan(4..<6, .link("/url"))])
    #expect(depth == 2)
    #expect(undonePaste == afterCut)
    #expect(pasteCaret == destination)
    #expect(undoneCut == original)
    #expect(anchor == (reversed ? end : start))
    #expect(head == (reversed ? start : end))
    #expect(redoneCut == afterCut)
    #expect(model.document.exportMarkdown() == expected)
    #expect(model.caret == TextPosition(paragraph: 1, offset: 6))
    #expect(!model.history.canRedo)
  }

  @Test func paste_RepeatedThenBranched_UndoesOneActionAndInvalidatesOnlyAbandonedRedo() {
    // Arrange
    let model = EditorModel(markdown: "左右")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let payload = "**太字** b"

    // Act
    model.insertMarkdown(payload)
    model.insertMarkdown(payload)
    let repeated = model.document.exportMarkdown()
    let depth = model.history.depth
    model.undo()
    let first = model.document.exportMarkdown()
    let firstCaret = model.caret
    model.insertMarkdown("")
    let stillRedoable = model.history.canRedo
    model.redo()
    let restored = model.document.exportMarkdown()
    model.undo()
    model.insertMarkdown("[別](/other)")
    let branch = model.document.exportMarkdown()
    let canRedo = model.history.canRedo
    model.redo()
    let afterNoOp = model.document.exportMarkdown()
    model.undo()
    let beforeBranch = model.document.exportMarkdown()
    model.undo()

    // Assert
    #expect(repeated == "左**太字** b**太字** b右")
    #expect(depth == 2)
    #expect(first == "左**太字** b右")
    #expect(firstCaret == TextPosition(paragraph: 0, offset: 5))
    #expect(stillRedoable)
    #expect(restored == repeated)
    #expect(branch == "左**太字** b[別](/other)右")
    #expect(!canRedo)
    #expect(afterNoOp == branch)
    #expect(beforeBranch == first)
    #expect(model.document.exportMarkdown() == "左右")
    #expect(!model.history.canUndo)
  }

  @Test(arguments: ["にほん", "か\u{3099}", "👩🏽‍💻"])
  func paste_DuringComposition_CommitsOnceAndSeparatesUndo(marked: String) {
    // Arrange
    let model = EditorModel(markdown: "前後")
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    let length = marked.utf16.count
    model.setMarked(marked, selected: length..<length)

    // Act
    model.insertMarkdown("")
    let composing = model.linearMarked
    let uncommitted = model.document.exportMarkdown()
    model.insertMarkdown("**貼付**")
    let result = model.document.exportMarkdown()
    let caret = model.caret
    let hasMarked = model.marked != nil
    model.undo()
    let committed = model.document.exportMarkdown()
    model.undo()
    let before = model.document.exportMarkdown()
    model.redo()
    model.redo()

    // Assert
    #expect(composing == 1..<(1 + length))
    #expect(uncommitted == "前後")
    #expect(!hasMarked)
    #expect(result.utf8.elementsEqual("前\(marked)**貼付**後".utf8))
    #expect(caret == TextPosition(paragraph: 0, offset: length + 3))
    #expect(committed.utf8.elementsEqual("前\(marked)後".utf8))
    #expect(before == "前後")
    #expect(model.document.exportMarkdown().utf8.elementsEqual(result.utf8))
    #expect(model.marked == nil)
  }

  @Test(arguments: [false, true], [0.0, 1.0])
  func paste_ImmediatelyAfterTyping_DoesNotUndoThePreviousKeystroke(
    reversed: Bool, delay: Double
  ) {
    // Arrange
    var time = 0.0
    let model = EditorModel(
      markdown: "左右", history: History(groupDelay: 0.5, maxEntries: 50, now: { time }))
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    model.insert("新")
    time += delay
    let start = TextPosition(paragraph: 0, offset: 1)
    let end = TextPosition(paragraph: 0, offset: 2)
    model.select(anchor: reversed ? end : start, head: reversed ? start : end)

    // Act
    model.insertMarkdown("**貼付**")
    let pasted = model.document.exportMarkdown()
    let depth = model.history.depth
    model.undo()
    let beforePaste = model.document.exportMarkdown()
    let selection = model.selectedPlainText()
    let anchor = model.anchor
    let caret = model.caret
    model.undo()
    let beforeTyping = model.document.exportMarkdown()
    model.redo()
    let afterTyping = model.document.exportMarkdown()
    model.redo()

    // Assert
    #expect(pasted == "左**貼付**右")
    #expect(depth == 2)
    #expect(beforePaste == "左新右")
    #expect(selection == "新")
    #expect(anchor == (reversed ? end : start))
    #expect(caret == (reversed ? start : end))
    #expect(beforeTyping == "左右")
    #expect(afterTyping == "左新右")
    #expect(model.document.exportMarkdown() == pasted)
    #expect(model.caret == TextPosition(paragraph: 0, offset: 3))
  }
}
