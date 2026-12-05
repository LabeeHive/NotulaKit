import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct AttachmentAdapterTests {
  @Test func parseAndPrint_GFMAdapter_HandlesDestinationsTitlesAndEscapes() throws {
    // Arrange
    let adapter = GFMAttachmentSyntaxAdapter()
    let source = #"![alt \[1\]](<images/my photo.png> "Caption")"#

    // Act
    let parsed = try #require(adapter.parseBlock(Array(source.utf16)))
    let printed = try #require(adapter.printBlock(parsed))

    // Assert
    #expect(parsed.source == "images/my photo.png")
    #expect(parsed.alt == "alt [1]")
    #expect(parsed.title == "Caption")
    #expect(parsed.syntaxID == "gfm")
    #expect(String(decoding: printed, as: UTF16.self) == source)
  }

  @Test func parseAndPrint_ObsidianAdapter_HandlesSubpathSizeHintAndAlias() throws {
    // Arrange
    let adapter = ObsidianAttachmentSyntaxAdapter()
    let sized = "![[paper.pdf#page=3|400x300]]"
    let aliased = "![[diagram.png|Architecture]]"

    // Act
    let parsedSized = try #require(adapter.parseBlock(Array(sized.utf16)))
    let parsedAliased = try #require(adapter.parseBlock(Array(aliased.utf16)))
    let printedSized = try #require(adapter.printBlock(parsedSized))
    let printedAliased = try #require(adapter.printBlock(parsedAliased))

    // Assert
    #expect(parsedSized.source == "paper.pdf#page=3")
    #expect(parsedSized.sizeHint == AttachmentSizeHint(width: 400, height: 300))
    #expect(parsedSized.alt.isEmpty)
    #expect(String(decoding: printedSized, as: UTF16.self) == sized)
    #expect(parsedAliased.source == "diagram.png")
    #expect(parsedAliased.sizeHint == nil)
    #expect(parsedAliased.alt == "Architecture")
    #expect(String(decoding: printedAliased, as: UTF16.self) == aliased)
  }

  @Test(arguments: [
    "9223372036854775807",
    "9223372036854775807x9223372036854775807",
    "9223372036854775808",
    "99999999999999999999",
    "+9223372036854775807",
    "+100",
    "100x+200",
    "100001",
    "100001x100",
    "100x100001",
    "1e300",
    "inf",
    "nan",
    "-100",
    "-100x200",
    "0",
  ])
  func parseAndPrint_ObsidianAdapterOutOfRangeSizeOption_PreservesRawOption(option: String) throws {
    // Arrange
    let adapter = ObsidianAttachmentSyntaxAdapter()
    let source = "![[a.png|\(option)]]"
    let sourceUnits = Array(source.utf16)

    // Act
    let parsed = try #require(adapter.parseBlock(sourceUnits))
    let printed = try #require(adapter.printBlock(parsed))
    let reparsed = try #require(adapter.parseBlock(printed))

    // Assert
    #expect(parsed.sizeHint == nil)
    #expect(parsed.rawOptions == option)
    #expect(parsed.alt == option)
    #expect(printed == sourceUnits)
    #expect(reparsed == parsed)
  }

  @Test(arguments: [
    AttachmentSizeHint(width: CGFloat(Int.max)),
    AttachmentSizeHint(width: 1e300),
    AttachmentSizeHint(width: .infinity),
    AttachmentSizeHint(width: -.infinity),
    AttachmentSizeHint(width: .nan),
    AttachmentSizeHint(width: -100),
    AttachmentSizeHint(width: -1e300),
    AttachmentSizeHint(width: 0),
    AttachmentSizeHint(width: 200, height: CGFloat(Int.max)),
    AttachmentSizeHint(width: 200, height: 1e300),
    AttachmentSizeHint(width: 200, height: .infinity),
    AttachmentSizeHint(width: 200, height: .nan),
    AttachmentSizeHint(width: 200, height: -50),
    AttachmentSizeHint(width: 200, height: -1e300),
    AttachmentSizeHint(width: 100_001),
    AttachmentSizeHint(width: 200, height: 100_001),
  ])
  func printBlock_ObsidianAdapterUnsafeSizeHint_FallsBackSafely(
    sizeHint: AttachmentSizeHint
  ) throws {
    // Arrange
    let adapter = ObsidianAttachmentSyntaxAdapter()
    let withoutAlt = AttachmentReference(
      source: "a.png",
      sizeHint: sizeHint,
      syntaxID: "obsidian",
      rawOptions: nil
    )
    let withAlt = AttachmentReference(
      source: "a.png",
      alt: "Caption",
      sizeHint: sizeHint,
      syntaxID: "obsidian",
      rawOptions: nil
    )

    // Act
    let printedWithoutAlt = try #require(adapter.printBlock(withoutAlt))
    let printedWithAlt = try #require(adapter.printBlock(withAlt))

    // Assert
    #expect(String(decoding: printedWithoutAlt, as: UTF16.self) == "![[a.png]]")
    #expect(String(decoding: printedWithAlt, as: UTF16.self) == "![[a.png|Caption]]")
  }

  @Test(arguments: [
    ("100000", AttachmentSizeHint(width: 100_000, height: nil)),
    ("100000x100000", AttachmentSizeHint(width: 100_000, height: 100_000)),
  ])
  func parseAndPrint_ObsidianAdapterMaximumSizeOption_ParsesAndRoundTrips(
    option: String,
    expectedSizeHint: AttachmentSizeHint
  ) throws {
    // Arrange
    let adapter = ObsidianAttachmentSyntaxAdapter()
    let source = "![[a.png|\(option)]]"
    let sourceUnits = Array(source.utf16)

    // Act
    let parsed = try #require(adapter.parseBlock(sourceUnits))
    let printed = try #require(adapter.printBlock(parsed))
    let reparsed = try #require(adapter.parseBlock(printed))

    // Assert
    #expect(parsed.sizeHint == expectedSizeHint)
    #expect(parsed.alt.isEmpty)
    #expect(parsed.rawOptions == option)
    #expect(printed == sourceUnits)
    #expect(reparsed == parsed)
  }

  @Test(arguments: [
    ("C:\\images\\a.png", nil as String?),
    ("a\\ b.png", nil as String?),
    ("a\\", nil as String?),
    ("a\\", "Caption" as String?),
  ])
  func parseAndPrint_GFMAdapterDestinationWithBackslashes_PreservesSource(
    source: String, title: String?
  ) throws {
    // Arrange
    let adapter = GFMAttachmentSyntaxAdapter()
    let reference = AttachmentReference(source: source, alt: "img", title: title, syntaxID: "gfm")

    // Act
    let printed = try #require(adapter.printBlock(reference))
    let reparsed = try #require(adapter.parseBlock(printed))

    // Assert
    #expect(reparsed.source == source)
    #expect(reparsed.alt == "img")
    #expect(reparsed.title == title)
    #expect(reparsed.syntaxID == "gfm")
  }
}
