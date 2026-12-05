import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import NotulaKit

struct NoteThemeTests {
  @Test func standard_Defaults_PreservesLegacyPropertiesAndIdentifiers() {
    // Arrange
    let light = NoteTheme.standard(dark: false)
    let dark = NoteTheme.standard(dark: true)

    // Act
    let legacy = NoteTheme(
      identifier: 42, bodySize: 13, textColor: light.textColor,
      secondaryColor: light.secondaryColor, linkColor: light.linkColor,
      accentColor: light.accentColor, codeBackground: light.codeBackground,
      quoteBar: light.quoteBar, selection: light.selection,
      markedUnderline: light.markedUnderline)

    // Assert
    #expect(light.identifier == 1)
    #expect(dark.identifier == 2)
    #expect(!light.isDark)
    #expect(dark.isDark)
    #expect(light.bodySize == 13)
    #expect(light.fontFamily == nil)
    #expect(light.monospaceFontFamily == nil)
    #expect(light.lineHeightMultiplier == 1.0)
    #expect(legacy.identifier == 42)
    #expect(legacy.fontFamily == nil)
    #expect(legacy.monospaceFontFamily == nil)
    #expect(legacy.lineHeightMultiplier == 1.0)
  }

  @Test func editorial_Presets_ConfigureSerifTypographyAndDistinctIdentifiers() {
    // Arrange
    let standardLight = NoteTheme.standard(dark: false)
    let standardDark = NoteTheme.standard(dark: true)

    // Act
    let editorialLight = NoteTheme.editorial(dark: false)
    let editorialDark = NoteTheme.editorial(dark: true)

    // Assert
    #expect(editorialLight.bodySize == 15)
    #expect(editorialDark.bodySize == 15)
    #expect(editorialLight.fontFamily == "Georgia")
    #expect(editorialDark.fontFamily == "Georgia")
    #expect(editorialLight.lineHeightMultiplier > 1.0)
    #expect(editorialDark.lineHeightMultiplier > 1.0)
    #expect(!editorialLight.isDark)
    #expect(editorialDark.isDark)
    #expect(
      Set([
        standardLight.identifier, standardDark.identifier, editorialLight.identifier,
        editorialDark.identifier,
      ]).count == 4)
  }

  @Test func monospaced_Presets_ConfigureMonospaceTypographyAndDistinctIdentifiers() {
    // Arrange
    let standardLight = NoteTheme.standard(dark: false)
    let editorialLight = NoteTheme.editorial(dark: false)

    // Act
    let monoLight = NoteTheme.monospaced(dark: false)
    let monoDark = NoteTheme.monospaced(dark: true)

    // Assert
    #expect(monoLight.bodySize == 13)
    #expect(monoDark.bodySize == 13)
    #expect(monoLight.fontFamily == "Menlo")
    #expect(monoLight.monospaceFontFamily == "Menlo")
    #expect(monoDark.fontFamily == "Menlo")
    #expect(monoDark.monospaceFontFamily == "Menlo")
    #expect(!monoLight.isDark)
    #expect(monoDark.isDark)
    #expect(
      Set([
        standardLight.identifier, editorialLight.identifier, monoLight.identifier,
        monoDark.identifier,
      ]).count == 4)
  }

  @Test func with_Overrides_UpdatesPropertiesAndDeterministicIdentifier() {
    // Arrange
    let base = NoteTheme.standard(dark: false)
    let red = CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
    let green = CGColor(red: 0.1, green: 0.7, blue: 0.2, alpha: 1)
    let blue = CGColor(red: 0.1, green: 0.2, blue: 0.9, alpha: 1)

    // Act
    let unchanged = base.with()
    let resized = base.with(bodySize: 16)
    let resizedAgain = base.with(bodySize: 16)
    let serif = base.with(fontFamily: "Georgia")
    let clearedSerif = serif.with(fontFamily: .some(nil))
    let customMono = base.with(monospaceFontFamily: "Courier New")
    let airy = base.with(lineHeightMultiplier: 1.5)
    let recolored = base.with(
      textColor: red, secondaryColor: green, linkColor: blue, accentColor: red,
      codeBackground: green, highlightBackground: blue, quoteBar: red)

    // Assert
    #expect(unchanged.identifier == base.identifier)
    #expect(resized.bodySize == 16)
    #expect(resized.identifier != base.identifier)
    #expect(resized.identifier == resizedAgain.identifier)
    #expect(serif.fontFamily == "Georgia")
    #expect(serif.identifier != base.identifier)
    #expect(clearedSerif.fontFamily == nil)
    #expect(clearedSerif.identifier != serif.identifier)
    #expect(customMono.monospaceFontFamily == "Courier New")
    #expect(customMono.identifier != base.identifier)
    #expect(airy.lineHeightMultiplier == 1.5)
    #expect(airy.identifier != base.identifier)
    #expect(recolored.textColor == red)
    #expect(recolored.secondaryColor == green)
    #expect(recolored.linkColor == blue)
    #expect(recolored.accentColor == red)
    #expect(recolored.codeBackground == green)
    #expect(recolored.highlightBackground == blue)
    #expect(recolored.quoteBar == red)
    #expect(recolored.identifier != base.identifier)
  }

  @Test func paragraphLayout_LineHeightMultiplier_ScalesHeightAndUpdatesCache() {
    // Arrange
    let model = EditorModel(markdown: "First line of sample text\nSecond line of sample text")
    let standard = NoteTheme.standard(dark: false)
    let compact = standard.with(lineHeightMultiplier: 0.8)
    let relaxed = standard.with(lineHeightMultiplier: 1.5)
    let layout = NoteLayout(width: 400, theme: standard)
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let standardHeight = layout.layout(0).height

    // Act
    layout.setTheme(relaxed)
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let relaxedHeight = layout.layout(0).height

    layout.setTheme(compact)
    layout.update(model)
    layout.prepare(visible: CGRect(x: 0, y: 0, width: 400, height: 400))
    let compactHeight = layout.layout(0).height

    // Assert
    #expect(relaxedHeight > standardHeight)
    #expect(compactHeight < standardHeight)
  }

  @Test func paragraphLayout_CustomFonts_AppliesFamilyTraitsAndMonospace() throws {
    // Arrange
    let model = EditorModel(markdown: "plain **bold** *italic* `code`")
    let paragraph = model.document.paragraphs[0]
    let theme = NoteTheme.standard(dark: false).with(
      fontFamily: "Georgia", monospaceFontFamily: "Courier New")
    let fonts = FontSet(size: theme.bodySize)

    // Act
    let styled = ParagraphLayout.styled(
      units: paragraph.content.text, content: paragraph.content, marked: nil, theme: theme,
      fonts: fonts, codeHighlighter: nil)
    let plainFont = try #require(fontAttribute(in: styled.string, at: 0))
    let boldRange = (styled.string.string as NSString).range(of: "bold")
    let boldFont = try #require(fontAttribute(in: styled.string, at: boldRange.location))
    let italicRange = (styled.string.string as NSString).range(of: "italic")
    let italicFont = try #require(fontAttribute(in: styled.string, at: italicRange.location))
    let codeRange = (styled.string.string as NSString).range(of: "code")
    let codeFont = try #require(fontAttribute(in: styled.string, at: codeRange.location))

    // Assert
    #expect((CTFontCopyFamilyName(plainFont) as String) == "Georgia")
    #expect(CTFontGetSymbolicTraits(boldFont).contains(.traitBold))
    #expect(CTFontGetSymbolicTraits(italicFont).contains(.traitItalic))
    #expect((CTFontCopyFamilyName(codeFont) as String) == "Courier New")
  }

  @Test func paragraphLayout_NonExistentFontFamily_FallsBackSafelyToSystemFont() throws {
    // Arrange
    let model = EditorModel(markdown: "Fallback body and `code`")
    let paragraph = model.document.paragraphs[0]
    let standard = NoteTheme.standard(dark: false)
    let missing = standard.with(
      fontFamily: "NotulaMissingFontFamily_99999",
      monospaceFontFamily: "NotulaMissingMonoFamily_99999")
    let standardFonts = FontSet(size: standard.bodySize)
    let missingFonts = FontSet(size: missing.bodySize)

    // Act
    let standardStyled = ParagraphLayout.styled(
      units: paragraph.content.text, content: paragraph.content, marked: nil, theme: standard,
      fonts: standardFonts, codeHighlighter: nil)
    let missingStyled = ParagraphLayout.styled(
      units: paragraph.content.text, content: paragraph.content, marked: nil, theme: missing,
      fonts: missingFonts, codeHighlighter: nil)
    let standardLayout = NoteLayout(width: 400, theme: standard)
    standardLayout.update(model)
    let missingLayout = NoteLayout(width: 400, theme: missing)
    missingLayout.update(model)

    let standardBodyFont = try #require(fontAttribute(in: standardStyled.string, at: 0))
    let missingBodyFont = try #require(fontAttribute(in: missingStyled.string, at: 0))
    let codeLocation = (standardStyled.string.string as NSString).range(of: "code").location
    let standardCodeFont = try #require(fontAttribute(in: standardStyled.string, at: codeLocation))
    let missingCodeFont = try #require(fontAttribute(in: missingStyled.string, at: codeLocation))

    // Assert
    #expect(
      (CTFontCopyPostScriptName(missingBodyFont) as String)
        == (CTFontCopyPostScriptName(standardBodyFont) as String))
    #expect(
      (CTFontCopyPostScriptName(missingCodeFont) as String)
        == (CTFontCopyPostScriptName(standardCodeFont) as String))
    #expect(missingLayout.layout(0).height == standardLayout.layout(0).height)
  }

  @Test func fontSet_ConcurrentLookupAndLineMetrics_ReturnsConsistentCachedFonts() async {
    // Arrange
    struct FontSnapshot: Sendable {
      let systemName: String
      let monoName: String
      let wideHeight: CGFloat
      let isMissingNil: Bool
    }
    let iterations = 32

    // Act
    let results = await withTaskGroup(of: FontSnapshot.self) { group in
      for index in 0..<iterations {
        group.addTask {
          let fonts = FontSet(size: 15)
          let system = fonts.font(
            size: 15, bold: index.isMultiple(of: 2), italic: false, mono: false)
          let mono = fonts.font(size: 15, bold: false, italic: false, mono: true)
          let metrics = fonts.lineMetrics(size: 15, bold: false, mono: false, gap: 0.25)
          let missing = fonts.customFont(
            family: "NotulaConcurrentMissing_99999", size: 15, bold: false, italic: false)
          return FontSnapshot(
            systemName: CTFontCopyPostScriptName(system) as String,
            monoName: CTFontCopyPostScriptName(mono) as String,
            wideHeight: metrics.wide,
            isMissingNil: missing == nil
          )
        }
      }
      var collected: [FontSnapshot] = []
      for await item in group { collected.append(item) }
      return collected
    }

    // Assert
    #expect(results.count == iterations)
    let monoNames = Set(results.map(\.monoName))
    let wideHeights = Set(results.map(\.wideHeight))
    #expect(monoNames.count == 1)
    #expect(wideHeights.count == 1)
    #expect(results.allSatisfy { $0.isMissingNil })
  }

  @Test func didSet_InvalidBodySizeAndLineHeightMultiplier_ClampsAndFallsBackSafely() {
    // Arrange
    var theme = NoteTheme.standard(dark: false)

    // Act
    theme.bodySize = .nan
    let nanBody = theme.bodySize
    theme.bodySize = .infinity
    let infBody = theme.bodySize
    theme.bodySize = -.infinity
    let negInfBody = theme.bodySize
    theme.bodySize = 0
    let zeroBody = theme.bodySize
    theme.bodySize = -10
    let negativeBody = theme.bodySize
    theme.bodySize = 0.1
    let tinyBody = theme.bodySize
    theme.bodySize = 1000
    let hugeBody = theme.bodySize

    theme.lineHeightMultiplier = .nan
    let nanLine = theme.lineHeightMultiplier
    theme.lineHeightMultiplier = .infinity
    let infLine = theme.lineHeightMultiplier
    theme.lineHeightMultiplier = -.infinity
    let negInfLine = theme.lineHeightMultiplier
    theme.lineHeightMultiplier = 0
    let zeroLine = theme.lineHeightMultiplier
    theme.lineHeightMultiplier = -2
    let negativeLine = theme.lineHeightMultiplier
    theme.lineHeightMultiplier = 0.1
    let tinyLine = theme.lineHeightMultiplier
    theme.lineHeightMultiplier = 100
    let hugeLine = theme.lineHeightMultiplier

    // Assert
    #expect(nanBody == 14)
    #expect(infBody == 14)
    #expect(negInfBody == 14)
    #expect(zeroBody == 14)
    #expect(negativeBody == 14)
    #expect(tinyBody == 1)
    #expect(hugeBody == 512)
    #expect(nanLine == 1.0)
    #expect(infLine == 1.0)
    #expect(negInfLine == 1.0)
    #expect(zeroLine == 1.0)
    #expect(negativeLine == 1.0)
    #expect(tinyLine == 0.5)
    #expect(hugeLine == 8.0)
  }

  @Test func with_InvalidPaddingAndMaximumTextWidth_NormalizesWithinSafeBounds() {
    // Arrange
    let base = NoteTheme.standard(dark: false)

    // Act
    let nanTheme = base.with(
      horizontalPadding: .nan, verticalPadding: .nan, maximumTextWidth: .some(.nan))
    let infTheme = base.with(
      horizontalPadding: .infinity, verticalPadding: -.infinity,
      maximumTextWidth: .some(.infinity))
    let negativeTheme = base.with(
      horizontalPadding: -20, verticalPadding: -5, maximumTextWidth: .some(-10))
    let zeroTheme = base.with(
      horizontalPadding: 0, verticalPadding: 0, maximumTextWidth: .some(0))
    let hugeTheme = base.with(
      horizontalPadding: 10_000, verticalPadding: 10_000, maximumTextWidth: .some(1_000_000))

    // Assert
    #expect(nanTheme.horizontalPadding == 0)
    #expect(nanTheme.verticalPadding == 0)
    #expect(nanTheme.maximumTextWidth == 40)
    #expect(infTheme.horizontalPadding == 0)
    #expect(infTheme.verticalPadding == 0)
    #expect(infTheme.maximumTextWidth == 40)
    #expect(negativeTheme.horizontalPadding == 0)
    #expect(negativeTheme.verticalPadding == 0)
    #expect(negativeTheme.maximumTextWidth == 40)
    #expect(zeroTheme.horizontalPadding == 0)
    #expect(zeroTheme.verticalPadding == 0)
    #expect(zeroTheme.maximumTextWidth == 40)
    #expect(hugeTheme.horizontalPadding == 1024)
    #expect(hugeTheme.verticalPadding == 1024)
    #expect(hugeTheme.maximumTextWidth == 100_000)
  }

  private func fontAttribute(in attributed: NSAttributedString, at location: Int) -> CTFont? {
    let fontKey = kCTFontAttributeName as NSAttributedString.Key
    guard let raw = attributed.attribute(fontKey, at: location, effectiveRange: nil) else {
      return nil
    }
    let cfObject = raw as AnyObject
    guard CFGetTypeID(cfObject) == CTFontGetTypeID() else { return nil }
    return unsafeDowncast(cfObject, to: CTFont.self)
  }
}
