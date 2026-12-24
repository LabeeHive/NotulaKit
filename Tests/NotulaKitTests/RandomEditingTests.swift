import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct RandomEditingTests {
  static let alphabet: [String] = [
    "a", "b", " ", "日", "本", "「", "」", "*", "_", "`", "~", "[", "]", "(", ")", "#", "-", ">",
    "1", ".", "\\", "<", "👍", "!", "|", "https://x.jp/a", "www.a.b", "\t",
  ]

  static let seeds: [UInt64] = Array(1...500)

  @Test(arguments: seeds)
  func roundTrip_EveryNormalizedLine_IsStable(seed: UInt64) throws {
    // Arrange
    var generator = SeededGenerator(seed: seed)
    var lines: [LineContent] = []
    var previousDepth = -1
    for _ in 0..<12 {
      var line = Self.randomContent(&generator)
      if line.block.kind.isList && line.block.depth > previousDepth + 1 {
        line = line.withBlock(
          BlockStyle(kind: line.block.kind, depth: previousDepth + 1, quote: line.block.quote))
      }
      previousDepth = line.block.kind.isList ? line.block.depth : -1
      if line.block.quote != (lines.last?.block.quote ?? line.block.quote) { previousDepth = -1 }
      lines.append(line)
    }

    let document = NoteDocument(contents: lines)
    for _ in 0..<4 {
      let fixups = StructureRules.fixups(document)
      if fixups.isEmpty { break }
      try document.apply(TransactionSpecification(operations: fixups, origin: .command))
    }
    lines = document.contents

    // Act
    let printed = MarkdownCodec.exportMarkdown(lines)

    // Assert
    let report = RoundTrip.problems(model: lines, exported: printed)
    #expect(report.isEmpty, "\(report.joined(separator: "\n"))")
  }

  @Test(arguments: seeds)
  func edit_RandomSeed_KeepsInvariantsAndUndoRestoresBytes(seed: UInt64) throws {
    // Arrange
    var generator = SeededGenerator(seed: seed)
    let source =
      try #require(MarkdownCodecTests.corpus.randomElement(using: &generator))
      + "\n- item **b**\n本文"
    var clock = 0.0
    let model = EditorModel(
      markdown: source, history: History(groupDelay: 0.5, maxEntries: 200, now: { clock }))

    // Act
    let snapshots = Self.applyRandomEdits(to: model, generator: &generator) { clock += $0 }
    var undoCount = 0
    while model.history.canUndo {
      model.undo()
      undoCount += 1
      #expect(model.lastError == nil)
      #expect(StructureRules.fixups(model.document).isEmpty)
    }
    let restored = model.document.exportMarkdown()
    while model.history.canRedo { model.redo() }
    let redone = model.document.exportMarkdown()

    // Assert
    #expect(restored == source)
    #expect(redone == snapshots.last)
    #expect(undoCount > 0)
  }

  @Test func edit_AnotherLine_KeepsUntouchedLinesByteIdentical() {
    // Arrange
    let source = "* star bullet\n1) paren\n__underscore bold__\n本文"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 3, offset: 2))
    model.insert("追記")

    // Assert
    #expect(model.document.exportMarkdown() == "* star bullet\n1) paren\n__underscore bold__\n本文追記")
  }

  @Test func enter_AtLineEnd_KeepsLineBytes() {
    // Arrange
    let model = EditorModel(markdown: "__keep__ me")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 7))
    model.newline()

    // Assert
    #expect(model.document.exportMarkdown() == "__keep__ me\n")
  }

  static func randomContent(_ generator: inout SeededGenerator) -> LineContent {
    let length = Int.random(in: 0...14, using: &generator)
    var text = ""
    for _ in 0..<length {
      if let element = alphabet.randomElement(using: &generator) { text += element }
    }
    let units = Array(text.utf16)
    var spans: [InlineSpan] = []
    if !units.isEmpty {
      for _ in 0..<Int.random(in: 0...3, using: &generator) {
        let a = Int.random(in: 0..<units.count, using: &generator)
        let b = Int.random(in: (a + 1)...units.count, using: &generator)
        guard
          let style = [
            InlineStyle.bold, .italic, .strike, .code, .link("https://e.x/\(a)"),
          ].randomElement(using: &generator)
        else { continue }
        spans.append(InlineSpan(a..<b, style))
      }
    }
    let kinds: [BlockKind] = [
      .paragraph, .paragraph, .heading(level: 2), .bullet(marker: 0x2D, task: nil),
      .bullet(marker: 0x2A, task: .open), .ordered(number: 3, delimiter: 0x2E, task: nil),
    ]
    guard let kind = kinds.randomElement(using: &generator) else {
      return LineContent(text: units, spans: spans)
    }
    let depth = kind.isList ? Int.random(in: 0...1, using: &generator) : 0
    return LineContent(
      text: units, spans: spans,
      block: BlockStyle(kind: kind, depth: depth, quote: Int.random(in: 0...1, using: &generator))
    ).exportable()
  }

  static func applyRandomEdits(
    to model: EditorModel, generator: inout SeededGenerator, advanceClock: (Double) -> Void
  ) -> [String] {
    var snapshots: [String] = []
    for _ in 0..<40 {
      advanceClock(Double.random(in: 0...1, using: &generator))
      let document = model.document
      let paragraph = Int.random(in: 0..<document.count, using: &generator)
      let length = document.paragraphs[paragraph].length
      model.setCaret(
        TextPosition(paragraph: paragraph, offset: Int.random(in: 0...length, using: &generator)))
      switch Int.random(in: 0..<15, using: &generator) {
      case 0, 1, 2:
        if let text = Self.alphabet.randomElement(using: &generator) { model.insert(text) }
      case 3:
        model.newline()
      case 4:
        model.deleteBackward()
      case 5:
        model.deleteForward()
      case 6:
        let other = Int.random(in: 0..<document.count, using: &generator)
        model.select(
          anchor: model.caret,
          head: TextPosition(paragraph: other, offset: document.paragraphs[other].length / 2))
        if let style = [InlineStyle.bold, .italic, .code, .strike].randomElement(using: &generator)
        {
          model.toggle(style)
        }
      case 7:
        model.insertMarkdown("x **y**\n- z")
      case 8:
        model.indent(by: Bool.random(using: &generator) ? 1 : -1)
      case 10:
        _ = model.moveCell(forward: Bool.random(using: &generator))
      case 11:
        model.insertTable(columns: Int.random(in: 1...3, using: &generator))
      case 12:
        model.insert("| a | b |")
        model.newline()
      case 13:
        if let alert = AlertKind.allCases.randomElement(using: &generator) { model.setAlert(alert) }
      case 14:
        model.insert("[!NOTE]")
        model.newline()
      default:
        model.setMarked("か", selected: 1..<1)
        model.setMarked("漢", selected: 1..<1)
        model.insert("漢")
      }
      #expect(model.lastError == nil)
      #expect(StructureRules.fixups(model.document).isEmpty)
      let exported = model.document.exportMarkdown()
      let report = RoundTrip.problems(model: model.document.contents, exported: exported)
      #expect(report.isEmpty, "\(report.joined(separator: "\n"))")
      snapshots.append(exported)
    }
    return snapshots
  }
}
