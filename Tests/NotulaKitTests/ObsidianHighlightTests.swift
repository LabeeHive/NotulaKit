import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ObsidianHighlightTests {
  @Test func parse_BasicHighlight_ProducesHighlightSpan() {
    // Arrange
    let source = "before ==important== after"

    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == "before important after")
    #expect(line.spans == [InlineSpan(7..<16, .highlight)])
  }

  @Test func parse_JapaneseHighlight_PreservesUTF16Range() {
    // Arrange
    let source = "日本語==「重要」==テスト"

    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == "日本語「重要」テスト")
    #expect(line.spans == [InlineSpan(3..<7, .highlight)])
  }

  @Test func parse_NestedInlineStyles_CoexistsWithHighlight() {
    // Arrange
    let source = "==**bold** and *italic* and ~~strike~~ and `code`=="

    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == "bold and italic and strike and code")
    #expect(line.spans.contains(InlineSpan(0..<35, .highlight)))
    #expect(line.spans.contains(InlineSpan(0..<4, .bold)))
    #expect(line.spans.contains(InlineSpan(9..<15, .italic)))
    #expect(line.spans.contains(InlineSpan(20..<26, .strike)))
    #expect(line.spans.contains(InlineSpan(31..<35, .code)))
  }

  @Test func parse_OuterBoldWrappingHighlight_KeepsBothStyles() {
    // Arrange
    let source = "**==bold highlight==**"

    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == "bold highlight")
    #expect(line.spans.contains(InlineSpan(0..<14, .bold)))
    #expect(line.spans.contains(InlineSpan(0..<14, .highlight)))
  }

  @Test func parse_HighlightWithLink_CoexistsInBothOrders() {
    // Arrange
    let outerHighlight = "==[link](https://example.com)=="
    let outerLink = "[==link==](https://example.com)"

    // Act
    let outerHighlightLine = MarkdownCodec.importMarkdown(outerHighlight).lines[0]
    let outerLinkLine = MarkdownCodec.importMarkdown(outerLink).lines[0]

    // Assert
    #expect(outerHighlightLine.string == "link")
    #expect(outerHighlightLine.spans.contains(InlineSpan(0..<4, .highlight)))
    #expect(outerHighlightLine.spans.contains(InlineSpan(0..<4, .link("https://example.com"))))
    #expect(outerLinkLine.string == "link")
    #expect(outerLinkLine.spans.contains(InlineSpan(0..<4, .highlight)))
    #expect(outerLinkLine.spans.contains(InlineSpan(0..<4, .link("https://example.com"))))
  }

  @Test(arguments: [
    "`==code==`",
    #"\==escaped=="#,
    #"==escaped\=="#,
    "=single=",
    "===triple===",
    "====",
    "a == b == c",
    "== spaced ==",
    "%%==comment==%%",
    "$==math==$",
    "[[==wikilink==]]",
  ])
  func parse_ExcludedContexts_DoesNotProduceHighlightSpan(source: String) {
    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(!line.spans.contains { $0.style == .highlight })
  }

  @Test(arguments: [
    "==highlighted==",
    "前 ==**太字**と*斜体*== 後",
    "**==両方==**",
    "==a== と ==b==",
  ])
  func roundTrip_HighlightMarkdown_IsByteIdenticalAndNormalizesCleanly(source: String) {
    // Arrange
    let imported = MarkdownCodec.importMarkdown(source).lines
    let normalized = imported.map { LineContent(text: $0.text, spans: $0.spans, block: $0.block) }

    // Act
    let verbatimExport = MarkdownCodec.exportMarkdown(imported)
    let normalizedExport = MarkdownCodec.exportMarkdown(normalized)
    let reimported = MarkdownCodec.importMarkdown(normalizedExport).lines

    // Assert
    #expect(verbatimExport == source)
    #expect(reimported == normalized)
  }

  @Test func edit_InsideHighlightSpan_ExportsUpdatedHighlightMarkdown() {
    // Arrange
    let model = EditorModel(markdown: "hello ==world==!")

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 11))
    model.insert("!")
    let exported = model.document.exportMarkdown()

    // Assert
    #expect(exported == "hello ==world!==!")
    #expect(RoundTrip.problems(model: model.document.contents, exported: exported).isEmpty)
  }

  @Test func export_LiteralDoubleEqualsWithoutStyle_EscapesToAvoidHighlight() {
    // Arrange
    let line = LineContent(text: Array("==literal==".utf16), spans: [], block: .paragraph)

    // Act
    let exported = MarkdownCodec.exportMarkdown([line])
    let reimported = MarkdownCodec.importMarkdown(exported).lines[0]

    // Assert
    #expect(reimported.string == "==literal==")
    #expect(reimported.spans.isEmpty)
  }

  @Test func htmlCodec_HighlightSpan_RendersMarkTag() {
    // Arrange
    let simple = MarkdownCodec.importMarkdown("hello ==world==!").lines
    let nested = MarkdownCodec.importMarkdown("hello ==a **world** b==!").lines
    let sameRange = MarkdownCodec.importMarkdown("hello ==**world**==!").lines

    // Act
    let simpleHTML = HTMLCodec().encode(simple, metadata: DefaultDocumentMetadata())
    let nestedHTML = HTMLCodec().encode(nested, metadata: DefaultDocumentMetadata())
    let sameRangeHTML = HTMLCodec().encode(sameRange, metadata: DefaultDocumentMetadata())

    // Assert
    #expect(simpleHTML == "<p>hello <mark>world</mark>!</p>")
    #expect(nestedHTML == "<p>hello <mark>a <strong>world</strong> b</mark>!</p>")
    #expect(sameRangeHTML == "<p>hello <strong><mark>world</mark></strong>!</p>")
  }

  @Test func layout_HighlightSpan_RecordsHighlightRangesAndPaintsBackground() throws {
    // Arrange
    let content = MarkdownCodec.importMarkdown("hello ==world==").lines[0]
    let lightTheme = NoteTheme.standard(dark: false)
    let darkTheme = NoteTheme.standard(dark: true)
    let fonts = FontSet(size: lightTheme.bodySize)

    // Act
    let lightLayout = ParagraphLayout(
      units: content.text, content: content, marked: nil, width: 320, theme: lightTheme,
      fonts: fonts, codeHighlighter: nil, attachmentProvider: nil)
    let darkLayout = ParagraphLayout(
      units: content.text, content: content, marked: nil, width: 320, theme: darkTheme,
      fonts: fonts, codeHighlighter: nil, attachmentProvider: nil)

    // Assert
    #expect(lightLayout.highlightRanges == [6..<11])
    #expect(darkLayout.highlightRanges == [6..<11])
    #expect(lightTheme.highlightBackground.alpha > 0)
    #expect(darkTheme.highlightBackground.alpha > 0)

    let highlightRect = try #require(lightLayout.rects(for: 6..<11).first)
    let width = 320
    let height = max(1, Int(ceil(lightLayout.height)) + 4)
    var pixels = [UInt8](repeating: 255, count: width * height * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = try #require(
      CGContext(
        data: &pixels, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    lightLayout.draw(in: context, origin: .zero, fullWidth: CGFloat(width))

    let sampleX = min(width - 1, max(0, Int(highlightRect.midX)))
    let sampleY = min(height - 1, max(0, Int(highlightRect.minY + 3)))
    let offset = (sampleY * width + sampleX) * 4
    let red = pixels[offset]
    let green = pixels[offset + 1]
    let blue = pixels[offset + 2]
    #expect(red > blue && green > blue)
  }
}
