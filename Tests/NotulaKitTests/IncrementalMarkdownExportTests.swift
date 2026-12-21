import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct IncrementalMarkdownExportTests {
  private static let fuzzSeeds: [UInt64] = [1, 2, 3, 4, 5]

  private static let fuzzAlphabet: [String] = [
    "a", "b", " ", "あ", "漢", "👍", "*", "_", "`", "~", "[", "]", "(", ")", ":", "#", "-",
    "=", ">", "1", ".", "\\", "<", "!", "|", "$", "%", "\t", "](https://example.com)",
  ]

  @Test func export_UnchangedDocument_ReturnsByteIdenticalOutput() {
    // Arrange
    let source = "# Title\n\nParagraph with **bold** and 日本語.\n- item 1\n  - item 2"
    let document = NoteDocument(markdown: source)
    let exporter = IncrementalMarkdownExporter()

    // Act
    let first = exporter.export(document: document)
    let second = exporter.export(document: document)
    let expected = document.exportMarkdown()

    // Assert
    #expect(Array(first.utf8) == Array(expected.utf8))
    #expect(Array(second.utf8) == Array(expected.utf8))
  }

  @Test func export_SingleParagraphEditsAcrossBlockTypes_MatchesFullExport() {
    // Arrange
    let source = [
      "## セクション 0",
      "本文 1: ASCII and **bold** and *italic*",
      "- bullet item",
      "  - nested bullet",
      "1. ordered item",
      "- [ ] task item",
      "> quote paragraph",
      "本文 7: 吾輩は猫である。絵文字👍🏽",
    ].joined(separator: "\n")
    let model = EditorModel(markdown: source)
    let exporter = IncrementalMarkdownExporter()
    _ = exporter.export(document: model.document)

    // Act
    let edits: [(paragraph: Int, offset: Int, text: String)] = [
      (0, 4, "追記"),
      (0, 6, "!"),
      (1, 5, " extra"),
      (7, 3, "猫"),
      (7, 4, "🐈"),
      (2, 6, " more"),
      (3, 6, " deep"),
      (4, 7, " next"),
      (5, 4, " done"),
      (6, 5, " quoted"),
      (1, 0, "Prefix "),
    ]
    var isAllMatched = true
    for edit in edits {
      model.setCaret(TextPosition(paragraph: edit.paragraph, offset: edit.offset))
      model.insert(edit.text)
      let incremental = exporter.export(document: model.document)
      let full = model.document.exportMarkdown()
      if !incremental.utf8.elementsEqual(full.utf8) {
        isAllMatched = false
      }
    }

    // Assert
    #expect(isAllMatched)
    #expect(
      exporter.export(document: model.document).utf8.elementsEqual(
        model.document.exportMarkdown().utf8))
  }

  @Test func export_BOMAndCRLFAndCREndings_MatchesFullExport() {
    // Arrange
    let crlfSource = "\u{FEFF}# 見出し\r\n本文1\r\n本文2\r\n- item"
    let crSource = "line1\rline2\rline3"
    let crlfModel = EditorModel(markdown: crlfSource)
    let crModel = EditorModel(markdown: crSource)
    let exporter = IncrementalMarkdownExporter()

    // Act
    let crlfInitial = exporter.export(document: crlfModel.document)
    crlfModel.setCaret(TextPosition(paragraph: 0, offset: 3))
    crlfModel.insert("更新")
    let crlfFirstLineEdit = exporter.export(document: crlfModel.document)
    let expectedFirstLineEdit = crlfModel.document.exportMarkdown()
    crlfModel.setCaret(TextPosition(paragraph: 1, offset: 3))
    crlfModel.insert("追記")
    let crlfSecondLineEdit = exporter.export(document: crlfModel.document)
    let expectedSecondLineEdit = crlfModel.document.exportMarkdown()
    crlfModel.document.setLineEnding(.lf)
    let crlfSwitchedEnding = exporter.export(document: crlfModel.document)
    let expectedSwitchedEnding = crlfModel.document.exportMarkdown()

    let crInitial = exporter.export(document: crModel.document)
    crModel.setCaret(TextPosition(paragraph: 1, offset: 5))
    crModel.insert("X")
    let crEdited = exporter.export(document: crModel.document)
    let expectedCREdited = crModel.document.exportMarkdown()

    // Assert
    #expect(Array(crlfInitial.utf8) == Array(crlfSource.utf8))
    #expect(Array(crlfFirstLineEdit.utf8) == Array(expectedFirstLineEdit.utf8))
    #expect(Array(crlfSecondLineEdit.utf8) == Array(expectedSecondLineEdit.utf8))
    #expect(Array(crlfSwitchedEnding.utf8) == Array(expectedSwitchedEnding.utf8))
    #expect(Array(crInitial.utf8) == Array(crSource.utf8))
    #expect(Array(crEdited.utf8) == Array(expectedCREdited.utf8))
  }

  @Test func export_BOMFirstLineEdit_MatchesFullExportExactly() {
    // Arrange
    let source = "\u{FEFF}first line\r\nsecond line\r\nthird line"
    let model = EditorModel(markdown: source)
    let exporter = IncrementalMarkdownExporter()
    _ = exporter.export(document: model.document)

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    model.insert(" edited")
    let afterFirst = exporter.export(document: model.document)
    let expectedFirst = model.document.exportMarkdown()
    model.setCaret(TextPosition(paragraph: 2, offset: 5))
    model.insert(" tail")
    let afterThird = exporter.export(document: model.document)
    let expectedThird = model.document.exportMarkdown()

    // Assert
    #expect(Array(afterFirst.utf8) == Array(expectedFirst.utf8))
    #expect(Array(afterThird.utf8) == Array(expectedThird.utf8))
  }

  @Test func export_ResetAndContentsOverride_MatchesFullExport() {
    // Arrange
    let model = EditorModel(markdown: "alpha\nbeta\ngamma")
    let exporter = IncrementalMarkdownExporter()
    _ = exporter.export(document: model.document)
    let overrideContents = [LineContent("override")]

    // Act
    let overridden = exporter.export(document: model.document, contents: overrideContents)
    let cachedAfterOverride = exporter.export(document: model.document)
    exporter.reset()
    model.setCaret(TextPosition(paragraph: 1, offset: 4))
    model.insert("2")
    let afterReset = exporter.export(document: model.document)

    // Assert
    #expect(overridden == "override")
    #expect(cachedAfterOverride == "alpha\nbeta\ngamma")
    #expect(Array(afterReset.utf8) == Array(model.document.exportMarkdown().utf8))
  }

  @Test func export_CrossLineTriggers_FallBackAndMatchFullExport() {
    // Arrange
    let triggers = [
      "`", "``", "|", "a | b", "[", "[ref]: https://example.com", "---", "===",
      "$$", "%%", "<!--", "<div>", "\\", "    ", "  ", "- ", "> [!NOTE]",
    ]
    let base = "first paragraph\nsecond paragraph\nthird paragraph\n---"
    var mismatches: [String] = []

    // Act
    for trigger in triggers {
      let model = EditorModel(markdown: base)
      let exporter = IncrementalMarkdownExporter()
      _ = exporter.export(document: model.document)
      model.setCaret(TextPosition(paragraph: 1, offset: 0))
      model.insert(trigger)
      let atStart = exporter.export(document: model.document)
      let expectedStart = model.document.exportMarkdown()
      if !atStart.utf8.elementsEqual(expectedStart.utf8) {
        mismatches.append("start(\(trigger))")
      }
      model.setCaret(TextPosition(paragraph: 1, offset: model.document.paragraphs[1].length))
      model.insert(trigger)
      let atEnd = exporter.export(document: model.document)
      let expectedEnd = model.document.exportMarkdown()
      if !atEnd.utf8.elementsEqual(expectedEnd.utf8) {
        mismatches.append("end(\(trigger))")
      }
      model.undo()
      let afterUndo = exporter.export(document: model.document)
      let expectedUndo = model.document.exportMarkdown()
      if !afterUndo.utf8.elementsEqual(expectedUndo.utf8) {
        mismatches.append("undo(\(trigger))")
      }
      model.redo()
      let afterRedo = exporter.export(document: model.document)
      let expectedRedo = model.document.exportMarkdown()
      if !afterRedo.utf8.elementsEqual(expectedRedo.utf8) {
        mismatches.append("redo(\(trigger))")
      }
    }

    // Assert
    #expect(mismatches.isEmpty, "Mismatches: \(mismatches.joined(separator: ", "))")
  }

  @Test func export_FrontmatterMathAndProtectedBlockTransitions_MatchFullExport() {
    // Arrange
    struct TransitionCase {
      let source: String
      let paragraph: Int
      let offset: Int
      let insert: String
      let deleteCount: Int
    }
    let cases: [TransitionCase] = [
      TransitionCase(
        source: "---\ntitle: demo\nabc", paragraph: 2, offset: 0, insert: "---", deleteCount: 3),
      TransitionCase(
        source: "abc\ntitle: demo\n---", paragraph: 0, offset: 0, insert: "---", deleteCount: 3),
      TransitionCase(
        source: "$$\n**bold**\n$$", paragraph: 1, offset: 0, insert: "plain", deleteCount: 4),
      TransitionCase(
        source: "%%\ncomment\nend", paragraph: 2, offset: 0, insert: "%%", deleteCount: 0),
      TransitionCase(
        source: "<div>\ninside\n\noutside", paragraph: 3, offset: 0, insert: "edited ",
        deleteCount: 0),
      TransitionCase(
        source: "| a | b |\n| - | - |\n| 1 | 2 |\nafter", paragraph: 3, offset: 0, insert: "x",
        deleteCount: 5),
      TransitionCase(source: "para\n    code", paragraph: 0, offset: 0, insert: "", deleteCount: 4),
      TransitionCase(source: "para\n---", paragraph: 0, offset: 0, insert: "", deleteCount: 4),
      TransitionCase(
        source: "> quote\noutside", paragraph: 1, offset: 0, insert: "edited ", deleteCount: 0),
      TransitionCase(source: "a | b\nc - d", paragraph: 1, offset: 2, insert: "|", deleteCount: 0),
      TransitionCase(
        source: "`open\nmiddle\nclose`", paragraph: 1, offset: 3, insert: "x", deleteCount: 0),
    ]
    var mismatches: [String] = []

    // Act
    for (caseIndex, item) in cases.enumerated() {
      let model = EditorModel(markdown: item.source)
      let exporter = IncrementalMarkdownExporter()
      _ = exporter.export(document: model.document)
      model.setCaret(TextPosition(paragraph: item.paragraph, offset: item.offset))
      if item.deleteCount > 0 {
        let end = min(
          item.offset + item.deleteCount, model.document.paragraphs[item.paragraph].length)
        model.select(
          anchor: TextPosition(paragraph: item.paragraph, offset: item.offset),
          head: TextPosition(paragraph: item.paragraph, offset: end))
        model.deleteBackward()
      }
      if !item.insert.isEmpty {
        model.insert(item.insert)
      }
      let actual = exporter.export(document: model.document)
      let expected = model.document.exportMarkdown()
      if !actual.utf8.elementsEqual(expected.utf8) {
        mismatches.append(
          "case \(caseIndex): actual=\(actual.debugDescription) expected=\(expected.debugDescription)"
        )
      }
    }

    // Assert
    #expect(mismatches.isEmpty, "\(mismatches.joined(separator: "\n"))")
  }

  @Test func export_ReferenceLinksWhenDefinitionDeletedOrAdded_MatchesFullExport() {
    // Arrange
    let sources = [
      "[foo][bar]\n\n[bar]: https://example.com",
      "[a][x][b][x]\n\n[x]: https://example.com",
      "[[wiki]]\n\n[wiki]: https://example.com",
      "[note] <https://example.com>\n\nplain line",
      "- [ ] task [inline](https://example.com/1)\n- [ ] task [inline2](https://example.com/2)\nplain line",
    ]
    var mismatches: [String] = []

    // Act
    for (caseIndex, source) in sources.enumerated() {
      let model = EditorModel(markdown: source)
      let exporter = IncrementalMarkdownExporter()
      let initial = exporter.export(document: model.document)
      if !initial.utf8.elementsEqual(model.document.exportMarkdown().utf8) {
        mismatches.append("initial \(caseIndex)")
      }
      let lastIndex = model.document.count - 1
      model.select(
        anchor: TextPosition(paragraph: lastIndex, offset: 0),
        head: TextPosition(
          paragraph: lastIndex, offset: model.document.paragraphs[lastIndex].length))
      model.insert("edited last line")
      let afterEdit = exporter.export(document: model.document)
      let expected = model.document.exportMarkdown()
      if !afterEdit.utf8.elementsEqual(expected.utf8) {
        mismatches.append("edit \(caseIndex)")
      }
      let reimported = NoteDocument(markdown: afterEdit).exportMarkdown()
      if !reimported.utf8.elementsEqual(afterEdit.utf8) {
        mismatches.append("roundtrip \(caseIndex)")
      }
    }

    // Assert
    #expect(mismatches.isEmpty, "\(mismatches.joined(separator: ", "))")
  }

  @Test func export_NewlineSplitJoinIndentOutdentAndUndoRedo_MatchesFullExport() {
    // Arrange
    let source = "# Title\n- item 1\n  - nested\n- item 2\nplain text"
    var clock = 0.0
    let model = EditorModel(
      markdown: source, history: History(groupDelay: 0, maxEntries: 200, now: { clock }))
    let exporter = IncrementalMarkdownExporter()
    _ = exporter.export(document: model.document)
    var mismatches: [String] = []

    // Act
    let steps: [(String, () -> Void)] = [
      (
        "insert-heading",
        {
          model.setCaret(TextPosition(paragraph: 0, offset: 5))
          model.insert("!")
        }
      ),
      (
        "newline-split",
        {
          model.setCaret(TextPosition(paragraph: 4, offset: 5))
          model.newline()
        }
      ),
      (
        "insert-tail",
        {
          model.insert("split")
        }
      ),
      (
        "join-back",
        {
          model.setCaret(TextPosition(paragraph: 5, offset: 0))
          model.deleteBackward()
        }
      ),
      (
        "indent-list",
        {
          model.setCaret(TextPosition(paragraph: 3, offset: 0))
          model.indent(by: 1)
        }
      ),
      (
        "outdent-list",
        {
          model.setCaret(TextPosition(paragraph: 3, offset: 0))
          model.indent(by: -1)
        }
      ),
      (
        "toggle-bold",
        {
          model.select(
            anchor: TextPosition(paragraph: 4, offset: 0),
            head: TextPosition(paragraph: 4, offset: 5))
          model.toggle(.bold)
        }
      ),
    ]
    for (name, action) in steps {
      clock += 1
      action()
      let actual = exporter.export(document: model.document)
      let expected = model.document.exportMarkdown()
      if !actual.utf8.elementsEqual(expected.utf8) {
        mismatches.append(name)
      }
    }
    while model.history.canUndo {
      model.undo()
      let actual = exporter.export(document: model.document)
      let expected = model.document.exportMarkdown()
      if !actual.utf8.elementsEqual(expected.utf8) {
        mismatches.append("undo")
      }
    }
    while model.history.canRedo {
      model.redo()
      let actual = exporter.export(document: model.document)
      let expected = model.document.exportMarkdown()
      if !actual.utf8.elementsEqual(expected.utf8) {
        mismatches.append("redo")
      }
    }

    // Assert
    #expect(mismatches.isEmpty, "\(mismatches.joined(separator: ", "))")
  }

  @Test(arguments: fuzzSeeds)
  func export_RandomizedFuzzEdits_MatchesFullExportAfterEveryStep(seed: UInt64) {
    // Arrange
    let source = Self.makeFuzzDocument()
    var generator = SeededGenerator(seed: seed)
    var clock = 0.0
    let model = EditorModel(
      markdown: source, history: History(groupDelay: 0.5, maxEntries: 200, now: { clock }))
    let exporter = IncrementalMarkdownExporter()

    // Act
    let failure = Self.runFuzzSession(
      model: model, exporter: exporter, steps: 150, generator: &generator
    ) { delta in
      clock += delta
    }

    // Assert
    #expect(failure == nil, "\(failure ?? "")")
  }

  @Test func export_LargeStressDocumentKeystrokes_MatchesFullExportByteForByte() {
    // Arrange
    let source = Self.makeStressDocument(lineCount: 3000)
    let model = EditorModel(markdown: source)
    let exporter = IncrementalMarkdownExporter()
    let initial = exporter.export(document: model.document)
    var mismatchStep: String?

    // Act
    let repeated = exporter.export(document: model.document)
    if !initial.utf8.elementsEqual(source.utf8) || !repeated.utf8.elementsEqual(source.utf8) {
      mismatchStep = "initial"
    }
    model.setCaret(TextPosition(paragraph: 1500, offset: 3))
    for step in 0..<25 {
      model.insert("あ")
      let actual = exporter.export(document: model.document)
      if step == 0 || step == 24 {
        let expected = model.document.exportMarkdown()
        if !actual.utf8.elementsEqual(expected.utf8) {
          mismatchStep = "heading-\(step)"
        }
      }
    }
    model.setCaret(TextPosition(paragraph: 1505, offset: 4))
    for step in 0..<25 {
      model.insert("い")
      let actual = exporter.export(document: model.document)
      if step == 0 || step == 24 {
        let expected = model.document.exportMarkdown()
        if !actual.utf8.elementsEqual(expected.utf8) {
          mismatchStep = "paragraph-\(step)"
        }
      }
    }
    model.setCaret(TextPosition(paragraph: 1503, offset: 3))
    model.insert("う")
    let afterList = exporter.export(document: model.document)
    let expectedList = model.document.exportMarkdown()
    if !afterList.utf8.elementsEqual(expectedList.utf8) {
      mismatchStep = "list"
    }

    // Assert
    #expect(mismatchStep == nil, "Mismatch at \(mismatchStep ?? "")")
  }

  private static func makeStressDocument(lineCount: Int) -> String {
    (0..<lineCount).map { index -> String in
      switch index % 10 {
      case 0: return "## セクション \(index / 10)"
      case 1, 2:
        return "- [ ] タスク \(index) **重要** と `code` と [リンク](https://example.com/\(index))"
      case 3: return "  - 入れ子 \(index) *斜体* ~~取り消し~~"
      case 4: return "> 引用 \(index) 日本語の文章がここに続きます。"
      default: return "本文 \(index): 吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。"
      }
    }.joined(separator: "\n")
  }

  private static func makeFuzzDocument() -> String {
    [
      "# 見出しセクション",
      "本文 1: 吾輩は猫である。**太字**と*斜体*と~~取消~~。",
      "- [ ] タスク 1 と [リンク](https://example.com/1)",
      "  - 入れ子項目 2",
      "1. 番号付きリスト",
      "> 引用行 1",
      "> 引用行 2",
      "```swift",
      "let value = 42",
      "```",
      "| 列A | 列B |",
      "| --- | --- |",
      "| 値1 | 値2 |",
      "本文 2: plain ASCII paragraph for edits.",
      "本文 3: another line right after.",
      "---",
      "末尾の段落。",
    ].joined(separator: "\n")
  }

  private static func runFuzzSession(
    model: EditorModel,
    exporter: IncrementalMarkdownExporter,
    steps: Int,
    generator: inout SeededGenerator,
    advanceClock: (Double) -> Void
  ) -> String? {
    let initial = exporter.export(document: model.document)
    let expectedInitial = model.document.exportMarkdown()
    if !initial.utf8.elementsEqual(expectedInitial.utf8) {
      return "initial mismatch"
    }
    for step in 0..<steps {
      advanceClock(Bool.random(using: &generator) ? 0.1 : 1.0)
      let paragraphCount = model.document.count
      let paragraphIndex = Int.random(in: 0..<paragraphCount, using: &generator)
      let length = model.document.paragraphs[paragraphIndex].length
      let offset = Int.random(in: 0...length, using: &generator)
      model.setCaret(TextPosition(paragraph: paragraphIndex, offset: offset))
      let action = Int.random(in: 0..<12, using: &generator)
      switch action {
      case 0...4:
        if let token = fuzzAlphabet.randomElement(using: &generator) {
          model.insert(token)
        }
      case 5:
        model.deleteBackward()
      case 6:
        model.newline()
      case 7:
        let end = Int.random(in: 0...length, using: &generator)
        model.select(
          anchor: TextPosition(paragraph: paragraphIndex, offset: min(offset, end)),
          head: TextPosition(paragraph: paragraphIndex, offset: max(offset, end)))
        if let style = [InlineStyle.bold, .italic, .strike, .code].randomElement(using: &generator)
        {
          model.toggle(style)
        }
      case 8:
        model.insertMarkdown("pasted\nsecond line")
      case 9:
        model.indent(by: Bool.random(using: &generator) ? 1 : -1)
      case 10:
        if model.history.canUndo {
          model.undo()
        }
      default:
        if model.history.canRedo {
          model.redo()
        }
      }
      let actual = exporter.export(document: model.document)
      let expected = model.document.exportMarkdown()
      if !actual.utf8.elementsEqual(expected.utf8) {
        return
          "step \(step) (action \(action)) mismatch:\nactual=\(actual.debugDescription)\nexpected=\(expected.debugDescription)"
      }
    }
    return nil
  }
}
