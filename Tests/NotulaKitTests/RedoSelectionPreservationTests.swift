import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct RedoSelectionPreservationTests {
  enum ListKindCase: String, CaseIterable, Sendable {
    case bullet
    case ordered
    case bulletTask
    case orderedTask

    var tightMarkdown: String {
      switch self {
      case .bullet:
        "- 親\n- 一\n- 二\n- [三](https://example.org)"
      case .ordered:
        "1. 親\n2. 一\n3. 二\n4. [三](https://example.org)"
      case .bulletTask:
        "- [ ] 親\n- [ ] 一\n- [x] 二\n- [x] [三](https://example.org)"
      case .orderedTask:
        "1. [ ] 親\n2. [ ] 一\n3. [x] 二\n4. [x] [三](https://example.org)"
      }
    }

    var looseMarkdown: String {
      switch self {
      case .bullet:
        "- 親\n\n- 一\n\n- 二\n\n- [三](https://example.org)"
      case .ordered:
        "1. 親\n\n2. 一\n\n3. 二\n\n4. [三](https://example.org)"
      case .bulletTask:
        "- [ ] 親\n\n- [ ] 一\n\n- [x] 二\n\n- [x] [三](https://example.org)"
      case .orderedTask:
        "1. [ ] 親\n\n2. [ ] 一\n\n3. [x] 二\n\n4. [x] [三](https://example.org)"
      }
    }
  }

  @Test(arguments: ListKindCase.allCases, [true, false])
  func listIndent_UndoRedoThenOutdent_RestoresAllItemsToDepthZero(
    listKind: ListKindCase, isForward: Bool
  ) {
    // Arrange
    let source = listKind.tightMarkdown
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 2, offset: 1)
    let anchor = isForward ? start : end
    let head = isForward ? end : start
    model.select(anchor: anchor, head: head)

    // Act
    model.indent(by: 1)
    let indented = model.document.exportMarkdown()
    let anchorAfterIndent = model.anchor
    let caretAfterIndent = model.caret
    model.undo()
    model.redo()
    let anchorAfterRedo = model.anchor
    let caretAfterRedo = model.caret
    let redone = model.document.exportMarkdown()
    model.indent(by: -1)
    let afterOutdent = model.document.exportMarkdown()

    // Assert
    #expect(anchorAfterRedo == anchorAfterIndent)
    #expect(caretAfterRedo == caretAfterIndent)
    #expect(anchorAfterRedo == anchor)
    #expect(caretAfterRedo == head)
    #expect(redone == indented)
    #expect(afterOutdent == source)
    #expect(model.document.paragraphs.allSatisfy { $0.content.block.depth == 0 })
    #expect(model.document.paragraphs[0].content.string == "親")
    #expect(model.document.paragraphs[3].content.string == "三")
    #expect(
      model.document.paragraphs[3].content.spans
        == [InlineSpan(0..<1, .link("https://example.org"))])
  }

  @Test(arguments: ListKindCase.allCases, [true, false])
  func listIndentWithBlankLines_UndoRedoThenOutdent_RestoresAllItemsToDepthZero(
    listKind: ListKindCase, isForward: Bool
  ) throws {
    // Arrange
    let source = listKind.looseMarkdown
    let model = EditorModel(markdown: source)
    let firstItemIndex = try #require(
      model.document.paragraphs.firstIndex { $0.content.string == "一" })
    let secondItemIndex = try #require(
      model.document.paragraphs.firstIndex { $0.content.string == "二" })
    let trailingItemIndex = try #require(
      model.document.paragraphs.firstIndex { $0.content.string == "三" })
    let start = TextPosition(paragraph: firstItemIndex, offset: 0)
    let end = TextPosition(paragraph: secondItemIndex, offset: 1)
    let anchor = isForward ? start : end
    let head = isForward ? end : start
    model.select(anchor: anchor, head: head)

    // Act
    model.indent(by: 1)
    let depthAfterIndentFirst = model.document.paragraphs[firstItemIndex].content.block.depth
    let depthAfterIndentSecond = model.document.paragraphs[secondItemIndex].content.block.depth
    let depthAfterIndentTrailing = model.document.paragraphs[trailingItemIndex].content.block.depth
    model.undo()
    model.redo()
    let anchorAfterRedo = model.anchor
    let caretAfterRedo = model.caret
    model.indent(by: -1)

    // Assert
    #expect(depthAfterIndentFirst == 1)
    #expect(depthAfterIndentSecond == 1)
    #expect(depthAfterIndentTrailing == 0)
    #expect(anchorAfterRedo == anchor)
    #expect(caretAfterRedo == head)
    #expect(model.document.paragraphs[0].content.block.depth == 0)
    #expect(model.document.paragraphs[firstItemIndex].content.block.depth == 0)
    #expect(model.document.paragraphs[secondItemIndex].content.block.depth == 0)
    #expect(model.document.paragraphs[trailingItemIndex].content.block.depth == 0)
    #expect(model.document.paragraphs[trailingItemIndex].content.string == "三")
    #expect(
      model.document.paragraphs[trailingItemIndex].content.spans
        == [InlineSpan(0..<1, .link("https://example.org"))])
    #expect(model.document.exportMarkdown() == source)
  }

  @Test(arguments: [true, false])
  func toggleBold_UndoRedo_PreservesSelectionDirectionAndUnselectedContent(isForward: Bool) {
    // Arrange
    let source = "先頭 [保持](https://keep.example)\n対象テキスト\n末尾テキスト"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 1, offset: 4)
    let anchor = isForward ? start : end
    let head = isForward ? end : start
    model.select(anchor: anchor, head: head)

    // Act
    model.toggle(.bold)
    let expected = model.document.exportMarkdown()
    model.undo()
    model.redo()

    // Assert
    #expect(model.anchor == anchor)
    #expect(model.caret == head)
    #expect(model.selection?.start == start)
    #expect(model.selection?.end == end)
    #expect(model.document.exportMarkdown() == expected)
    #expect(model.document.paragraphs[0].content.string == "先頭 保持")
    #expect(
      model.document.paragraphs[0].content.spans
        == [InlineSpan(3..<5, .link("https://keep.example"))])
    #expect(model.document.paragraphs[2].content.string == "末尾テキスト")
  }

  @Test(arguments: [true, false])
  func setBlock_UndoRedo_PreservesSelectionDirectionAndUnselectedContent(isForward: Bool) {
    // Arrange
    let source = "先頭 [保持](https://keep.example)\n一行目\n二行目\n末尾"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 1)
    let end = TextPosition(paragraph: 2, offset: 2)
    let anchor = isForward ? start : end
    let head = isForward ? end : start
    model.select(anchor: anchor, head: head)

    // Act
    model.setBlock { BlockStyle(kind: .heading(level: 2), quote: $0.quote) }
    let expected = model.document.exportMarkdown()
    model.undo()
    model.redo()

    // Assert
    #expect(model.anchor == anchor)
    #expect(model.caret == head)
    #expect(model.selection?.start == start)
    #expect(model.selection?.end == end)
    #expect(model.document.exportMarkdown() == expected)
    #expect(model.document.paragraphs[0].content.block.kind == .paragraph)
    #expect(
      model.document.paragraphs[0].content.spans
        == [InlineSpan(3..<5, .link("https://keep.example"))])
    #expect(model.document.paragraphs[3].content.block.kind == .paragraph)
    #expect(model.document.paragraphs[3].content.string == "末尾")
  }

  @Test(arguments: [true, false])
  func setAlert_UndoRedo_PreservesSelectionDirectionAndUnselectedContent(isForward: Bool) throws {
    // Arrange
    let source = "先頭 [保持](https://keep.example)\n警告本文一\n警告本文二\n末尾"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 2, offset: 3)
    let anchor = isForward ? start : end
    let head = isForward ? end : start
    model.select(anchor: anchor, head: head)

    // Act
    model.setAlert(.note)
    let expected = model.document.exportMarkdown()
    let expectedAnchor = try #require(model.anchor)
    let expectedCaret = model.caret
    let expectedSelection = model.selection
    model.undo()
    model.redo()

    // Assert
    #expect(expectedAnchor != expectedCaret)
    #expect(isForward ? (expectedAnchor < expectedCaret) : (expectedAnchor > expectedCaret))
    #expect(model.anchor == expectedAnchor)
    #expect(model.caret == expectedCaret)
    #expect(model.selection?.start == expectedSelection?.start)
    #expect(model.selection?.end == expectedSelection?.end)
    #expect(model.document.exportMarkdown() == expected)
    #expect(model.document.paragraphs[0].content.string == "先頭 保持")
    #expect(
      model.document.paragraphs[0].content.spans
        == [InlineSpan(3..<5, .link("https://keep.example"))])
    #expect(model.document.paragraphs.last?.content.string == "末尾")
    #expect(model.document.paragraphs.last?.content.block.quote == 0)
  }

  @Test(arguments: [true, false])
  func setLink_UndoRedo_PreservesSelectionDirectionAndUnselectedContent(isForward: Bool) {
    // Arrange
    let source = "先頭 [保持](https://keep.example)\nリンク対象\n末尾"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 1, offset: 5)
    let anchor = isForward ? start : end
    let head = isForward ? end : start
    model.select(anchor: anchor, head: head)

    // Act
    model.setLink("https://target.example")
    let expected = model.document.exportMarkdown()
    model.undo()
    model.redo()

    // Assert
    #expect(model.anchor == anchor)
    #expect(model.caret == head)
    #expect(model.selection?.start == start)
    #expect(model.selection?.end == end)
    #expect(model.document.exportMarkdown() == expected)
    #expect(
      model.document.paragraphs[0].content.spans
        == [InlineSpan(3..<5, .link("https://keep.example"))])
    #expect(
      model.document.paragraphs[1].content.spans
        == [InlineSpan(0..<5, .link("https://target.example"))])
    #expect(model.document.paragraphs[2].content.string == "末尾")
  }

  @Test(arguments: [true, false])
  func indentAndOutdent_UndoRedo_PreservesSelectionDirectionAndUnselectedDepths(isForward: Bool) {
    // Arrange
    let source = "- 親\n  - 一\n  - 二\n  - [三](https://example.org)"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 2, offset: 1)
    let anchor = isForward ? start : end
    let head = isForward ? end : start
    model.select(anchor: anchor, head: head)

    // Act
    model.indent(by: -1)
    let afterOutdent = model.document.exportMarkdown()
    model.undo()
    model.redo()
    let anchorAfterOutdentRedo = model.anchor
    let caretAfterOutdentRedo = model.caret
    let redoneOutdent = model.document.exportMarkdown()

    model.indent(by: 1)
    let afterIndent = model.document.exportMarkdown()
    model.undo()
    model.redo()
    let anchorAfterIndentRedo = model.anchor
    let caretAfterIndentRedo = model.caret
    let redoneIndent = model.document.exportMarkdown()

    // Assert
    #expect(anchorAfterOutdentRedo == anchor)
    #expect(caretAfterOutdentRedo == head)
    #expect(redoneOutdent == afterOutdent)
    #expect(anchorAfterIndentRedo == anchor)
    #expect(caretAfterIndentRedo == head)
    #expect(redoneIndent == afterIndent)
    #expect(afterIndent == source)
    #expect(model.document.paragraphs[0].content.block.depth == 0)
    #expect(model.document.paragraphs[3].content.block.depth == 1)
    #expect(
      model.document.paragraphs[3].content.spans
        == [InlineSpan(0..<1, .link("https://example.org"))])
  }

  @Test(arguments: [true, false])
  func redo_WhenHistoryEntryHasNilSelectionAfter_PreservesMappedSelection(isForward: Bool) throws {
    // Arrange
    let source = "- 親\n- 一\n- 二"
    let model = EditorModel(markdown: source)
    let start = TextPosition(paragraph: 1, offset: 0)
    let end = TextPosition(paragraph: 2, offset: 1)
    let anchor = isForward ? start : end
    let head = isForward ? end : start
    model.select(anchor: anchor, head: head)
    let targetParagraph = model.document.paragraphs[1]
    let indentedBlock = BlockStyle(
      kind: targetParagraph.content.block.kind, depth: 1, quote: targetParagraph.content.block.quote
    )
    let spec = TransactionSpecification(
      operations: [
        .setContent(
          id: targetParagraph.id, content: targetParagraph.content.withBlock(indentedBlock))
      ],
      selectionBefore: ModelSelection(
        anchor: model.modelPosition(anchor), head: model.modelPosition(head)),
      selectionAfter: nil,
      origin: .command)
    let applied = try model.document.apply(spec)
    model.history.record(applied)

    // Act
    model.undo()
    model.redo()

    // Assert
    #expect(model.anchor == anchor)
    #expect(model.caret == head)
    #expect(model.selection?.start == start)
    #expect(model.selection?.end == end)
  }
}
