import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct AttachmentHugeDimensionTests {
  @Test(arguments: [
    "![[img.png|9223372036854775807]]",
    "![[img.png|9223372036854775807x10]]",
    "![[img.png|10x9223372036854775807]]",
    "![[img.png|100001]]",
  ])
  func export_ObsidianImageWithAHugeSize_KeepsTheSourceBytes(source: String) {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])

    // Act
    let document = NoteDocument(source: source, codec: codec)
    let exported = document.export(using: codec)

    // Assert
    #expect(exported == source)
  }

  @Test(arguments: ["9223372036854775807", "100001"])
  func parse_ObsidianImageWithAHugeSize_HasNoSizeHint(option: String) throws {
    // Arrange
    let adapter = ObsidianAttachmentSyntaxAdapter()
    let line = Array("![[img.png|\(option)]]".utf16)

    // Act
    let reference = try #require(adapter.parseBlock(line))

    // Assert
    #expect(reference.sizeHint == nil)
    #expect(reference.rawOptions == option)
  }

  @Test(arguments: [
    AttachmentSizeHint(width: 9_223_372_036_854_775_807, height: nil),
    AttachmentSizeHint(width: 1e300, height: nil),
    AttachmentSizeHint(width: 100, height: .infinity),
    AttachmentSizeHint(width: .nan, height: nil),
  ])
  func printBlock_WithAnUnrepresentableSize_DoesNotWriteTheSize(sizeHint: AttachmentSizeHint) {
    // Arrange
    let adapter = ObsidianAttachmentSyntaxAdapter()
    let reference = AttachmentReference(
      source: "img.png",
      alt: "",
      title: nil,
      sizeHint: sizeHint,
      syntaxID: adapter.syntaxID,
      rawOptions: nil
    )

    // Act
    let printed = adapter.printBlock(reference).map { String(decoding: $0, as: UTF16.self) }

    // Assert
    #expect(printed == "![[img.png]]")
  }

  @Test(arguments: [
    AttachmentSizeHint(width: 9_223_372_036_854_775_807, height: nil),
    AttachmentSizeHint(width: 1e300, height: 10),
  ])
  func print_WikiEmbedWithAnUnrepresentableSize_DoesNotWriteTheSize(
    dimensions: AttachmentSizeHint
  ) {
    // Arrange
    let link = ObsidianWikiLink(
      isEmbed: true,
      target: "img.png",
      subpath: nil,
      alias: nil,
      dimensions: dimensions
    )

    // Act
    let printed = ObsidianWikiLinkSyntax.print(link)

    // Assert
    #expect(printed == "![[img.png]]")
  }

  @Test(arguments: [CGFloat(9_223_372_036_854_775_807), 1e300, 100_001])
  func commitSize_WithAHugeWidth_IsRejectedWithoutChangingTheSource(width: CGFloat) {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[img.png|200x100]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document,
      history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
    )
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let resizer = EditorAttachmentResizer()

    // Act
    let outcome = resizer.commitSize(
      AttachmentSizeHint(width: width, height: nil),
      forParagraphID: document.paragraphs[0].id,
      in: model,
      layout: layout,
      visibleRect: CGRect(x: 0, y: 0, width: 480, height: 600)
    )

    // Assert
    #expect(outcome == .invalidSize)
    #expect(document.export(using: codec) == source)
  }

  @Test(arguments: [
    (CGFloat(9_223_372_036_854_775_807), nil as Int?),
    (1e300, nil),
    (-1e300, nil),
    (.infinity, nil),
    (-.infinity, nil),
    (.nan, nil),
    (-100, nil),
    (0, nil),
    (0.4, nil),
    (0.5, 1),
    (100_001, nil),
    (100_000, 100_000),
    (199.6, 200),
  ])
  func dimension_ForEachValue_ReturnsARepresentableInteger(value: CGFloat, expected: Int?) {
    // Act
    let result = AttachmentSizeHint.dimension(value)

    // Assert
    #expect(result == expected)
  }
}
