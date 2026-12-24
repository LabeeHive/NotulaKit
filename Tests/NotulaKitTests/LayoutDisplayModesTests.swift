import CoreGraphics
import Testing

@testable import NotulaKit

struct LayoutDisplayModesTests {
  // MARK: - Tests

  @Test
  func blankLineDisplayMode_FixedAndCompactBetweenBlocks_AdjustsHeightWithoutChangingMarkdown() {
    // Arrange
    let source = "First\n\nSecond"
    let model = EditorModel(markdown: source)
    let fullTheme = NoteTheme.standard(dark: false, bodySize: 15)
    let fixedTheme = fullTheme.with(blankLineDisplayMode: .fixed(8), paragraphSpacing: 6)
    let compactTheme = fullTheme.with(blankLineDisplayMode: .compactBetweenBlocks(8))
    let layout = NoteLayout(width: 400, theme: fullTheme)
    layout.update(model)
    let fullBlankHeight = layout.layout(1).height
    let fullFirstHeight = layout.layout(0).height

    // Act
    _ = layout.setTheme(fixedTheme)
    layout.update(model)
    let fixedBlankHeight = layout.layout(1).height
    let fixedFirstHeight = layout.layout(0).height

    _ = layout.setTheme(compactTheme)
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    layout.update(model)
    let compactUnfocusedBlankHeight = layout.layout(1).height

    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    let didSyncOnEnterBlank = layout.syncInteractiveDisplay(for: model)
    let compactFocusedBlankHeight = layout.layout(1).height

    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    let didSyncOnLeaveBlank = layout.syncInteractiveDisplay(for: model)
    let compactAfterLeaveHeight = layout.layout(1).height

    // Assert
    #expect(fullBlankHeight > 12)
    #expect(fixedBlankHeight == 8)
    #expect(fixedFirstHeight == fullFirstHeight + 6)
    #expect(compactUnfocusedBlankHeight == 8)
    #expect(didSyncOnEnterBlank)
    #expect(compactFocusedBlankHeight == fullBlankHeight)
    #expect(didSyncOnLeaveBlank)
    #expect(compactAfterLeaveHeight == 8)
    #expect(model.document.exportMarkdown() == source)
  }

