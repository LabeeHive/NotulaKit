import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct AttachmentIntegrationTests {
  private final class SpyAttachmentProvider: AttachmentProviderProtocol {
    var descriptors: [String: AttachmentDescriptor] = [:]
    var visibleRequests: [AttachmentRequest] = []
    var prefetchRequests: [AttachmentRequest] = []
    var drawnSources: [String] = []

    func cachedDescriptor(
      for reference: AttachmentReference, maxWidth: CGFloat
    ) -> AttachmentDescriptor {
      descriptors[reference.source] ?? AttachmentDescriptor(kind: .image, state: .placeholder)
    }

    func updateVisibleAttachments(
      visible: [AttachmentRequest], prefetch: [AttachmentRequest]
    ) {
      visibleRequests = visible
      prefetchRequests = prefetch
    }

    func drawAttachment(
      _ reference: AttachmentReference, descriptor: AttachmentDescriptor,
      in context: CGContext, rect: CGRect, theme: NoteTheme
    ) -> Bool {
      drawnSources.append(reference.source)
      return true
    }
  }

  @Test(arguments: ["backspace", "delete", "range", "paste", "typing"])
  func edit_ImageBoundary_PreservesFollowingTextAndUndo(action: String) {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let image = "![x](a.png)"
    let source = image + "\nKeep me"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0, maxEntries: 20, now: { 0 }))

    // Act
    let expected: String
    switch action {
    case "backspace":
      model.setCaret(TextPosition(paragraph: 1, offset: 0))
      model.deleteBackward()
      expected = "Keep me"
    case "delete":
      model.deleteForward()
      expected = "Keep me"
    case "range":
      model.select(anchor: model.caret, head: TextPosition(paragraph: 1, offset: 4))
      model.insert("Read")
      expected = "Read me"
    case "paste":
      model.insertMarkdown("**XYZ**")
      expected = image + "\n**XYZ**\nKeep me"
    default:
      model.insert("XYZ")
      expected = image + "\nXYZ\nKeep me"
    }
    let edited = document.export(using: codec)
    let reopened = NoteDocument(source: edited, codec: codec)
    let contents = document.contents
    model.undo()

    // Assert
    #expect(model.lastError == nil)
    #expect(edited == expected)
    #expect(reopened.contents == contents)
    #expect(document.export(using: codec) == source)
  }

  @Test func codecAndLayout_AttachmentsWithAdapters_RoundTripHitTestAndAsyncResize() {
    // Arrange
    let source = """
      # Gallery
      ![Logo](images/logo.png "Brand")
      ![[paper.pdf#page=2|300x200]]
      https://youtu.be/dQw4w9WgXcQ
      """
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
      VideoEmbedAttachmentAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let provider = SpyAttachmentProvider()
    layout.attachmentProvider = provider
    layout.update(model)

    // Act
    let exported = document.export(using: codec)
    let html = document.export(using: HTMLCodec())
    _ = layout.prepare(visible: CGRect(x: 0, y: 0, width: 480, height: 800))
    let logoID = model.document.paragraphs[1].id
    let beforeHeight = layout.layout(1).height
    provider.descriptors["images/logo.png"] = AttachmentDescriptor(
      kind: .image, state: .ready, intrinsicSize: CGSize(width: 400, height: 300),
      contentVersion: 1)
    _ = layout.invalidateParagraphs(
      ids: [logoID], visible: CGRect(x: 0, y: 0, width: 480, height: 800))
    let afterHeight = layout.layout(1).height
    let hit = layout.attachmentHit(at: CGPoint(x: 40, y: layout.top(of: 1) + 20))

    // Assert
    #expect(exported.utf8.elementsEqual(source.utf8))
    #expect(model.document.paragraphs[1].content.block.kind.isAttachment)
    #expect(model.document.paragraphs[2].content.block.kind.isAttachment)
    #expect(model.document.paragraphs[3].content.block.kind.isAttachment)
    #expect(
      html.contains("<figure><img src=\"images/logo.png\" alt=\"Logo\" title=\"Brand\" /></figure>")
    )
    #expect(beforeHeight == 144)
    #expect(afterHeight == 304)
    #expect(hit?.paragraphIndex == 1)
    #expect(hit?.reference.source == "images/logo.png")
    #expect(provider.visibleRequests.count == 3)
  }

  @Test func codecAndLayout_OutOfRangeObsidianDimensions_PreservesSourceAndFiniteLayout() {
    // Arrange
    let source = """
      ![[a.png|9223372036854775807]]
      ![[a.png|9223372036854775808]]
      ![[a.png|1e300]]
      ![[a.png|inf]]
      ![[a.png|nan]]
      ![[a.png|-100]]
      """
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    let provider = SpyAttachmentProvider()
    layout.attachmentProvider = provider
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 2000)

    // Act
    _ = layout.prepare(visible: visible)
    let heights = (0..<model.document.count).map { layout.layout($0).height }
    let totalHeight = layout.totalHeight
    let hits = (0..<model.document.count).map {
      layout.attachmentHit(at: CGPoint(x: 40, y: layout.top(of: $0) + 20))
    }
    let exported = document.export(using: codec)
    let html = document.export(using: HTMLCodec())
    let reloaded = NoteDocument(source: exported, codec: codec)
    let reloadedExport = reloaded.export(using: codec)

    // Assert
    #expect(model.document.count == 6)
    #expect(model.document.paragraphs.allSatisfy { $0.content.block.kind.isAttachment })
    #expect(heights.allSatisfy { $0.isFinite && $0 > 0 })
    #expect(totalHeight.isFinite && totalHeight > 0)
    for (index, hit) in hits.enumerated() {
      #expect(hit?.paragraphIndex == index)
      #expect(hit?.reference.source == "a.png")
    }
    #expect(exported.utf8.elementsEqual(source.utf8))
    #expect(reloadedExport.utf8.elementsEqual(source.utf8))
    #expect(html.contains("<figure><img src=\"a.png\""))
    #expect(provider.visibleRequests.count == 6)
  }

  @Test func layout_ExtremeModelSizeHintsAndDescriptors_StaysFinite() {
    // Arrange
    let hints = [
      AttachmentSizeHint(width: CGFloat(Int.max), height: nil),
      AttachmentSizeHint(width: 1e300, height: nil),
      AttachmentSizeHint(width: -1e300, height: nil),
      AttachmentSizeHint(width: .infinity, height: nil),
      AttachmentSizeHint(width: -.infinity, height: nil),
      AttachmentSizeHint(width: .nan, height: nil),
      AttachmentSizeHint(width: -100, height: nil),
      AttachmentSizeHint(width: 200, height: .infinity),
      AttachmentSizeHint(width: 200, height: 1e300),
      AttachmentSizeHint(width: 200, height: -1e300),
    ]
    let hintLines = hints.enumerated().map { index, hint in
      let reference = AttachmentReference(
        source: "hint-\(index).png", alt: "", title: nil, sizeHint: hint,
        syntaxID: "obsidian", rawOptions: nil)
      return LineContent(block: BlockStyle(kind: .attachment(reference)))
    }
    let providerSources = [
      "provider-inf-size.png",
      "provider-tiny-ratio.png",
      "provider-nan-ratio.png",
      "provider-inf-ratio.png",
    ]
    let providerLines = providerSources.map { source in
      let reference = AttachmentReference(
        source: source, alt: "", title: nil, sizeHint: nil,
        syntaxID: "obsidian", rawOptions: nil)
      return LineContent(block: BlockStyle(kind: .attachment(reference)))
    }
    let provider = SpyAttachmentProvider()
    provider.descriptors["provider-inf-size.png"] = AttachmentDescriptor(
      kind: .image, state: .ready,
      intrinsicSize: CGSize(width: CGFloat.infinity, height: CGFloat.infinity),
      contentVersion: 1)
    provider.descriptors["provider-tiny-ratio.png"] = AttachmentDescriptor(
      kind: .image, state: .ready, aspectRatio: 1e-308, contentVersion: 1)
    provider.descriptors["provider-nan-ratio.png"] = AttachmentDescriptor(
      kind: .image, state: .ready, aspectRatio: .nan, contentVersion: 1)
    provider.descriptors["provider-inf-ratio.png"] = AttachmentDescriptor(
      kind: .image, state: .ready, aspectRatio: .infinity, contentVersion: 1)
    let document = NoteDocument(contents: hintLines + providerLines)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.attachmentProvider = provider
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 4000)

    // Act
    _ = layout.prepare(visible: visible)
    let heights = (0..<model.document.count).map { layout.layout($0).height }
    let totalHeight = layout.totalHeight

    // Assert
    #expect(heights.allSatisfy { $0.isFinite && $0 > 0 })
    #expect(totalHeight.isFinite && totalHeight > 0)
  }

  @Test func export_ExtremeModelSizeHints_DoesNotCrashAndReloads() {
    // Arrange
    let hints = [
      AttachmentSizeHint(width: CGFloat(Int.max), height: nil),
      AttachmentSizeHint(width: 1e300, height: nil),
      AttachmentSizeHint(width: -1e300, height: nil),
      AttachmentSizeHint(width: .infinity, height: nil),
      AttachmentSizeHint(width: -.infinity, height: nil),
      AttachmentSizeHint(width: .nan, height: nil),
      AttachmentSizeHint(width: -100, height: nil),
      AttachmentSizeHint(width: 200, height: .infinity),
      AttachmentSizeHint(width: 200, height: 1e300),
      AttachmentSizeHint(width: 200, height: -1e300),
    ]
    let lines = hints.enumerated().map { index, hint in
      let reference = AttachmentReference(
        source: "hint-\(index).png", alt: "", title: nil, sizeHint: hint,
        syntaxID: "obsidian", rawOptions: nil)
      return LineContent(block: BlockStyle(kind: .attachment(reference)))
    }
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let document = NoteDocument(contents: lines)

    // Act
    let exported = document.export(using: codec)
    let reloaded = NoteDocument(source: exported, codec: codec)
    let html = document.export(using: HTMLCodec())

    // Assert
    #expect(reloaded.count == document.count)
    #expect(html.contains("<figure><img src=\"hint-0.png\""))
  }

  @Test func richTextFragment_ExtremeModelSizeHints_EncodesAndDecodes() throws {
    // Arrange
    let hints = [
      AttachmentSizeHint(width: CGFloat(Int.max), height: nil),
      AttachmentSizeHint(width: 1e300, height: nil),
      AttachmentSizeHint(width: -1e300, height: nil),
      AttachmentSizeHint(width: .infinity, height: nil),
      AttachmentSizeHint(width: -.infinity, height: nil),
      AttachmentSizeHint(width: .nan, height: nil),
      AttachmentSizeHint(width: -100, height: nil),
      AttachmentSizeHint(width: 200, height: .infinity),
      AttachmentSizeHint(width: 200, height: 1e300),
      AttachmentSizeHint(width: 200, height: -1e300),
    ]
    let lines = hints.enumerated().map { index, hint in
      let reference = AttachmentReference(
        source: "hint-\(index).png", alt: "", title: nil, sizeHint: hint,
        syntaxID: "obsidian", rawOptions: nil)
      return LineContent(block: BlockStyle(kind: .attachment(reference)))
    }
    let document = NoteDocument(contents: lines)

    // Act
    let fragmentData = try #require(RichTextFragment(lines: document.contents).encodedData())
    let decodedFragment = try #require(RichTextFragment(data: fragmentData))
    let decodedLines = decodedFragment.toLineContents()

    // Assert
    #expect(decodedLines.count == document.count)
  }
}
