import CoreGraphics
import Testing

@testable import NotulaKit

struct ObsidianCalloutFoldTests {
  @Test func toggleCalloutFold_AlertWithMultipleBodyParagraphs_UpdatesStateAndTotalHeight() {
    // Arrange
    let markdown = """
      > [!NOTE]
      > first body line
      > second body line
      > third body line

      after paragraph
      """
    let model = EditorModel(markdown: markdown)
    let document = model.document
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let expectedBodyIDs = [
      document.paragraphs[1].id,
      document.paragraphs[2].id,
      document.paragraphs[3].id,
    ]
    let initialHeight = layout.totalHeight
    let bodyHeight =
      layout.layout(1).height + layout.layout(2).height + layout.layout(3).height

    // Act
    let bodyIDs = layout.calloutBodyParagraphIDs(forHeaderAt: 0, in: document)
    let isCollapsedBefore = layout.isCalloutCollapsed(at: 0, in: document)
    _ = layout.toggleCalloutFold(at: 0, in: document)
    let isCollapsedAfterCollapse = layout.isCalloutCollapsed(at: 0, in: document)
    let collapsedTotalHeight = layout.totalHeight
    _ = layout.toggleCalloutFold(at: 0, in: document)
    let isCollapsedAfterExpand = layout.isCalloutCollapsed(at: 0, in: document)
    let restoredTotalHeight = layout.totalHeight

    // Assert
    #expect(bodyIDs == expectedBodyIDs)
    #expect(!isCollapsedBefore)
    #expect(isCollapsedAfterCollapse)
    #expect(abs(collapsedTotalHeight - (initialHeight - bodyHeight)) < 0.5)
    #expect(!isCollapsedAfterExpand)
    #expect(abs(restoredTotalHeight - initialHeight) < 0.5)
  }

  @Test func setCalloutCollapsed_CustomCalloutHeaderInQuote_CollapsesAndRestoresBody() {
    // Arrange
    let markdown = """
      > [!ABSTRACT]- Summary title
      > body line one
      > body line two

      outside
      """
    let model = EditorModel(markdown: markdown)
    let document = model.document
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let initialHeight = layout.totalHeight

    // Act
    let bodyIDs = layout.calloutBodyParagraphIDs(forHeaderAt: 0, in: document)
    _ = layout.setCalloutCollapsed(true, at: 0, in: document)
    let isCollapsed = layout.isCalloutCollapsed(at: 0, in: document)
    let collapsedHeight = layout.totalHeight
    _ = layout.setCalloutCollapsed(false, at: 0, in: document)
    let isExpanded = !layout.isCalloutCollapsed(at: 0, in: document)
    let expandedHeight = layout.totalHeight

    // Assert
    #expect(bodyIDs == [document.paragraphs[1].id, document.paragraphs[2].id])
    #expect(isCollapsed)
    #expect(collapsedHeight < initialHeight)
    #expect(isExpanded)
    #expect(abs(expandedHeight - initialHeight) < 0.5)
  }

  @Test func collapsedCallout_CaretRectAndParagraphIndex_SkipsCollapsedBodyParagraphs() {
    // Arrange
    let markdown = """
      > [!TIP]
      > hidden one
      > hidden two

      after
      """
    let model = EditorModel(markdown: markdown)
    let document = model.document
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let afterIndex = document.paragraphs.count - 1
    let goalX = layout.caretRect(TextPosition(paragraph: 0, offset: 0)).minX

    // Act
    _ = layout.setCalloutCollapsed(true, at: 0, in: document)
    let hiddenCaret = layout.caretRect(TextPosition(paragraph: 1, offset: 0))
    let afterCaret = layout.caretRect(TextPosition(paragraph: afterIndex, offset: 0))
    let hitAtCollapsedBoundary = layout.paragraphIndex(atY: layout.top(of: 1) + 0.5)
    let movedDown = layout.vertical(
      from: TextPosition(paragraph: 0, offset: 0), up: false, goalX: goalX)
    let movedUp = layout.vertical(
      from: TextPosition(paragraph: afterIndex, offset: 0), up: true, goalX: goalX)

    // Assert
    #expect(hiddenCaret.height == 0)
    #expect(afterCaret.height > 0)
    #expect(hitAtCollapsedBoundary != 1 && hitAtCollapsedBoundary != 2)
    #expect(movedDown.position.paragraph != 1 && movedDown.position.paragraph != 2)
    #expect(movedUp.position.paragraph != 1 && movedUp.position.paragraph != 2)
  }

