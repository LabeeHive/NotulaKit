import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct LinkFormattingRoundTripTests {
  private struct LinkCase {
    let markdown: String
    let start: Int
    let end: Int
    let expectedText: String
    let linkRange: Range<Int>
  }

  private static let formattingStyles: [InlineStyle] = [.bold, .italic, .strike, .highlight]

  @Test(arguments: formattingStyles)
  func formattingAfterASCIIPrefix_WithInlineLink_PreservesTextStylesAndLink(style: InlineStyle) {
    // Arrange
    let prefixes = ["a", "Z", "0"]

    // Act & Assert
    for prefix in prefixes {
      let model = EditorModel(markdown: "\(prefix)[資料](https://example.org)後")
      model.select(
        anchor: TextPosition(paragraph: 0, offset: 1),
        head: TextPosition(paragraph: 0, offset: 4))
      model.toggle(style)
      let expectedSpans = model.document.paragraphs[0].content.spans
      let exported = model.document.exportMarkdown()
      let reloaded = NoteDocument(markdown: exported)

      #expect(reloaded.paragraphs[0].content.string == "\(prefix)資料後")
      #expect(reloaded.paragraphs[0].content.spans == expectedSpans)
      #expect(
        reloaded.paragraphs[0].content.spans.contains(
          InlineSpan(1..<3, .link("https://example.org", title: nil))))
      #expect(reloaded.paragraphs[0].content.spans.contains(InlineSpan(1..<4, style)))
    }
  }

  @Test(arguments: formattingStyles)
  func formattingAfterASCIIPrefix_WithTitledInlineLink_PreservesTitleAndLink(style: InlineStyle) {
    // Arrange
    let model = EditorModel(markdown: "a[資料](https://example.org \"題\")後")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 4))
    model.toggle(style)
    let expectedSpans = model.document.paragraphs[0].content.spans
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(reloaded.paragraphs[0].content.string == "a資料後")
    #expect(reloaded.paragraphs[0].content.spans == expectedSpans)
    #expect(
      reloaded.paragraphs[0].content.spans.contains(
        InlineSpan(1..<3, .link("https://example.org", title: "題"))))
    #expect(reloaded.paragraphs[0].content.spans.contains(InlineSpan(1..<4, style)))
  }

  @Test(arguments: formattingStyles)
  func formattingBeforeASCIISuffix_WithInlineLink_PreservesTextStylesAndLink(style: InlineStyle) {
    // Arrange
    let suffixes = ["a", "Z", "0"]

    // Act & Assert
    for suffix in suffixes {
      let model = EditorModel(markdown: "前[資料](https://example.org)\(suffix)")
      model.select(
        anchor: TextPosition(paragraph: 0, offset: 0),
        head: TextPosition(paragraph: 0, offset: 3))
      model.toggle(style)
      let expectedSpans = model.document.paragraphs[0].content.spans
      let exported = model.document.exportMarkdown()
      let reloaded = NoteDocument(markdown: exported)

      #expect(reloaded.paragraphs[0].content.string == "前資料\(suffix)")
      #expect(reloaded.paragraphs[0].content.spans == expectedSpans)
      #expect(
        reloaded.paragraphs[0].content.spans.contains(
          InlineSpan(1..<3, .link("https://example.org", title: nil))))
      #expect(reloaded.paragraphs[0].content.spans.contains(InlineSpan(0..<3, style)))
    }
  }

  @Test(arguments: formattingStyles)
  func formattingBetweenASCIIChars_WithInlineLink_PreservesTextStylesAndLink(style: InlineStyle) {
    // Arrange
    let cases = [
      LinkCase(
        markdown: "a[資料](https://example.org)b", start: 1, end: 3, expectedText: "a資料b",
        linkRange: 1..<3),
      LinkCase(
        markdown: "a[資料](https://example.org)後b", start: 1, end: 4, expectedText: "a資料後b",
        linkRange: 1..<3),
      LinkCase(
        markdown: "a前[資料](https://example.org)b", start: 1, end: 4, expectedText: "a前資料b",
        linkRange: 2..<4),
    ]

    // Act & Assert
    for item in cases {
      let model = EditorModel(markdown: item.markdown)
      model.select(
        anchor: TextPosition(paragraph: 0, offset: item.start),
        head: TextPosition(paragraph: 0, offset: item.end))
      model.toggle(style)
      let expectedSpans = model.document.paragraphs[0].content.spans
      let exported = model.document.exportMarkdown()
      let reloaded = NoteDocument(markdown: exported)

      #expect(reloaded.paragraphs[0].content.string == item.expectedText)
      #expect(reloaded.paragraphs[0].content.spans == expectedSpans)
      #expect(
        reloaded.paragraphs[0].content.spans.contains(
          InlineSpan(item.linkRange, .link("https://example.org", title: nil))))
      #expect(
        reloaded.paragraphs[0].content.spans.contains(InlineSpan(item.start..<item.end, style)))
    }
  }

  @Test(arguments: formattingStyles)
  func formattingAfterASCIIPrefix_WithFullReferenceLink_PreservesReferenceTracking(
    style: InlineStyle
  ) {
    // Arrange
    let markdown = "a[資料][ref]後\n\n[ref]: https://example.org '題'"
    let model = EditorModel(markdown: markdown)

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 4))
    model.toggle(style)
    let expectedSpans = model.document.paragraphs[0].content.spans
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)
    let updatedMarkdown = exported.replacingOccurrences(
      of: "[ref]: https://example.org '題'",
      with: "[ref]: https://example.net '新題'")
    let updated = NoteDocument(markdown: updatedMarkdown)

    // Assert
    #expect(reloaded.paragraphs[0].content.string == "a資料後")
    #expect(reloaded.paragraphs[0].content.spans == expectedSpans)
    #expect(updated.paragraphs[0].content.string == "a資料後")
    #expect(
      updated.paragraphs[0].content.spans.contains(
        InlineSpan(1..<3, .link("https://example.net", title: "新題"))))
    #expect(updated.paragraphs[0].content.spans.contains(InlineSpan(1..<4, style)))
  }

  @Test(arguments: formattingStyles)
  func formattingBeforeASCIISuffix_WithFullReferenceLink_PreservesReferenceTracking(
    style: InlineStyle
  ) {
    // Arrange
    let markdown = "前[資料][ref]a\n\n[ref]: https://example.org '題'"
    let model = EditorModel(markdown: markdown)

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 0, offset: 3))
    model.toggle(style)
    let expectedSpans = model.document.paragraphs[0].content.spans
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)
    let updatedMarkdown = exported.replacingOccurrences(
      of: "[ref]: https://example.org '題'",
      with: "[ref]: https://example.net '新題'")
    let updated = NoteDocument(markdown: updatedMarkdown)

    // Assert
    #expect(reloaded.paragraphs[0].content.string == "前資料a")
    #expect(reloaded.paragraphs[0].content.spans == expectedSpans)
    #expect(updated.paragraphs[0].content.string == "前資料a")
    #expect(
      updated.paragraphs[0].content.spans.contains(
        InlineSpan(1..<3, .link("https://example.net", title: "新題"))))
    #expect(updated.paragraphs[0].content.spans.contains(InlineSpan(0..<3, style)))
  }

  @Test func formattingAfterASCIIPrefix_WithCollapsedAndShortcutReferenceLinks_PreservesTracking() {
    // Arrange
    let inputs = [
      "a[資料][]後\n\n[資料]: https://example.org '題'",
      "a[資料]後\n\n[資料]: https://example.org '題'",
    ]

    // Act & Assert
    for markdown in inputs {
      let model = EditorModel(markdown: markdown)
      model.select(
        anchor: TextPosition(paragraph: 0, offset: 1),
        head: TextPosition(paragraph: 0, offset: 4))
      model.toggle(.bold)
      let exported = model.document.exportMarkdown()
      let reloaded = NoteDocument(markdown: exported)
      let updatedMarkdown = exported.replacingOccurrences(
        of: "[資料]: https://example.org '題'",
        with: "[資料]: https://example.net '新題'")
      let updated = NoteDocument(markdown: updatedMarkdown)

      #expect(reloaded.paragraphs[0].content.string == "a資料後")
      #expect(
        reloaded.paragraphs[0].content.spans.contains(
          InlineSpan(1..<3, .link("https://example.org", title: "題"))))
      #expect(reloaded.paragraphs[0].content.spans.contains(InlineSpan(1..<4, .bold)))
      #expect(
        updated.paragraphs[0].content.spans.contains(
          InlineSpan(1..<3, .link("https://example.net", title: "新題"))))
      #expect(updated.paragraphs[0].content.spans.contains(InlineSpan(1..<4, .bold)))
    }
  }

  @Test func formattingMultipleStyles_CoveringLinkAndAdjacentText_PreservesAllStylesAndLink() {
    // Arrange
    let model = EditorModel(markdown: "a[資料](https://example.org)後")

    // Act
    model.select(
      anchor: TextPosition(paragraph: 0, offset: 1),
      head: TextPosition(paragraph: 0, offset: 4))
    for style in Self.formattingStyles {
      model.toggle(style)
    }
    let expectedSpans = model.document.paragraphs[0].content.spans
    let exported = model.document.exportMarkdown()
    let reloaded = NoteDocument(markdown: exported)

    // Assert
    #expect(reloaded.paragraphs[0].content.string == "a資料後")
    #expect(reloaded.paragraphs[0].content.spans == expectedSpans)
    #expect(
      reloaded.paragraphs[0].content.spans.contains(
        InlineSpan(1..<3, .link("https://example.org", title: nil))))
    for style in Self.formattingStyles {
      #expect(reloaded.paragraphs[0].content.spans.contains(InlineSpan(1..<4, style)))
    }
  }

  @Test func reduceToRepresentable_WhenUnrepresentableFormattingCoversLink_PreservesLink() {
    // Arrange
    let linkSpan = InlineSpan(1..<3, .link("https://example.org", title: nil))
    let boldSpan = InlineSpan(1..<5, .bold)
    let content = LineContent(text: Array("a資料 後".utf16), spans: [linkSpan, boldSpan])

    // Act
    let reduced = content.exportable()

    // Assert
    #expect(reduced.spans.contains(linkSpan))
    #expect(!reduced.spans.contains(boldSpan))
  }
}
