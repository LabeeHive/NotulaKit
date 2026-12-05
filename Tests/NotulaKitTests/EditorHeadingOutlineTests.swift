import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorHeadingOutlineTests {
  @Test func items_ATXAndSetextHeadings_ReturnsHierarchySectionRangesAndMarkdownLines() {
    // Arrange
    let markdown = """
      Title One
      ===

      Intro line

      ## Section A
      Body A

      Sub Section
      ---
      Sub Body

      # Title Two
      Final line
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)

    // Act
    let items = outline.items()

    // Assert
    #expect(items.count == 4)
    #expect(items[0].title == "Title One")
    #expect(items[0].level == 1)
    #expect(items[0].paragraphIndex == 0)
    #expect(items[0].paragraphID == model.document.paragraphs[0].id)
    #expect(items[0].markdownLine == 0)
    #expect(items[0].sectionRange == 0...9)
    #expect(!items[0].isCollapsed)

    #expect(items[1].title == "Section A")
    #expect(items[1].level == 2)
    #expect(items[1].paragraphIndex == 4)
    #expect(items[1].sectionRange == 4...6)

    #expect(items[2].title == "Sub Section")
    #expect(items[2].level == 2)
    #expect(items[2].paragraphIndex == 7)
    #expect(items[2].sectionRange == 7...9)

    #expect(items[3].title == "Title Two")
    #expect(items[3].level == 1)
    #expect(items[3].paragraphIndex == 10)
    #expect(items[3].sectionRange == 10...11)
  }

  @Test func items_DuplicateTitlesSkippedLevelsNoHeadingsAndCodeFence_HandlesEdgeCases() {
    // Arrange
    let markdown = """
      # Same
      ```swift
      # Not a heading
      ## Still code
      ```
      #### Deep
      body deep
      ## Same
      body two
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)

    let emptyModel = EditorModel(markdown: "plain paragraph\nanother line")
    let emptyLayout = NoteLayout(width: 400, theme: .standard(dark: false))
    emptyLayout.update(emptyModel)
    let emptyOutline = EditorHeadingOutline(model: emptyModel, layout: emptyLayout)

    // Act
    let items = outline.items()
    let emptyItems = emptyOutline.items()

    // Assert
    #expect(emptyItems.isEmpty)
    #expect(items.count == 3)
    #expect(items.map(\.title) == ["Same", "Deep", "Same"])
    #expect(items.map(\.level) == [1, 4, 2])
    #expect(items[0].paragraphID != items[2].paragraphID)
    #expect(items[0].sectionRange == 0...8)
    #expect(items[1].sectionRange == 5...6)
    #expect(items[2].sectionRange == 7...8)
  }

  @Test func setCollapsed_NestedHeadings_PreservesChildStateWhenParentReopens() {
    // Arrange
    let markdown = """
      # Parent
      Parent body
      ## Child
      Child body 1
      Child body 2
      # Sibling
      Sibling body
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let items = outline.items()
    let parent = items[0]
    let child = items[1]
    let parentBodyID = model.document.paragraphs[1].id
    let childHeadingID = child.paragraphID
    let childBody1ID = model.document.paragraphs[3].id
    let childBody2ID = model.document.paragraphs[4].id
    let siblingID = items[2].paragraphID
    let initialHeight = layout.totalHeight
    let visible = CGRect(x: 0, y: 0, width: 400, height: 600)

    // Act
    outline.setCollapsed(true, headingID: childHeadingID, visibleRect: visible)
    let childBodyHiddenAfterChildCollapse = layout.isCollapsed(paragraphID: childBody1ID)
    let parentBodyVisibleAfterChildCollapse = !layout.isCollapsed(paragraphID: parentBodyID)

    outline.setCollapsed(true, headingID: parent.paragraphID, visibleRect: visible)
    let childHeadingHiddenAfterParentCollapse = layout.isCollapsed(paragraphID: childHeadingID)
    let siblingVisibleAfterParentCollapse = !layout.isCollapsed(paragraphID: siblingID)

    outline.setCollapsed(false, headingID: parent.paragraphID, visibleRect: visible)
    let parentBodyVisibleAfterParentExpand = !layout.isCollapsed(paragraphID: parentBodyID)
    let childHeadingVisibleAfterParentExpand = !layout.isCollapsed(paragraphID: childHeadingID)
    let childBodyStillHiddenAfterParentExpand =
      layout.isCollapsed(paragraphID: childBody1ID)
      && layout.isCollapsed(paragraphID: childBody2ID)
    let childStillMarkedCollapsed = outline.isCollapsed(headingID: childHeadingID)

    outline.setCollapsed(false, headingID: childHeadingID, visibleRect: visible)
    let allExpandedHeight = layout.totalHeight

    // Assert
    #expect(childBodyHiddenAfterChildCollapse)
    #expect(parentBodyVisibleAfterChildCollapse)
    #expect(childHeadingHiddenAfterParentCollapse)
    #expect(siblingVisibleAfterParentCollapse)
    #expect(parentBodyVisibleAfterParentExpand)
    #expect(childHeadingVisibleAfterParentExpand)
    #expect(childBodyStillHiddenAfterParentExpand)
    #expect(childStillMarkedCollapsed)
    #expect(!layout.isCollapsed(paragraphID: childBody1ID))
    #expect(abs(allExpandedHeight - initialHeight) < 0.5)
  }

  @Test func setCollapsed_CaretInsideCollapsedSection_EvacuatesCaretToHeadingLine() {
    // Arrange
    let markdown = """
      # Parent
      Parent body
      ## Child
      Child body
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let items = outline.items()
    let parent = items[0]
    let child = items[1]
    let visible = CGRect(x: 0, y: 0, width: 400, height: 400)

    // Act
    model.setCaret(TextPosition(paragraph: 3, offset: 4))
    outline.setCollapsed(true, headingID: child.paragraphID, visibleRect: visible)
    let caretAfterChildCollapse = model.caret
    let caretParagraphVisibleAfterChild = !layout.isCollapsed(
      paragraphID: model.document.paragraphs[caretAfterChildCollapse.paragraph].id)

    outline.setCollapsed(true, headingID: parent.paragraphID, visibleRect: visible)
    let caretAfterParentCollapse = model.caret
    let caretParagraphVisibleAfterParent = !layout.isCollapsed(
      paragraphID: model.document.paragraphs[caretAfterParentCollapse.paragraph].id)

    // Assert
    #expect(caretAfterChildCollapse == TextPosition(paragraph: child.paragraphIndex, offset: 0))
    #expect(caretParagraphVisibleAfterChild)
    #expect(caretAfterParentCollapse == TextPosition(paragraph: parent.paragraphIndex, offset: 0))
    #expect(caretParagraphVisibleAfterParent)
  }

  @Test func toggleCollapsed_CollapseAndExpand_DoesNotMutateMarkdownRevisionOrHistory() {
    // Arrange
    let markdown = """
      # Heading
      Paragraph inside section
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let headingID = outline.items()[0].paragraphID
    model.setCaret(TextPosition(paragraph: 1, offset: 3))
    let initialMarkdown = model.document.exportMarkdown()
    let initialRevision = model.revision
    let initialDepth = model.history.depth

    // Act
    outline.toggleCollapsed(headingID: headingID)
    outline.toggleCollapsed(headingID: headingID)

    // Assert
    #expect(model.document.exportMarkdown() == initialMarkdown)
    #expect(model.revision == initialRevision)
    #expect(model.history.depth == initialDepth)
    #expect(!model.history.canUndo)
    #expect(!model.history.canRedo)
  }

  @Test func setCollapsed_ComposingInsideCollapsedSection_CancelsCompositionAndEvacuatesCaret() {
    // Arrange
    let model = EditorModel(markdown: "# Title\nBody")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let headingID = outline.items()[0].paragraphID
    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    model.setMarked("あ", selected: 1..<1)

    // Act
    outline.setCollapsed(true, headingID: headingID)

    // Assert
    #expect(model.marked == nil)
    #expect(model.document.paragraphs[1].content.string == "Body")
    #expect(model.caret == TextPosition(paragraph: 0, offset: 0))
  }

  @Test func collapseAllAndExpandAll_NestedHeadings_CollapsesAndRestoresWithoutHistoryMutation() {
    // Arrange
    let markdown = """
      # Parent
      Parent body
      ## Child
      Child body
      # Sibling
      Sibling body
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let initialHeight = layout.totalHeight
    let visible = CGRect(x: 0, y: initialHeight, width: 400, height: 600)
    let initialRevision = model.revision

    // Act
    let collapseDelta = outline.collapseAll(visibleRect: visible)
    let allItemsCollapsed = outline.items().allSatisfy(\.isCollapsed)
    let collapsedHeight = layout.totalHeight
    let expandDelta = outline.expandAll(visibleRect: visible)
    let allItemsExpanded = outline.items().allSatisfy { !$0.isCollapsed }
    let restoredHeight = layout.totalHeight

    // Assert
    #expect(collapseDelta < 0)
    #expect(allItemsCollapsed)
    #expect(collapsedHeight < initialHeight)
    #expect(expandDelta > 0)
    #expect(allItemsExpanded)
    #expect(abs(restoredHeight - initialHeight) < 0.5)
    #expect(model.revision == initialRevision)
    #expect(!model.history.canUndo)
  }

  @Test func containingSection_NestedDuplicateTrailingSetextAndEmptyHeadings_MatchesItemsResult()
    throws
  {
    // Arrange
    let markdown = """
      Intro line
      # Title One
      ===
      Body 1
      # Same
      # Same
      ## Child
      Child body
      Sub Setext
      ---
      Sub body
      #### Trailing Empty
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let items = outline.items()

    // Act
    let matches = (0..<model.document.count).map { index -> Bool in
      let actual = outline.containingSection(forParagraphIndex: index)
      let expectedItem = items.last { $0.sectionRange.contains(index) }
      guard let expectedItem else { return actual == nil }
      let hasCollapsedAncestor = items.contains { candidate in
        candidate.paragraphID != expectedItem.paragraphID
          && candidate.isCollapsed
          && candidate.sectionRange.contains(expectedItem.paragraphIndex)
      }
      let expected = EditorContainingSectionInfo(
        paragraphID: expectedItem.paragraphID,
        paragraphIndex: expectedItem.paragraphIndex,
        level: expectedItem.level,
        hasBody: expectedItem.hasBody,
        isCollapsed: expectedItem.isCollapsed,
        hasCollapsedAncestor: hasCollapsedAncestor
      )
      return actual == expected
    }
    let lastIndex = model.document.count - 1
    let trailingSection = try #require(outline.containingSection(forParagraphIndex: lastIndex))
    model.setCaret(TextPosition(paragraph: lastIndex - 1, offset: 0))
    let caretSection = outline.containingSectionAtCaret()
    let byIDSection = outline.containingSection(
      forParagraphID: model.document.paragraphs[lastIndex - 1].id)

    // Assert
    #expect(matches.allSatisfy { $0 })
    #expect(!trailingSection.hasBody)
    #expect(trailingSection.level == 4)
    #expect(caretSection == byIDSection)
    #expect(caretSection?.paragraphID == items.first { $0.title == "Sub Setext" }?.paragraphID)
  }

  @Test func containingSection_CollapsedAncestorsAndSiblings_ReportsCollapsedFlags() throws {
    // Arrange
    let markdown = """
      # Parent
      Parent body
      ## Child
      Child body
      ### Grandchild
      Grandchild body
      # Sibling
      Sibling body
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let items = outline.items()
    let parent = items[0]
    let child = items[1]
    let grandchild = items[2]
    let sibling = items[3]
    let visible = CGRect(x: 0, y: 0, width: 400, height: 600)

    // Act
    outline.setCollapsed(true, headingID: parent.paragraphID, visibleRect: visible)
    let parentInfo = try #require(outline.containingSection(forParagraphIndex: 1))
    let childInfo = try #require(outline.containingSection(forParagraphIndex: 3))
    let grandchildInfo = try #require(outline.containingSection(forParagraphIndex: 5))
    let siblingInfo = try #require(outline.containingSection(forParagraphIndex: 7))

    outline.setCollapsed(true, headingID: child.paragraphID, visibleRect: visible)
    let childInfoAfterSelfCollapse = try #require(outline.containingSection(forParagraphIndex: 3))
    let grandchildInfoAfterChildCollapse = try #require(
      outline.containingSection(forParagraphIndex: 5))

    // Assert
    #expect(parentInfo.paragraphID == parent.paragraphID)
    #expect(parentInfo.isCollapsed)
    #expect(!parentInfo.hasCollapsedAncestor)
    #expect(childInfo.paragraphID == child.paragraphID)
    #expect(!childInfo.isCollapsed)
    #expect(childInfo.hasCollapsedAncestor)
    #expect(grandchildInfo.paragraphID == grandchild.paragraphID)
    #expect(!grandchildInfo.isCollapsed)
    #expect(grandchildInfo.hasCollapsedAncestor)
    #expect(siblingInfo.paragraphID == sibling.paragraphID)
    #expect(!siblingInfo.isCollapsed)
    #expect(!siblingInfo.hasCollapsedAncestor)
    #expect(childInfoAfterSelfCollapse.isCollapsed)
    #expect(childInfoAfterSelfCollapse.hasCollapsedAncestor)
    #expect(!grandchildInfoAfterChildCollapse.isCollapsed)
    #expect(grandchildInfoAfterChildCollapse.hasCollapsedAncestor)
  }

  @Test func containingSection_BeforeFirstHeadingAndOutOfRange_ReturnsNil() {
    // Arrange
    let model = EditorModel(markdown: "Intro\n# Heading\nBody")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)

    // Act
    let beforeHeading = outline.containingSection(forParagraphIndex: 0)
    let negativeIndex = outline.containingSection(forParagraphIndex: -1)
    let beyondEnd = outline.containingSection(forParagraphIndex: 99)
    let missingID = outline.containingSection(forParagraphID: 999_999)

    // Assert
    #expect(beforeHeading == nil)
    #expect(negativeIndex == nil)
    #expect(beyondEnd == nil)
    #expect(missingID == nil)
  }

  @Test func containingSection_ManyHeadings_MatchesItemsWithoutMutatingModelOrHistory() throws {
    // Arrange
    let headingCount = 1500
    var lines: [String] = []
    lines.reserveCapacity(headingCount * 2)
    for index in 0..<headingCount {
      let hashes = index.isMultiple(of: 5) ? "#" : "##"
      lines.append("\(hashes) Heading \(index)")
      lines.append("Body \(index)")
    }
    let model = EditorModel(markdown: lines.joined(separator: "\n"))
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let targetIndex = model.document.count - 1
    let initialRevision = model.revision
    let initialDepth = model.history.depth

    // Act
    let fastInfo = try #require(outline.containingSection(forParagraphIndex: targetIndex))
    let expectedItem = try #require(outline.items().last { $0.sectionRange.contains(targetIndex) })

    // Assert
    #expect(fastInfo.paragraphID == expectedItem.paragraphID)
    #expect(fastInfo.paragraphIndex == expectedItem.paragraphIndex)
    #expect(fastInfo.level == expectedItem.level)
    #expect(fastInfo.hasBody == expectedItem.hasBody)
    #expect(fastInfo.isCollapsed == expectedItem.isCollapsed)
    #expect(!fastInfo.hasCollapsedAncestor)
    #expect(model.revision == initialRevision)
    #expect(model.history.depth == initialDepth)
    #expect(!model.history.canUndo)
  }

  @Test func setCollapsedBatch_MultipleHeadings_MatchesSequentialResultAndCaretEvacuation() {
    // Arrange
    let markdown = """
      # Parent
      Parent body
      ## Child
      Child body
      # Sibling
      Sibling body
      # Tail
      Tail body
      """
    let batchModel = EditorModel(markdown: markdown)
    let batchLayout = NoteLayout(width: 400, theme: .standard(dark: false))
    batchLayout.update(batchModel)
    batchLayout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let batchOutline = EditorHeadingOutline(model: batchModel, layout: batchLayout)

    let seqModel = EditorModel(markdown: markdown)
    let seqLayout = NoteLayout(width: 400, theme: .standard(dark: false))
    seqLayout.update(seqModel)
    seqLayout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let seqOutline = EditorHeadingOutline(model: seqModel, layout: seqLayout)

    let batchItems = batchOutline.items()
    let seqItems = seqOutline.items()
    let targetBatchIDs: Set<Int> = [batchItems[0].paragraphID, batchItems[1].paragraphID]
    let visible = CGRect(x: 0, y: 500, width: 400, height: 600)
    batchModel.setCaret(TextPosition(paragraph: 3, offset: 2))
    seqModel.setCaret(TextPosition(paragraph: 3, offset: 2))
    let initialMarkdown = batchModel.document.exportMarkdown()
    let initialRevision = batchModel.revision

    // Act
    let batchDelta = batchOutline.setCollapsed(
      true, forParagraphIDs: targetBatchIDs, visibleRect: visible)
    let seqDeltaChild = seqOutline.setCollapsed(
      true, headingID: seqItems[1].paragraphID, visibleRect: visible)
    let seqDeltaParent = seqOutline.setCollapsed(
      true, headingID: seqItems[0].paragraphID, visibleRect: visible)
    let expandDelta = batchOutline.setCollapsed(
      false, forParagraphIDs: targetBatchIDs, visibleRect: visible)

    // Assert
    #expect(abs(batchDelta - (seqDeltaChild + seqDeltaParent)) < 0.5)
    #expect(batchModel.caret == seqModel.caret)
    #expect(batchModel.caret == TextPosition(paragraph: 0, offset: 0))
    #expect(expandDelta > 0)
    #expect(batchOutline.items().allSatisfy { !$0.isCollapsed })
    #expect(batchModel.document.exportMarkdown() == initialMarkdown)
    #expect(batchModel.revision == initialRevision)
    #expect(!batchModel.history.canUndo)
  }

  @Test func setCollapsedBatch_EmptyInvalidAndNoBodyTargets_ReturnsZeroWithoutMutation() {
    // Arrange
    let markdown = """
      # Empty One
      # Empty Two
      Paragraph body
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let items = outline.items()
    let bodyID = model.document.paragraphs[2].id
    let revisionBefore = model.revision

    // Act
    let emptyDelta = outline.setCollapsed(true, forParagraphIDs: [])
    let invalidDelta = outline.setCollapsed(true, forParagraphIDs: [bodyID, 999_999])
    let noBodyDelta = outline.setCollapsed(true, forParagraphIDs: [items[0].paragraphID])

    // Assert
    #expect(emptyDelta == 0)
    #expect(invalidDelta == 0)
    #expect(noBodyDelta == 0)
    #expect(outline.collapsedHeadingIDs.isEmpty)
    #expect(model.revision == revisionBefore)
    #expect(!model.history.canUndo)
  }
}
