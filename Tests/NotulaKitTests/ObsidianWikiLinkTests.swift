import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct ObsidianWikiLinkTests {
  @Test func parse_SimpleNote_ReturnsTargetOnly() throws {
    // Arrange
    let source = "[[ノート]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(!parsed.isEmbed)
    #expect(parsed.target == "ノート")
    #expect(parsed.subpath == nil)
    #expect(parsed.alias == nil)
    #expect(parsed.dimensions == nil)
    #expect(!parsed.isBlockReference)
    #expect(parsed.blockID == nil)
    #expect(parsed.pageNumber == nil)
  }

  @Test func parse_NoteWithHeadingAndAlias_ReturnsStructuredFields() throws {
    // Arrange
    let source = "[[ノート#見出し|別名]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(!parsed.isEmbed)
    #expect(parsed.target == "ノート")
    #expect(parsed.subpath == "見出し")
    #expect(parsed.alias == "別名")
    #expect(parsed.dimensions == nil)
    #expect(!parsed.isBlockReference)
  }

  @Test func parse_NestedHeadingSubpath_PreservesFullSubpath() throws {
    // Arrange
    let source = "[[ノート#セクションA#サブ見出しB]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(parsed.target == "ノート")
    #expect(parsed.subpath == "セクションA#サブ見出しB")
    #expect(!parsed.isBlockReference)
  }

  @Test func parse_BlockReference_SetsIsBlockReferenceAndBlockID() throws {
    // Arrange
    let source = "[[ノート#^block-id]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(!parsed.isEmbed)
    #expect(parsed.target == "ノート")
    #expect(parsed.subpath == "^block-id")
    #expect(parsed.isBlockReference)
    #expect(parsed.blockID == "block-id")
    #expect(parsed.pageNumber == nil)
  }

  @Test func parse_SameNoteHeading_ReturnsEmptyTargetAndSubpath() throws {
    // Arrange
    let source = "[[#見出し]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(!parsed.isEmbed)
    #expect(parsed.target.isEmpty)
    #expect(parsed.subpath == "見出し")
    #expect(parsed.alias == nil)
  }

  @Test func parse_ImageEmbedWithWidth_ParsesWidthDimension() throws {
    // Arrange
    let source = "![[画像.png|200]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(parsed.isEmbed)
    #expect(parsed.target == "画像.png")
    #expect(parsed.subpath == nil)
    #expect(parsed.alias == "200")
    #expect(parsed.dimensions == AttachmentSizeHint(width: 200, height: nil))
  }

  @Test func parse_ImageEmbedWithWidthAndHeight_ParsesBothDimensions() throws {
    // Arrange
    let source = "![[画像.png|200x100]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(parsed.isEmbed)
    #expect(parsed.target == "画像.png")
    #expect(parsed.alias == "200x100")
    #expect(parsed.dimensions == AttachmentSizeHint(width: 200, height: 100))
  }

  @Test func parse_NonEmbedNumericAlias_DoesNotParseDimensions() throws {
    // Arrange
    let source = "[[ノート|200]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(!parsed.isEmbed)
    #expect(parsed.alias == "200")
    #expect(parsed.dimensions == nil)
  }

  @Test func parse_PDFEmbedWithPageSubpath_ExtractsPageNumber() throws {
    // Arrange
    let source = "![[doc.pdf#page=3]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(parsed.isEmbed)
    #expect(parsed.target == "doc.pdf")
    #expect(parsed.subpath == "page=3")
    #expect(parsed.pageNumber == 3)
    #expect(!parsed.isBlockReference)
  }

  @Test func parse_NoteWithEmphasisCharacters_PreservesTargetVerbatim() throws {
    // Arrange
    let source = "[[a_b_c]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))

    // Assert
    #expect(parsed.target == "a_b_c")
    #expect(ObsidianWikiLinkSyntax.print(parsed) == source)
  }

  @Test func parse_InvalidInputs_ReturnsNil() {
    // Arrange
    let invalidInputs = [
      "",
      "[[]]",
      "![[]]",
      "[[   ]]",
      "[[#]]",
      "[[|別名]]",
      "[[未閉じ",
      "ノート]]",
      "[[行を\nまたぐ]]",
      "[[外[[内]]",
    ]

    // Act
    let results = invalidInputs.map { ObsidianWikiLinkSyntax.parse($0) }

    // Assert
    #expect(results.allSatisfy { $0 == nil })
  }

  @Test func print_RoundTripAllVariants_PreservesOriginalSyntax() throws {
    // Arrange
    let sources = [
      "[[ノート]]",
      "[[ノート#見出し|別名]]",
      "[[ノート#A#B]]",
      "[[ノート#^block-id]]",
      "[[#見出し]]",
      "![[画像.png|200]]",
      "![[画像.png|200x100]]",
      "![[doc.pdf#page=3]]",
      "[[a_b_c]]",
    ]

    // Act
    let results = try sources.map { source -> (String, ObsidianWikiLink, ObsidianWikiLink) in
      let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))
      let printed = ObsidianWikiLinkSyntax.print(parsed)
      let reparsed = try #require(ObsidianWikiLinkSyntax.parse(printed))
      return (printed, parsed, reparsed)
    }

    // Assert
    for (index, item) in results.enumerated() {
      #expect(item.0 == sources[index])
      #expect(item.2 == item.1)
    }
  }

  @Test func print_EmbedWithDimensionsAndNilAlias_FormatsSizeOption() {
    // Arrange
    let widthOnly = ObsidianWikiLink(
      isEmbed: true,
      target: "画像.png",
      dimensions: AttachmentSizeHint(width: 200, height: nil)
    )
    let widthAndHeight = ObsidianWikiLink(
      isEmbed: true,
      target: "画像.png",
      dimensions: AttachmentSizeHint(width: 200, height: 100)
    )

    // Act
    let printedWidthOnly = ObsidianWikiLinkSyntax.print(widthOnly)
    let printedWidthAndHeight = ObsidianWikiLinkSyntax.print(widthAndHeight)

    // Assert
    #expect(printedWidthOnly == "![[画像.png|200]]")
    #expect(printedWidthAndHeight == "![[画像.png|200x100]]")
  }

  @Test(arguments: [
    "9223372036854775807",
    "9223372036854775807x100",
    "9223372036854775808",
    "99999999999999999999",
    "+100",
    "100001",
    "100001x100",
    "100x100001",
    "1e300",
    "inf",
    "nan",
    "-100",
    "0",
  ])
  func parseAndPrint_OutOfRangeDimensionOption_PreservesAliasWithoutDimensions(
    option: String
  ) throws {
    // Arrange
    let source = "![[a.png|\(option)]]"

    // Act
    let parsed = try #require(ObsidianWikiLinkSyntax.parse(source))
    let printed = ObsidianWikiLinkSyntax.print(parsed)
    let reparsed = try #require(ObsidianWikiLinkSyntax.parse(printed))

    // Assert
    #expect(parsed.dimensions == nil)
    #expect(parsed.alias == option)
    #expect(printed == source)
    #expect(reparsed == parsed)
  }

  @Test(arguments: [
    AttachmentSizeHint(width: CGFloat(Int.max), height: nil),
    AttachmentSizeHint(width: 1e300, height: nil),
    AttachmentSizeHint(width: .infinity, height: nil),
    AttachmentSizeHint(width: -.infinity, height: nil),
    AttachmentSizeHint(width: .nan, height: nil),
    AttachmentSizeHint(width: -100, height: nil),
    AttachmentSizeHint(width: -1e300, height: nil),
    AttachmentSizeHint(width: 0, height: nil),
    AttachmentSizeHint(width: 200, height: CGFloat(Int.max)),
    AttachmentSizeHint(width: 200, height: 1e300),
    AttachmentSizeHint(width: 200, height: .infinity),
    AttachmentSizeHint(width: 200, height: .nan),
    AttachmentSizeHint(width: 200, height: -50),
    AttachmentSizeHint(width: 200, height: -1e300),
    AttachmentSizeHint(width: 100_001, height: nil),
    AttachmentSizeHint(width: 200, height: 100_001),
  ])
  func print_EmbedWithUnsafeDimensions_FallsBackToTargetOnly(dimensions: AttachmentSizeHint) {
    // Arrange
    let link = ObsidianWikiLink(
      isEmbed: true,
      target: "a.png",
      alias: nil,
      dimensions: dimensions
    )

    // Act
    let printed = ObsidianWikiLinkSyntax.print(link)

    // Assert
    #expect(printed == "![[a.png]]")
  }

  @Test func scan_MultipleLinksAndEmbeds_ReturnsExactUTF16Ranges() {
    // Arrange
    let text = "参照: [[ノート#見出し|別名]] と ![[画像.png|200x100]] です。"
    let units = Array(text.utf16)

    // Act
    let matches = ObsidianWikiLinkSyntax.scan(in: text)

    // Assert
    #expect(matches.count == 2)
    #expect(String(decoding: units[matches[0].range], as: UTF16.self) == "[[ノート#見出し|別名]]")
    #expect(matches[0].link.target == "ノート")
    #expect(matches[0].link.subpath == "見出し")
    #expect(matches[0].link.alias == "別名")
    #expect(String(decoding: units[matches[1].range], as: UTF16.self) == "![[画像.png|200x100]]")
    #expect(matches[1].link.isEmbed)
    #expect(matches[1].link.dimensions == AttachmentSizeHint(width: 200, height: 100))
  }

  @Test func scan_CodeSpansAndEscapes_ExcludesProtectedSyntax() {
    // Arrange
    let text = #"\[[除外1]] `[[除外2]]` ``![[除外3|200]]`` \\[[有効1]] [[a_b_c]]"#
    let units = Array(text.utf16)

    // Act
    let matches = ObsidianWikiLinkSyntax.scan(in: text)

    // Assert
    #expect(matches.count == 2)
    #expect(String(decoding: units[matches[0].range], as: UTF16.self) == "[[有効1]]")
    #expect(matches[0].link.target == "有効1")
    #expect(String(decoding: units[matches[1].range], as: UTF16.self) == "[[a_b_c]]")
    #expect(matches[1].link.target == "a_b_c")
  }

  @Test func scan_NestedUnclosedOpeningBracket_RecoversInnerWikiLink() {
    // Arrange
    let text = "[[未閉じ [[内側]]"
    let units = Array(text.utf16)

    // Act
    let matches = ObsidianWikiLinkSyntax.scan(in: text)

    // Assert
    #expect(matches.count == 1)
    #expect(String(decoding: units[matches[0].range], as: UTF16.self) == "[[内側]]")
    #expect(matches[0].link.target == "内側")
  }

  @Test(arguments: [
    "[[a_b_c]]",
    "[[note*1*#sec_2|alias]]",
    "![[img_1.png|200]]",
    "![[img_a_b.png|200x100]]",
    "[[note_1|~~strike~~ and ==mark==]]",
  ])
  func inlineParse_WikiLinkProtectedRegion_PreservesInnerSyntaxAndRoundTrips(source: String) {
    // Act
    let imported = MarkdownCodec.importMarkdown(source).lines
    let line = imported[0]
    let normalized = imported.map { LineContent(text: $0.text, spans: $0.spans, block: $0.block) }

    // Assert
    #expect(line.string == source)
    #expect(line.spans.isEmpty)
    #expect(MarkdownCodec.exportMarkdown(imported) == source)
    #expect(MarkdownCodec.exportMarkdown(normalized) == source)
  }

  @Test func inlineParse_WikiLinkSurroundingMarkdown_KeepsOuterStyles() {
    // Arrange
    let source = "**太字** [[a_b_c]] ![[img_1.png|200]] *斜体* ==重要=="

    // Act
    let line = MarkdownCodec.importMarkdown(source).lines[0]

    // Assert
    #expect(line.string == "太字 [[a_b_c]] ![[img_1.png|200]] 斜体 重要")
    #expect(
      line.spans == [
        InlineSpan(0..<2, .bold),
        InlineSpan(32..<34, .italic),
        InlineSpan(35..<37, .highlight),
      ])
  }

  @Test func inlineParse_CommonMarkNestedBracketLinks_DoNotCollideWithWikiLinks() {
    // Arrange
    let inlineLink = "[[foo]](/url)"
    let referenceLink = "[[foo]][bar]\n\n[bar]: /url"
    let shortcutReference = "[[foo]]\n\n[foo]: /url"

    // Act
    let inlineLine = MarkdownCodec.importMarkdown(inlineLink).lines[0]
    let referenceLine = MarkdownCodec.importMarkdown(referenceLink).lines[0]
    let shortcutLine = MarkdownCodec.importMarkdown(shortcutReference).lines[0]

    // Assert
    #expect(inlineLine.string == "[foo]")
    #expect(inlineLine.spans == [InlineSpan(0..<5, .link("/url"))])
    #expect(referenceLine.string == "[foo]")
    #expect(referenceLine.spans == [InlineSpan(0..<5, .link("/url"))])
    #expect(shortcutLine.string == "[foo]")
    #expect(shortcutLine.spans == [InlineSpan(1..<4, .link("/url"))])
  }

  @Test func inlineParse_EscapedAndUnclosedWikiLink_AllowsFollowingMarkdown() {
    // Arrange
    let escaped = #"\[[*italic*]]"#
    let unclosed = "[[unclosed *italic*"

    // Act
    let escapedLine = MarkdownCodec.importMarkdown(escaped).lines[0]
    let unclosedLine = MarkdownCodec.importMarkdown(unclosed).lines[0]

    // Assert
    #expect(escapedLine.string == "[[italic]]")
    #expect(escapedLine.spans == [InlineSpan(2..<8, .italic)])
    #expect(unclosedLine.string == "[[unclosed italic")
    #expect(unclosedLine.spans == [InlineSpan(11..<17, .italic)])
  }
}
