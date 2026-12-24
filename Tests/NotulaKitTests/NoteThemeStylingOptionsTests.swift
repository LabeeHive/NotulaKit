import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import NotulaKit

struct NoteThemeStylingOptionsTests {
  // MARK: - Tests

  @Test func headingStyles_CustomPointsScaleAndWeight_AppliesPerLevelAndSanitizes() throws {
    // Arrange
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let themed = base.with(headingStyles: [
      0: HeadingStyle(points: 40, weight: .bold),
      1: HeadingStyle(points: 20, weight: .semibold),
      2: HeadingStyle(scale: 1.2, weight: .medium),
      3: HeadingStyle(points: 16, weight: .regular),
      7: HeadingStyle(points: 10, weight: .light),
    ])
    let fonts = FontSet(size: themed.bodySize)

    // Act
    let h1Spec = BlockMetricsSpec(block: BlockStyle(kind: .heading(level: 1)), theme: themed)
    let h2Spec = BlockMetricsSpec(block: BlockStyle(kind: .heading(level: 2)), theme: themed)
    let h3Spec = BlockMetricsSpec(block: BlockStyle(kind: .heading(level: 3)), theme: themed)
    let h4Spec = BlockMetricsSpec(block: BlockStyle(kind: .heading(level: 4)), theme: themed)
    let h1Styled = ParagraphLayout.styled(
      units: Array("Title".utf16),
      content: LineContent("Title", block: BlockStyle(kind: .heading(level: 1))),
      marked: nil,
      theme: themed,
      fonts: fonts,
      codeHighlighter: nil)
    let h1Font = try #require(fontAttribute(in: h1Styled.string, at: 0))
    let h3Styled = ParagraphLayout.styled(
      units: Array("Sub".utf16),
      content: LineContent("Sub", block: BlockStyle(kind: .heading(level: 3))),
      marked: nil,
      theme: themed,
      fonts: fonts,
      codeHighlighter: nil)
    let h3Font = try #require(fontAttribute(in: h3Styled.string, at: 0))

    // Assert
    #expect(themed.headingStyles[0] == nil)
    #expect(themed.headingStyles[7] == nil)
    #expect(h1Spec.fontSize == 20)
    #expect(h1Spec.fontWeight == .semibold)
    #expect(h2Spec.fontSize == 18)
    #expect(h2Spec.fontWeight == .medium)
    #expect(h3Spec.fontSize == 16)
    #expect(h3Spec.fontWeight == .regular)
    #expect(!h3Spec.isBold)
    #expect(h4Spec.fontSize == 15 * 1.08)
    #expect(h4Spec.isBold)
    #expect(CTFontGetSize(h1Font) == 20)
    #expect(CTFontGetSize(h3Font) == 16)
    #expect(!CTFontGetSymbolicTraits(h3Font).contains(.traitBold))
  }

  @Test func showsLinkUnderline_WhenDisabled_OmitsUnderlineAttributeWhileKeepingLinkColor() throws {
    // Arrange
    let defaultTheme = NoteTheme.standard(dark: false, bodySize: 15)
    let noUnderlineTheme = defaultTheme.with(showsLinkUnderline: false)
    let fonts = FontSet(size: defaultTheme.bodySize)
    let content = LineContent(
      "Link",
      spans: [InlineSpan(0..<4, .link("https://example.com"))])

    // Act
    let defaultStyled = ParagraphLayout.styled(
      units: content.text, content: content, marked: nil, theme: defaultTheme, fonts: fonts,
      codeHighlighter: nil)
    let noUnderlineStyled = ParagraphLayout.styled(
      units: content.text, content: content, marked: nil, theme: noUnderlineTheme, fonts: fonts,
      codeHighlighter: nil)
    let defaultUnderline = defaultStyled.string.attribute(
      kCTUnderlineStyleAttributeName as NSAttributedString.Key, at: 0, effectiveRange: nil)
    let disabledUnderline = noUnderlineStyled.string.attribute(
      kCTUnderlineStyleAttributeName as NSAttributedString.Key, at: 0, effectiveRange: nil)
    let disabledColor = try #require(colorAttribute(in: noUnderlineStyled.string, at: 0))

    // Assert
    #expect(defaultUnderline != nil)
    #expect(disabledUnderline == nil)
    #expect(disabledColor == noUnderlineTheme.linkColor)
  }

