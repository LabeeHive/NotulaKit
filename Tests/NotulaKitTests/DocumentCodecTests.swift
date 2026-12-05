import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct DocumentCodecTests {
  @Test func decodeAndExport_GFMCodec_PreservesBytesAndSupportsPlainTextPresentation() {
    // Arrange
    let source = "# Heading\r\n- **Bold** item\r\nPlain"
    let gfm = GFMMarkdownCodec()
    let plain = PlainTextCodec()

    // Act
    let document = NoteDocument(source: source, codec: gfm)
    let exportedGFM = document.export(using: gfm)
    let exportedPlain = document.export(using: plain)

    // Assert
    #expect(GFMMarkdownCodec.formatIdentifier == "gfm-markdown")
    #expect(PlainTextCodec.formatIdentifier == "plain-text")
    #expect(exportedGFM.utf8.elementsEqual(source.utf8))
    #expect(exportedPlain == "Heading\r\nBold item\r\nPlain")
  }

  @Test func decodeAndExport_PlainTextCodec_PreservesMixedLineEndingsAndSyntaxLiterals() {
    // Arrange
    let source = "# not heading\rsecond\nthird\r\nfourth"
    let plain = PlainTextCodec()

    // Act
    let document = NoteDocument(source: source, codec: plain)
    let exported = document.export(using: plain)

    // Assert
    #expect(
      document.contents.map(\.block.kind) == [.paragraph, .paragraph, .paragraph, .paragraph])
    #expect(exported.utf8.elementsEqual(source.utf8))
  }

  @Test func editorModel_GenericCodecSelectionAndExternalUpdate_WorksAcrossCodecs() {
    // Arrange
    let model = EditorModel(markdown: "# Title\nHello **world**")
    model.select(
      anchor: TextPosition(paragraph: 1, offset: 0),
      head: TextPosition(paragraph: 1, offset: 11))

    // Act
    let htmlFragment = model.selectedContent(using: HTMLCodec())
    let plainFragment = model.selectedContent(using: PlainTextCodec())
    let applied = model.applyExternal(source: "plain line 1\nplain line 2", codec: PlainTextCodec())

    // Assert
    #expect(htmlFragment == "<p>Hello <strong>world</strong></p>")
    #expect(plainFragment == "Hello world")
    #expect(applied)
    #expect(model.document.contents.map(\.string) == ["plain line 1", "plain line 2"])
  }

  @Test func protocolHierarchy_CodecsAndEncoders_SeparatesBidirectionalFromOneWay() {
    // Arrange
    let document = NoteDocument(source: "# Title\n\n**Bold**", codec: GFMMarkdownCodec())
    let gfm: any DocumentEncoderProtocol = GFMMarkdownCodec()
    let plain: any DocumentEncoderProtocol = PlainTextCodec()
    let html: any DocumentEncoderProtocol = HTMLCodec()

    // Act
    let exportedHTML = document.export(using: HTMLCodec())
    let isGFMBidirectional = (gfm as Any) is any DocumentCodecProtocol
    let isPlainBidirectional = (plain as Any) is any DocumentCodecProtocol
    let isHTMLBidirectional = (html as Any) is any DocumentCodecProtocol

    // Assert
    #expect(exportedHTML == "<h1>Title</h1>\n<p><strong>Bold</strong></p>")
    #expect(isGFMBidirectional)
    #expect(isPlainBidirectional)
    #expect(!isHTMLBidirectional)
  }
}
