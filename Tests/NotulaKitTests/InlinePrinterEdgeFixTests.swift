import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct InlinePrinterEdgeFixTests {
  @Test(arguments: [
    "https://example.com/?a=1&copy;2",
    "https://example.com/?a=&#65;2",
    "https://example.com/?a=&#x41;2",
    "https://example.com/a b?x=&copy;1",
    "https://example.com/\\&copy;",
  ])
  func export_LinkDestinationWithHTMLEntity_PreservesLinkDestination(url: String) throws {
    // Arrange
    let line = LineContent(
      text: Array("click".utf16),
      spans: [InlineSpan(0..<5, .link(url))])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = try #require(MarkdownCodec.importMarkdown(exported).lines.first)

    // Assert
    #expect(reparsed.string == "click")
    #expect(reparsed.spans == line.spans)
  }

  @Test func export_LinkDestinationWithPlainAmpersand_DoesNotEscapeAmpersand() throws {
    // Arrange
    let url = "https://example.com/?a=1&b=2"
    let line = LineContent(
      text: Array("click".utf16),
      spans: [InlineSpan(0..<5, .link(url))])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = try #require(MarkdownCodec.importMarkdown(exported).lines.first)

    // Assert
    #expect(exported == "[click](https://example.com/?a=1&b=2)")
    #expect(reparsed.string == "click")
    #expect(reparsed.spans == line.spans)
  }

  @Test(arguments: [
    "a &copy; b",
    "a &#65; &#x41; b",
    #"say "hi" \ &copy;"#,
  ])
  func export_LinkTitleWithHTMLEntity_PreservesLinkAndTitle(title: String) throws {
    // Arrange
    let line = LineContent(
      text: Array("click".utf16),
      spans: [InlineSpan(0..<5, .link("https://example.com", title: title))])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = try #require(MarkdownCodec.importMarkdown(exported).lines.first)

    // Assert
    #expect(reparsed.string == "click")
    #expect(reparsed.spans == line.spans)
  }

  @Test func export_LinkTitleWithPlainAmpersand_DoesNotEscapeAmpersand() throws {
    // Arrange
    let line = LineContent(
      text: Array("click".utf16),
      spans: [InlineSpan(0..<5, .link("https://example.com", title: "a & b"))])

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = try #require(MarkdownCodec.importMarkdown(exported).lines.first)

    // Assert
    #expect(exported == #"[click](https://example.com "a & b")"#)
    #expect(reparsed.string == "click")
    #expect(reparsed.spans == line.spans)
  }

  @Test(arguments: [
    ("abcdefghi", [InlineSpan(0..<6, .bold), InlineSpan(3..<9, .italic)]),
    ("abcdefghi", [InlineSpan(0..<6, .italic), InlineSpan(3..<9, .bold)]),
    ("xabcdefghiy", [InlineSpan(1..<7, .bold), InlineSpan(4..<10, .italic)]),
    ("xabcdefghiy", [InlineSpan(1..<7, .italic), InlineSpan(4..<10, .bold)]),
    ("abc", [InlineSpan(0..<2, .bold), InlineSpan(1..<3, .italic)]),
    ("abc", [InlineSpan(0..<2, .italic), InlineSpan(1..<3, .bold)]),
    ("hello world", [InlineSpan(0..<5, .bold), InlineSpan(3..<8, .italic)]),
    ("hello world", [InlineSpan(3..<8, .italic), InlineSpan(6..<11, .bold)]),
    (
      "abcdefghi",
      [InlineSpan(0..<3, .italic), InlineSpan(1..<8, .bold), InlineSpan(6..<9, .italic)]
    ),
  ])
  func export_OverlappingIntrawordBoldAndItalic_PreservesBothStyles(
    text: String, spans: [InlineSpan]
  ) throws {
    // Arrange
    let line = LineContent(text: Array(text.utf16), spans: spans)

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reparsed = try #require(MarkdownCodec.importMarkdown(exported).lines.first)

    // Assert
    #expect(reparsed.string == text)
    #expect(reparsed.spans == line.spans)
  }
}
