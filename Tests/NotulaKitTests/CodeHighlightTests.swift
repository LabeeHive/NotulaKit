import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import NotulaKit

struct CodeHighlightTests {
  private final class FakeMultilineCodeHighlighter: CodeHighlighterProtocol {
    let commentColor = CGColor(red: 0.2, green: 0.65, blue: 0.25, alpha: 1)
    let stringColor = CGColor(red: 0.85, green: 0.3, blue: 0.15, alpha: 1)
    let keywordColor = CGColor(red: 0.15, green: 0.35, blue: 0.85, alpha: 1)
    var blockCalls: [(lines: [String], language: String?)] = []

    func highlight(text: String, language: String, theme: NoteTheme) -> [CodeHighlightSpan] {
      highlightBlock(
        lines: [text], language: language.isEmpty ? nil : language, theme: theme
      ).first ?? []
    }

    func highlightBlock(
      lines: [String], language: String?, theme: NoteTheme
    ) -> [[CodeHighlightSpan]] {
      blockCalls.append((lines, language))
      var isInComment = false
      var isInMultilineString = false
      var result: [[CodeHighlightSpan]] = []
      result.reserveCapacity(lines.count)
      for line in lines {
        let units = Array(line.utf16)
        var spans: [CodeHighlightSpan] = []
        var cursor = 0
        while cursor < units.count {
          if isInComment {
            if let end = findPair(0x2A, 0x2F, in: units, from: cursor) {
              spans.append(
                CodeHighlightSpan(
                  range: cursor..<(end + 2), color: commentColor, fontStyle: .italic))
              isInComment = false
              cursor = end + 2
            } else {
              spans.append(
                CodeHighlightSpan(
                  range: cursor..<units.count, color: commentColor, fontStyle: .italic))
              cursor = units.count
            }
          } else if isInMultilineString {
            if let end = findTripleQuote(in: units, from: cursor) {
              spans.append(CodeHighlightSpan(range: cursor..<(end + 3), color: stringColor))
              isInMultilineString = false
              cursor = end + 3
            } else {
              spans.append(CodeHighlightSpan(range: cursor..<units.count, color: stringColor))
              cursor = units.count
            }
          } else if cursor + 1 < units.count, units[cursor] == 0x2F, units[cursor + 1] == 0x2A {
            if let end = findPair(0x2A, 0x2F, in: units, from: cursor + 2) {
              spans.append(
                CodeHighlightSpan(
                  range: cursor..<(end + 2), color: commentColor, fontStyle: .italic))
              cursor = end + 2
            } else {
              spans.append(
                CodeHighlightSpan(
                  range: cursor..<units.count, color: commentColor, fontStyle: .italic))
              isInComment = true
              cursor = units.count
            }
          } else if cursor + 2 < units.count, units[cursor] == 0x22, units[cursor + 1] == 0x22,
            units[cursor + 2] == 0x22
          {
            if let end = findTripleQuote(in: units, from: cursor + 3) {
              spans.append(CodeHighlightSpan(range: cursor..<(end + 3), color: stringColor))
              cursor = end + 3
            } else {
              spans.append(CodeHighlightSpan(range: cursor..<units.count, color: stringColor))
              isInMultilineString = true
              cursor = units.count
            }
          } else if matchesLetKeyword(in: units, at: cursor) {
            spans.append(
              CodeHighlightSpan(
                range: cursor..<(cursor + 3), color: keywordColor, fontStyle: .bold))
            cursor += 3
          } else {
            cursor += 1
          }
        }
        result.append(spans)
      }
      return result
    }

    private func findPair(
      _ first: UInt16, _ second: UInt16, in units: [UInt16], from start: Int
    ) -> Int? {
      guard start + 1 < units.count else { return nil }
      return (start..<(units.count - 1)).first {
        units[$0] == first && units[$0 + 1] == second
      }
    }

    private func findTripleQuote(in units: [UInt16], from start: Int) -> Int? {
      guard start + 2 < units.count else { return nil }
      return (start..<(units.count - 2)).first {
        units[$0] == 0x22 && units[$0 + 1] == 0x22 && units[$0 + 2] == 0x22
      }
    }

