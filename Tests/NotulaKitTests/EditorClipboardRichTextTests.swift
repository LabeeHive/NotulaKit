import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorClipboardRichTextTests {
  @Test(arguments: 0...6, 0...6)
  func copy_EveryClusterBoundaryInStyledLink_ClipsStylesAndRetainsTheDestination(
    anchor: Int, head: Int
  ) {
    // Arrange
    let glyphs = ["前", "資", "👩🏽‍💻", "e\u{301}", "料", "後"]
    let original = "前[資**👩🏽‍💻e\u{301}**料](/doc '題名')後"
    let model = EditorModel(markdown: original)
    let destination = EditorModel(markdown: "左右")
    let offsets = (0...glyphs.count).map { glyphs.prefix($0).joined().utf16.count }
    let range = min(anchor, head)..<max(anchor, head)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: offsets[anchor]),
      head: TextPosition(paragraph: 0, offset: offsets[head]))
    destination.setCaret(TextPosition(paragraph: 0, offset: 1))
    var expected: Set<InlineSpan> = []
    let styles: [(Range<Int>, InlineStyle)] = [
      (1..<5, .link("/doc", title: "題名")), (2..<4, .bold),
    ]
    for (span, style) in styles where span.overlaps(range) {
      let clipped = span.clamped(to: range)
      let start = 1 + offsets[clipped.lowerBound] - offsets[range.lowerBound]
      let end = 1 + offsets[clipped.upperBound] - offsets[range.lowerBound]
      expected.insert(InlineSpan(start..<end, style))
    }

    // Act
    let copied = model.selectedMarkdown()
    destination.insertMarkdown(copied ?? "")
    let line = destination.currentParagraph.content
    let saved = destination.document.exportMarkdown()
    let reopened = NoteDocument(markdown: saved).paragraphs[0].content
    let caret = destination.caret
    let depth = destination.history.depth
    destination.undo()
    let undone = destination.document.exportMarkdown()
    destination.redo()

    // Assert
    let visible = glyphs[range].joined()
    #expect((copied == nil) == range.isEmpty)
    #expect((model.selectedPlainText() ?? "").utf8.elementsEqual(visible.utf8))
    #expect(model.document.exportMarkdown().utf8.elementsEqual(original.utf8))
    #expect(line.text == Array("左\(visible)右".utf16))
    #expect(Set(line.spans) == expected)
    #expect(line.spans.count == expected.count)
    #expect(reopened.text == line.text)
    #expect(reopened.spans == line.spans)
    #expect(caret == TextPosition(paragraph: 0, offset: 1 + visible.utf16.count))
    #expect(depth == (range.isEmpty ? 0 : 1))
    #expect(undone == "左右")
    #expect(destination.document.exportMarkdown().utf8.elementsEqual(saved.utf8))
    #expect(destination.currentParagraph.content.spans == line.spans)
  }

  @Test(arguments: [
    ("**日本**", "日本", InlineStyle.bold),
    ("__日本__", "日本", .bold),
    ("*日本*", "日本", .italic),
    ("_日本_", "日本", .italic),
    ("~~日本~~", "日本", .strike),
    ("==日本==", "日本", .highlight),
    ("`*日本*`", "*日本*", .code),
    ("``a`b``", "a`b", .code),
    ("[日本](</任意> '題名')", "日本", .link("/任意", title: "題名")),
    ("[日本](/doc (題名))", "日本", .link("/doc", title: "題名")),
    ("[日本](https://example.org)", "日本", .link("https://example.org")),
    ("**&#x1F600;**", "😀", .bold),
    ("**&copy;**", "©", .bold),
    ("**\\***", "*", .bold),
    ("**👩🏽‍💻**", "👩🏽‍💻", .bold),
    ("**e\u{301}**", "e\u{301}", .bold),
    ("**か\u{3099}**", "か\u{3099}", .bold),
    ("**🇯🇵**", "🇯🇵", .bold),
  ])
  func paste_RichTextOverEmojiAndCombiningMark_PreservesSourceAndExactStyle(
    markup: String, visible: String, style: InlineStyle
  ) throws {
    // Arrange
    let source = "序 \(markup) 末"
    let original = "前 🪴e\u{301} 後"
    let expected = "前 \(markup) 後"
    let start = TextPosition(paragraph: 0, offset: 2)
    let end = TextPosition(paragraph: 0, offset: 2 + visible.utf16.count)
    let oldEnd = TextPosition(paragraph: 0, offset: 6)
    let sender = EditorModel(markdown: source)
    sender.select(anchor: end, head: start)
    let receiver = EditorModel(markdown: original)
    receiver.select(anchor: oldEnd, head: start)

    // Act
    let payload = try #require(sender.selectedMarkdown())
    receiver.insertMarkdown(payload)
    let saved = receiver.document.exportMarkdown()
    let line = receiver.currentParagraph.content
    let caret = receiver.caret
    receiver.undo()
    let undone = receiver.document.exportMarkdown()
    let restoredHead = receiver.caret
    let restoredAnchor = receiver.anchor
    receiver.redo()

    // Assert
    #expect(payload.utf8.elementsEqual(markup.utf8))
    #expect(sender.selectedPlainText()?.utf8.elementsEqual(visible.utf8) == true)
    #expect(sender.document.exportMarkdown().utf8.elementsEqual(source.utf8))
    #expect(!sender.history.canUndo)
    #expect(saved.utf8.elementsEqual(expected.utf8))
    #expect(line.text == Array("前 \(visible) 後".utf16))
    #expect(line.spans == [InlineSpan(start.offset..<end.offset, style)])
    let reopened = NoteDocument(markdown: saved).paragraphs[0].content
    #expect(reopened.text == line.text)
    #expect(reopened.spans == line.spans)
    #expect(caret == end)
    #expect(undone.utf8.elementsEqual(original.utf8))
    #expect(restoredHead == start)
    #expect(restoredAnchor == oldEnd)
    #expect(receiver.document.exportMarkdown().utf8.elementsEqual(expected.utf8))
    #expect(receiver.currentParagraph.content.spans == line.spans)
    #expect(receiver.caret == end)
    #expect(receiver.selection == nil)
    #expect(receiver.history.depth == 1)
    #expect(receiver.lastError == nil)
  }

  @Test(
    arguments: ["[資料][案内]", "[資料][]", "[資料]"],
    [
      (0..<2, ""), (0..<2, "/original \"題名\""), (0..<2, "/other"),
      (0..<1, ""), (0..<1, "/original \"題名\""), (0..<1, "/other"),
      (1..<2, ""), (1..<2, "/original \"題名\""), (1..<2, "/other"),
    ])
  func paste_ReferenceWithoutDefinition_KeepsTitleAndURLInAnotherDocument(
    reference: String, selection: (range: Range<Int>, definition: String)
  ) throws {
    // Arrange
    let label = reference == "[資料][案内]" ? "案内" : "資料"
    let source = "\(reference)\n\n[\(label)]: /original \"題名\""
    let sender = EditorModel(markdown: source)
    let visible = String(Array("資料")[selection.range])
    let expected = InlineSpan(1..<(1 + visible.utf16.count), .link("/original", title: "題名"))
    sender.select(
      anchor: TextPosition(paragraph: 0, offset: selection.range.lowerBound),
      head: TextPosition(paragraph: 0, offset: selection.range.upperBound))
    let suffix = selection.definition.isEmpty ? "" : "\n\n[\(label)]: \(selection.definition)"
    let destination = "前後" + suffix
    let receiver = EditorModel(markdown: destination)
    receiver.setCaret(TextPosition(paragraph: 0, offset: 1))

    // Act
    let copied = try #require(sender.selectedMarkdown())
    receiver.insertMarkdown(copied)
    let saved = receiver.document.exportMarkdown()
    let line = receiver.currentParagraph.content
    let reopened = NoteDocument(markdown: saved).paragraphs[0].content
    receiver.undo()
    let restored = receiver.document.exportMarkdown()
    receiver.redo()

    // Assert
    #expect(sender.selectedPlainText() == visible)
    #expect(sender.document.exportMarkdown() == source)
    #expect(sender.currentParagraph.content.linkReferences.count == 1)
    #expect(line.string == "前\(visible)後")
    #expect(line.spans == [expected])
    #expect(reopened.string == line.string)
    #expect(reopened.spans == [expected])
    #expect(saved.hasSuffix("後" + suffix))
    #expect(restored == destination)
    #expect(receiver.document.exportMarkdown() == saved)
    #expect(receiver.currentParagraph.content.spans == [expected])
  }

  @Test(arguments: ["[資料][案内]", "[資料][]", "[資料]"], [false, true])
  func paste_ReferenceWithoutDefinitionWithinSameDocument_BecomesInlineLink(
    reference: String, surroundingText: Bool
  ) throws {
    // Arrange
    let label = reference == "[資料][案内]" ? "案内" : "資料"
    let first = surroundingText ? "左 \(reference) 右" : reference
    let original = "\(first)\n前後 [直接](/old)\n\n[\(label)]: /old"
    let model = EditorModel(markdown: original)
    let start = surroundingText ? 2 : 0
    model.select(
      anchor: TextPosition(paragraph: 0, offset: start + 2),
      head: TextPosition(paragraph: 0, offset: start))
    let copied = try #require(model.selectedMarkdown())
    let expected = "\(first)\n前[資料](/old)後 [直接](/old)\n\n[\(label)]: /old"

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 1))
    model.insertMarkdown(copied)
    let pasted = model.document.exportMarkdown()
    let line = model.currentParagraph.content
    let definition = try #require(model.document.paragraphs.dropFirst(3).first)
    model.select(
      anchor: TextPosition(paragraph: 3, offset: 0),
      head: TextPosition(paragraph: 3, offset: definition.length))
    model.insert("[\(label)]: /new")
    let changed = model.document.exportMarkdown()
    let sourceLine = model.document.paragraphs[0].content
    let pastedLine = model.document.paragraphs[1].content
    let reopened = NoteDocument(markdown: changed)
    model.undo()
    let restoredPaste = model.document.exportMarkdown()
    model.undo()

    // Assert
    #expect(copied == "[資料](/old)")
    #expect(pasted == expected)
    #expect(line.string == "前資料後 直接")
    #expect(line.linkReferences.isEmpty)
    #expect(line.spans == [InlineSpan(1..<3, .link("/old")), InlineSpan(5..<7, .link("/old"))])
    #expect(sourceLine.linkReferences.map(\.kind.rawLabel) == [label])
    #expect(sourceLine.spans == [InlineSpan(start..<(start + 2), .link("/new"))])
    #expect(pastedLine.linkReferences.isEmpty)
    #expect(
      pastedLine.spans == [InlineSpan(1..<3, .link("/old")), InlineSpan(5..<7, .link("/old"))])
    #expect(reopened.paragraphs[0].content.spans == sourceLine.spans)
    #expect(reopened.paragraphs[1].content.spans == pastedLine.spans)
    #expect(restoredPaste == expected)
    #expect(model.document.exportMarkdown() == original)
    #expect(model.caret == TextPosition(paragraph: 1, offset: 1))
    #expect(!model.history.canUndo)
  }

  @Test(arguments: ["[資料][案内]", "[資料][]", "[資料]"])
  func insertMarkdown_ReferenceSyntaxWithExistingDefinition_FollowsDefinition(
    reference: String
  ) throws {
    // Arrange
    let label = reference == "[資料][案内]" ? "案内" : "資料"
    let original = "前後 [直接](/old)\n\n[\(label)]: /old"
    let model = EditorModel(markdown: original)
    let expected = "前\(reference)後 [直接](/old)\n\n[\(label)]: /old"

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 1))
    model.insertMarkdown(reference)
    let pasted = model.document.exportMarkdown()
    let line = model.currentParagraph.content
    let definition = try #require(model.document.paragraphs.dropFirst(2).first)
    model.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: definition.length))
    model.insert("[\(label)]: /new")
    let changed = model.document.exportMarkdown()
    let live = model.document.paragraphs[0].content
    let reopened = NoteDocument(markdown: changed).paragraphs[0].content
    model.undo()
    let restoredPaste = model.document.exportMarkdown()
    model.undo()

    // Assert
    #expect(pasted == expected)
    #expect(line.string == "前資料後 直接")
    #expect(line.linkReferences.map(\.kind.rawLabel) == [label])
    #expect(line.spans == [InlineSpan(1..<3, .link("/old")), InlineSpan(5..<7, .link("/old"))])
    #expect(live.spans == [InlineSpan(1..<3, .link("/new")), InlineSpan(5..<7, .link("/old"))])
    #expect(reopened.spans == live.spans)
    #expect(restoredPaste == expected)
    #expect(model.document.exportMarkdown() == original)
    #expect(model.caret == TextPosition(paragraph: 0, offset: 1))
    #expect(!model.history.canUndo)
  }

  @Test(arguments: ["[資料][案内]", "[資料][]", "[資料]"])
  func paste_ReferenceWithDefinition_RemainsEditableIndependentlyOfSameURL(
    reference: String
  ) throws {
    // Arrange
    let label = reference == "[資料][案内]" ? "案内" : "資料"
    let first = "\(reference) [別][b] [直接](/old)"
    let original = "\(first)\n\n[\(label)]: /old\n[b]: /old"
    let source = EditorModel(markdown: original)
    source.selectAll()
    let target = EditorModel(markdown: "置換前")
    target.selectAll()
    let updated = "\(first)\n\n[\(label)]: /new \"新\"\n[b]: /old"

    // Act
    target.insertMarkdown(try #require(source.selectedMarkdown()))
    let pasted = target.document.exportMarkdown()
    let definition = try #require(target.document.paragraphs.dropFirst(2).first)
    target.select(
      anchor: TextPosition(paragraph: 2, offset: 0),
      head: TextPosition(paragraph: 2, offset: definition.length))
    target.insert("[\(label)]: /new \"新\"")
    let changed = target.document.exportMarkdown()
    let live = target.document.paragraphs[0].content
    let reopened = NoteDocument(markdown: changed).paragraphs[0].content
    target.undo()
    let firstUndo = target.document.exportMarkdown()
    target.undo()
    let secondUndo = target.document.exportMarkdown()
    target.redo()
    let firstRedo = target.document.exportMarkdown()
    target.redo()

    // Assert
    #expect(pasted == original)
    #expect(changed == updated)
    #expect(live.linkReferences.map(\.kind.rawLabel) == [label, "b"])
    #expect(
      live.spans == [
        InlineSpan(0..<2, .link("/new", title: "新")),
        InlineSpan(3..<4, .link("/old")),
        InlineSpan(5..<7, .link("/old")),
      ])
    #expect(reopened.linkReferences == live.linkReferences)
    #expect(reopened.spans == live.spans)
    #expect(firstUndo == original)
    #expect(secondUndo == "置換前")
    #expect(firstRedo == original)
    #expect(target.document.exportMarkdown() == updated)
    #expect(target.document.paragraphs[0].content.spans == live.spans)
    #expect(source.document.exportMarkdown() == original)
  }
}
