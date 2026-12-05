import CoreGraphics
import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct HeadingFoldAndSearchExpandTests {
  @Test func toggleCollapsed_NestedDuplicateAndTrailingHeadings_OnlyTogglesTargetSection() {
    // Arrange
    let markdown = """
      # Alpha
      Alpha body
      ## Same
      Same first body
      ### Deep
      Deep body
      ## Same
      Same second body
      # Trailing
      Trailing body
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 800))
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let initialMarkdown = model.document.exportMarkdown()
    let initialRevision = model.revision
    let initialHistoryDepth = model.history.depth

    let firstSameBodyID = model.document.paragraphs[3].id
    let deepHeadingID = model.document.paragraphs[4].id
    let deepBodyID = model.document.paragraphs[5].id
    let secondSameHeadingID = model.document.paragraphs[6].id
    let secondSameBodyID = model.document.paragraphs[7].id
    let trailingHeadingID = model.document.paragraphs[8].id
    let trailingBodyID = model.document.paragraphs[9].id

    // Act
    outline.toggleCollapsed(atParagraphIndex: 2)
    let isFirstSameHidden =
      layout.isCollapsed(paragraphID: firstSameBodyID)
      && layout.isCollapsed(paragraphID: deepHeadingID)
      && layout.isCollapsed(paragraphID: deepBodyID)
    let isSecondSameVisibleAfterFirstToggle =
      !layout.isCollapsed(paragraphID: secondSameHeadingID)
      && !layout.isCollapsed(paragraphID: secondSameBodyID)
    let isTrailingVisibleAfterFirstToggle =
      !layout.isCollapsed(paragraphID: trailingHeadingID)
      && !layout.isCollapsed(paragraphID: trailingBodyID)

    outline.toggleCollapsed(atParagraphIndex: 8)
    let isTrailingHiddenAfterTrailingToggle = layout.isCollapsed(paragraphID: trailingBodyID)
    let isSecondSameStillVisible = !layout.isCollapsed(paragraphID: secondSameBodyID)

    outline.toggleCollapsed(atParagraphIndex: 6)
    let isSecondSameHiddenAfterSecondToggle = layout.isCollapsed(paragraphID: secondSameBodyID)

    outline.toggleCollapsed(atParagraphIndex: 8)
    let isTrailingVisibleAfterReopen = !layout.isCollapsed(paragraphID: trailingBodyID)
    let isFirstSameStillHiddenAfterTrailingReopen = layout.isCollapsed(paragraphID: firstSameBodyID)

    // Assert
    #expect(isFirstSameHidden)
    #expect(isSecondSameVisibleAfterFirstToggle)
    #expect(isTrailingVisibleAfterFirstToggle)
    #expect(isTrailingHiddenAfterTrailingToggle)
    #expect(isSecondSameStillVisible)
    #expect(isSecondSameHiddenAfterSecondToggle)
    #expect(isTrailingVisibleAfterReopen)
    #expect(isFirstSameStillHiddenAfterTrailingReopen)
    #expect(model.document.exportMarkdown() == initialMarkdown)
    #expect(model.revision == initialRevision)
    #expect(model.history.depth == initialHistoryDepth)
    #expect(!model.history.canUndo)
  }

  @Test func headingFoldRectAndHit_ExpandedCollapsedNestedAndNonHeading_ReturnsAccurateGeometry()
    throws
  {
    // Arrange
    let markdown = """
      # Parent
      Parent body
      ## Child
      Child body
      # Empty Trailing
      """
    let gutterTheme = NoteTheme.standard(dark: false).with(horizontalPadding: 24)
    let compactTheme = NoteTheme.standard(dark: false)
    let model = EditorModel(markdown: markdown)
    let gutterLayout = NoteLayout(width: 400, theme: gutterTheme)
    gutterLayout.update(model)
    gutterLayout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))
    let outline = EditorHeadingOutline(model: model, layout: gutterLayout)

    let compactLayout = NoteLayout(width: 400, theme: compactTheme)
    compactLayout.update(model)
    compactLayout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 600))

    // Act
    let parentRect = gutterLayout.headingFoldRect(forParagraph: 0)
    let bodyRect = gutterLayout.headingFoldRect(forParagraph: 1)
    let childRectBefore = gutterLayout.headingFoldRect(forParagraph: 2)
    let emptyHeadingRect = gutterLayout.headingFoldRect(forParagraph: 4)
    let outOfBoundsRect = gutterLayout.headingFoldRect(forParagraph: 99)
    let parentExpandedIndicator = gutterLayout.headingCollapsedIndicatorRect(forParagraph: 0)

    let parentHitBefore = parentRect.flatMap {
      gutterLayout.headingFoldHit(at: CGPoint(x: $0.midX, y: $0.midY))
    }
    let childHitBefore = childRectBefore.flatMap {
      gutterLayout.headingFoldHit(at: CGPoint(x: $0.midX, y: $0.midY))
    }
    let parentTextCaret = gutterLayout.caretRect(TextPosition(paragraph: 0, offset: 0))
    let textStartHit = gutterLayout.headingFoldHit(
      at: CGPoint(x: parentTextCaret.minX + 2, y: parentTextCaret.midY))

    let compactParentRect = compactLayout.headingFoldRect(forParagraph: 0)
    let compactCaret = compactLayout.caretRect(TextPosition(paragraph: 0, offset: 0))
    let compactHit = compactParentRect.flatMap {
      compactLayout.headingFoldHit(at: CGPoint(x: $0.midX, y: $0.midY))
    }
    let compactTextStartHit = compactLayout.headingFoldHit(
      at: CGPoint(x: compactCaret.minX + 2, y: compactCaret.midY))

    outline.setCollapsed(true, atParagraphIndex: 0)
    let parentRectCollapsed = gutterLayout.headingFoldRect(forParagraph: 0)
    let childRectWhileHidden = gutterLayout.headingFoldRect(forParagraph: 2)
    let parentCollapsedIndicator = gutterLayout.headingCollapsedIndicatorRect(forParagraph: 0)
    let parentHitCollapsed = parentRectCollapsed.flatMap {
      gutterLayout.headingFoldHit(at: CGPoint(x: $0.midX, y: $0.midY))
    }

    // Assert
    let foldRect = try #require(parentRect)
    #expect(foldRect.minX >= 0 && foldRect.maxX <= gutterLayout.padding)
    #expect(bodyRect == nil)
    #expect(childRectBefore != nil)
    #expect(emptyHeadingRect == nil)
    #expect(outOfBoundsRect == nil)
    #expect(parentExpandedIndicator == nil)
    #expect(parentHitBefore == 0)
    #expect(childHitBefore == 2)
    #expect(textStartHit == nil)
    let compactFoldRect = try #require(compactParentRect)
    #expect(compactFoldRect.minX >= 0 && compactFoldRect.maxX <= compactLayout.width)
    #expect(compactHit == 0)
    #expect(compactTextStartHit == nil)
    #expect(parentRectCollapsed != nil)
    #expect(childRectWhileHidden == nil)
    let collapsedIndicator = try #require(parentCollapsedIndicator)
    #expect(collapsedIndicator.maxX <= gutterLayout.width)
    #expect(parentHitCollapsed == 0)
  }

  @Test func headingFoldHit_ScrolledDocument_ResolvesOffscreenHeadingAccurately() throws {
    // Arrange
    let prefix = (0..<60).map { "Filler paragraph \($0)" }.joined(separator: "\n")
    let markdown = "\(prefix)\n# Distant Heading\nDistant body 1\nDistant body 2"
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(
      width: 420, theme: NoteTheme.standard(dark: false).with(horizontalPadding: 24))
    layout.update(model)
    let headingIndex = 60
    let scrolledTop = max(0, layout.top(of: headingIndex) - 40)
    let visible = CGRect(x: 0, y: scrolledTop, width: 420, height: 300)
    layout.prepare(visible: visible)
    let outline = EditorHeadingOutline(model: model, layout: layout)

    // Act
    let rectBefore = layout.headingFoldRect(forParagraph: headingIndex)
    let hitBefore = rectBefore.flatMap {
      layout.headingFoldHit(at: CGPoint(x: $0.midX, y: $0.midY))
    }
    outline.toggleCollapsed(atParagraphIndex: headingIndex, visibleRect: visible)
    let rectAfter = layout.headingFoldRect(forParagraph: headingIndex)
    let hitAfter = rectAfter.flatMap {
      layout.headingFoldHit(at: CGPoint(x: $0.midX, y: $0.midY))
    }
    let isDistantBodyCollapsed = layout.isCollapsed(
      paragraphID: model.document.paragraphs[headingIndex + 1].id)

    // Assert
    let foldRectBefore = try #require(rectBefore)
    #expect(foldRectBefore.minY > 500)
    #expect(hitBefore == headingIndex)
    #expect(rectAfter != nil)
    #expect(hitAfter == headingIndex)
    #expect(isDistantBodyCollapsed)
  }

  @Test func draw_ExpandedAndCollapsedHeadings_RendersChevronAndIndicatorWithoutMutatingDocument()
    throws
  {
    // Arrange
    let markdown = """
      # Heading
      Section body line
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(
      width: 320, theme: NoteTheme.standard(dark: false).with(horizontalPadding: 24))
    layout.update(model)
    let bounds = CGRect(x: 0, y: 0, width: 320, height: 120)
    layout.prepare(visible: bounds)
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let initialMarkdown = model.document.exportMarkdown()
    let initialRevision = model.revision
    let initialDepth = model.history.depth

    // Act
    let expandedFoldRect = try #require(layout.headingFoldRect(forParagraph: 0))
    let expandedPixels = renderAndCountOpaquePixels(
      layout: layout, bounds: bounds, sampleRect: expandedFoldRect)

    outline.setCollapsed(true, atParagraphIndex: 0, visibleRect: bounds)
    let collapsedFoldRect = try #require(layout.headingFoldRect(forParagraph: 0))
    let indicatorRect = try #require(layout.headingCollapsedIndicatorRect(forParagraph: 0))
    let collapsedChevronPixels = renderAndCountOpaquePixels(
      layout: layout, bounds: bounds, sampleRect: collapsedFoldRect)
    let collapsedIndicatorPixels = renderAndCountOpaquePixels(
      layout: layout, bounds: bounds, sampleRect: indicatorRect)

    // Assert
    #expect(expandedPixels > 0)
    #expect(collapsedChevronPixels > 0)
    #expect(collapsedIndicatorPixels > 0)
    #expect(model.document.exportMarkdown() == initialMarkdown)
    #expect(model.revision == initialRevision)
    #expect(model.history.depth == initialDepth)
    #expect(!model.history.canUndo)
  }

  @Test
  func ancestorHeadingParagraphs_NestedDuplicateAndHeadingItself_ReturnsExactEnclosingChain() {
    // Arrange
    let markdown = """
      # H1
      intro
      ## Same
      first body
      ### H3
      deep body
      ## Same
      second body
      # Tail
      tail body
      """
    let model = EditorModel(markdown: markdown)

    // Act
    let topHeadingAncestors = EditorHeadingOutline.ancestorHeadingParagraphs(
      containing: 0, in: model)
    let deepBodyAncestors = EditorHeadingOutline.ancestorHeadingParagraphs(
      containing: 5, in: model)
    let h3HeadingAncestors = EditorHeadingOutline.ancestorHeadingParagraphs(
      containing: 4, in: model)
    let secondSameBodyAncestors = EditorHeadingOutline.ancestorHeadingParagraphs(
      containing: 7, in: model)
    let tailBodyAncestors = EditorHeadingOutline.ancestorHeadingParagraphs(
      containing: 9, in: model)
    let invalidAncestors = EditorHeadingOutline.ancestorHeadingParagraphs(
      containing: 99, in: model)

    // Assert
    #expect(topHeadingAncestors.isEmpty)
    #expect(deepBodyAncestors == [0, 2, 4])
    #expect(h3HeadingAncestors == [0, 2])
    #expect(secondSameBodyAncestors == [0, 6])
    #expect(tailBodyAncestors == [8])
    #expect(invalidAncestors.isEmpty)
  }

  @Test
  func searchNavigation_DoublyNestedCollapsedSection_UnfoldsOnlyNecessaryAncestors() {
    // Arrange
    let markdown = """
      # Outer
      outer intro
      ## Inner
      nested target here
      ## Sibling Inner
      sibling body
      # Unrelated
      unrelated body
      # Trailing
      trailing target here
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 800))
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let search = EditorSearchSession(model: model, headingOutline: outline)

    let outerID = model.document.paragraphs[0].id
    let innerID = model.document.paragraphs[2].id
    let nestedTargetID = model.document.paragraphs[3].id
    let siblingInnerID = model.document.paragraphs[4].id
    let siblingBodyID = model.document.paragraphs[5].id
    let unrelatedID = model.document.paragraphs[6].id
    let unrelatedBodyID = model.document.paragraphs[7].id
    let trailingID = model.document.paragraphs[8].id
    let trailingTargetID = model.document.paragraphs[9].id

    outline.collapseAll()
    let initialMarkdown = model.document.exportMarkdown()
    let initialRevision = model.revision
    let initialDepth = model.history.depth

    // Act
    let found = search.search("target")
    let isNestedStillCollapsedAfterSearch = layout.isCollapsed(paragraphID: nestedTargetID)

    let firstMatch = search.next()
    let isOuterExpandedAfterNext = !outline.isCollapsed(headingID: outerID)
    let isInnerExpandedAfterNext = !outline.isCollapsed(headingID: innerID)
    let isNestedVisibleAfterNext = !layout.isCollapsed(paragraphID: nestedTargetID)
    let firstCaretHeight = firstMatch.map { layout.caretRect($0.start).height } ?? 0
    let isSiblingStillCollapsedAfterNext =
      outline.isCollapsed(headingID: siblingInnerID)
      && layout.isCollapsed(paragraphID: siblingBodyID)
    let isUnrelatedStillCollapsedAfterNext =
      outline.isCollapsed(headingID: unrelatedID)
      && layout.isCollapsed(paragraphID: unrelatedBodyID)
    let isTrailingStillCollapsedAfterNext =
      outline.isCollapsed(headingID: trailingID)
      && layout.isCollapsed(paragraphID: trailingTargetID)

    let wrappedPreviousMatch = search.previous()
    let isTrailingExpandedAfterPrevious =
      !outline.isCollapsed(headingID: trailingID)
      && !layout.isCollapsed(paragraphID: trailingTargetID)
    let previousCaretHeight = wrappedPreviousMatch.map { layout.caretRect($0.start).height } ?? 0
    let isUnrelatedStillCollapsedAfterPrevious =
      outline.isCollapsed(headingID: unrelatedID)
      && layout.isCollapsed(paragraphID: unrelatedBodyID)
    let isSiblingStillCollapsedAfterPrevious =
      outline.isCollapsed(headingID: siblingInnerID)
      && layout.isCollapsed(paragraphID: siblingBodyID)

    // Assert
    #expect(found.count == 2)
    #expect(isNestedStillCollapsedAfterSearch)
    #expect(firstMatch?.start.paragraph == 3)
    #expect(isOuterExpandedAfterNext)
    #expect(isInnerExpandedAfterNext)
    #expect(isNestedVisibleAfterNext)
    #expect(firstCaretHeight > 0)
    #expect(isSiblingStillCollapsedAfterNext)
    #expect(isUnrelatedStillCollapsedAfterNext)
    #expect(isTrailingStillCollapsedAfterNext)
    #expect(wrappedPreviousMatch?.start.paragraph == 9)
    #expect(isTrailingExpandedAfterPrevious)
    #expect(previousCaretHeight > 0)
    #expect(isUnrelatedStillCollapsedAfterPrevious)
    #expect(isSiblingStillCollapsedAfterPrevious)
    #expect(model.document.exportMarkdown() == initialMarkdown)
    #expect(model.revision == initialRevision)
    #expect(model.history.depth == initialDepth)
    #expect(!model.history.canUndo)
  }

  @Test func selectMatch_CollapsedSubheadingTitle_UnfoldsAncestorsWhilePreservingSubheadingFold() {
    // Arrange
    let markdown = """
      # Outer
      outer body
      ## SpecialHeading
      hidden sub body
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let search = EditorSearchSession(model: model, headingOutline: outline)
    let outerID = model.document.paragraphs[0].id
    let subHeadingID = model.document.paragraphs[2].id
    let subBodyID = model.document.paragraphs[3].id
    outline.collapseAll()

    // Act
    let found = search.search("SpecialHeading")
    let selected = search.selectMatch(at: 0)

    // Assert
    #expect(found.count == 1)
    #expect(selected?.start.paragraph == 2)
    #expect(!outline.isCollapsed(headingID: outerID))
    #expect(!layout.isCollapsed(paragraphID: subHeadingID))
    #expect(outline.isCollapsed(headingID: subHeadingID))
    #expect(layout.isCollapsed(paragraphID: subBodyID))
  }

  @Test
  func replaceCurrent_NestedCollapsedSection_UnfoldsTargetAndPreservesUnrelated() {
    // Arrange
    let markdown = """
      # Outer
      ## Inner
      replace needle here
      # Other
      another needle here
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let search = EditorSearchSession(model: model, headingOutline: outline)
    let outerID = model.document.paragraphs[0].id
    let innerID = model.document.paragraphs[1].id
    let targetBodyID = model.document.paragraphs[2].id
    let otherID = model.document.paragraphs[3].id
    let otherBodyID = model.document.paragraphs[4].id
    outline.collapseAll()
    search.search("needle")

    // Act
    let rejectedReadOnly = search.replaceCurrent(with: "FIXED", isReadOnly: true)
    let isStillCollapsedAfterRejection = layout.isCollapsed(paragraphID: targetBodyID)
    let applied = search.replaceCurrent(with: "FIXED", isReadOnly: false)
    let isTargetVisibleAfterReplace =
      !outline.isCollapsed(headingID: outerID)
      && !outline.isCollapsed(headingID: innerID)
      && !layout.isCollapsed(paragraphID: targetBodyID)
    let isOtherStillCollapsedAfterReplace =
      outline.isCollapsed(headingID: otherID)
      && layout.isCollapsed(paragraphID: otherBodyID)
    let replacedText = model.document.paragraphs[2].content.string
    model.undo()
    let restoredMarkdown = model.document.exportMarkdown()

    // Assert
    #expect(rejectedReadOnly == .rejected(.readOnly))
    #expect(isStillCollapsedAfterRejection)
    #expect(applied == .applied)
    #expect(isTargetVisibleAfterReplace)
    #expect(isOtherStillCollapsedAfterReplace)
    #expect(replacedText == "replace FIXED here")
    #expect(restoredMarkdown == markdown)
  }

  @Test
  func replaceAll_MultipleCollapsedSections_UnfoldsOnlyMatchedSectionsInOneUndo() {
    // Arrange
    let markdown = """
      # First
      first token
      # Untouched
      plain content
      # Deep
      ## Nested
      nested token
      """
    let model = EditorModel(markdown: markdown)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false))
    layout.update(model)
    let outline = EditorHeadingOutline(model: model, layout: layout)
    let search = EditorSearchSession(model: model, headingOutline: outline)
    let firstID = model.document.paragraphs[0].id
    let firstBodyID = model.document.paragraphs[1].id
    let untouchedID = model.document.paragraphs[2].id
    let untouchedBodyID = model.document.paragraphs[3].id
    let deepID = model.document.paragraphs[4].id
    let nestedID = model.document.paragraphs[5].id
    let nestedBodyID = model.document.paragraphs[6].id
    outline.collapseAll()
    search.search("token")

    // Act
    let outcome = search.replaceAll(with: "UPDATED", isReadOnly: false)
    let isFirstVisible =
      !outline.isCollapsed(headingID: firstID) && !layout.isCollapsed(paragraphID: firstBodyID)
    let isDeepAndNestedVisible =
      !outline.isCollapsed(headingID: deepID)
      && !outline.isCollapsed(headingID: nestedID)
      && !layout.isCollapsed(paragraphID: nestedBodyID)
    let isUntouchedStillCollapsed =
      outline.isCollapsed(headingID: untouchedID)
      && layout.isCollapsed(paragraphID: untouchedBodyID)
    let firstLine = model.document.paragraphs[1].content.string
    let nestedLine = model.document.paragraphs[6].content.string
    model.undo()
    let restoredMarkdown = model.document.exportMarkdown()

    // Assert
    #expect(outcome == .applied)
    #expect(search.lastReplacedCount == 2)
    #expect(isFirstVisible)
    #expect(isDeepAndNestedVisible)
    #expect(isUntouchedStillCollapsed)
    #expect(firstLine == "first UPDATED")
    #expect(nestedLine == "nested UPDATED")
    #expect(restoredMarkdown == markdown)
  }

  private func renderAndCountOpaquePixels(
    layout: NoteLayout, bounds: CGRect, sampleRect: CGRect
  ) -> Int {
    let width = Int(ceil(bounds.width))
    let height = Int(ceil(bounds.height))
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    pixels.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress,
          width: width,
          height: height,
          bitsPerComponent: 8,
          bytesPerRow: bytesPerRow,
          space: colorSpace,
          bitmapInfo: bitmapInfo)
      else { return }
      context.translateBy(x: 0, y: CGFloat(height))
      context.scaleBy(x: 1, y: -1)
      layout.draw(in: context, rect: bounds)
    }
    let minX = max(0, Int(floor(sampleRect.minX)))
    let maxX = min(width, Int(ceil(sampleRect.maxX)))
    let minY = max(0, Int(floor(sampleRect.minY)))
    let maxY = min(height, Int(ceil(sampleRect.maxY)))
    var count = 0
    for y in minY..<maxY {
      for x in minX..<maxX {
        let alpha = pixels[y * bytesPerRow + x * 4 + 3]
        if alpha > 0 {
          count += 1
        }
      }
    }
    return count
  }
}
