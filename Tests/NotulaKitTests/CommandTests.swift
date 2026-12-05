import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct CommandTests {
  @Test func lineEnd_OnWrappedLine_StaysOnVisualLine() {
    // Arrange
    let model = EditorModel(markdown: String(repeating: "あいうえおかきくけこ", count: 12))
    let layout = NoteLayout(width: 200, theme: .standard(dark: false))
    layout.update(model)
    let start = TextPosition(paragraph: 0, offset: 0)

    // Act
    let end = layout.lineBoundary(of: start, end: true)
    let rect = layout.caretRect(end.position, upstream: end.upstream)
    let startRect = layout.caretRect(start)

    // Assert
    #expect(layout.layout(0).lineCount > 1)
    #expect(end.upstream)
    #expect(abs(rect.midY - startRect.midY) < 1)
    #expect(rect.minX > startRect.minX + 100)
    let again = layout.lineBoundary(of: end.position, upstream: end.upstream, end: true)
    #expect(again.position == end.position)
  }

  @Test func click_PastWrappedLineEnd_ReturnsUpstreamPosition() {
    // Arrange
    let model = EditorModel(markdown: String(repeating: "あいうえおかきくけこ", count: 12))
    let layout = NoteLayout(width: 200, theme: .standard(dark: false))
    layout.update(model)
    let firstLine = layout.caretRect(TextPosition(paragraph: 0, offset: 0))

    // Act
    let hit = layout.hit(at: CGPoint(x: 199, y: firstLine.midY))

    // Assert
    #expect(hit.upstream)
    #expect(
      layout.lineBoundary(of: TextPosition(paragraph: 0, offset: 0), end: true).position
        == hit.position)
  }

  @Test func find_CyclingMatches_IgnoresCaseAndWidth() {
    // Arrange
    let model = EditorModel(markdown: "Apple\nａｐｐｌｅ pie\nno")

    // Act
    let first = model.findNext("apple")
    let second = model.findNext("apple")
    let wrapped = model.findNext("apple")
    let back = model.findNext("apple", backwards: true)

    // Assert
    #expect(model.matches(of: "apple").count == 2)
    #expect(first?.start == TextPosition(paragraph: 0, offset: 0))
    #expect(second?.start == TextPosition(paragraph: 1, offset: 0))
    #expect(wrapped?.start == TextPosition(paragraph: 0, offset: 0))
    #expect(back?.start == TextPosition(paragraph: 1, offset: 0))
  }

  @Test func setLink_OnLink_ReplacesAndRemoves() {
    // Arrange
    let model = EditorModel(markdown: "see [docs](https://a.example) now")
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 4), head: TextPosition(paragraph: 0, offset: 8))

    // Act
    #expect(model.selectedLinkURL == "https://a.example")
    model.setLink("https://b.example")
    let replaced = model.document.exportMarkdown()
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 4), head: TextPosition(paragraph: 0, offset: 8))
    model.setLink(nil)

    // Assert
    #expect(replaced == "see [docs](https://b.example) now")
    #expect(model.document.exportMarkdown() == "see docs now")
  }

  @Test func displayNumber_AcrossNestingAndGaps_IsSequential() {
    // Arrange
    let source = "1. a\n3. b\n   - x\n7. c\n\npara\n\n5. d\n9. e"
    let model = EditorModel(markdown: source)

    // Act
    let numbers = model.displayNumbers()

    // Assert
    #expect(numbers[0] == 1)
    #expect(numbers[1] == 2)
    #expect(numbers[3] == 3)
    #expect(numbers[7] == 5)
    #expect(numbers[8] == 6)
    #expect(model.document.exportMarkdown() == source)
  }

  @Test func tableColumn_FirstColumn_HonoursRightAlignment() {
    // Arrange
    let model = EditorModel(markdown: "| 数値 | b |\n| --: | - |\n| 1 | x |\n| 12345 | y |")
    let layout = NoteLayout(width: 600, theme: .standard(dark: false))

    // Act
    layout.update(model)

    // Assert
    let short = layout.caretRect(TextPosition(paragraph: 2, offset: 1)).minX
    let long = layout.caretRect(TextPosition(paragraph: 3, offset: 5)).minX
    #expect(abs(short - long) < 1)
    let secondColumnShort = layout.caretRect(TextPosition(paragraph: 2, offset: 2)).minX
    let secondColumnLong = layout.caretRect(TextPosition(paragraph: 3, offset: 6)).minX
    #expect(abs(secondColumnShort - secondColumnLong) < 1)
  }
}
