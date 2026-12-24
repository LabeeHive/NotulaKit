import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import NotulaKit

struct Wave3DisplayAndThemeEdgeCaseTests {
  // MARK: - Tests

  @Test func markedUnderline_SelectionBoundariesEmptyUnitsAndOrigin_HandlesAllCasesSafely() throws {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let fonts = FontSet(size: theme.bodySize)
    let text = "あいうえお"
    let units = Array(text.utf16)

    // Act
    let fullSelLayout = makeMarkedLayout(
      units: units, marked: MarkedText(paragraph: 0, offset: 0, units: units, selected: 0..<5),
      theme: theme, fonts: fonts)
    let trailingSelLayout = makeMarkedLayout(
      units: units, marked: MarkedText(paragraph: 0, offset: 0, units: units, selected: 3..<5),
      theme: theme, fonts: fonts)
    let outOfBoundsSelLayout = makeMarkedLayout(
      units: units, marked: MarkedText(paragraph: 0, offset: 0, units: units, selected: 2..<99),
      theme: theme, fonts: fonts)
    let emptyMarkedLayout = makeMarkedLayout(
      units: units, marked: MarkedText(paragraph: 0, offset: 2, units: [], selected: 0..<0),
      theme: theme, fonts: fonts)
    let origin = CGPoint(x: 12, y: 34)
    let zeroOriginSegments = fullSelLayout.markedUnderlineSegments(origin: .zero)
    let offsetSegments = fullSelLayout.markedUnderlineSegments(origin: origin)

    // Assert
    #expect(fullSelLayout.markedUnderlineSegments().count == 1)
    #expect(fullSelLayout.markedUnderlineSegments().first?.isSelected == true)
    #expect(trailingSelLayout.markedUnderlineSegments().count == 2)
    #expect(trailingSelLayout.markedUnderlineSegments().last?.isSelected == true)
    #expect(outOfBoundsSelLayout.markedUnderlineSegments().count == 2)
    #expect(emptyMarkedLayout.markedUnderlineSegments().isEmpty)
    let firstZero = try #require(zeroOriginSegments.first)
    let firstOffset = try #require(offsetSegments.first)
    #expect(abs((firstOffset.rect.minX - firstZero.rect.minX) - 12) < 0.001)
    #expect(abs((firstOffset.rect.minY - firstZero.rect.minY) - 34) < 0.001)
  }