    private func matchesLetKeyword(in units: [UInt16], at index: Int) -> Bool {
      guard index + 3 <= units.count else { return false }
      guard units[index] == 0x6C, units[index + 1] == 0x65, units[index + 2] == 0x74 else {
        return false
      }
      let hasLeadingBoundary = index == 0 || units[index - 1] == 0x20
      let hasTrailingBoundary = index + 3 == units.count || units[index + 3] == 0x20
      return hasLeadingBoundary && hasTrailingBoundary
    }
  }

  private final class SpyLegacyCodeHighlighter: CodeHighlighterProtocol {
    let color: CGColor
    var calls: [(text: String, language: String)] = []

    init(color: CGColor) {
      self.color = color
    }

    func highlight(text: String, language: String, theme: NoteTheme) -> [CodeHighlightSpan] {
      calls.append((text, language))
      return [CodeHighlightSpan(range: 0..<text.utf16.count, color: color)]
    }
  }

  private final class StubStyledCodeHighlighter: CodeHighlighterProtocol {
    let spans: [CodeHighlightSpan]
    private(set) var blockCallCount = 0

    init(spans: [CodeHighlightSpan]) {
      self.spans = spans
    }

    func highlight(text: String, language: String, theme: NoteTheme) -> [CodeHighlightSpan] {
      spans
    }

    func highlightBlock(
      lines: [String], language: String?, theme: NoteTheme
    ) -> [[CodeHighlightSpan]] {
      blockCallCount += 1
      return lines.map { _ in spans }
    }
  }

  @Test func noteLayout_MultilineComment_HighlightsAcrossLinesAndCachesBlock() throws {
    // Arrange
    let source = "```swift\n/* start\nmiddle line\nend */ let x = 1\n```"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let highlighter = FakeMultilineCodeHighlighter()
    layout.codeHighlighter = highlighter
    layout.update(model)

    // Act
    let line1 = layout.layout(1)
    let line2 = layout.layout(2)
    let line3 = layout.layout(3)
    _ = layout.layout(1)
    _ = layout.layout(2)

    // Assert
    #expect(highlighter.blockCalls.count == 1)
    #expect(highlighter.blockCalls[0].language == "swift")
    #expect(highlighter.blockCalls[0].lines == ["/* start", "middle line", "end */ let x = 1"])
    #expect(foregroundColor(in: line1, at: 0) == highlighter.commentColor)
    #expect(foregroundColor(in: line2, at: 0) == highlighter.commentColor)
    #expect(foregroundColor(in: line3, at: 0) == highlighter.commentColor)
    #expect(foregroundColor(in: line3, at: 7) == highlighter.keywordColor)
    let middleFont = try #require(font(in: line2, at: 0))
    let keywordFont = try #require(font(in: line3, at: 7))
    #expect(CTFontGetSymbolicTraits(middleFont).contains(.traitItalic))
    #expect(CTFontGetSymbolicTraits(keywordFont).contains(.traitBold))
  }

