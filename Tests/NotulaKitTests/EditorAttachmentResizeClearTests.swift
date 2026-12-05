import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorAttachmentResizeClearTests {
  @Test func clearSize_ObsidianWidthAndWidthHeight_RestoresOriginalSyntax() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = """
      ![[img.png|200]]
      ![[img.png|200x100]]
      ![[paper.pdf#page=3|400x300]]
      > ![[quoted.png|180x90]]
      """
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()

    // Act
    let firstOutcome = EditorAttachmentResizer.clearSize(paragraph: 0, in: model)
    let secondOutcome = resizer.clearSize(
      forParagraphID: document.paragraphs[1].id, in: model)
    let thirdOutcome = EditorAttachmentResizer.clearSize(paragraph: 2, in: model)
    let quotedOutcome = resizer.clearSize(
      forParagraphID: document.paragraphs[3].id, in: model)
    let exported = document.export(using: codec)

    // Assert
    #expect(firstOutcome == .applied)
    #expect(secondOutcome.isApplied)
    #expect(thirdOutcome == .applied)
    #expect(quotedOutcome.isApplied)
    #expect(
      exported == """
        ![[img.png]]
        ![[img.png]]
        ![[paper.pdf#page=3]]
        > ![[quoted.png]]
        """)
  }

  @Test func clearSize_GFMAndObsidianWithAltAndTitle_PreservesMetadata() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let gfmSized = AttachmentReference(
      source: "images/my photo.png",
      alt: "代替テキスト",
      title: "タイトル",
      sizeHint: AttachmentSizeHint(width: 240, height: 120),
      syntaxID: "gfm",
      rawOptions: nil)
    let obsidianAltSized = AttachmentReference(
      source: "diagram.png",
      alt: "図解キャプション",
      title: nil,
      sizeHint: AttachmentSizeHint(width: 300, height: nil),
      syntaxID: "obsidian",
      rawOptions: "300")
    let document = NoteDocument(contents: [
      LineContent(block: BlockStyle(kind: .attachment(gfmSized))),
      LineContent(block: BlockStyle(kind: .attachment(obsidianAltSized))),
    ])
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))

    // Act
    let gfmOutcome = EditorAttachmentResizer.clearSize(paragraph: 0, in: model)
    let obsidianOutcome = EditorAttachmentResizer.clearSize(paragraph: 1, in: model)
    let exported = document.export(using: codec)
    let gfmAfter = EditorAttachmentResizer.attachment(at: 0, in: model)
    let obsidianAfter = EditorAttachmentResizer.attachment(at: 1, in: model)

    // Assert
    #expect(gfmOutcome == .applied)
    #expect(obsidianOutcome == .applied)
    #expect(gfmAfter?.sizeHint == nil)
    #expect(gfmAfter?.alt == "代替テキスト")
    #expect(gfmAfter?.title == "タイトル")
    #expect(obsidianAfter?.sizeHint == nil)
    #expect(obsidianAfter?.alt == "図解キャプション")
    #expect(obsidianAfter?.rawOptions == nil)
    #expect(
      exported == """
        ![代替テキスト](<images/my photo.png> "タイトル")
        ![[diagram.png|図解キャプション]]
        """)
  }

  @Test func clearSizeAndCommitSize_DuplicateImages_UpdatesOnlyTargetedParagraph() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[img.png|200x100]]\n![[img.png|200x100]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let firstID = document.paragraphs[0].id
    let secondID = document.paragraphs[1].id

    // Act
    let clearOutcome = resizer.clearSize(forParagraphID: secondID, in: model)
    let afterClear = document.export(using: codec)
    let commitOutcome = resizer.commitSize(
      AttachmentSizeHint(width: 320, height: nil), forParagraphID: firstID, in: model)
    let afterCommit = document.export(using: codec)

    // Assert
    #expect(clearOutcome.isApplied)
    #expect(afterClear == "![[img.png|200x100]]\n![[img.png]]")
    #expect(commitOutcome.isApplied)
    #expect(afterCommit == "![[img.png|320]]\n![[img.png]]")
  }

  @Test func clearSize_SingleStepUndoAndRedoWithActivePreview_RestoresCommittedOriginal() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[img.png|200x100]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 600)
    let resizer = EditorAttachmentResizer()
    let paragraphID = document.paragraphs[0].id

    // Act
    let previewOutcome = resizer.previewSize(
      AttachmentSizeHint(width: 360, height: 240),
      forParagraphID: paragraphID, in: model, layout: layout, visibleRect: visible)
    let clearOutcome = resizer.clearSize(
      forParagraphID: paragraphID, in: model, layout: layout, visibleRect: visible)
    let afterClear = document.export(using: codec)
    let historyDepthAfterClear = model.history.depth
    model.undo()
    let afterUndo = document.export(using: codec)
    model.redo()
    let afterRedo = document.export(using: codec)

    // Assert
    #expect(previewOutcome.isPreviewed)
    #expect(clearOutcome.isApplied)
    #expect(!resizer.hasActivePreview)
    #expect(historyDepthAfterClear == 1)
    #expect(afterClear == "![[img.png]]")
    #expect(afterUndo == source)
    #expect(afterRedo == "![[img.png]]")
  }

  @Test func clearSize_NoSizeReadOnlyComposingAndInvalidRange_RejectsAppropriately() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let source = """
      通常の段落
      ![[unsized.png]]
      ![[captioned.png|キャプション]]
      ![代替](photo.png "タイトル")
      ![[sized.png|200]]
      """
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()

    // Act
    let unsizedOutcome = EditorAttachmentResizer.clearSize(paragraph: 1, in: model)
    let captionedOutcome = EditorAttachmentResizer.clearSize(paragraph: 2, in: model)
    let gfmNoSizeOutcome = EditorAttachmentResizer.clearSize(paragraph: 3, in: model)
    let readOnlyOutcome = EditorAttachmentResizer.clearSize(
      paragraph: 4, in: model, isReadOnly: true)
    let nonAttachmentStatic = EditorAttachmentResizer.clearSize(paragraph: 0, in: model)
    let nonAttachmentInstance = resizer.clearSize(
      forParagraphID: document.paragraphs[0].id, in: model)
    let outOfBoundsNegative = EditorAttachmentResizer.clearSize(paragraph: -1, in: model)
    let outOfBoundsHigh = EditorAttachmentResizer.clearSize(paragraph: 99, in: model)

    let unsizedID = document.paragraphs[1].id
    let previewBeforeNoChange = resizer.previewSize(
      AttachmentSizeHint(width: 240, height: nil), forParagraphID: unsizedID, in: model)
    let clearUnsizedWithPreview = resizer.clearSize(forParagraphID: unsizedID, in: model)

    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.setMarked("へんかん", selected: 0..<4)
    let composingStatic = EditorAttachmentResizer.clearSize(paragraph: 4, in: model)
    let composingInstance = resizer.clearSize(
      forParagraphID: document.paragraphs[4].id, in: model)
    model.cancelComposition()

    // Assert
    #expect(unsizedOutcome == .rejected(.noChange))
    #expect(captionedOutcome == .rejected(.noChange))
    #expect(gfmNoSizeOutcome == .rejected(.noChange))
    #expect(readOnlyOutcome == .rejected(.readOnly))
    #expect(nonAttachmentStatic == .rejected(.invalidRange))
    #expect(nonAttachmentInstance == .notAttachment)
    #expect(outOfBoundsNegative == .rejected(.invalidRange))
    #expect(outOfBoundsHigh == .rejected(.invalidRange))
    #expect(previewBeforeNoChange.isPreviewed)
    #expect(clearUnsizedWithPreview == .rejected(.noChange))
    #expect(!resizer.hasActivePreview)
    #expect(composingStatic == .rejected(.composing))
    #expect(composingInstance == .rejected(.composing))
    #expect(document.export(using: codec) == source)
    #expect(!model.history.canUndo)
  }

  @Test func currentAttachmentAndAttachmentAt_VariousParagraphs_ReturnsExactReferenceOrNil() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let source = """
      本文
      ![代替](photo.png "タイトル")
      ![[sized.png|300x150]]
      ![[plain.png]]
      """
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()

    // Act
    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    let textInfo = EditorAttachmentResizer.currentAttachment(in: model)

    model.setCaret(TextPosition(paragraph: 1, offset: 0))
    let gfmInfo = EditorAttachmentResizer.currentAttachment(in: model)

    model.setCaret(TextPosition(paragraph: 2, offset: 0))
    let sizedInfo = EditorAttachmentResizer.currentAttachment(in: model)

    model.setCaret(TextPosition(paragraph: 3, offset: 0))
    let plainInfo = EditorAttachmentResizer.currentAttachment(in: model)

    model.select(
      anchor: TextPosition(paragraph: 0, offset: 0),
      head: TextPosition(paragraph: 1, offset: 0))
    let multiParagraphInfo = EditorAttachmentResizer.currentAttachment(in: model)

    let previewed = resizer.previewSize(
      AttachmentSizeHint(width: 480, height: nil),
      forParagraphID: document.paragraphs[3].id, in: model)
    model.setCaret(TextPosition(paragraph: 3, offset: 0))
    let committedDuringPreview = resizer.currentAttachment(in: model)
    let directAtDuringPreview = resizer.attachment(at: 3, in: model)
    let canClearUnsized = resizer.canClearSize(
      paragraphID: document.paragraphs[3].id, in: model)
    let canClearSized = resizer.canClearSize(
      paragraphID: document.paragraphs[2].id, in: model)
    _ = resizer.cancelPreview(forParagraphID: document.paragraphs[3].id, in: model)

    let textDirect = EditorAttachmentResizer.attachment(at: 0, in: model)
    let gfmDirect = EditorAttachmentResizer.attachment(at: 1, in: model)
    let outOfBoundsDirect = EditorAttachmentResizer.attachment(at: 99, in: model)

    // Assert
    #expect(textInfo == nil)
    #expect(gfmInfo?.paragraph == 1)
    #expect(gfmInfo?.paragraphID == document.paragraphs[1].id)
    #expect(gfmInfo?.reference.source == "photo.png")
    #expect(gfmInfo?.reference.alt == "代替")
    #expect(gfmInfo?.reference.title == "タイトル")
    #expect(gfmInfo?.reference.sizeHint == nil)
    #expect(sizedInfo?.paragraph == 2)
    #expect(sizedInfo?.reference.sizeHint == AttachmentSizeHint(width: 300, height: 150))
    #expect(plainInfo?.paragraph == 3)
    #expect(plainInfo?.reference.sizeHint == nil)
    #expect(multiParagraphInfo == nil)
    #expect(previewed.isPreviewed)
    #expect(committedDuringPreview?.reference.sizeHint == nil)
    #expect(directAtDuringPreview?.sizeHint == nil)
    #expect(!canClearUnsized)
    #expect(canClearSized)
    #expect(textDirect == nil)
    #expect(gfmDirect == gfmInfo?.reference)
    #expect(outOfBoundsDirect == nil)
  }

  @Test func previewSize_DuringActivePreview_DoesNotAlterHistoryOrCommittedExport() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[img.png|200x100]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(model)
    let visible = CGRect(x: 0, y: 0, width: 480, height: 600)
    let resizer = EditorAttachmentResizer()
    let paragraphID = document.paragraphs[0].id
    let initialRevision = model.revision

    // Act
    let previewOutcome = resizer.previewSize(
      AttachmentSizeHint(width: 340, height: 220),
      forParagraphID: paragraphID, in: model, layout: layout, visibleRect: visible)
    let committedExportDuringPreview = codec.encode(
      resizer.committedContents(in: document),
      metadata: DefaultDocumentMetadata(lineEnding: document.lineEnding))
    let canUndoDuringPreview = model.history.canUndo
    let revisionDuringPreview = model.revision
    let cancelOutcome = resizer.cancelPreview(
      forParagraphID: paragraphID, in: model, layout: layout, visibleRect: visible)
    let exportAfterCancel = document.export(using: codec)

    // Assert
    #expect(previewOutcome.isPreviewed)
    #expect(committedExportDuringPreview == source)
    #expect(!canUndoDuringPreview)
    #expect(revisionDuringPreview == initialRevision)
    #expect(cancelOutcome == .cancelled)
    #expect(exportAfterCancel == source)
  }
}
