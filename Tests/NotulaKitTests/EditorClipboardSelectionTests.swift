import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorClipboardSelectionTests {
  private static let markdown = "a **太字の中** b\n2行目はそのまま"
  private static let plain = Array("a 太字の中 b\n2行目はそのまま")
  private static let bold = 2..<6

  @Test(arguments: 0...17, 0...17)
  func cut_EverySelectionDirection_MatchesCopyAndRestoresSelection(anchor: Int, head: Int) {
    // Arrange
    let model = EditorModel(markdown: Self.markdown)
    let range = min(anchor, head)..<max(anchor, head)
    select(model, anchor, head)
    let expected = range.isEmpty ? nil : fragment(range)

    // Act
    let copied = model.selectedMarkdown()
    let text = model.selectedPlainText()
    let beforeCut = model.document.exportMarkdown()
    let revision = model.revision
    let cut = model.cut()

    // Assert
    #expect(copied == expected)
    #expect(text == (range.isEmpty ? nil : String(Self.plain[range])))
    #expect(beforeCut == Self.markdown)
    #expect(revision == 0)
    #expect(cut == expected)
    if range.isEmpty {
      #expect(model.revision == 0)
      #expect(model.history.depth == 0)
      #expect(model.document.exportMarkdown() == Self.markdown)
      #expect(model.linearSelection == range)
    } else {
      checkEdit(model, anchor: anchor, head: head, inserted: 0..<0)
    }
  }

  @Test(arguments: 0...17, 0...17)
  func paste_EveryDirectedSelection_ReplacesEveryDirectedDestination(anchor: Int, head: Int) {
    // Arrange
    let source = min(anchor, head)..<max(anchor, head)
    let model = EditorModel(markdown: Self.markdown)
    select(model, anchor, head)

    // Act
    let payload = model.selectedMarkdown()
    let original = model.document.exportMarkdown()

    // Assert
    #expect(original == Self.markdown)
    #expect(payload == (source.isEmpty ? nil : fragment(source)))
    for start in 0...Self.plain.count {
      for end in 0...Self.plain.count {
        checkPaste(model, payload: payload, source: source, anchor: start, head: end)
      }
    }
  }

  private func checkPaste(
    _ model: EditorModel, payload: String?, source: Range<Int>, anchor: Int, head: Int
  ) {
    select(model, anchor, head)
    let revision = model.revision
    model.insertMarkdown(payload ?? "")
    if source.isEmpty {
      #expect(model.revision == revision)
      #expect(model.document.exportMarkdown() == Self.markdown)
      #expect(model.history.depth == 0)
      #expect(model.caret == position(head))
      #expect(model.anchor == (anchor == head ? nil : position(anchor)))
    } else {
      checkEdit(model, anchor: anchor, head: head, inserted: source)
      model.undo()
    }
  }

  private func position(_ offset: Int) -> TextPosition {
    offset <= 8
      ? TextPosition(paragraph: 0, offset: offset)
      : TextPosition(paragraph: 1, offset: offset - 9)
  }

  private func select(_ model: EditorModel, _ anchor: Int, _ head: Int) {
    model.select(anchor: position(anchor), head: position(head))
  }

  private func fragment(_ range: Range<Int>) -> String {
    let strong = Self.bold.clamped(to: range)
    guard !strong.isEmpty else { return String(Self.plain[range]) }
    let before = String(Self.plain[range.lowerBound..<strong.lowerBound])
    let after = String(Self.plain[strong.upperBound..<range.upperBound])
    return before + "**" + String(Self.plain[strong]) + "**" + after
  }

  private func checkEdit(
    _ model: EditorModel, anchor: Int, head: Int, inserted: Range<Int>
  ) {
    let replaced = min(anchor, head)..<max(anchor, head)
    let caret = replaced.lowerBound + inserted.count
    let context = "source \(inserted), destination \(anchor) → \(head)"
    var indices = Array(Self.plain.indices)
    indices.replaceSubrange(replaced, with: inserted)
    let expected = String(indices.map { Self.plain[$0] })
    let styles = indices.map { Self.bold.contains($0) }
    let saved = model.document.exportMarkdown()
    #expect(model.lastError == nil, "\(context)")
    #expect(model.history.depth == 1, "\(context)")
    #expect(model.linearSelection == caret..<caret, "\(context)")
    #expect(!model.history.canRedo, "\(context)")
    checkContent(model.document, text: expected, styles: styles, context: context)
    let reopened = NoteDocument(markdown: saved)
    #expect(reopened.exportMarkdown() == saved, "\(context)")
    checkContent(reopened, text: expected, styles: styles, context: context)
    if replaced.lowerBound >= 9 {
      let left = String(Self.plain[9..<replaced.lowerBound])
      let right = String(Self.plain[replaced.upperBound...])
      let exact = "a **太字の中** b\n" + left + fragment(inserted) + right
      #expect(saved == exact, "\(context)")
    }

    model.undo()
    #expect(model.document.exportMarkdown() == Self.markdown, "\(context)")
    #expect(model.anchor == (anchor == head ? nil : position(anchor)), "\(context)")
    #expect(model.caret == position(head), "\(context)")
    #expect(!model.history.canUndo && model.history.canRedo, "\(context)")
    model.redo()
    #expect(model.document.exportMarkdown() == saved, "\(context)")
    #expect(model.linearSelection == caret..<caret, "\(context)")
    #expect(model.history.depth == 1 && !model.history.canRedo, "\(context)")
    checkContent(model.document, text: expected, styles: styles, context: context)
  }

  private func checkContent(
    _ document: NoteDocument, text: String, styles: [Bool], context: String
  ) {
    let expectedLines = text.split(separator: "\n", omittingEmptySubsequences: false)
    #expect(document.count == expectedLines.count, "\(context)")
    var actualStyles: [Bool] = []
    for (index, paragraph) in document.paragraphs.enumerated() {
      guard expectedLines.indices.contains(index) else { return }
      let line = paragraph.content
      let expected = expectedLines[index]
      #expect(line.block.hardBreak == .none, "\(context)")
      #expect(line.string == String(expected), "\(context)")
      if index > 0 { actualStyles.append(false) }
      #expect(line.spans.allSatisfy { $0.style == .bold }, "\(context)")
      for offset in 0..<line.length {
        actualStyles.append(line.spans.contains { $0.range.contains(offset) })
      }
    }
    #expect(actualStyles == styles, "\(context)")
  }
}
