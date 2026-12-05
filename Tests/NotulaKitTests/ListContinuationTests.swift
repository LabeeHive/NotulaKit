import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ListContinuationTests {
  @Test func import_BulletListContinuation_SetsContinuationFlagAndStripsIndent() {
    // Arrange
    let source = "- item\n  continuation"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.count == 2)
    #expect(imported.lines[0].block == BlockStyle(kind: .bullet(marker: 0x2D, task: nil), depth: 0))
    #expect(
      imported.lines[1].block == BlockStyle(kind: .paragraph, depth: 0, isListContinuation: true))
    #expect(imported.lines[1].string == "continuation")
    #expect(MarkdownCodec.exportMarkdown(imported.lines) == source)
  }

  @Test func import_OrderedListContinuation_SetsContinuationFlagAndStripsIndent() {
    // Arrange
    let source = "1. item\n   continuation"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.count == 2)
    #expect(
      imported.lines[0].block
        == BlockStyle(kind: .ordered(number: 1, delimiter: 0x2E, task: nil), depth: 0))
    #expect(
      imported.lines[1].block == BlockStyle(kind: .paragraph, depth: 0, isListContinuation: true))
    #expect(imported.lines[1].string == "continuation")
    #expect(MarkdownCodec.exportMarkdown(imported.lines) == source)
  }

  @Test func import_NestedListContinuation_TracksParentDepth() {
    // Arrange
    let source = "- outer\n  - inner\n    inner cont\n  outer cont"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.count == 4)
    #expect(imported.lines[0].block.depth == 0)
    #expect(imported.lines[1].block.depth == 1)
    #expect(
      imported.lines[2].block == BlockStyle(kind: .paragraph, depth: 1, isListContinuation: true))
    #expect(imported.lines[2].string == "inner cont")
    #expect(
      imported.lines[3].block == BlockStyle(kind: .paragraph, depth: 0, isListContinuation: true))
    #expect(imported.lines[3].string == "outer cont")
    #expect(MarkdownCodec.exportMarkdown(imported.lines) == source)
  }

  @Test(arguments: [
    "+ First\n  - Nested\n\n    Another paragraph",
    "10. First\n\n    Another paragraph",
    "100. First\n\n     Another paragraph",
    "> + First\n>   - Nested\n>\n>     Another paragraph",
  ])
  func edit_LooseListAtFourOrMoreColumns_AlignsAndRetainsTheContinuation(source: String) {
    // Arrange
    let model = EditorModel(markdown: source)
    let last = model.document.count - 1
    let layout = NoteLayout(width: 320, theme: .standard(dark: false))
    layout.update(model)
    let original = model.document.exportMarkdown()
    let parent = layout.layout(last - 2).inset
    let child = layout.layout(last).inset

    // Act
    model.setCaret(TextPosition(paragraph: last, offset: model.document.paragraphs[last].length))
    model.insert("続き")
    let edited = model.document.exportMarkdown()
    let reopened = NoteDocument(markdown: edited)

    // Assert
    #expect(original == source)
    #expect(child == parent)
    #expect(edited == source + "続き")
    #expect(reopened.contents == model.document.contents)
    #expect(reopened.paragraphs[last].content.block.isListContinuation)
  }

  @Test func edit_IndentedCodeInsideNestedList_KeepsLiteralMarkersAndBlankLines() {
    // Arrange
    let source = "- First\n  - Nested\n\n        x**y**\n        \n        - z"
    let model = EditorModel(markdown: source)
    let original = model.document.exportMarkdown()

    // Act
    model.setCaret(TextPosition(paragraph: 3, offset: 0))
    model.insert("a")
    let edited = model.document.exportMarkdown()
    let reopened = NoteDocument(markdown: edited)

    // Assert
    #expect(original == source)
    #expect(reopened.contents == model.document.contents)
    #expect(reopened.contents.suffix(3).allSatisfy { $0.block.kind == .code })
    #expect(reopened.contents.suffix(3).map(\.string) == ["ax**y**", "", "- z"])
  }

  @Test(arguments: [
    "100. item\n\n    one\n    two",
    "10. outer\n\n    1000. inner\n\n        one\n        two",
  ])
  func edit_IndentedCodeAfterOutdent_DoesNotRestoreDeeperListColumns(source: String) {
    // Arrange
    let model = EditorModel(markdown: source)
    let last = model.document.count - 1

    // Act
    model.setCaret(TextPosition(paragraph: last, offset: 3))
    model.insert("!")
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(edited == source + "!")
    #expect(NoteDocument(markdown: edited).contents == model.document.contents)
  }

  @Test func edit_FencedCodeInLooseOrderedList_KeepsTheDelimitersAndLiteralBody() {
    // Arrange
    let source = "10. item\n\n    ~~~\n    **literal**\n    ~~~"
    let model = EditorModel(markdown: source)
    let original = model.document.exportMarkdown()

    // Act
    model.setCaret(TextPosition(paragraph: 3, offset: 0))
    model.insert("a")
    let edited = model.document.exportMarkdown()

    // Assert
    #expect(original == source)
    #expect(model.document.contents[2].block.kind == .fence(marker: "~~~"))
    #expect(model.document.contents[3].block.kind == .code)
    #expect(model.document.contents[3].string == "a**literal**")
    #expect(edited == "10. item\n\n    ~~~\n    a**literal**\n    ~~~")
    #expect(NoteDocument(markdown: edited).contents == model.document.contents)
  }

  @Test func edit_ChangingListMarkerSpacing_KeepsAnIndentedFenceInItsContainer() {
    // Arrange
    let model = EditorModel(markdown: "1.  foo\n\n    ~~~\n    **literal**\n    ~~~\n\n    baz")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 3))
    model.insert("x")
    let edited = model.document.exportMarkdown()
    let reopened = NoteDocument(markdown: edited)

    // Assert
    #expect(edited.hasPrefix("1.  foox\n"))
    #expect(reopened.contents[2].block.kind == .fence(marker: "~~~"))
    #expect(reopened.contents[3].block.kind == .code)
    #expect(reopened.contents[3].string == "**literal**")
    #expect(reopened.contents[6].block.isListContinuation)
    #expect(reopened.exportMarkdown() == edited)
  }

  @Test func import_IndentedLiteralBackticksAfterShallowList_PreservesCodeText() {
    // Arrange
    let source = "- z\n\n    ```\n続き"

    // Act
    let lines = MarkdownCodec.importMarkdown(source).lines

    // Assert
    #expect(lines[2].block.kind == .code)
    #expect(lines[2].string == "```")
    #expect(lines[3].block.kind == .paragraph)
    #expect(MarkdownCodec.exportMarkdown(lines) == source)
  }

  @Test func import_LooseListContinuationAcrossBlankLine_PreservesContinuation() {
    // Arrange
    let source = "- item\n\n  loose continuation\n\n- next"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.count == 5)
    #expect(imported.lines[1].block == .paragraph)
    #expect(!imported.lines[1].block.isListContinuation)
    #expect(
      imported.lines[2].block == BlockStyle(kind: .paragraph, depth: 0, isListContinuation: true))
    #expect(imported.lines[2].string == "loose continuation")
    #expect(MarkdownCodec.exportMarkdown(imported.lines) == source)
  }

  @Test func import_OrderedLooseListContinuationAcrossBlankLine_PreservesContinuation() {
    // Arrange
    let source = "1. first\n\n   ordered loose\n\n2. second"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines.count == 5)
    #expect(
      imported.lines[2].block == BlockStyle(kind: .paragraph, depth: 0, isListContinuation: true))
    #expect(imported.lines[2].string == "ordered loose")
    #expect(MarkdownCodec.exportMarkdown(imported.lines) == source)
  }

  @Test func import_ListContinuationWithInlineFormatting_ParsesSpansAndRoundTrips() {
    // Arrange
    let source = "- item\n  **bold** and `code` and [link](https://example.com)"

    // Act
    let imported = MarkdownCodec.importMarkdown(source)

    // Assert
    #expect(imported.lines[1].block.isListContinuation)
    #expect(imported.lines[1].string == "bold and code and link")
    #expect(imported.lines[1].spans.contains { $0.style == .bold })
    #expect(imported.lines[1].spans.contains { $0.style == .code })
    #expect(
      imported.lines[1].spans.contains {
        if case .link("https://example.com", nil) = $0.style { true } else { false }
      })
    #expect(MarkdownCodec.exportMarkdown(imported.lines) == source)
  }

  @Test func import_NonParagraphBlock_NormalizesIsListContinuationToFalse() {
    // Act
    let heading = BlockStyle(kind: .heading(level: 1), depth: 2, isListContinuation: true)
    let bullet = BlockStyle(
      kind: .bullet(marker: 0x2D, task: nil), depth: 1, isListContinuation: true)
    let plain = BlockStyle(kind: .paragraph, depth: 2, isListContinuation: false)

    // Assert
    #expect(!heading.isListContinuation)
    #expect(heading.depth == 0)
    #expect(!bullet.isListContinuation)
    #expect(bullet.depth == 1)
    #expect(!plain.isListContinuation)
    #expect(plain.depth == 0)
  }

  @Test func edit_ListContinuation_ExportsNormalizedIndentAndUndoRestoresBytes() {
    // Arrange
    let source = "1. first\n   old continuation\n2. second"
    let model = EditorModel(markdown: source)

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: model.document.paragraphs[1].length))
    model.insert(" edited")
    let afterEdit = model.document.exportMarkdown()
    let editedContents = model.document.contents
    let editedFixups = StructureRules.fixups(model.document)
    let reimported = MarkdownCodec.importMarkdown(afterEdit).lines
    model.undo()
    let restored = model.document.exportMarkdown()

    // Assert
    #expect(afterEdit == "1. first\n   old continuation edited\n2. second")
    #expect(reimported == editedContents)
    #expect(editedFixups.isEmpty)
    #expect(restored == source)
  }

  @Test func structureRules_OrphanedListContinuation_DemotesToPlainParagraph() throws {
    // Arrange
    let document = NoteDocument(contents: [
      LineContent("plain paragraph", block: .paragraph),
      LineContent(
        "orphaned",
        block: BlockStyle(kind: .paragraph, depth: 0, quote: 0, isListContinuation: true)),
    ])

    // Act
    let fixups = StructureRules.fixups(document)
    try document.apply(TransactionSpecification(operations: fixups, origin: .command))

    // Assert
    #expect(!fixups.isEmpty)
    #expect(document.paragraphs[1].content.block == .paragraph)
    #expect(!document.paragraphs[1].content.block.isListContinuation)
    #expect(document.paragraphs[1].content.block.depth == 0)
    #expect(StructureRules.fixups(document).isEmpty)
  }

  @Test func export_OrphanedListContinuation_FallsBackSafelyToParagraph() {
    // Arrange
    let lines = [
      LineContent(
        "orphaned",
        block: BlockStyle(kind: .paragraph, depth: 1, quote: 0, isListContinuation: true))
    ]

    // Act
    let exported = MarkdownCodec.exportMarkdown(lines)

    // Assert
    #expect(exported == "orphaned")
    let reimported = MarkdownCodec.importMarkdown(exported).lines
    #expect(reimported[0].block == .paragraph)
    #expect(reimported[0].string == "orphaned")
  }

  @Test func layout_ListContinuationInset_MatchesParentListBody() {
    // Arrange
    let source = """
      - bullet item
        bullet continuation
      1. ordered item
         ordered continuation
      - [ ] task item
        task continuation
      - outer
        - inner
          inner continuation
      """
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 500, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let bulletItem = layout.layout(0)
    let bulletCont = layout.layout(1)
    let orderedItem = layout.layout(2)
    let orderedCont = layout.layout(3)
    let taskItem = layout.layout(4)
    let taskCont = layout.layout(5)
    let innerItem = layout.layout(7)
    let innerCont = layout.layout(8)

    // Assert
    #expect(abs(bulletCont.inset - bulletItem.inset) < 0.01)
    #expect(abs(orderedCont.inset - orderedItem.inset) < 0.01)
    #expect(abs(taskCont.inset - taskItem.inset) < 0.01)
    #expect(abs(innerCont.inset - innerItem.inset) < 0.01)
    #expect(bulletCont.inset > 0)
    #expect(innerCont.inset > bulletCont.inset)

    let caret = layout.caretRect(TextPosition(paragraph: 1, offset: 0))
    #expect(abs(caret.minX - (layout.padding + bulletItem.inset)) < 0.01)
    let hit = layout.position(at: CGPoint(x: caret.minX + 0.5, y: caret.midY))
    #expect(hit == TextPosition(paragraph: 1, offset: 0))
  }

  @Test func layout_OffscreenParent_AlignsVisibleContinuationWithoutLayingOutTheParent() {
    // Arrange
    let source = "123456. parent\n" + String(repeating: "        continued\n", count: 300)
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 440, theme: .standard(dark: false))
    layout.update(model)

    // Act
    let before = layout.liveLayoutCount
    let continuation = layout.layout(299)
    let after = layout.liveLayoutCount
    let item = layout.layout(0)

    // Assert
    #expect(before == 0)
    #expect(after == 1)
    #expect(item.inset > 20)
    #expect(continuation.inset == item.inset)
    #expect(layout.layout(299) === continuation)
  }

  @Test func update_SwitchingDocumentsWithEqualVersions_RebuildsContinuationParents() {
    // Arrange
    let first = EditorModel(markdown: "- [ ] task\n  continuation")
    let second = EditorModel(markdown: "123456. item\n        continuation")
    let layout = NoteLayout(width: 440, theme: .standard(dark: false))
    layout.update(first)
    let taskInset = layout.layout(1).inset

    // Act
    layout.update(second)
    let continued = layout.layout(1).inset
    let ordered = layout.layout(0).inset
    layout.update(first)

    // Assert
    #expect(taskInset == 22)
    #expect(continued == ordered)
    #expect(continued > taskInset)
    #expect(layout.layout(1).inset == taskInset)
  }

  @Test func update_RenumberedParent_InvalidatesCachedContinuationAcrossUndoAndRedo() {
    // Arrange
    let source = "1. first\n1. second\n   continued"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 500, theme: .standard(dark: false))
    layout.update(model)
    let before = layout.layout(2).inset
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    model.setBlock { _ in BlockStyle(kind: .ordered(number: 99999, delimiter: 0x2E, task: nil)) }
    layout.update(model)
    let widened = layout.layout(2).inset
    let parent = layout.layout(1).inset
    model.undo()
    layout.update(model)
    let restored = layout.layout(2).inset
    model.redo()
    layout.update(model)

    // Assert
    #expect(widened == parent)
    #expect(widened > before)
    #expect(restored == before)
    #expect(layout.layout(2).inset == widened)
  }

  @Test func update_ChangingBulletToTask_InvalidatesOnlyItsOwnContinuation() {
    // Arrange
    let model = EditorModel(markdown: "- first\n  child\n- second\n  unaffected")
    let layout = NoteLayout(width: 440, theme: .standard(dark: false))
    layout.update(model)
    let child = layout.layout(1)
    let unaffected = layout.layout(3)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))

    // Act
    model.setBlock { _ in BlockStyle(kind: .bullet(marker: 0x2D, task: .open)) }
    layout.update(model)
    let changed = layout.layout(1)
    let reused = layout.layout(3)

    // Assert
    #expect(changed !== child)
    #expect(changed.inset == 22)
    #expect(changed.inset == layout.layout(0).inset)
    #expect(reused === unaffected)
    #expect(reused.inset == layout.layout(2).inset)
  }

  @Test func layout_NestedQuotedLists_RestoresOuterInsetAcrossBlankLinesAndThemeChanges() {
    // Arrange
    let source = "> 1) outer\n>    - [ ] inner\n>      child\n>\n>    parent"
    let model = EditorModel(markdown: source)
    let theme = NoteTheme.standard(dark: false)
    let layout = NoteLayout(width: 460, theme: theme)
    layout.update(model)

    // Act
    let inner = layout.layout(2).inset
    let outer = layout.layout(4).inset
    let task = layout.layout(1).inset
    let item = layout.layout(0).inset
    layout.setTheme(theme.with(bodySize: 28))
    layout.update(model)

    // Assert
    #expect(inner == task)
    #expect(outer == item)
    #expect(inner == 56)
    #expect(layout.layout(4).inset == layout.layout(0).inset)
    #expect(layout.layout(4).inset > outer)
    #expect(layout.layout(2).inset == inner)
  }
}
