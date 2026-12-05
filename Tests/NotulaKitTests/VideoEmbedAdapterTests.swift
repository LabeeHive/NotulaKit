import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct VideoEmbedAdapterTests {
  @Test(arguments: [
    "https://youtu.be/dQw4w9WgXcQ?t=42", "![映画](media/clip.mp4)", "![[clip.mp4|400x225]]",
    "![海](media/coast.png)",
  ])
  func insertAttachment_EmptyParagraph_RendersAndUndoesWithoutChangingSource(source: String) {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      VideoEmbedAttachmentAdapter(), ObsidianAttachmentSyntaxAdapter(),
      GFMAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let model = EditorModel(
      markdown: "", history: History(groupDelay: 0, maxEntries: 10, now: { 0 }))

    // Act
    let inserted = model.insertAttachment(source, adapters: adapters)
    let saved = model.document.export(using: codec)
    model.undo()

    // Assert
    #expect(inserted)
    #expect(saved == source)
    #expect(model.document.export(using: codec).isEmpty)
  }

  @Test(arguments: ["text", "# Title", "~~~\n\n~~~", "    preceding code"])
  func insertAttachment_OccupiedParagraph_LeavesSurroundingTextAlone(source: String) {
    // Arrange
    let model = EditorModel(
      markdown: source, history: History(groupDelay: 0, maxEntries: 10, now: { 0 }))

    // Act
    let inserted = model.insertAttachment(
      "https://youtu.be/dQw4w9WgXcQ", adapters: [VideoEmbedAttachmentAdapter()])

    // Assert
    #expect(!inserted)
    #expect(model.document.export(using: GFMMarkdownCodec()) == source)
  }

  @Test(arguments: ["\(Int.max)h", "\(Int.max)m", "\(Int.max)s1s", "1h\(Int.max)s"])
  func detect_OverflowingTimestamp_PreservesVideoWithoutOffset(timestamp: String) {
    // Arrange
    let url = "https://youtu.be/dQw4w9WgXcQ?t=\(timestamp)"

    // Act
    let provider = EmbedProvider.detect(urlString: url)

    // Assert
    #expect(provider == .youtube(videoID: "dQw4w9WgXcQ", startSeconds: nil))
  }

  @Test func detect_YouTubeURLVariants_ExtractsVideoIDAndStartSeconds() {
    // Arrange
    let watchURL = "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    let watchWithSeconds = "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=90"
    let watchWithHMS = "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1m30s"
    let shortLink = "https://youtu.be/dQw4w9WgXcQ?t=1h2m3s"
    let shortsURL = "https://www.youtube.com/shorts/abcDEF123_-"
    let embedURL = "https://www.youtube.com/embed/dQw4w9WgXcQ?start=45"
    let mobileURL = "https://m.youtube.com/watch?v=dQw4w9WgXcQ"

    // Act
    let watch = EmbedProvider.detect(urlString: watchURL)
    let withSeconds = EmbedProvider.detect(urlString: watchWithSeconds)
    let withHMS = EmbedProvider.detect(urlString: watchWithHMS)
    let short = EmbedProvider.detect(urlString: shortLink)
    let shorts = EmbedProvider.detect(urlString: shortsURL)
    let embed = EmbedProvider.detect(urlString: embedURL)
    let mobile = EmbedProvider.detect(urlString: mobileURL)

    // Assert
    #expect(watch == .youtube(videoID: "dQw4w9WgXcQ", startSeconds: nil))
    #expect(withSeconds == .youtube(videoID: "dQw4w9WgXcQ", startSeconds: 90))
    #expect(withHMS == .youtube(videoID: "dQw4w9WgXcQ", startSeconds: 90))
    #expect(short == .youtube(videoID: "dQw4w9WgXcQ", startSeconds: 3723))
    #expect(shorts == .youtube(videoID: "abcDEF123_-", startSeconds: nil))
    #expect(embed == .youtube(videoID: "dQw4w9WgXcQ", startSeconds: 45))
    #expect(mobile == .youtube(videoID: "dQw4w9WgXcQ", startSeconds: nil))
  }

  @Test func detect_VimeoURLVariants_ExtractsNumericVideoID() {
    // Arrange
    let standardURL = "https://vimeo.com/123456789"
    let playerURL = "https://player.vimeo.com/video/987654321?h=abcdef"
    let nonNumericURL = "https://vimeo.com/channels"

    // Act
    let standard = EmbedProvider.detect(urlString: standardURL)
    let player = EmbedProvider.detect(urlString: playerURL)
    let nonNumeric = EmbedProvider.detect(urlString: nonNumericURL)

    // Assert
    #expect(standard == .vimeo(videoID: "123456789"))
    #expect(player == .vimeo(videoID: "987654321"))
    #expect(nonNumeric == .generic)
  }

  @Test func detect_MediaExtensionsWithQueryAndFragment_ClassifiesMediaKind() {
    // Arrange
    let urls = [
      ("clips/demo.mp4?v=1", EmbedProvider.videoFile),
      ("https://cdn.example.com/movie.MOV#t=5", EmbedProvider.videoFile),
      ("clip.m4v", EmbedProvider.videoFile),
      ("clip.webm", EmbedProvider.videoFile),
      ("podcast.mp3?token=abc", EmbedProvider.audioFile),
      ("voice.m4a#t=10", EmbedProvider.audioFile),
      ("track.wav", EmbedProvider.audioFile),
      ("stream.aac", EmbedProvider.audioFile),
      ("paper.pdf#page=3", EmbedProvider.pdf),
      ("diagram.png?w=400", EmbedProvider.image),
      ("photo.jpg", EmbedProvider.image),
      ("photo.jpeg", EmbedProvider.image),
      ("anim.gif", EmbedProvider.image),
      ("hero.webp#top", EmbedProvider.image),
      ("camera.heic", EmbedProvider.image),
      ("icon.svg", EmbedProvider.image),
    ]

    // Act
    let results = urls.map { EmbedProvider.detect(urlString: $0.0) }

    // Assert
    for (index, expected) in urls.enumerated() {
      #expect(results[index] == expected.1)
    }
  }

  @Test func detect_GenericAndInvalidURLs_ReturnsGeneric() {
    // Arrange
    let candidates = [
      "https://example.com/articles/notula",
      "https://example.mov",
      "https://www.youtube.com/watch?v=short",
      "https://www.youtube.com/watch?v=bad!chars!!",
      "https://vimeo.com/12345abc",
      "not a url",
    ]

    // Act
    let results = candidates.map(EmbedProvider.detect(urlString:))

    // Assert
    for result in results {
      #expect(result == .generic)
    }
  }

  @Test func parseAndPrint_StandaloneVideoURL_RoundTripsAsEmbed() throws {
    // Arrange
    let adapter = VideoEmbedAttachmentAdapter()
    let youtubeLine = "  https://youtu.be/dQw4w9WgXcQ?t=90  "
    let vimeoLine = "https://vimeo.com/123456789"

    // Act
    let parsedYouTube = try #require(adapter.parseBlock(Array(youtubeLine.utf16)))
    let printedYouTube = try #require(adapter.printBlock(parsedYouTube))
    let parsedVimeo = try #require(adapter.parseBlock(Array(vimeoLine.utf16)))
    let printedVimeo = try #require(adapter.printBlock(parsedVimeo))

    // Assert
    #expect(parsedYouTube.source == "https://youtu.be/dQw4w9WgXcQ?t=90")
    #expect(parsedYouTube.alt.isEmpty)
    #expect(parsedYouTube.title == nil)
    #expect(parsedYouTube.sizeHint == nil)
    #expect(parsedYouTube.syntaxID == "embed")
    #expect(parsedYouTube.rawOptions == nil)
    #expect(String(decoding: printedYouTube, as: UTF16.self) == "https://youtu.be/dQw4w9WgXcQ?t=90")
    #expect(parsedVimeo.source == "https://vimeo.com/123456789")
    #expect(parsedVimeo.syntaxID == "embed")
    #expect(String(decoding: printedVimeo, as: UTF16.self) == "https://vimeo.com/123456789")
  }

  @Test func parseAndPrint_TitledVideoEmbed_PreservesAltAndRoundTrips() throws {
    // Arrange
    let adapter = VideoEmbedAttachmentAdapter()
    let youtubeSource = "![Launch Keynote](https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1m30s)"
    let vimeoSource = "![Product Demo](https://player.vimeo.com/video/123456789)"

    // Act
    let parsedYouTube = try #require(adapter.parseBlock(Array(youtubeSource.utf16)))
    let printedYouTube = try #require(adapter.printBlock(parsedYouTube))
    let parsedVimeo = try #require(adapter.parseBlock(Array(vimeoSource.utf16)))
    let printedVimeo = try #require(adapter.printBlock(parsedVimeo))

    // Assert
    #expect(parsedYouTube.source == "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1m30s")
    #expect(parsedYouTube.alt == "Launch Keynote")
    #expect(parsedYouTube.syntaxID == "embed")
    #expect(String(decoding: printedYouTube, as: UTF16.self) == youtubeSource)
    #expect(parsedVimeo.source == "https://player.vimeo.com/video/123456789")
    #expect(parsedVimeo.alt == "Product Demo")
    #expect(parsedVimeo.syntaxID == "embed")
    #expect(String(decoding: printedVimeo, as: UTF16.self) == vimeoSource)
  }

  @Test func parseBlock_NonVideoLines_ReturnsNil() {
    // Arrange
    let adapter = VideoEmbedAttachmentAdapter()
    let lines = [
      "https://example.com/page",
      "![Screenshot](https://example.com/image.png)",
      "https://youtu.be/dQw4w9WgXcQ extra text",
      "Watch https://youtu.be/dQw4w9WgXcQ",
      "![Video](https://example.com/watch?v=dQw4w9WgXcQ)",
      "",
    ]

    // Act
    let results = lines.map { adapter.parseBlock(Array($0.utf16)) }

    // Assert
    for result in results {
      #expect(result == nil)
    }
  }
}