  @Test func toggleCalloutFold_AboveViewport_PreservesAnchorDelta() {
    // Arrange
    let trailingLines = (0..<80).map { "line \($0)" }.joined(separator: "\n")
    let markdown = "> [!WARNING]\n> hidden 1\n> hidden 2\n> hidden 3\n\n\(trailingLines)"
    let model = EditorModel(markdown: markdown)
    let document = model.document
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let viewportTop = layout.top(of: 50) + 4
    layout.prepare(visible: CGRect(x: 0, y: viewportTop, width: 400, height: 300))
    let anchor = layout.paragraphIndex(atY: viewportTop)
    let offset = viewportTop - layout.top(of: anchor)
    let beforeTop = layout.top(of: anchor)

    // Act
    let collapseDelta = layout.toggleCalloutFold(at: 0, in: document, viewportTop: viewportTop)
    let topAfterCollapse = layout.top(of: anchor)
    let shiftedTop = viewportTop + collapseDelta
    let expandDelta = layout.toggleCalloutFold(at: 0, in: document, viewportTop: shiftedTop)
    let topAfterExpand = layout.top(of: anchor)

    // Assert
    #expect(collapseDelta < 0)
    #expect(abs(topAfterCollapse + offset - (viewportTop + collapseDelta)) < 0.5)
    #expect(abs(collapseDelta - (topAfterCollapse - beforeTop)) < 0.5)
    #expect(expandDelta > 0)
    #expect(abs(topAfterExpand - beforeTop) < 0.5)
  }

  @Test func calloutBodyParagraphIDs_SeparatedAndAdjacentCallouts_DoesNotIncludeOtherCallouts() {
    // Arrange
    let separatedMarkdown = """
      > [!NOTE]
      > first body

      between

      > [!TIP]
      > second body
      """
    let separatedModel = EditorModel(markdown: separatedMarkdown)
    let separatedDocument = separatedModel.document
    let separatedLayout = NoteLayout(width: 400, theme: .standard(dark: false))
    separatedLayout.update(separatedModel)

    let adjacentDocument = NoteDocument(contents: [
      LineContent("", block: BlockStyle(kind: .alert(.note), quote: 1)),
      LineContent("first body", block: BlockStyle(quote: 1)),
      LineContent("", block: BlockStyle(kind: .alert(.warning), quote: 1)),
      LineContent("second body", block: BlockStyle(quote: 1)),
    ])
    let adjacentModel = EditorModel(
      document: adjacentDocument,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let adjacentLayout = NoteLayout(width: 400, theme: .standard(dark: false))
    adjacentLayout.update(adjacentModel)

    // Act
    let separatedFirst = separatedLayout.calloutBodyParagraphIDs(
      forHeaderAt: 0, in: separatedDocument)
    let separatedSecond = separatedLayout.calloutBodyParagraphIDs(
      forHeaderAt: 5, in: separatedDocument)
    let adjacentFirst = adjacentLayout.calloutBodyParagraphIDs(
      forHeaderAt: 0, in: adjacentDocument)
    let adjacentSecond = adjacentLayout.calloutBodyParagraphIDs(
      forHeaderAt: 2, in: adjacentDocument)

    // Assert
    #expect(separatedFirst == [separatedDocument.paragraphs[1].id])
    #expect(separatedSecond == [separatedDocument.paragraphs[6].id])
    #expect(adjacentFirst == [adjacentDocument.paragraphs[1].id])
    #expect(adjacentSecond == [adjacentDocument.paragraphs[3].id])
  }

  @Test func calloutFoldAPI_NonCalloutAndOutOfBounds_IsSafeNoOp() {
    // Arrange
    let markdown = """
      plain paragraph

      > regular quote
      > quote body

      > [!NOTE]
      """
    let model = EditorModel(markdown: markdown)
    let document = model.document
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let initialHeight = layout.totalHeight
    let indices = [-1, 0, 2, 3, 5, document.paragraphs.count]

    // Act
    let bodyLists = indices.map { layout.calloutBodyParagraphIDs(forHeaderAt: $0, in: document) }
    let collapsedFlags = indices.map { layout.isCalloutCollapsed(at: $0, in: document) }
    let toggleDeltas = indices.map { layout.toggleCalloutFold(at: $0, in: document) }
    let setDeltas = indices.map { layout.setCalloutCollapsed(true, at: $0, in: document) }

    // Assert
    #expect(bodyLists.allSatisfy { $0.isEmpty })
    #expect(collapsedFlags.allSatisfy { !$0 })
    #expect(toggleDeltas.allSatisfy { $0 == 0 })
    #expect(setDeltas.allSatisfy { $0 == 0 })
    #expect(layout.collapsedParagraphIDs.isEmpty)
    #expect(layout.totalHeight == initialHeight)
  }
}
