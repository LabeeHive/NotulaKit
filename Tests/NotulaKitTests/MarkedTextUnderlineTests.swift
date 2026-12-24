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

  @Test func markedUnderline_OffscreenRender_DrawsWithoutError() throws {
    // Arrange
    let theme = NoteTheme.standard(dark: false, bodySize: 15)
    let model = EditorModel(markdown: "メモ")
    model.setCaret(TextPosition(paragraph: 0, offset: 2))
    model.setMarked("にゅうr", selected: 0..<3)
    let layout = NoteLayout(width: 320, theme: theme)
    layout.update(model)
    let context = try #require(
      CGContext(
        data: nil, width: 320, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))

    // Act
    layout.draw(in: context, rect: CGRect(x: 0, y: 0, width: 320, height: 80))
    let image = context.makeImage()

    // Assert
    #expect(image != nil)
    #expect(layout.layout(0).markedUnderlineSegments().count == 2)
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
}
