import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorAttachmentResizerTests {
  @Test func previewAndCancel_ObsidianImage_UpdatesLayoutWithoutHistoryOrRevision() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[img.png|200x100]]\n![[img.png|200x100]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 600)
    let resizer = EditorAttachmentResizer()
    let firstID = document.paragraphs[0].id
    let initialHeight = layout.layout(0).height
    let initialRevision = model.revision

    // Act
    let previewOutcome = resizer.previewSize(
      AttachmentSizeHint(width: 300, height: 240),
      forParagraphID: firstID, in: model, layout: layout, visibleRect: visible)
    let previewHeight = layout.layout(0).height
    let revisionDuringPreview = model.revision
    let canUndoDuringPreview = model.history.canUndo
    let cancelOutcome = resizer.cancelPreview(
      forParagraphID: firstID, in: model, layout: layout, visibleRect: visible)
    let restoredHeight = layout.layout(0).height

    // Assert
    #expect(previewOutcome.isPreviewed)
    #expect(previewHeight > initialHeight)
    #expect(revisionDuringPreview == initialRevision)
    #expect(!canUndoDuringPreview)
    #expect(cancelOutcome == .cancelled)
    #expect(restoredHeight == initialHeight)
    #expect(!resizer.hasActivePreview)
    #expect(document.export(using: codec) == source)
  }

  @Test func commitSize_DuplicateObsidianImages_UpdatesOnlySelectedAndSupportsRoundTripUndoRedo() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[img.png]]\n![[img.png]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 600)
    let resizer = EditorAttachmentResizer()
    let secondID = document.paragraphs[1].id

    // Act
    let previewOutcome = resizer.previewSize(
      AttachmentSizeHint(width: 240, height: nil),
      forParagraphID: secondID, in: model, layout: layout, visibleRect: visible)
    let widthOnlyOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 200, height: nil),
      forParagraphID: secondID, in: model, layout: layout, visibleRect: visible)
    let exportedWidthOnly = document.export(using: codec)
    let reloadedWidthOnly = NoteDocument(source: exportedWidthOnly, codec: codec)

    model.undo()
    let afterFirstUndo = document.export(using: codec)
    model.redo()
    let afterFirstRedo = document.export(using: codec)

    let widthAndHeightOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 200, height: 100),
      forParagraphID: secondID, in: model, layout: layout, visibleRect: visible)
    let exportedWidthAndHeight = document.export(using: codec)
    let reloadedWidthAndHeight = NoteDocument(source: exportedWidthAndHeight, codec: codec)

    // Assert
    #expect(previewOutcome.isPreviewed)
    #expect(widthOnlyOutcome.isApplied)
    #expect(exportedWidthOnly == "![[img.png]]\n![[img.png|200]]")
    #expect(reloadedWidthOnly.export(using: codec) == exportedWidthOnly)
    #expect(afterFirstUndo == source)
    #expect(afterFirstRedo == "![[img.png]]\n![[img.png|200]]")
    #expect(widthAndHeightOutcome.isApplied)
    #expect(exportedWidthAndHeight == "![[img.png]]\n![[img.png|200x100]]")
    #expect(reloadedWidthAndHeight.export(using: codec) == exportedWidthAndHeight)
    #expect(!resizer.hasActivePreview)
  }

  @Test
  func
    commitSize_StandardMarkdownAndUnknownObsidianOptions_ReturnsUnsupportedSyntaxAndPreservesAlt()
  {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let source = "![代替テキスト](photo.png \"タイトル\")\n![[photo.png|キャプション]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let gfmID = document.paragraphs[0].id
    let obsidianCaptionID = document.paragraphs[1].id

    // Act
    let gfmOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 200, height: 100), forParagraphID: gfmID, in: model)
    let captionOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 200, height: 100), forParagraphID: obsidianCaptionID, in: model)

    // Assert
    #expect(gfmOutcome.isUnsupportedSyntax)
    #expect(captionOutcome.isUnsupportedSyntax)
    #expect(!resizer.canResize(paragraphID: gfmID, in: model))
    #expect(!resizer.canResize(paragraphID: obsidianCaptionID, in: model))
    #expect(document.export(using: codec) == source)
    #expect(!model.history.canUndo)
  }

  @Test func commitSize_InvalidSizeReadOnlyAndNonAttachment_RejectsAppropriately() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "通常の段落\n![[img.png]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let textID = document.paragraphs[0].id
    let imageID = document.paragraphs[1].id

    // Act
    let nonAttachmentOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 200, height: nil), forParagraphID: textID, in: model)
    let invalidWidthOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 0, height: 100), forParagraphID: imageID, in: model)
    let missingWidthOutcome = resizer.commitSize(
      AttachmentSizeHint(width: nil, height: 100), forParagraphID: imageID, in: model)
    let readOnlyOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 200, height: nil), forParagraphID: imageID, in: model,
      isReadOnly: true)

    // Assert
    #expect(nonAttachmentOutcome == .notAttachment)
    #expect(invalidWidthOutcome == .invalidSize)
    #expect(missingWidthOutcome == .invalidSize)
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(document.export(using: codec) == source)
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
    AttachmentSizeHint(width: 200, height: -1e300),
    AttachmentSizeHint(width: 200, height: .infinity),
    AttachmentSizeHint(width: 200, height: .nan),
    AttachmentSizeHint(width: 200, height: -50),
    AttachmentSizeHint(width: 100_001, height: nil),
    AttachmentSizeHint(width: 200, height: 100_001),
  ])
  func previewAndCommitSize_DangerousDimensions_RejectsWithoutMutation(
    sizeHint: AttachmentSizeHint
  ) {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[img.png|200x100]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 600)
    _ = layout.prepare(visible: visible)
    let resizer = EditorAttachmentResizer()
    let imageID = document.paragraphs[0].id
    let initialHeight = layout.layout(0).height

    // Act
    let previewOutcome = resizer.previewSize(
      sizeHint, forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    let commitOutcome = resizer.commitSize(
      sizeHint, forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    let afterHeight = layout.layout(0).height

    // Assert
    #expect(previewOutcome == .invalidSize)
    #expect(commitOutcome == .invalidSize)
    #expect(!model.history.canUndo)
    #expect(!resizer.hasActivePreview)
    #expect(afterHeight == initialHeight)
    #expect(afterHeight.isFinite)
    #expect(document.export(using: codec) == source)
  }

  @Test(arguments: [
    "![[a.png|9223372036854775807]]",
    "![[a.png|9223372036854775808]]",
    "![[a.png|1e300]]",
    "![[a.png|inf]]",
    "![[a.png|nan]]",
    "![[a.png|-100]]",
    "![[a.png|100001]]",
  ])
  func resizerAndExport_OutOfRangeObsidianDimensions_RejectsAndPreservesBytes(
    attachmentLine: String
  ) {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = attachmentLine + "\nBody"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 600)
    let resizer = EditorAttachmentResizer()
    let attachmentID = document.paragraphs[0].id

    // Act
    let canResize = resizer.canResize(paragraphID: attachmentID, in: model)
    let commitOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 200, height: nil),
      forParagraphID: attachmentID, in: model, layout: layout, visibleRect: visible)
    model.setCaret(TextPosition(paragraph: 1, offset: 4))
    model.insert(" edited")
    let exported = document.export(using: codec)
    let reloaded = NoteDocument(source: exported, codec: codec)
    let reloadedExport = reloaded.export(using: codec)
    layout.update(model)
    _ = layout.prepare(visible: visible)
    let heights = (0..<model.document.count).map { layout.layout($0).height }
    let totalHeight = layout.totalHeight

    // Assert
    let expected = attachmentLine + "\nBody edited"
    #expect(!canResize)
    #expect(commitOutcome == .unsupportedSyntax)
    #expect(exported.utf8.elementsEqual(expected.utf8))
    #expect(reloadedExport.utf8.elementsEqual(expected.utf8))
    #expect(heights.allSatisfy { $0.isFinite && $0 > 0 })
    #expect(totalHeight.isFinite && totalHeight > 0)
  }

  @Test func cancelPreview_AfterUndoDuringPreview_PreservesUndoneSizeAndClearsPreview() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[img.png|200]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 600)
    let resizer = EditorAttachmentResizer()
    let imageID = document.paragraphs[0].id

    // Act
    let commitOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 300, height: nil),
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    let previewOutcome = resizer.previewSize(
      AttachmentSizeHint(width: 400, height: nil),
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    model.undo()
    _ = resizer.cancelPreview(
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    let exportedAfterCancel = document.export(using: codec)

    // Assert
    #expect(commitOutcome.isApplied)
    #expect(previewOutcome.isPreviewed)
    #expect(exportedAfterCancel == source)
    #expect(!model.history.canUndo)
    #expect(!resizer.hasActivePreview)
  }

  @Test
  func
    previewEntry_OtherParagraphEditRedoAndParagraphRegeneration_TracksTargetParagraphVersionOnly()
  {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let initial = "Header\n![[img.png|200]]"
    let document = NoteDocument(source: initial, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 600)
    let resizer = EditorAttachmentResizer()
    let imageID = document.paragraphs[1].id

    // Act
    _ = resizer.previewSize(
      AttachmentSizeHint(width: 260, height: nil),
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    model.setCaret(TextPosition(paragraph: 0, offset: 6))
    model.insert(" edited")
    let committedExportAfterOtherEdit = codec.encode(
      resizer.committedContents(in: document),
      metadata: DefaultDocumentMetadata(lineEnding: document.lineEnding))
    let cancelAfterOtherEdit = resizer.cancelPreview(
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    let exportAfterOtherEditCancel = document.export(using: codec)

    _ = resizer.commitSize(
      AttachmentSizeHint(width: 300, height: nil),
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    model.undo()
    _ = resizer.previewSize(
      AttachmentSizeHint(width: 400, height: nil),
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    model.redo()
    let cancelAfterRedo = resizer.cancelPreview(
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    let exportAfterRedoCancel = document.export(using: codec)
    let hasPreviewAfterRedoCancel = resizer.hasActivePreview

    let originalParagraph = document.paragraphs[1]
    let originalObjectID = ObjectIdentifier(originalParagraph)
    _ = resizer.previewSize(
      AttachmentSizeHint(width: 350, height: nil),
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    _ = model.run([.removeParagraphs(ids: [imageID])], origin: .command, caretAfter: nil)
    model.undo()
    let regeneratedObjectID = ObjectIdentifier(document.paragraphs[1])
    let cancelAfterRegeneration = resizer.cancelPreview(
      forParagraphID: imageID, in: model, layout: layout, visibleRect: visible)
    let hasPreviewAfterRegenerationCancel = resizer.hasActivePreview

    // Assert
    withExtendedLifetime(originalParagraph) {
      #expect(originalObjectID != regeneratedObjectID)
    }
    #expect(committedExportAfterOtherEdit == "Header edited\n![[img.png|200]]")
    #expect(cancelAfterOtherEdit == .cancelled)
    #expect(exportAfterOtherEditCancel == "Header edited\n![[img.png|200]]")
    #expect(cancelAfterRedo == .rejected(.noChange))
    #expect(exportAfterRedoCancel == "Header edited\n![[img.png|300]]")
    #expect(!hasPreviewAfterRedoCancel)
    #expect(cancelAfterRegeneration == .rejected(.noChange))
    #expect(!hasPreviewAfterRegenerationCancel)
  }
}
