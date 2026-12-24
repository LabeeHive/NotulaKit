import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorDropAndPastePayloadTests {
  private static let documentID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x0A, 0x01))

  @Test func dropItemAndPayload_AllCases_PreserveValuesAndEquality() throws {
    // Arrange
    let imageData = Data([0x89, 0x50, 0x4E, 0x47])
    let fileURL = URL(fileURLWithPath: "/tmp/sample.png")
    let webURL = try #require(URL(string: "https://example.com/docs"))
    let anchor = EditorInsertionAnchor(
      documentID: Self.documentID,
      paragraphID: 1,
      offset: 4,
      revision: 2
    )
    let items: [EditorDropItem] = [
      .image(data: imageData, contentType: "public.png", suggestedFilename: "clip.png"),
      .fileURL(fileURL),
      .url(webURL),
      .text("note"),
    ]

    // Act
    let first = EditorDropPayload(items: items, anchor: anchor)
    let second = EditorDropPayload(items: items, anchor: anchor)

    // Assert
    #expect(first == second)
    #expect(first.items.count == 4)
    #expect(first.anchor == anchor)
    #expect(
      first.items[0]
        == .image(data: imageData, contentType: "public.png", suggestedFilename: "clip.png"))
    #expect(first.items[1] == .fileURL(fileURL))
    #expect(first.items[2] == .url(webURL))
    #expect(first.items[3] == .text("note"))
  }

  @Test func pastePayload_HasRichPayloadAndRawConversion_ReflectsAttachedMediaChannels() throws {
    // Arrange
    let anchor = EditorInsertionAnchor(
      documentID: Self.documentID,
      paragraphID: 3,
      offset: 0,
      revision: 7
    )
    let pngImage = EditorPastedImage(
      data: Data([0x01, 0x02]),
      contentType: "public.png",
      suggestedFilename: "shot.png"
    )
    let defaultNamedImage = EditorPastedImage(data: Data([0x03]), contentType: "public.jpeg")
    let fileURL = URL(fileURLWithPath: "/tmp/report.pdf")
    let webURL = try #require(URL(string: "https://example.org/guide"))

    let emptyRaw = EditorRawPasteContent()
    let textOnlyRaw = EditorRawPasteContent(
      plainText: "hello",
      markdown: "**hello**",
      html: "<p>hello</p>"
    )
    let imageRaw = EditorRawPasteContent(images: [pngImage])
    let fileRaw = EditorRawPasteContent(fileURLs: [fileURL])
    let urlRaw = EditorRawPasteContent(urls: [webURL])

    // Act
    let emptyPayload = emptyRaw.payload(anchor: anchor)
    let textOnlyPayload = textOnlyRaw.payload(anchor: anchor)
    let imagePayload = imageRaw.payload(anchor: anchor)
    let filePayload = fileRaw.payload(anchor: anchor)
    let urlPayload = urlRaw.payload(anchor: anchor)

    // Assert
    #expect(!emptyRaw.hasAnyContent)
    #expect(!emptyRaw.hasRichPayload)
    #expect(!emptyPayload.hasRichPayload)
    #expect(textOnlyRaw.hasAnyContent)
    #expect(!textOnlyRaw.hasRichPayload)
    #expect(!textOnlyPayload.hasRichPayload)
    #expect(textOnlyPayload.plainText == "hello")
    #expect(textOnlyPayload.markdown == "**hello**")
    #expect(textOnlyPayload.html == "<p>hello</p>")
    #expect(imagePayload.hasRichPayload)
    #expect(imagePayload.images == [pngImage])
    #expect(defaultNamedImage.suggestedFilename == nil)
    #expect(filePayload.hasRichPayload)
    #expect(filePayload.fileURLs == [fileURL])
    #expect(urlPayload.hasRichPayload)
    #expect(urlPayload.urls == [webURL])
    #expect(urlPayload.anchor == anchor)
  }

  @Test func dropFallback_ImagesAndFileURLsOnly_ReturnsNil() {
    // Arrange
    let localFile = URL(fileURLWithPath: "/tmp/photo.png")
    let items: [EditorDropItem] = [
      .image(data: Data([0xAA, 0xBB]), contentType: "public.png", suggestedFilename: nil),
      .fileURL(localFile),
      .url(localFile),
      .text(""),
    ]

    // Act
    let payload = EditorDropFallback.insertionPayload(for: items)
    let emptyPayload = EditorDropFallback.insertionPayload(for: [])

    // Assert
    #expect(payload == nil)
    #expect(emptyPayload == nil)
  }

  @Test func dropFallback_SingleURLOrSingleText_ReturnsDirectPayload() throws {
    // Arrange
    let webURL = try #require(URL(string: "https://example.com/article"))

    // Act
    let urlPayload = EditorDropFallback.insertionPayload(for: [.url(webURL)])
    let textPayload = EditorDropFallback.insertionPayload(for: [.text("Dropped text")])

    // Assert
    #expect(urlPayload == .link(title: webURL.absoluteString, url: webURL.absoluteString))
    #expect(textPayload == .text("Dropped text"))
  }

  @Test func dropFallback_MixedItems_SkipsMediaAndInsertsRemainingItemsInSingleUndo() throws {
    // Arrange
    let firstURL = try #require(URL(string: "https://example.com/one"))
    let secondURL = try #require(URL(string: "https://example.com/two"))
    let items: [EditorDropItem] = [
      .image(data: Data([0x89, 0x50]), contentType: "public.png", suggestedFilename: "a.png"),
      .url(firstURL),
      .fileURL(URL(fileURLWithPath: "/tmp/local.pdf")),
      .text("Middle"),
      .url(secondURL),
    ]
    let model = EditorModel(markdown: "Start ", history: Live.makeHistory())
    model.setCaret(TextPosition(paragraph: 0, offset: 6))
    let anchor = EditorInsertionCoordinator.capture(from: model, documentID: Self.documentID)

    // Act
    let payload = try #require(EditorDropFallback.insertionPayload(for: items))
    let outcome = EditorInsertionCoordinator.apply(
      payload,
      at: anchor,
      in: model,
      documentID: Self.documentID
    )
    let markdownAfterInsert = model.document.exportMarkdown()
    model.undo()
    let markdownAfterUndo = model.document.exportMarkdown()

    // Assert
    #expect(
      payload
        == .items([
          .link(title: firstURL.absoluteString, url: firstURL.absoluteString),
          .text("\n"),
          .text("Middle"),
          .text("\n"),
          .link(title: secondURL.absoluteString, url: secondURL.absoluteString),
        ])
    )
    #expect(outcome == .applied)
    #expect(
      markdownAfterInsert
        == "Start https://example.com/one\nMiddle\nhttps://example.com/two"
    )
    #expect(markdownAfterUndo == "Start ")
  }

  @Test func dropFallback_TextEndingWithNewline_DoesNotInsertDuplicateSeparator() throws {
    // Arrange
    let webURL = try #require(URL(string: "https://example.com/next"))
    let items: [EditorDropItem] = [
      .text("Line one\n"),
      .url(webURL),
    ]

    // Act
    let payload = EditorDropFallback.insertionPayload(for: items)

    // Assert
    #expect(
      payload
        == .items([
          .text("Line one\n"),
          .link(title: webURL.absoluteString, url: webURL.absoluteString),
        ])
    )
  }
}