  @Test func markedUnderline_MultiParagraphElisionBlocksAndZWJ_StaysAlignedAndCleansUp() {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let fonts = FontSet(size: theme.bodySize)
    let model = EditorModel(markdown: "First\nSecond\nThird")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 2),
      head: TextPosition(paragraph: 2, offset: 2))
    model.setMarked("変換", selected: 0..<2)
    let layout = NoteLayout(width: 300, theme: theme)
    layout.update(model)

    // Act
    let segmentsDuringMultiParaIME = layout.layout(0).markedUnderlineSegments()
    let hiddenMidParagraphHeight = layout.layout(1).height
    model.cancelComposition()
    layout.update(model)
    let segmentsAfterCancel = layout.layout(0).markedUnderlineSegments()
    let restoredMidParagraphHeight = layout.layout(1).height

    let zwjUnits = Array("👨‍👩‍👧‍👦テスト".utf16)
    let zwjLayout = makeMarkedLayout(
      units: zwjUnits,
      marked: MarkedText(paragraph: 0, offset: 0, units: zwjUnits, selected: 0..<11),
      theme: theme,
      fonts: fonts)
    let headingLayout = ParagraphLayout(
      units: Array("見出し変換".utf16),
      content: LineContent("見出し", block: BlockStyle(kind: .heading(level: 1))),
      marked: MarkedText(paragraph: 0, offset: 3, units: Array("変換".utf16), selected: 0..<2),
      width: 300,
      theme: theme,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)
    let narrowWrappedUnits = Array("あいうえおかきくけこさしすせそ".utf16)
    let narrowWrapped = makeMarkedLayout(
      units: narrowWrappedUnits,
      marked: MarkedText(
        paragraph: 0, offset: 0, units: narrowWrappedUnits, selected: 2..<12),
      width: 60,
      theme: theme,
      fonts: fonts)

    // Assert
    #expect(segmentsDuringMultiParaIME.count == 1)
    #expect(hiddenMidParagraphHeight == 0)
    #expect(segmentsAfterCancel.isEmpty)
    #expect(restoredMidParagraphHeight > 0)
    #expect(zwjLayout.markedUnderlineSegments().count == 2)
    #expect(headingLayout.markedUnderlineSegments().count == 1)
    let selectedWrappedCount = narrowWrapped.markedUnderlineSegments().filter(\.isSelected).count
    #expect(selectedWrappedCount >= 2)
  }

  @Test func noteTheme_HeadingLevelsWeightsEmptyPruningAndResetEquality_BehaveConsistently() throws
  {
    // Arrange
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    var styleWithDidSet = HeadingStyle(points: 20, weight: .bold)
    styleWithDidSet.size = .points(-50)
    var styleWithTinyPositive = HeadingStyle(points: 20, weight: .bold)
    styleWithTinyPositive.size = .points(0.2)
    let emptyPruned = base.with(headingStyles: [
      1: HeadingStyle(),
      2: HeadingStyle(points: 22),
      3: HeadingStyle(weight: .light),
    ])
    let nonExistentFontTheme = base.with(
      fontFamily: .some("NonExistentFontFamilyXYZ12345"),
      headingStyles: [1: HeadingStyle(points: 20, weight: .bold)])
    let fonts = FontSet(size: base.bodySize)
    let customColor = CGColor(red: 0.4, green: 0.5, blue: 0.6, alpha: 1)

    // Act
    let defaultSizes = (1...6).map { base.resolvedHeadingSize(for: $0) }
    let outOfRangeLow = base.resolvedHeadingSize(for: 0)
    let outOfRangeNeg = base.resolvedHeadingSize(for: -1)
    let outOfRangeHigh = base.resolvedHeadingSize(for: 7)
    let lightSystemFont = fonts.font(
      size: 16, bold: false, italic: false, mono: false, weight: .light)
    let regularSystemFont = fonts.font(
      size: 16, bold: false, italic: false, mono: false, weight: .regular)
    let semiboldSystemFont = fonts.font(
      size: 16, bold: false, italic: false, mono: false, weight: .semibold)
    let boldSystemFont = fonts.font(
      size: 16, bold: false, italic: false, mono: false, weight: .bold)
    let lightWeightTrait = fontWeightTrait(of: lightSystemFont)
    let regularWeightTrait = fontWeightTrait(of: regularSystemFont)
    let semiboldWeightTrait = fontWeightTrait(of: semiboldSystemFont)
    let boldWeightTrait = fontWeightTrait(of: boldSystemFont)
    let allWeightSizesValid = NoteThemeFontWeight.allCases.allSatisfy { weight in
      CTFontGetSize(fonts.font(size: 16, bold: false, italic: false, mono: false, weight: weight))
        == 16
    }
    let fallbackStyled = ParagraphLayout.styled(
      units: Array("Fallback".utf16),
      content: LineContent("Fallback", block: BlockStyle(kind: .heading(level: 1))),
      marked: nil,
      theme: nonExistentFontTheme,
      fonts: fonts,
      codeHighlighter: nil)
    let fallbackFont = try #require(fontAttribute(in: fallbackStyled.string, at: 0))
    let italicLightStyled = ParagraphLayout.styled(
      units: Array("ItalicBold".utf16),
      content: LineContent(
        "ItalicBold",
        spans: [InlineSpan(0..<6, .italic), InlineSpan(6..<10, .bold)],
        block: BlockStyle(kind: .heading(level: 3))),
      marked: nil,
      theme: emptyPruned,
      fonts: fonts,
      codeHighlighter: nil)
    let italicFont = try #require(fontAttribute(in: italicLightStyled.string, at: 0))
    let boldInLightFont = try #require(fontAttribute(in: italicLightStyled.string, at: 6))

    let quoteReset = base.with(quoteTextColor: customColor).with(quoteTextColor: .some(nil))
    let codeReset = base.with(inlineCodeTextColor: customColor).with(
      inlineCodeTextColor: .some(nil))
    let taskReset = base.with(completedTaskTextColor: customColor).with(
      completedTaskTextColor: .some(nil))
    let markerReset = base.with(listMarkerColor: customColor).with(listMarkerColor: .some(nil))

    // Assert
    #expect(defaultSizes.count == 6)
    #expect(defaultSizes[0] > defaultSizes[1] && defaultSizes[1] > defaultSizes[2])
    #expect(outOfRangeLow == defaultSizes[0])
    #expect(outOfRangeNeg == defaultSizes[0])
    #expect(outOfRangeHigh == defaultSizes[5])
    #expect(styleWithDidSet.size == nil)
    #expect(styleWithTinyPositive.size == .points(1))
    #expect(emptyPruned.headingStyles[1] == nil)
    #expect(emptyPruned.headingStyles[2]?.size == .points(22))
    #expect(emptyPruned.headingStyles[2]?.weight == nil)
    #expect(emptyPruned.headingStyles[3]?.weight == .light)
    #expect(allWeightSizesValid)
    #expect(lightWeightTrait < regularWeightTrait)
    #expect(regularWeightTrait < semiboldWeightTrait)
    #expect(semiboldWeightTrait <= boldWeightTrait)
    #expect(CTFontGetSymbolicTraits(boldSystemFont).contains(.traitBold))
    #expect(!CTFontGetSymbolicTraits(lightSystemFont).contains(.traitBold))
    #expect(CTFontGetSize(fallbackFont) == 20)
    #expect(CTFontGetSymbolicTraits(italicFont).contains(.traitItalic))
    #expect(CTFontGetSymbolicTraits(boldInLightFont).contains(.traitBold))
    #expect(quoteReset.identifier == base.with(quoteTextColor: .some(nil)).identifier)
    #expect(codeReset.identifier == base.with(inlineCodeTextColor: .some(nil)).identifier)
    #expect(taskReset.identifier == base.with(completedTaskTextColor: .some(nil)).identifier)
    #expect(markerReset.identifier == base.with(listMarkerColor: .some(nil)).identifier)
  }

  @Test func noteTheme_ListMarkerBoundsContinuationInsetAndTaskProtection_WorkAsExpected() {
    // Arrange
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let lowScale = base.with(listMarkerScale: 0.1)
    let zeroScale = base.with(listMarkerScale: 0)
    let negativeScale = base.with(listMarkerScale: -2)
    let scaledTheme = base.with(listMarkerScale: 2.0)
    let fonts = FontSet(size: base.bodySize)
    let taskBlock = BlockStyle(kind: .bullet(marker: 0x2D, task: .open))

    let orderedModel = EditorModel(markdown: "100. Item\n\n     Continuation")
    let orderedLayout = NoteLayout(width: 300, theme: scaledTheme)
    orderedLayout.update(orderedModel)

    // Act
    let orderedInset = orderedLayout.layout(0).inset
    let continuationInset = orderedLayout.layout(2).inset
    let baseTaskLayout = ParagraphLayout(
      units: Array("Task".utf16),
      content: LineContent("Task", block: taskBlock),
      marked: nil,
      width: 300,
      theme: base,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)
    let scaledTaskLayout = ParagraphLayout(
      units: Array("Task".utf16),
      content: LineContent("Task", block: taskBlock),
      marked: nil,
      width: 300,
      theme: scaledTheme,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)
    let negParagraphSpacing = base.with(paragraphSpacing: -10)
    let nanParagraphSpacing = base.with(paragraphSpacing: .nan)

    // Assert
    #expect(lowScale.listMarkerScale == 0.5)
    #expect(zeroScale.listMarkerScale == 1.0)
    #expect(negativeScale.listMarkerScale == 1.0)
    #expect(continuationInset == orderedInset)
    #expect(baseTaskLayout.inset == scaledTaskLayout.inset)
    #expect(negParagraphSpacing.paragraphSpacing == 0)
    #expect(nanParagraphSpacing.paragraphSpacing == 0)
  }

  @Test func noteLayout_DirectThemeMutationsAndAppearanceGeneration_DetectEveryWave3Property() {
    // Arrange
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let layout = NoteLayout(width: 400, theme: base)
    let startGen = layout.appearanceGeneration

    // Act
    var t1 = base
    t1.quoteTextColor = CGColor(red: 0.2, green: 0.3, blue: 0.4, alpha: 1)
    let changedQuote = layout.setTheme(t1)

    var t2 = t1
    t2.inlineCodeTextColor = CGColor(red: 0.7, green: 0.2, blue: 0.2, alpha: 1)
    let changedCode = layout.setTheme(t2)

    var t3 = t2
    t3.completedTaskTextColor = CGColor(red: 0.1, green: 0.5, blue: 0.2, alpha: 1)
    let changedTask = layout.setTheme(t3)

    var t4 = t3
    t4.listMarkerScale = 1.5
    let changedScale = layout.setTheme(t4)

    var t5 = t4
    t5.listItemSpacing = 6
    let changedListSpace = layout.setTheme(t5)

    var t6 = t5
    t6.blankLineDisplayMode = .fixed(10)
    let changedBlank = layout.setTheme(t6)

    var t7 = t6
    t7.paragraphSpacing = 8
    let changedParaSpace = layout.setTheme(t7)

    var t8 = t7
    t8.headingStyles = [1: HeadingStyle(points: 24, weight: .bold)]
    let changedHeadings = layout.setTheme(t8)

    let unchangedAgain = layout.setTheme(t8)

    // Assert
    #expect(changedQuote && changedCode && changedTask && changedScale)
    #expect(changedListSpace && changedBlank && changedParaSpace && changedHeadings)
    #expect(!unchangedAgain)
    #expect(layout.appearanceGeneration == startGen + 8)
  }

  @Test func blankLineModes_ConsecutiveBlanksIMEEmptyDocAndBounds_ExpandIndividually() {
    // Arrange
    let model = EditorModel(markdown: "Top\n\n\n\nBottom")
    let compactTheme = NoteTheme.standard(dark: false, bodySize: 15).with(
      blankLineDisplayMode: .compactBetweenBlocks(8))
    let fixedTheme = NoteTheme.standard(dark: false, bodySize: 15).with(
      blankLineDisplayMode: .fixed(8))
    let layout = NoteLayout(width: 400, theme: compactTheme)
    let unupdatedLayout = NoteLayout(width: 400, theme: compactTheme)

    // Act
    let syncBeforeUpdate = unupdatedLayout.syncInteractiveDisplay(for: model)
    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    layout.update(model)
    let h1Unfocused = layout.layout(1).height
    let h2Focused = layout.layout(2).height
    let h3Unfocused = layout.layout(3).height

    model.setMarked("あ", selected: 1..<1)
    layout.update(model)
    let h2CompactIME = layout.layout(2).height
    _ = layout.setTheme(fixedTheme)
    layout.update(model)
    let h2FixedIME = layout.layout(2).height
    model.cancelComposition()

    let emptyDocModel = EditorModel(markdown: "")
    let emptyDocLayout = NoteLayout(width: 400, theme: compactTheme)
    emptyDocLayout.update(emptyDocModel)
    let emptyDocSyncNoOp = emptyDocLayout.syncInteractiveDisplay(for: emptyDocModel)
    let emptyDocCompactHeight = emptyDocLayout.layout(0).height

    let tinyMode = BlankLineDisplayMode.fixed(1).sanitized()
    let hugeMode = BlankLineDisplayMode.compactBetweenBlocks(999).sanitized()
    let zeroMode = BlankLineDisplayMode.fixed(0).sanitized()

    // Assert
    #expect(!syncBeforeUpdate)
    #expect(h1Unfocused == 8)
    #expect(h2Focused > 12)
    #expect(h3Unfocused == 8)
    #expect(h2CompactIME > 12)
    #expect(h2FixedIME > 8)
    #expect(!emptyDocSyncNoOp)
    #expect(emptyDocCompactHeight > 12)
    #expect(tinyMode == .fixed(4))
    #expect(hugeMode == .compactBetweenBlocks(256))
    #expect(zeroMode == .fixed(8))
  }

  @Test
  func syncInteractiveDisplay_IMEMultilineThemeSwitchAndDeleteToEmpty_KeepsHeightIndexAccurate() {
    // Arrange
    let compactTheme = NoteTheme.standard(dark: false, bodySize: 15).with(
      blankLineDisplayMode: .compactBetweenBlocks(8))
    let imeModel = EditorModel(markdown: "First\n\nSecond")
    let imeLayout = NoteLayout(width: 110, theme: compactTheme)
    imeModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    imeLayout.update(imeModel)

    let deleteModel = EditorModel(markdown: "Top\nX\nBottom")
    let deleteLayout = NoteLayout(width: 400, theme: compactTheme)
    deleteModel.setCaret(TextPosition(paragraph: 1, offset: 1))
    deleteLayout.update(deleteModel)

    let modeSwitchModel = EditorModel(markdown: "Top\n\n```swift\nlet a = 1\n```\n\nEnd")
    let modeSwitchLayout = NoteLayout(width: 400, theme: compactTheme)
    modeSwitchModel.setCaret(TextPosition(paragraph: 3, offset: 0))
    modeSwitchLayout.update(modeSwitchModel)

    // Act
    imeModel.setCaret(TextPosition(paragraph: 1, offset: 0))
    imeModel.setMarked("あいうえおかきくけこさしすせそたちつてと", selected: 0..<5)
    imeLayout.update(imeModel)
    let imeIndexSpanBeforeDirectLayout = imeLayout.top(of: 2) - imeLayout.top(of: 1)
    let imeMeasuredHeight = imeLayout.layout(1).height

    deleteModel.deleteBackward()
    deleteLayout.update(deleteModel)
    deleteModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    deleteModel.setBlock { _ in BlockStyle(kind: .heading(level: 1)) }
    deleteLayout.update(deleteModel)
    let deletedBlankSpanAfterBlockEdit = deleteLayout.top(of: 2) - deleteLayout.top(of: 1)

    modeSwitchLayout.codeFenceDisplayMode = .hideWhenInactive
    modeSwitchLayout.update(modeSwitchModel)
    modeSwitchModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    modeSwitchModel.setBlock { _ in BlockStyle(kind: .heading(level: 1)) }
    modeSwitchLayout.update(modeSwitchModel)
    let closeFenceSpanAfterModeSwitch =
      modeSwitchLayout.top(of: 5) - modeSwitchLayout.top(of: 4)

    // Assert
    #expect(imeMeasuredHeight > 28)
    #expect(abs(imeIndexSpanBeforeDirectLayout - imeMeasuredHeight) < 0.01)
    #expect(deletedBlankSpanAfterBlockEdit == 8)
    #expect(closeFenceSpanAfterModeSwitch == BlockMetricsSpec.collapsedCodeFenceHeight)
  }

  @Test func headingFoldModes_BodylessNestedHoverAndNarrowIndicator_HandleEdgeCases() {
    // Arrange
    let model = EditorModel(markdown: "# H1A\n# H1B\n## H2\nBody")
    let layout = NoteLayout(width: 400, theme: .standard(dark: false, bodySize: 15))
    layout.headingFoldControlVisibility = .onHoverOrCollapsed
    layout.update(model)
    let h1aID = model.document.paragraphs[0].id
    let h1bID = model.document.paragraphs[1].id
    let h2ID = model.document.paragraphs[2].id

    // Act
    let bodylessIDs = layout.headingBodyParagraphIDs(forHeadingAt: 0, in: model.document)
    layout.hoveredHeadingParagraphID = h1aID
    let bodylessChevron = layout.headingFoldRect(forParagraph: 0)
    layout.hoveredHeadingParagraphID = h2ID
    let nestedH2Chevron = layout.headingFoldRect(forParagraph: 2)
    let unhoveredH1BChevron = layout.headingFoldRect(forParagraph: 1)

    let narrowLayout = NoteLayout(width: 30, theme: .standard(dark: false, bodySize: 15))
    let longHeadingModel = EditorModel(
      markdown: "# VeryLongHeadingTitleWithoutSpaces\n\nBody")
    narrowLayout.update(longHeadingModel)
    let bodyIDs = narrowLayout.headingBodyParagraphIDs(
      forHeadingAt: 0, in: longHeadingModel.document)
    _ = narrowLayout.setCollapsed(
      true, paragraphIDs: bodyIDs, visible: CGRect(x: 0, y: 0, width: 30, height: 200))
    let narrowIndicator = narrowLayout.headingCollapsedIndicatorRect(forParagraph: 0)

    let genBeforeNoOp = layout.appearanceGeneration
    layout.codeFenceDisplayMode = .alwaysVisible
    let genAfterNoOp = layout.appearanceGeneration
    layout.hoveredHeadingParagraphID = h1bID
    layout.codeFenceDisplayMode = .hideWhenInactive
    let genAfterSwitch = layout.appearanceGeneration

    // Assert
    #expect(bodylessIDs.isEmpty)
    #expect(bodylessChevron == nil)
    #expect(nestedH2Chevron != nil)
    #expect(unhoveredH1BChevron == nil)
    #expect(narrowIndicator == nil)
    #expect(genAfterNoOp == genBeforeNoOp)
    #expect(genAfterSwitch > genBeforeNoOp)
  }

  @Test func codeFenceModes_UnclosedTildeQuotedLanguageToggleMultiJumpAndNarrowDraw_WorkSafely()
    throws
  {
    // Arrange
    let multiBlockSource = """
      Top

      ```swift
      let a = 1
      ```

      ~~~python
      x = 2
      ~~~

      > ```
      > quoted
      > ```

      ```
      ```

      ```
      unclosed
      """
    let model = EditorModel(markdown: multiBlockSource)
    let layout = NoteLayout(width: 360, theme: .standard(dark: false, bodySize: 15))
    layout.codeFenceDisplayMode = .hideWhenInactive
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    layout.update(model)

    // Act
    let swiftOpenInactive = layout.layout(2).height
    let tildeOpenInactive = layout.layout(6).height
    let quotedOpenInactive = layout.layout(10).height
    let emptyFenceOpenInactive = layout.layout(14).height
    let unclosedOpenInactive = layout.layout(17).height

    model.setCaret(TextPosition(paragraph: 3, offset: 0))
    let didEnterBlock1 = layout.syncInteractiveDisplay(for: model)
    let block1CloseActive = layout.layout(4).height

    model.setCaret(TextPosition(paragraph: 11, offset: 0))
    let didJumpToBlock3 = layout.syncInteractiveDisplay(for: model)
    let block1CloseAfterJump = layout.layout(4).height
    let block3CloseActive = layout.layout(12).height

    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 15, offset: 0))
    _ = layout.syncInteractiveDisplay(for: model)
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 0))
    let didShrinkSelectionOut = layout.syncInteractiveDisplay(for: model)
    let block3CloseAfterShrink = layout.layout(12).height

    let langEditModel = EditorModel(markdown: "Intro\n\n```\nbody\n```")
    let langLayout = NoteLayout(width: 360, theme: .standard(dark: false, bodySize: 15))
    langLayout.codeFenceDisplayMode = .hideWhenInactive
    langEditModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    langLayout.update(langEditModel)
    let hiddenHeightBeforeLang = langLayout.layout(2).height
    langEditModel.setCaret(TextPosition(paragraph: 2, offset: 0))
    langEditModel.insert("rust")
    langEditModel.setCaret(TextPosition(paragraph: 0, offset: 0))
    langLayout.update(langEditModel)
    let labelHeightAfterLang = langLayout.layout(2).height

    let narrowLayout = NoteLayout(width: 8, theme: .standard(dark: false, bodySize: 15))
    narrowLayout.codeFenceDisplayMode = .hideWhenInactive
    narrowLayout.update(langEditModel)
    let context = try #require(
      CGContext(
        data: nil, width: 32, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    narrowLayout.draw(in: context, rect: CGRect(x: 0, y: 0, width: 32, height: 120))
    let renderedImage = context.makeImage()

    // Assert
    #expect(swiftOpenInactive > BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(tildeOpenInactive > BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(quotedOpenInactive == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(emptyFenceOpenInactive == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(unclosedOpenInactive == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(didEnterBlock1)
    #expect(block1CloseActive > BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(didJumpToBlock3)
    #expect(block1CloseAfterJump == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(block3CloseActive > BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(didShrinkSelectionOut)
    #expect(block3CloseAfterShrink == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(hiddenHeightBeforeLang == BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(labelHeightAfterLang > BlockMetricsSpec.collapsedCodeFenceHeight)
    #expect(renderedImage != nil)
  }

  // MARK: - Private methods

  private func makeMarkedLayout(
    units: [UInt16],
    marked: MarkedText,
    width: CGFloat = 400,
    theme: NoteTheme,
    fonts: FontSet
  ) -> ParagraphLayout {
    ParagraphLayout(
      units: units,
      content: LineContent(""),
      marked: marked,
      width: width,
      theme: theme,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)
  }

  private func fontAttribute(in attributed: NSAttributedString, at location: Int) -> CTFont? {
    let key = kCTFontAttributeName as NSAttributedString.Key
    guard let raw = attributed.attribute(key, at: location, effectiveRange: nil) else {
      return nil
    }
    let cfObject = raw as AnyObject
    guard CFGetTypeID(cfObject) == CTFontGetTypeID() else { return nil }
    return unsafeDowncast(cfObject, to: CTFont.self)
  }

  private func fontWeightTrait(of font: CTFont) -> CGFloat {
    let traits = CTFontCopyTraits(font) as NSDictionary
    return (traits[kCTFontWeightTrait as NSString] as? NSNumber).map { CGFloat($0.doubleValue) }
      ?? 0
  }
}