  @Test func quoteTextColor_WhenSpecified_AppliesOnlyToQuotedBlocksAndCanReset() {
    // Arrange
    let customQuoteColor = CGColor(red: 0.3, green: 0.4, blue: 0.5, alpha: 1)
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let themed = base.with(quoteTextColor: customQuoteColor)
    let reset = themed.with(quoteTextColor: .some(nil))

    // Act
    let plainSpec = BlockMetricsSpec(block: BlockStyle(kind: .paragraph, quote: 0), theme: themed)
    let quoteSpec = BlockMetricsSpec(block: BlockStyle(kind: .paragraph, quote: 1), theme: themed)
    let resetQuoteSpec = BlockMetricsSpec(
      block: BlockStyle(kind: .paragraph, quote: 1), theme: reset)

    // Assert
    #expect(plainSpec.textColor == themed.textColor)
    #expect(quoteSpec.textColor == customQuoteColor)
    #expect(resetQuoteSpec.textColor == reset.textColor)
  }

  @Test func inlineCodeTextColor_WhenSpecified_AppliesToCodeSpansWithoutOverridingLinks() throws {
    // Arrange
    let customCodeColor = CGColor(red: 0.8, green: 0.2, blue: 0.3, alpha: 1)
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let themed = base.with(inlineCodeTextColor: customCodeColor)
    let fonts = FontSet(size: themed.bodySize)
    let content = LineContent(
      "code link",
      spans: [
        InlineSpan(0..<4, .code),
        InlineSpan(5..<9, .code),
        InlineSpan(5..<9, .link("https://example.com")),
      ])

    // Act
    let defaultStyled = ParagraphLayout.styled(
      units: content.text, content: content, marked: nil, theme: base, fonts: fonts,
      codeHighlighter: nil)
    let themedStyled = ParagraphLayout.styled(
      units: content.text, content: content, marked: nil, theme: themed, fonts: fonts,
      codeHighlighter: nil)
    let defaultCodeColor = try #require(colorAttribute(in: defaultStyled.string, at: 0))
    let themedCodeColor = try #require(colorAttribute(in: themedStyled.string, at: 0))
    let themedLinkedCodeColor = try #require(colorAttribute(in: themedStyled.string, at: 5))

    // Assert
    #expect(defaultCodeColor == base.textColor)
    #expect(themedCodeColor == customCodeColor)
    #expect(themedLinkedCodeColor == themed.linkColor)
  }

  @Test func completedTaskTextColor_WhenSpecified_SeparatesFromSecondaryColor() {
    // Arrange
    let completedColor = CGColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1)
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let themed = base.with(completedTaskTextColor: completedColor)

    // Act
    let defaultDoneSpec = BlockMetricsSpec(
      block: BlockStyle(kind: .bullet(marker: 0x2D, task: .done)), theme: base)
    let themedDoneSpec = BlockMetricsSpec(
      block: BlockStyle(kind: .bullet(marker: 0x2D, task: .done)), theme: themed)
    let themedOpenSpec = BlockMetricsSpec(
      block: BlockStyle(kind: .bullet(marker: 0x2D, task: .open)), theme: themed)
    let themedH6Spec = BlockMetricsSpec(block: BlockStyle(kind: .heading(level: 6)), theme: themed)