  @Test func noteLayout_MultilineStringWithBlankLine_MaintainsStateAcrossLines() {
    // Arrange
    let source = "```swift\nlet s = \"\"\"\nline one\n\nline two\n\"\"\"\n```"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let highlighter = FakeMultilineCodeHighlighter()
    layout.codeHighlighter = highlighter
    layout.update(model)

    // Act
    let openLine = layout.layout(1)
    let firstBodyLine = layout.layout(2)
    _ = layout.layout(3)
    let secondBodyLine = layout.layout(4)
    let closeLine = layout.layout(5)

    // Assert
    #expect(highlighter.blockCalls.count == 1)
    #expect(
      highlighter.blockCalls[0].lines == ["let s = \"\"\"", "line one", "", "line two", "\"\"\""])
    #expect(foregroundColor(in: openLine, at: 0) == highlighter.keywordColor)
    #expect(foregroundColor(in: openLine, at: 8) == highlighter.stringColor)
    #expect(foregroundColor(in: firstBodyLine, at: 0) == highlighter.stringColor)
    #expect(foregroundColor(in: secondBodyLine, at: 0) == highlighter.stringColor)
    #expect(foregroundColor(in: closeLine, at: 0) == highlighter.stringColor)
  }

  @Test func noteLayout_IndentedCodeBlock_PassesNilLanguageToHighlightBlock() {
    // Arrange
    let source = "    /* first\n    second */"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let highlighter = FakeMultilineCodeHighlighter()
    layout.codeHighlighter = highlighter
    layout.update(model)

    // Act
    let firstLine = layout.layout(0)
    let secondLine = layout.layout(1)

    // Assert
    #expect(highlighter.blockCalls.count == 1)
    #expect(highlighter.blockCalls[0].language == nil)
    #expect(highlighter.blockCalls[0].lines == ["/* first", "second */"])
    #expect(foregroundColor(in: firstLine, at: 0) == highlighter.commentColor)
    #expect(foregroundColor(in: secondLine, at: 0) == highlighter.commentColor)
  }

  @Test func noteLayout_EditOpeningMultilineComment_RebuildsFollowingLines() {
    // Arrange
    let source = "```swift\nlet a = 1\nlet b = 2\n```"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let highlighter = FakeMultilineCodeHighlighter()
    layout.codeHighlighter = highlighter
    layout.update(model)
    let initialSecondLine = layout.layout(2)
    let secondVersionBefore = model.document.paragraphs[2].version

    // Act
    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    model.insert("/* ")
    layout.update(model)
    let updatedSecondLine = layout.layout(2)

    // Assert
    #expect(model.document.paragraphs[2].version == secondVersionBefore)
    #expect(foregroundColor(in: initialSecondLine, at: 0) == highlighter.keywordColor)
    #expect(foregroundColor(in: updatedSecondLine, at: 0) == highlighter.commentColor)
    #expect(highlighter.blockCalls.count == 2)
  }

  @Test func codeHighlighter_LegacySingleLineImplementation_WorksViaDefaultHighlightBlock() {
    // Arrange
    let source = "```swift\nlet a = 1\n\nlet b = 2\n```\n\n    indented"
    let model = EditorModel(markdown: source)
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let legacyColor = CGColor(red: 0.1, green: 0.5, blue: 0.9, alpha: 1)
    let legacyHighlighter = SpyLegacyCodeHighlighter(color: legacyColor)
    let defaultSpan = CodeHighlightSpan(range: 0..<3, color: legacyColor)
    layout.codeHighlighter = legacyHighlighter
    layout.update(model)

    // Act
    let firstFenced = layout.layout(1)
    _ = layout.layout(2)
    let secondFenced = layout.layout(3)
    let indented = layout.layout(6)
    _ = layout.layout(1)

    // Assert
    #expect(defaultSpan.fontStyle.isEmpty)
    #expect(!defaultSpan.isBold)
    #expect(!defaultSpan.isItalic)
    #expect(defaultSpan.backgroundColor == nil)
    #expect(legacyHighlighter.calls.count == 3)
    #expect(legacyHighlighter.calls[0].text == "let a = 1")
    #expect(legacyHighlighter.calls[0].language == "swift")
    #expect(legacyHighlighter.calls[1].text == "let b = 2")
    #expect(legacyHighlighter.calls[1].language == "swift")
    #expect(legacyHighlighter.calls[2].text == "indented")
    #expect(legacyHighlighter.calls[2].language.isEmpty)
    #expect(foregroundColor(in: firstFenced, at: 0) == legacyColor)
    #expect(foregroundColor(in: secondFenced, at: 0) == legacyColor)
    #expect(foregroundColor(in: indented, at: 0) == legacyColor)
  }

  @Test func paragraphLayout_StyledCodeSpans_AppliesBoldItalicAndBackgroundColor() throws {
    // Arrange
    let model = EditorModel(markdown: "```swift\nlet value = 42\n```")
    let paragraph = model.document.paragraphs[1]
    let theme = NoteTheme.standard(dark: false)
    let fonts = FontSet(size: theme.bodySize)
    let boldColor = CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1)
    let italicColor = CGColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1)
    let backgroundColor = CGColor(red: 0.95, green: 0.2, blue: 0.2, alpha: 0.9)
    let spans = [
      CodeHighlightSpan(range: 0..<3, color: boldColor, fontStyle: .bold),
      CodeHighlightSpan(
        range: 4..<9, color: italicColor, fontStyle: .italic, backgroundColor: backgroundColor),
      CodeHighlightSpan(range: 6..<9, color: boldColor, fontStyle: .bold),
      CodeHighlightSpan(range: 12..<99, color: boldColor, fontStyle: [.bold, .italic]),
    ]

    // Act
    let styled = ParagraphLayout.styled(
      units: paragraph.content.text, content: paragraph.content, marked: nil, theme: theme,
      fonts: fonts, codeLanguage: "swift", codeHighlighter: nil, codeHighlightSpans: spans)
    let paragraphLayout = ParagraphLayout(
      units: paragraph.content.text, content: paragraph.content, marked: nil, width: 320,
      theme: theme, fonts: fonts, codeLanguage: "swift", codeHighlighter: nil,
      codeHighlightSpans: spans, attachmentProvider: nil)

    // Assert
    let boldFont = try #require(fontAttribute(in: styled.string, at: 0))
    let italicFont = try #require(fontAttribute(in: styled.string, at: 4))
    let overlapFont = try #require(fontAttribute(in: styled.string, at: 6))
    let clampedFont = try #require(fontAttribute(in: styled.string, at: 12))
    #expect(CTFontGetSymbolicTraits(boldFont).contains(.traitBold))
    #expect(!CTFontGetSymbolicTraits(boldFont).contains(.traitItalic))
    #expect(CTFontGetSymbolicTraits(italicFont).contains(.traitItalic))
    #expect(!CTFontGetSymbolicTraits(italicFont).contains(.traitBold))
    #expect(CTFontGetSymbolicTraits(overlapFont).contains(.traitBold))
    #expect(CTFontGetSymbolicTraits(overlapFont).contains(.traitItalic))
    #expect(CTFontGetSymbolicTraits(clampedFont).contains(.traitBold))
    #expect(CTFontGetSymbolicTraits(clampedFont).contains(.traitItalic))
    #expect(paragraphLayout.codeHighlightBackgrounds.count == 1)
    #expect(paragraphLayout.codeHighlightBackgrounds[0].range == 4..<9)
    #expect(paragraphLayout.codeHighlightBackgrounds[0].color == backgroundColor)

    let tokenRect = try #require(paragraphLayout.rects(for: 4..<9).first)
    let bitmapWidth = 320
    let bitmapHeight = max(1, Int(ceil(paragraphLayout.height)) + 4)
    var pixels = [UInt8](repeating: 255, count: bitmapWidth * bitmapHeight * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = try #require(
      CGContext(
        data: &pixels, width: bitmapWidth, height: bitmapHeight, bitsPerComponent: 8,
        bytesPerRow: bitmapWidth * 4, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.translateBy(x: 0, y: CGFloat(bitmapHeight))
    context.scaleBy(x: 1, y: -1)
    paragraphLayout.draw(in: context, origin: .zero, fullWidth: CGFloat(bitmapWidth))

    let sampleX = min(bitmapWidth - 1, max(0, Int(tokenRect.midX)))
    let sampleY = min(bitmapHeight - 1, max(0, Int(tokenRect.minY + 3)))
    let offset = (sampleY * bitmapWidth + sampleX) * 4
    let red = pixels[offset]
    let green = pixels[offset + 1]
    let blue = pixels[offset + 2]
    #expect(red > green && red > blue)
  }

  @Test func noteLayout_SwappingCodeHighlighter_InvalidatesStampAndRebuildsCodeParagraphs() {
    // Arrange
    let source = "plain paragraph\n```swift\nlet x = 1\n```"
    let model = EditorModel(markdown: source)
    let theme = NoteTheme.standard(dark: false)
    let layout = NoteLayout(width: 480, theme: theme)
    let colorA = CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
    let colorB = CGColor(red: 0.1, green: 0.2, blue: 0.9, alpha: 1)
    let backgroundB = CGColor(red: 0.95, green: 0.9, blue: 0.2, alpha: 0.5)
    let highlighterA = StubStyledCodeHighlighter(
      spans: [CodeHighlightSpan(range: 0..<3, color: colorA)])
    let highlighterB = StubStyledCodeHighlighter(
      spans: [
        CodeHighlightSpan(
          range: 0..<3, color: colorB, fontStyle: .bold, backgroundColor: backgroundB)
      ])
    layout.codeHighlighter = highlighterA
    layout.update(model)
    _ = layout.layout(0)
    let layoutA = layout.layout(2)
    let generationA = model.document.paragraphs[2].heightStamp.codeHighlightGeneration

    // Act
    layout.codeHighlighter = highlighterB
    layout.update(model)
    let plainMeasuredAfterSwap = model.document.paragraphs[0].heightStamp.isMeasured
    let codeMeasuredAfterSwap = model.document.paragraphs[2].heightStamp.isMeasured
    _ = layout.layout(0)
    let reusedAfterPlain = layout.lastReused
    let rebuiltAfterPlain = layout.lastRebuilt
    let layoutB = layout.layout(2)
    let generationB = model.document.paragraphs[2].heightStamp.codeHighlightGeneration

    layout.codeHighlighter = nil
    let layoutCleared = layout.layout(2)

    // Assert
    #expect(plainMeasuredAfterSwap)
    #expect(!codeMeasuredAfterSwap)
    #expect(reusedAfterPlain == 1)
    #expect(rebuiltAfterPlain == 0)
    #expect(layout.lastRebuilt == 2)
    #expect(generationB > generationA)
    #expect(highlighterA.blockCallCount == 1)
    #expect(highlighterB.blockCallCount == 1)
    #expect(foregroundColor(in: layoutA, at: 0) == colorA)
    #expect(foregroundColor(in: layoutB, at: 0) == colorB)
    #expect(layoutB.codeHighlightBackgrounds.count == 1)
    #expect(foregroundColor(in: layoutCleared, at: 0) == theme.textColor)
    #expect(layoutCleared.codeHighlightBackgrounds.isEmpty)
  }

  private func runAttributes(in paragraphLayout: ParagraphLayout, at location: Int) -> NSDictionary?
  {
    guard let line = paragraphLayout.lines.first?.line else { return nil }
    let runs = CTLineGetGlyphRuns(line)
    let runCount = CFArrayGetCount(runs)
    for index in 0..<runCount {
      let rawRun = CFArrayGetValueAtIndex(runs, index)
      let run = unsafeBitCast(rawRun, to: CTRun.self)
      let range = CTRunGetStringRange(run)
      if range.location <= location && location < range.location + range.length {
        return CTRunGetAttributes(run) as NSDictionary
      }
    }
    return nil
  }

  private func foregroundColor(in paragraphLayout: ParagraphLayout, at location: Int) -> CGColor? {
    guard let attributes = runAttributes(in: paragraphLayout, at: location),
      let raw = attributes[kCTForegroundColorAttributeName as NSString]
    else { return nil }
    let cfObject = raw as AnyObject
    guard CFGetTypeID(cfObject) == CGColor.typeID else { return nil }
    return unsafeDowncast(cfObject, to: CGColor.self)
  }

  private func font(in paragraphLayout: ParagraphLayout, at location: Int) -> CTFont? {
    guard let attributes = runAttributes(in: paragraphLayout, at: location),
      let raw = attributes[kCTFontAttributeName as NSString]
    else { return nil }
    let cfObject = raw as AnyObject
    guard CFGetTypeID(cfObject) == CTFontGetTypeID() else { return nil }
    return unsafeDowncast(cfObject, to: CTFont.self)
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
