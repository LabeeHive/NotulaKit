import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct LinearOffsetTests {
  static let seeds: [UInt64] = Array(1...60)

  @Test(arguments: seeds)
  func linearOffsets_AfterRandomEdits_MatchParagraphScan(seed: UInt64) {
    // Arrange
    var generator = SeededGenerator(seed: seed)
    let model = EditorModel(markdown: "# 見出し\n本文 **太字**\n- a\n\n> 引用")
    var problems: [String] = []

    // Act
    for _ in 0..<30 {
      let document = model.document
      let paragraph = Int.random(in: 0..<document.count, using: &generator)
      model.setCaret(
        TextPosition(
          paragraph: paragraph,
          offset: Int.random(in: 0...document.paragraphs[paragraph].length, using: &generator)))
      switch Int.random(in: 0..<6, using: &generator) {
      case 0: model.insert("あい")
      case 1: model.newline()
      case 2: model.deleteBackward()
      case 3: model.insertMarkdown("x\n- y\nz")
      case 4: model.undo()
      default: model.setMarked("かな", selected: 2..<2)
      }
      problems += Self.mismatches(model)
      model.commitMarked()
      problems += Self.mismatches(model)
    }

    // Assert
    #expect(problems.isEmpty, "\(problems.prefix(5).joined(separator: "\n"))")
  }

  static func referenceLengths(_ model: EditorModel) -> [Int] {
    (0..<model.document.count).map { model.displayedLength($0) }
  }

  static func referenceStart(_ lengths: [Int], _ paragraph: Int) -> Int {
    lengths.prefix(paragraph).reduce(0) { $0 + $1 + 1 }
  }

  static func referencePosition(_ lengths: [Int], _ value: Int) -> TextPosition {
    var remaining = max(0, value)
    for (index, length) in lengths.enumerated() {
      if remaining <= length { return TextPosition(paragraph: index, offset: remaining) }
      remaining -= length + 1
    }
    return TextPosition(paragraph: lengths.count - 1, offset: lengths[lengths.count - 1])
  }

  static func mismatches(_ model: EditorModel) -> [String] {
    let lengths = referenceLengths(model)
    var problems: [String] = []
    let total = lengths.reduce(0, +) + lengths.count - 1
    if model.linearLength != total {
      problems.append("linearLength \(model.linearLength) != \(total)")
    }
    for (index, paragraph) in model.document.paragraphs.enumerated()
    where model.document.indexOf(paragraph.id) != index {
      problems.append(
        "indexOf(\(paragraph.id)) \(model.document.indexOf(paragraph.id)) != \(index)")
    }
    for paragraph in 0...lengths.count {
      let expected = referenceStart(lengths, paragraph)
      let actual = model.linearStart(of: paragraph)
      if actual != expected { problems.append("start(\(paragraph)) \(actual) != \(expected)") }
    }
    for value in 0...(total + 2) {
      let expected = referencePosition(lengths, value)
      let actual = model.position(linear: value)
      if actual != expected { problems.append("position(\(value)) \(actual) != \(expected)") }
    }
    return problems
  }
}