  @Test
  func
    headingFoldControlVisibility_AlwaysHoverAndHidden_ControlsChevronAndPreservesCollapsedIndicator()
    throws
  {
    // Arrange
    let model = EditorModel(markdown: "# Heading\n\nBody paragraph")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false, bodySize: 15))
    layout.update(model)
    let headingID = model.document.paragraphs[0].id

    // Act
    let alwaysRect = layout.headingFoldRect(forParagraph: 0)

    layout.headingFoldControlVisibility = .onHoverOrCollapsed
    let hoverHiddenRect = layout.headingFoldRect(forParagraph: 0)
    layout.hoveredHeadingParagraphID = headingID
    let hoverVisibleRect = layout.headingFoldRect(forParagraph: 0)
    layout.hoveredHeadingParagraphID = nil

    layout.headingFoldControlVisibility = .hidden
    let hiddenModeRect = layout.headingFoldRect(forParagraph: 0)
    let bodyIDs = layout.headingBodyParagraphIDs(forHeadingAt: 0, in: model.document)
    _ = layout.setCollapsed(
      true, paragraphIDs: bodyIDs, visible: CGRect(x: 0, y: 0, width: 400, height: 300))
    let hiddenCollapsedChevron = layout.headingFoldRect(forParagraph: 0)
    let collapsedIndicator = try #require(layout.headingCollapsedIndicatorRect(forParagraph: 0))
    let hitOnCollapsedIndicator = layout.headingFoldHit(
      at: CGPoint(x: collapsedIndicator.midX, y: collapsedIndicator.midY))

    layout.headingFoldControlVisibility = .onHoverOrCollapsed
    let hoverCollapsedChevron = layout.headingFoldRect(forParagraph: 0)

    // Assert
    #expect(alwaysRect != nil)
    #expect(hoverHiddenRect == nil)
    #expect(hoverVisibleRect != nil)
    #expect(hiddenModeRect == nil)
    #expect(hiddenCollapsedChevron == nil)
    #expect(hitOnCollapsedIndicator == 0)
    #expect(hoverCollapsedChevron != nil)
  }

  @Test
  func codeFenceDisplayMode_HideWhenInactive_HidesMarkersAndExpandsOnCaretWithoutChangingMarkdown()
  {
    // Arrange
    let source = "Before\n\n```swift\nlet x = 1\n```\n\n```\nplain\n```"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 400, theme: .standard(dark: false, bodySize: 15))
    layout.update(model)
    let rawOpeningHeight = layout.layout(2).height
    let rawClosingHeight = layout.layout(4).height

    // Act
    layout.codeFenceDisplayMode = .hideWhenInactive
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    layout.update(model)
    let inactiveSwiftOpen = layout.layout(2)
    let inactiveSwiftClose = layout.layout(4)
    let inactivePlainOpen = layout.layout(6)
    let inactivePlainClose = layout.layout(8)

    model.setCaret(TextPosition(paragraph: 3, offset: 0))
    let didSyncOnEnterCode = layout.syncInteractiveDisplay(for: model)
    let activeSwiftOpen = layout.layout(2)
    let activeSwiftClose = layout.layout(4)

    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let didSyncOnLeaveCode = layout.syncInteractiveDisplay(for: model)
    let relapsedSwiftClose = layout.layout(4)

    // Assert
    #expect(inactiveSwiftOpen.decoration.isNone)
    #expect(inactiveSwiftClose.decoration.isNone)
    #expect(inactiveSwiftClose.height == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(inactivePlainOpen.height == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(inactivePlainClose.height == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(didSyncOnEnterCode)
    #expect(!activeSwiftOpen.decoration.isNone)
    #expect(!activeSwiftClose.decoration.isNone)
    #expect(activeSwiftOpen.height == rawOpeningHeight)
    #expect(activeSwiftClose.height == rawClosingHeight)
    #expect(didSyncOnLeaveCode)
    #expect(relapsedSwiftClose.height == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(model.document.exportMarkdown() == source)
  }

  @Test func codeFenceDisplayMode_SingleLineHiddenFenceRender_DrawsSafelyWithoutCrash() throws {
    // Arrange
    let model = EditorModel(markdown: "Hello\n\n```")
    let layout = NoteLayout(width: 320, theme: .standard(dark: false, bodySize: 15))
    layout.codeFenceDisplayMode = .hideWhenInactive
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    layout.update(model)
    let context = try #require(
      CGContext(
        data: nil, width: 320, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))

    // Act
    layout.draw(in: context, rect: CGRect(x: 0, y: 0, width: 320, height: 120))
    let image = context.makeImage()
    let fenceHeight = layout.layout(2).height

    // Assert
    #expect(image != nil)
    #expect(fenceHeight == BlockMetricsSpec.collapsedCodeFenceHeight)
  }

  @Test
  func compactBlankLines_AfterStructuralInsertAboveFocusedBlank_UpdatesShiftedParagraphHeight() {
    // Arrange
    let model = EditorModel(markdown: "First\n\nSecond")
    let theme = NoteTheme.standard(dark: false, bodySize: 15).with(
      blankLineDisplayMode: .compactBetweenBlocks(8))
    let layout = NoteLayout(width: 400, theme: theme)
    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    layout.update(model)
    let focusedBlankHeight = layout.layout(1).height

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 5))
    model.newline()
    layout.update(model)
    let shiftedBlankTop = layout.top(of: 2)
    let shiftedBlankNextTop = layout.top(of: 3)
    let shiftedBlankHeight = layout.layout(2).height

    // Assert
    #expect(focusedBlankHeight > 12)
    #expect(shiftedBlankNextTop - shiftedBlankTop == 8)
    #expect(shiftedBlankHeight == 8)
  }

  @Test func displayModes_QuotedBlankLineSelectionAndDocumentSwitch_MaintainExpectedBehavior() {
    // Arrange
    let source = "> Line 1\n>\n> Line 2\n\n```swift\nlet x = 1\n```"
    let model = EditorModel(markdown: source)
    let theme = NoteTheme.standard(dark: false, bodySize: 15).with(
      blankLineDisplayMode: .fixed(8))
    let layout = NoteLayout(width: 400, theme: theme)
    layout.codeFenceDisplayMode = .hideWhenInactive
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    layout.update(model)

    // Act
    let quotedBlankHeight = layout.layout(1).height
    let inactiveLabelHeight = layout.layout(4).height
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 5, offset: 3))
    let didSyncOnSelectionIntoCode = layout.syncInteractiveDisplay(for: model)
    let activeFenceDecoration = layout.layout(4).decoration
    let otherModel = EditorModel(markdown: "# Other\n\nBody")
    layout.hoveredHeadingParagraphID = 0
    layout.update(otherModel)
    let hoveredAfterSwitch = layout.hoveredHeadingParagraphID

    // Assert
    #expect(quotedBlankHeight > 12)
    #expect(inactiveLabelHeight > BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(didSyncOnSelectionIntoCode)
    #expect(!activeFenceDecoration.isNone)
    #expect(hoveredAfterSwitch == nil)
  }
}

extension Decoration {
  fileprivate var isNone: Bool {
    if case .none = self { return true }
    return false
  }
}