    // Assert
    #expect(defaultDoneSpec.textColor == base.secondaryColor)
    #expect(themedDoneSpec.textColor == completedColor)
    #expect(themedOpenSpec.textColor == themed.textColor)
    #expect(themedH6Spec.textColor == themed.secondaryColor)
  }

  @Test func listMarkerOptions_ScaleColorAndItemSpacing_ApplyAndSanitize() {
    // Arrange
    let markerColor = CGColor(red: 0.9, green: 0.4, blue: 0.1, alpha: 1)
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let themed = base.with(
      listMarkerScale: 1.8, listMarkerColor: markerColor, listItemSpacing: 8)
    let clamped = base.with(listMarkerScale: 10, listItemSpacing: -5)
    let fonts = FontSet(size: themed.bodySize)
    let bulletBlock = BlockStyle(kind: .bullet(marker: 0x2D, task: nil))
    let orderedBlock = BlockStyle(kind: .ordered(number: 123, delimiter: 0x2E, task: nil))

    // Act
    let baseLayout = ParagraphLayout(
      units: Array("Item".utf16),
      content: LineContent("Item", block: bulletBlock),
      marked: nil,
      width: 300,
      theme: base,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)
    let themedLayout = ParagraphLayout(
      units: Array("Item".utf16),
      content: LineContent("Item", block: bulletBlock),
      marked: nil,
      width: 300,
      theme: themed,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)
    let baseOrderedInset = ParagraphLayout.listItemInset(
      for: orderedBlock, displayNumber: 123, theme: base, fonts: fonts)
    let themedOrderedInset = ParagraphLayout.listItemInset(
      for: orderedBlock, displayNumber: 123, theme: themed, fonts: fonts)

    // Assert
    #expect(clamped.listMarkerScale == 3.0)
    #expect(clamped.listItemSpacing == 0)
    #expect(themedLayout.height == baseLayout.height + 8)
    #expect(themedOrderedInset > baseOrderedInset)
    #expect(themed.identifier != base.identifier)
  }

  @Test func listMarker_CustomColorAndLargeScale_AppliesColorAndAvoidsTextOverlap() throws {
    // Arrange
    let markerColor = CGColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 1)
    let theme = NoteTheme.standard(dark: false, bodySize: 15).with(
      listMarkerScale: 3.0, listMarkerColor: markerColor)
    let fonts = FontSet(size: theme.bodySize)
    let block = BlockStyle(kind: .bullet(marker: 0x2D, task: nil))

    // Act
    let layout = ParagraphLayout(
      units: Array("Item".utf16),
      content: LineContent("Item", block: block),
      marked: nil,
      width: 300,
      theme: theme,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)
    guard case .marker(let markerLine, let markerX) = layout.decoration else {
      Issue.record("Expected marker decoration")
      return
    }
    let markerWidth = CGFloat(CTLineGetTypographicBounds(markerLine, nil, nil, nil))
    let resolvedMarkerColor = try #require(lineForegroundColor(in: markerLine))

    // Assert
    #expect(resolvedMarkerColor == markerColor)
    #expect(markerX >= 0)
    #expect(markerX + markerWidth <= layout.inset)
  }

  @Test func customFontHeadingWeights_HelveticaNeueAndGeorgia_ResolvesDistinctWeights() throws {
    // Arrange
    let helveticaTheme = NoteTheme.standard(dark: false, bodySize: 15).with(
      fontFamily: .some("Helvetica Neue"),
      headingStyles: [
        1: HeadingStyle(points: 22, weight: .bold),
        2: HeadingStyle(points: 22, weight: .medium),
        3: HeadingStyle(points: 22, weight: .light),
      ])
    let georgiaTheme = NoteTheme.editorial(dark: false, bodySize: 15).with(
      headingStyles: [1: HeadingStyle(points: 20, weight: .semibold)])
    let helveticaFonts = FontSet(size: helveticaTheme.bodySize)
    let georgiaFonts = FontSet(size: georgiaTheme.bodySize)

    // Act
    let h1Styled = ParagraphLayout.styled(
      units: Array("Title".utf16),
      content: LineContent("Title", block: BlockStyle(kind: .heading(level: 1))),
      marked: nil, theme: helveticaTheme, fonts: helveticaFonts, codeHighlighter: nil)
    let h2Styled = ParagraphLayout.styled(
      units: Array("Title".utf16),
      content: LineContent("Title", block: BlockStyle(kind: .heading(level: 2))),
      marked: nil, theme: helveticaTheme, fonts: helveticaFonts, codeHighlighter: nil)
    let h3Styled = ParagraphLayout.styled(
      units: Array("Title".utf16),
      content: LineContent("Title", block: BlockStyle(kind: .heading(level: 3))),
      marked: nil, theme: helveticaTheme, fonts: helveticaFonts, codeHighlighter: nil)
    let georgiaStyled = ParagraphLayout.styled(
      units: Array("Title".utf16),
      content: LineContent("Title", block: BlockStyle(kind: .heading(level: 1))),
      marked: nil, theme: georgiaTheme, fonts: georgiaFonts, codeHighlighter: nil)

    let h1Font = try #require(fontAttribute(in: h1Styled.string, at: 0))
    let h2Font = try #require(fontAttribute(in: h2Styled.string, at: 0))
    let h3Font = try #require(fontAttribute(in: h3Styled.string, at: 0))
    let georgiaFont = try #require(fontAttribute(in: georgiaStyled.string, at: 0))

    // Assert
    #expect(
      CTFontCopyPostScriptName(h1Font) as String != CTFontCopyPostScriptName(h3Font) as String)
    #expect(
      CTFontCopyPostScriptName(h1Font) as String != CTFontCopyPostScriptName(h2Font) as String)
    #expect(CTFontGetSymbolicTraits(georgiaFont).contains(.traitBold))
  }

  @Test func quoteColorPrecedence_WithHeadingsTasksCodeAndLinks_PreservesSpecificColors() throws {
    // Arrange
    let quoteColor = CGColor(red: 0.3, green: 0.4, blue: 0.5, alpha: 1)
    let codeColor = CGColor(red: 0.8, green: 0.2, blue: 0.3, alpha: 1)
    let doneColor = CGColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1)
    let theme = NoteTheme.standard(dark: false, bodySize: 15).with(
      quoteTextColor: quoteColor,
      inlineCodeTextColor: codeColor,
      completedTaskTextColor: doneColor)
    let fonts = FontSet(size: theme.bodySize)
    let quotedInline = LineContent(
      "text code link",
      spans: [
        InlineSpan(5..<9, .code),
        InlineSpan(10..<14, .link("https://example.com")),
      ],
      block: BlockStyle(kind: .paragraph, quote: 1))

    // Act
    let h1InQuote = BlockMetricsSpec(
      block: BlockStyle(kind: .heading(level: 1), quote: 1), theme: theme)
    let h6InQuote = BlockMetricsSpec(
      block: BlockStyle(kind: .heading(level: 6), quote: 1), theme: theme)
    let doneInQuote = BlockMetricsSpec(
      block: BlockStyle(kind: .bullet(marker: 0x2D, task: .done), quote: 1), theme: theme)
    let styled = ParagraphLayout.styled(
      units: quotedInline.text, content: quotedInline, marked: nil, theme: theme, fonts: fonts,
      codeHighlighter: nil)
    let plainColor = try #require(colorAttribute(in: styled.string, at: 0))
    let inlineCodeColor = try #require(colorAttribute(in: styled.string, at: 5))
    let inlineLinkColor = try #require(colorAttribute(in: styled.string, at: 10))

    // Assert
    #expect(h1InQuote.textColor == quoteColor)
    #expect(h6InQuote.textColor == theme.secondaryColor)
    #expect(doneInQuote.textColor == doneColor)
    #expect(plainColor == quoteColor)
    #expect(inlineCodeColor == codeColor)
    #expect(inlineLinkColor == theme.linkColor)
  }

  @Test func themeSanitization_NonFiniteNegativeAndExtremeValues_ClampsSafely() {
    // Arrange
    let base = NoteTheme.standard(dark: false, bodySize: 512)
    let nanHeading = HeadingSize.scale(.nan)
    let negativeHeading = HeadingSize.points(-10)

    // Act
    let sanitizedTheme = base.with(
      listMarkerScale: .nan,
      listItemSpacing: .infinity,
      blankLineDisplayMode: .fixed(.nan),
      paragraphSpacing: 999)
    let resolvedNaN = nanHeading.resolvedPoints(bodySize: .nan, fallbackScale: .nan)
    let resolvedNegative = negativeHeading.resolvedPoints(bodySize: -5, fallbackScale: 0)
    let resolvedMaxDefaultHeading = base.resolvedHeadingSize(for: 1)

    // Assert
    #expect(sanitizedTheme.listMarkerScale == 1.0)
    #expect(sanitizedTheme.listItemSpacing == 0)
    #expect(sanitizedTheme.blankLineDisplayMode == .fixed(8))
    #expect(sanitizedTheme.paragraphSpacing == 128)
    #expect(resolvedNaN.isFinite && resolvedNaN >= 1 && resolvedNaN <= 512)
    #expect(resolvedNegative.isFinite && resolvedNegative >= 1 && resolvedNegative <= 512)
    #expect(resolvedMaxDefaultHeading == 512)
  }

  @Test func noteLayoutSetTheme_OnDirectMutationAndWithOverrides_DetectsChanges() {
    // Arrange
    let base = NoteTheme.standard(dark: false, bodySize: 15)
    let layout = NoteLayout(width: 400, theme: base)
    var mutated = base
    mutated.showsLinkUnderline = false

    // Act
    let didChangeOnIdentical = layout.setTheme(base)
    let didChangeOnDirectMutation = layout.setTheme(mutated)
    let didChangeOnSameMutated = layout.setTheme(mutated)

    // Assert
    #expect(!didChangeOnIdentical)
    #expect(didChangeOnDirectMutation)
    #expect(!didChangeOnSameMutated)
  }

  // MARK: - Private methods

  private func fontAttribute(in attributed: NSAttributedString, at location: Int) -> CTFont? {
    let key = kCTFontAttributeName as NSAttributedString.Key
    guard let raw = attributed.attribute(key, at: location, effectiveRange: nil) else {
      return nil
    }
    let cfObject = raw as AnyObject
    guard CFGetTypeID(cfObject) == CTFontGetTypeID() else { return nil }
    return unsafeDowncast(cfObject, to: CTFont.self)
  }

  private func colorAttribute(in attributed: NSAttributedString, at location: Int) -> CGColor? {
    let key = kCTForegroundColorAttributeName as NSAttributedString.Key
    guard let raw = attributed.attribute(key, at: location, effectiveRange: nil) else {
      return nil
    }
    let cfObject = raw as AnyObject
    guard CFGetTypeID(cfObject) == CGColor.typeID else { return nil }
    return unsafeDowncast(cfObject, to: CGColor.self)
  }

  private func lineForegroundColor(in line: CTLine) -> CGColor? {
    let runs = CTLineGetGlyphRuns(line) as [AnyObject]
    guard let firstRun = runs.first, CFGetTypeID(firstRun) == CTRunGetTypeID() else { return nil }
    let run = unsafeDowncast(firstRun, to: CTRun.self)
    let attributes = CTRunGetAttributes(run) as NSDictionary
    guard let raw = attributes[kCTForegroundColorAttributeName as NSString] else { return nil }
    let cfObject = raw as AnyObject
    guard CFGetTypeID(cfObject) == CGColor.typeID else { return nil }
    return unsafeDowncast(cfObject, to: CGColor.self)
  }
}
