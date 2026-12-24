import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import NotulaKit

struct MarkedTextUnderlineTests {
  // MARK: - Tests

  @Test func markedUnderline_AcrossKanaRomajiAndDigits_KeepsConstantBaselinePosition() throws {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let fonts = FontSet(size: theme.bodySize)
    let content = LineContent("メモ")
    let samples = [
      "n", "ny", "にゅ", "にゅう", "にゅうr", "にゅうry", "にゅうりょ", "にゅうりょk", "にゅうりょく", "2026年", "iPhone", "ｎ",
    ]

    // Act
    var yPositions: [CGFloat] = []
    var heights: [CGFloat] = []
    for sample in samples {
      let units = Array(sample.utf16)
      let marked = MarkedText(paragraph: 0, offset: 2, units: units, selected: 0..<0)
      let displayed = Array("メモ".utf16) + units
      let layout = ParagraphLayout(
        units: displayed,
        content: content,
        marked: marked,
        width: 400,
        theme: theme,
        fonts: fonts,
        codeHighlighter: nil,
        attachmentProvider: nil
      )
      let segment = try #require(layout.markedUnderlineSegments().first)
      yPositions.append(segment.rect.midY)
      heights.append(segment.rect.height)
    }

    // Assert
    let baselineY = try #require(yPositions.first)
    let baselineHeight = try #require(heights.first)
    #expect(yPositions.allSatisfy { abs($0 - baselineY) < 0.001 })
    #expect(heights.allSatisfy { abs($0 - baselineHeight) < 0.001 })
  }

  @Test func markedUnderline_WithSelectedClause_UsesSameCenterAndThickerStroke() throws {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let fonts = FontSet(size: theme.bodySize)
    let content = LineContent("")
    let sample = "にゅう2026りょく"
    let units = Array(sample.utf16)
    let marked = MarkedText(paragraph: 0, offset: 0, units: units, selected: 3..<7)

    // Act
    let layout = ParagraphLayout(
      units: units,
      content: content,
      marked: marked,
      width: 400,
      theme: theme,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil
    )
    let segments = layout.markedUnderlineSegments()
    let regularSegments = segments.filter { !$0.isSelected }
    let selectedSegment = try #require(segments.first { $0.isSelected })
    let styled = ParagraphLayout.styled(
      units: units,
      content: content,
      marked: marked,
      theme: theme,
      fonts: fonts,
      codeHighlighter: nil
    )
    let ctUnderlineAttribute = styled.string.attribute(
      kCTUnderlineStyleAttributeName as NSAttributedString.Key, at: 0, effectiveRange: nil)

    // Assert
    #expect(regularSegments.count == 2)
    #expect(regularSegments.allSatisfy { abs($0.rect.midY - selectedSegment.rect.midY) < 0.001 })
    #expect(selectedSegment.rect.height > regularSegments[0].rect.height)
    #expect(ctUnderlineAttribute == nil)
  }

  @Test func markedUnderline_OffscreenRender_DrawsVisibleUnderlinePixels() throws {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let plainModel = EditorModel(markdown: "メモ")
    let markedModel = EditorModel(markdown: "メモ")
    markedModel.setCaret(TextPosition(paragraph: 0, offset: 2))
    markedModel.setMarked("にゅうr", selected: 0..<3)
    let plainLayout = NoteLayout(width: 320, theme: theme)
    plainLayout.update(plainModel)
    let markedLayout = NoteLayout(width: 320, theme: theme)
    markedLayout.update(markedModel)

    // Act
    let plainBytes = try renderRGBA(layout: plainLayout, width: 320, height: 80)
    let markedBytes = try renderRGBA(layout: markedLayout, width: 320, height: 80)
    let markedSegments = markedLayout.layout(0).markedUnderlineSegments()

    // Assert
    #expect(markedSegments.count == 2)
    #expect(plainBytes != markedBytes)
  }

  @Test func markedUnderline_WrappedLinesTableCellsAndRTL_MaintainsConsistentUnderlines() throws {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let fonts = FontSet(size: theme.bodySize)
    let longMarked = "にゅうりょく2026てすとabcにゅうりょく2026てすと"
    let longUnits = Array(longMarked.utf16)
    let wrappedMarked = MarkedText(paragraph: 0, offset: 0, units: longUnits, selected: 0..<0)
    let wrappedLayout = ParagraphLayout(
      units: longUnits,
      content: LineContent(""),
      marked: wrappedMarked,
      width: 110,
      theme: theme,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)

    let tableModel = EditorModel(markdown: "| Col1 | Col2 |\n| --- | --- |\n| 項目 | 値 |")
    tableModel.setCaret(TextPosition(paragraph: 2, offset: 2))
    tableModel.setMarked("にゅう2026", selected: 0..<3)
    let tableLayout = NoteLayout(width: 240, theme: theme)
    tableLayout.update(tableModel)

    let rtlUnits = Array("مرحبا".utf16)
    let rtlMarked = MarkedText(paragraph: 0, offset: 0, units: rtlUnits, selected: 0..<2)
    let rtlLayout = ParagraphLayout(
      units: rtlUnits,
      content: LineContent(""),
      marked: rtlMarked,
      width: 300,
      theme: theme,
      fonts: fonts,
      codeHighlighter: nil,
      attachmentProvider: nil)

    // Act
    let wrappedSegments = wrappedLayout.markedUnderlineSegments()
    let tableSegments = tableLayout.layout(2).markedUnderlineSegments()
    let rtlSegments = rtlLayout.markedUnderlineSegments()

    // Assert
    #expect(wrappedSegments.count >= 2)
    let firstWrappedHeight = try #require(wrappedSegments.first?.rect.height)
    #expect(wrappedSegments.allSatisfy { abs($0.rect.height - firstWrappedHeight) < 0.001 })
    #expect(tableSegments.count == 2)
    #expect(abs(tableSegments[0].rect.midY - tableSegments[1].rect.midY) < 0.001)
    #expect(!rtlSegments.isEmpty)
    #expect(rtlSegments.allSatisfy { $0.rect.width > 0 && $0.rect.height > 0 })
  }

  @Test func markedUnderline_TableCellWithHTMLBreak_MapsNonIdentityOffsetsSafely() {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let model = EditorModel(markdown: "| Col1 | Col2 |\n| --- | --- |\n| line1<br>line2 | B |")
    let secondPartOffset = model.document.paragraphs[2].content.string.utf16.count - 2
    model.setCaret(TextPosition(paragraph: 2, offset: secondPartOffset))
    model.setMarked("変換", selected: 0..<2)
    let layout = NoteLayout(width: 300, theme: theme)
    layout.update(model)

    // Act
    let segments = layout.layout(2).markedUnderlineSegments()

    // Assert
    #expect(segments.count == 1)
    #expect(segments[0].isSelected)
    #expect(segments[0].rect.width > 0 && segments[0].rect.height > 0)
  }

  // MARK: - Private methods

  private func renderRGBA(layout: NoteLayout, width: Int, height: Int) throws -> [UInt8] {
    var buffer = [UInt8](repeating: 0, count: width * height * 4)
    let context = try #require(
      buffer.withUnsafeMutableBytes { raw in
        CGContext(
          data: raw.baseAddress,
          width: width,
          height: height,
          bitsPerComponent: 8,
          bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      })
    layout.draw(in: context, rect: CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
  }
}
