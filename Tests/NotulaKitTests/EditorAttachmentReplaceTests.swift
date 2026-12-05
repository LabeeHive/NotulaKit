import CoreGraphics
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct EditorAttachmentReplaceTests {
  @Test func replaceWithText_AttachmentParagraph_ReplacesInSingleUndoStepAndPlacesCaretAtEnd() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "前の段落\n![[photo.png|240x120]]\n後ろの段落"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let replacement = "置換テキスト🌟"

    // Act
    let outcome = EditorAttachmentResizer.replaceWithText(replacement, paragraph: 1, in: model)
    let afterReplaceExport = document.export(using: codec)
    let afterReplaceParagraph = document.paragraphs[1].content
    let caretAfterReplace = model.caret
    let selectionAfterReplace = model.selection
    let historyDepthAfterReplace = model.history.depth

    model.undo()
    let afterUndoExport = document.export(using: codec)
    let afterUndoContent = document.paragraphs[1].content
    let attachmentAfterUndo = EditorAttachmentResizer.attachment(at: 1, in: model)

    model.redo()
    let afterRedoExport = document.export(using: codec)
    let caretAfterRedo = model.caret

    // Assert
    #expect(outcome == .applied)
    #expect(historyDepthAfterReplace == 1)
    #expect(afterReplaceParagraph.block == BlockStyle(kind: .paragraph, quote: 0))
    #expect(afterReplaceParagraph.string == replacement)
    #expect(afterReplaceParagraph.spans.isEmpty)
    #expect(caretAfterReplace == TextPosition(paragraph: 1, offset: replacement.utf16.count))
    #expect(selectionAfterReplace == nil)
    #expect(afterReplaceExport == "前の段落\n\(replacement)\n後ろの段落")
    #expect(afterUndoExport == source)
    #expect(afterUndoContent.original == "![[photo.png|240x120]]")
    #expect(attachmentAfterUndo?.sizeHint == AttachmentSizeHint(width: 240, height: 120))
    #expect(afterRedoExport == "前の段落\n\(replacement)\n後ろの段落")
    #expect(caretAfterRedo == TextPosition(paragraph: 1, offset: replacement.utf16.count))
  }

  @Test func replaceWithLink_TitleAndEmptyTitle_ReplacesWithLinkSpanAndRoundTripsInSingleUndo() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let source = "![代替](card.png \"タイトル\")\n![[bookmark.png]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let title = "Example 記事"
    let firstURL = "https://example.com/article"
    let secondURL = "https://example.org/fallback"

    // Act
    let titledOutcome = EditorAttachmentResizer.replaceWithLink(
      title: title, url: firstURL, paragraph: 0, in: model)
    let titledContent = document.paragraphs[0].content
    let caretAfterTitled = model.caret
    let historyDepthAfterFirst = model.history.depth

    let untitledOutcome = EditorAttachmentResizer.replaceWithLink(
      title: "", url: secondURL, paragraph: 1, in: model)
    let untitledContent = document.paragraphs[1].content
    let caretAfterUntitled = model.caret
    let historyDepthAfterSecond = model.history.depth

    let exported = document.export(using: codec)
    let reloaded = NoteDocument(source: exported, codec: codec)

    model.undo()
    let afterFirstUndoExport = document.export(using: codec)
    model.undo()
    let afterSecondUndoExport = document.export(using: codec)
    let restoredFirstOriginal = document.paragraphs[0].content.original
    let restoredSecondOriginal = document.paragraphs[1].content.original
    model.redo()
    model.redo()
    let afterRedoExport = document.export(using: codec)

    // Assert
    #expect(titledOutcome == .applied)
    #expect(historyDepthAfterFirst == 1)
    #expect(titledContent.block == BlockStyle(kind: .paragraph, quote: 0))
    #expect(titledContent.string == title)
    #expect(titledContent.spans == [InlineSpan(0..<title.utf16.count, .link(firstURL))])
    #expect(caretAfterTitled == TextPosition(paragraph: 0, offset: title.utf16.count))

    #expect(untitledOutcome == .applied)
    #expect(historyDepthAfterSecond == 2)
    #expect(untitledContent.string == secondURL)
    #expect(untitledContent.spans == [InlineSpan(0..<secondURL.utf16.count, .link(secondURL))])
    #expect(caretAfterUntitled == TextPosition(paragraph: 1, offset: secondURL.utf16.count))

    #expect(exported == "[\(title)](\(firstURL))\n\(secondURL)")
    #expect(reloaded.paragraphs[0].content.string == title)
    #expect(
      reloaded.paragraphs[0].content.spans == [InlineSpan(0..<title.utf16.count, .link(firstURL))])
    #expect(reloaded.paragraphs[1].content.string == secondURL)
    #expect(
      reloaded.paragraphs[1].content.spans
        == [InlineSpan(0..<secondURL.utf16.count, .link(secondURL))])

    #expect(afterFirstUndoExport == "[\(title)](\(firstURL))\n![[bookmark.png]]")
    #expect(afterSecondUndoExport == source)
    #expect(restoredFirstOriginal == "![代替](card.png \"タイトル\")")
    #expect(restoredSecondOriginal == "![[bookmark.png]]")
    #expect(afterRedoExport == exported)
  }

  @Test func replaceWithTextAndLink_QuotedBOMAndCRLF_PreservesLineMetadata() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "\u{FEFF}> > ![[first.png]]\r\n> ![[second.png]]\r\n本文"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))

    // Act
    let textOutcome = EditorAttachmentResizer.replaceWithText("引用テキスト", paragraph: 0, in: model)
    let linkOutcome = EditorAttachmentResizer.replaceWithLink(
      title: "引用リンク", url: "https://example.com", paragraph: 1, in: model)
    let firstContent = document.paragraphs[0].content
    let secondContent = document.paragraphs[1].content
    let exported = document.export(using: codec)

    // Assert
    #expect(textOutcome == .applied)
    #expect(linkOutcome == .applied)
    #expect(firstContent.block == BlockStyle(kind: .paragraph, quote: 2))
    #expect(firstContent.hasLeadingBOM)
    #expect(firstContent.originalLineEnding == .crlf)
    #expect(secondContent.block == BlockStyle(kind: .paragraph, quote: 1))
    #expect(!secondContent.hasLeadingBOM)
    #expect(secondContent.originalLineEnding == .crlf)
    #expect(exported == "\u{FEFF}> > 引用テキスト\r\n>\r\n> [引用リンク](https://example.com)\r\n\r\n本文")
  }

  @Test func replaceWithTextAndLink_DuplicateAttachments_ReplacesOnlyTargetedParagraph() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[dup.png|200]]\n![[dup.png|200]]\n![[dup.png|200]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let thirdID = document.paragraphs[2].id

    // Act
    let secondOutcome = EditorAttachmentResizer.replaceWithText("中央のみ", paragraph: 1, in: model)
    let thirdOutcome = resizer.replaceWithLink(
      title: "末尾のみ", url: "https://example.com/tail", forParagraphID: thirdID, in: model)
    let exported = document.export(using: codec)

    // Assert
    #expect(secondOutcome == .applied)
    #expect(thirdOutcome == .applied)
    #expect(exported == "![[dup.png|200]]\n中央のみ\n[末尾のみ](https://example.com/tail)")
  }

  @Test func replaceWithTextAndLink_ActiveResizePreview_ClearsPreviewAndRestoresCommittedOnUndo() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[one.png|160x80]]\n![[two.png|200x100]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let firstID = document.paragraphs[0].id
    let secondID = document.paragraphs[1].id

    // Act
    let firstPreview = resizer.previewSize(
      AttachmentSizeHint(width: 400, height: 300), forParagraphID: firstID, in: model)
    let textReplaceOutcome = resizer.replaceWithText(
      "通常文字列", forParagraphID: firstID, in: model)
    let hasPreviewAfterFirst = resizer.hasActivePreview

    let secondPreview = resizer.previewSize(
      AttachmentSizeHint(width: 480, height: 320), forParagraphID: secondID, in: model)
    let linkReplaceOutcome = resizer.replaceWithLink(
      title: "リンク復帰", url: "https://example.com/card", forParagraphID: secondID, in: model)
    let hasPreviewAfterSecond = resizer.hasActivePreview
    let depthAfterBoth = model.history.depth

    model.undo()
    let secondRestored = EditorAttachmentResizer.attachment(at: 1, in: model)
    let secondOriginalAfterUndo = document.paragraphs[1].content.original
    model.undo()
    let firstRestored = EditorAttachmentResizer.attachment(at: 0, in: model)
    let firstOriginalAfterUndo = document.paragraphs[0].content.original
    let exportedAfterUndoAll = document.export(using: codec)

    // Assert
    #expect(firstPreview.isPreviewed)
    #expect(textReplaceOutcome == .applied)
    #expect(!hasPreviewAfterFirst)
    #expect(secondPreview.isPreviewed)
    #expect(linkReplaceOutcome == .applied)
    #expect(!hasPreviewAfterSecond)
    #expect(depthAfterBoth == 2)
    #expect(secondRestored?.sizeHint == AttachmentSizeHint(width: 200, height: 100))
    #expect(secondOriginalAfterUndo == "![[two.png|200x100]]")
    #expect(firstRestored?.sizeHint == AttachmentSizeHint(width: 160, height: 80))
    #expect(firstOriginalAfterUndo == "![[one.png|160x80]]")
    #expect(exportedAfterUndoAll == source)
  }

  @Test func replaceWithTextAndLink_InvalidGuards_RejectsWithoutMutatingDocumentOrPreview() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "通常の段落\n![[photo.png|200]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let textID = document.paragraphs[0].id
    let attachmentID = document.paragraphs[1].id

    // Act
    let previewOutcome = resizer.previewSize(
      AttachmentSizeHint(width: 320, height: nil), forParagraphID: attachmentID, in: model)

    let readOnlyTextStatic = EditorAttachmentResizer.replaceWithText(
      "x", paragraph: 1, in: model, isReadOnly: true)
    let readOnlyLinkStatic = EditorAttachmentResizer.replaceWithLink(
      title: "x", url: "", paragraph: 1, in: model, isReadOnly: true)
    let readOnlyTextInstance = resizer.replaceWithText(
      "x", forParagraphID: attachmentID, in: model, isReadOnly: true)
    let readOnlyLinkInstance = resizer.replaceWithLink(
      title: "x", url: "", forParagraphID: attachmentID, in: model, isReadOnly: true)

    let nonAttachmentTextStatic = EditorAttachmentResizer.replaceWithText(
      "x", paragraph: 0, in: model)
    let nonAttachmentLinkStatic = EditorAttachmentResizer.replaceWithLink(
      title: "x", url: "https://example.com", paragraph: 0, in: model)
    let nonAttachmentTextInstance = resizer.replaceWithText(
      "x", forParagraphID: textID, in: model)
    let nonAttachmentLinkInstance = resizer.replaceWithLink(
      title: "x", url: "https://example.com", forParagraphID: textID, in: model)

    let outOfBoundsLow = EditorAttachmentResizer.replaceWithText("x", paragraph: -1, in: model)
    let outOfBoundsHigh = EditorAttachmentResizer.replaceWithLink(
      title: "x", url: "https://example.com", paragraph: 99, in: model)
    let unknownIDText = resizer.replaceWithText("x", forParagraphID: 9999, in: model)
    let unknownIDLink = resizer.replaceWithLink(
      title: "x", url: "https://example.com", forParagraphID: 9999, in: model)

    let emptyURLStatic = EditorAttachmentResizer.replaceWithLink(
      title: "タイトル", url: "", paragraph: 1, in: model)
    let emptyURLInstance = resizer.replaceWithLink(
      title: "タイトル", url: "", forParagraphID: attachmentID, in: model)

    model.setCaret(TextPosition(paragraph: 0, offset: 0))
    model.setMarked("へんかん", selected: 0..<4)
    let composingTextStatic = EditorAttachmentResizer.replaceWithText("x", paragraph: 1, in: model)
    let composingLinkStatic = EditorAttachmentResizer.replaceWithLink(
      title: "x", url: "", paragraph: 1, in: model)
    let composingTextInstance = resizer.replaceWithText(
      "x", forParagraphID: attachmentID, in: model)
    let composingLinkInstance = resizer.replaceWithLink(
      title: "x", url: "", forParagraphID: attachmentID, in: model)
    model.cancelComposition()

    let hasPreviewStillActive = resizer.hasActivePreview
    _ = resizer.cancelPreview(forParagraphID: attachmentID, in: model)

    // Assert
    #expect(previewOutcome.isPreviewed)
    #expect(readOnlyTextStatic == .rejected(.readOnly))
    #expect(readOnlyLinkStatic == .rejected(.readOnly))
    #expect(readOnlyTextInstance == .rejected(.readOnly))
    #expect(readOnlyLinkInstance == .rejected(.readOnly))
    #expect(nonAttachmentTextStatic == .rejected(.invalidRange))
    #expect(nonAttachmentLinkStatic == .rejected(.invalidRange))
    #expect(nonAttachmentTextInstance == .rejected(.invalidRange))
    #expect(nonAttachmentLinkInstance == .rejected(.invalidRange))
    #expect(outOfBoundsLow == .rejected(.invalidRange))
    #expect(outOfBoundsHigh == .rejected(.invalidRange))
    #expect(unknownIDText == .rejected(.invalidRange))
    #expect(unknownIDLink == .rejected(.invalidRange))
    #expect(emptyURLStatic == .rejected(.invalidRange))
    #expect(emptyURLInstance == .rejected(.invalidRange))
    #expect(composingTextStatic == .rejected(.composing))
    #expect(composingLinkStatic == .rejected(.composing))
    #expect(composingTextInstance == .rejected(.composing))
    #expect(composingLinkInstance == .rejected(.composing))
    #expect(hasPreviewStillActive)
    #expect(!model.history.canUndo)
    #expect(document.export(using: codec) == source)
  }

  @Test func updateMetadata_GFMAndObsidian_UpdatesSafelyRoundTripsAndSupportsUndoRedo() {
    // Arrange
    let adapters: [any AttachmentSyntaxAdapterProtocol] = [
      GFMAttachmentSyntaxAdapter(),
      ObsidianAttachmentSyntaxAdapter(),
    ]
    let codec = GFMMarkdownCodec(attachmentAdapters: adapters)
    let source = "![old alt](photo.png \"old title\")\n![[sized.png|240x120]]\n![[note.png|label]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let gfmID = document.paragraphs[0].id
    let sizedID = document.paragraphs[1].id
    let labeledID = document.paragraphs[2].id

    // Act
    let gfmOutcome = resizer.updateMetadata(
      alt: "new alt", title: "new title", forParagraphID: gfmID, in: model)
    let sizedOutcome = resizer.updateMetadata(
      alt: "diagram", title: "Architecture", forParagraphID: sizedID, in: model)
    let labeledOutcome = resizer.updateMetadata(
      alt: "updated label", title: nil, forParagraphID: labeledID, in: model)
    let exported = document.export(using: codec)
    let reloaded = NoteDocument(source: exported, codec: codec)
    let sizedRefAfter = EditorAttachmentResizer.attachment(at: 1, in: model)
    let depthAfterAll = model.history.depth

    model.undo()
    model.undo()
    model.undo()
    let restoredExport = document.export(using: codec)
    let restoredSizedRef = EditorAttachmentResizer.attachment(at: 1, in: model)

    model.redo()
    model.redo()
    model.redo()
    let redoneExport = document.export(using: codec)

    // Assert
    #expect(gfmOutcome == .applied)
    #expect(sizedOutcome == .applied)
    #expect(labeledOutcome == .applied)
    #expect(depthAfterAll == 3)
    #expect(
      exported
        == "![new alt](photo.png \"new title\")\n![[sized.png|240x120]]\n![[note.png|updated label]]"
    )
    #expect(sizedRefAfter?.alt == "diagram")
    #expect(sizedRefAfter?.title == "Architecture")
    #expect(sizedRefAfter?.rawOptions == "240x120")
    #expect(sizedRefAfter?.sizeHint == AttachmentSizeHint(width: 240, height: 120))
    let reloadedModel = EditorModel(
      document: reloaded, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    #expect(EditorAttachmentResizer.attachment(at: 0, in: reloadedModel)?.alt == "new alt")
    #expect(EditorAttachmentResizer.attachment(at: 0, in: reloadedModel)?.title == "new title")
    #expect(EditorAttachmentResizer.attachment(at: 2, in: reloadedModel)?.alt == "updated label")
    #expect(restoredExport == source)
    #expect(restoredSizedRef?.alt == "")
    #expect(restoredSizedRef?.title == nil)
    #expect(redoneExport == exported)
  }

  @Test func updateMetadata_NoChangeReadOnlyComposingInvalid_RejectsWithoutMutation() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [GFMAttachmentSyntaxAdapter()])
    let source = "Plain paragraph\n![alt](img.png \"title\")"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let plainID = document.paragraphs[0].id
    let attachmentID = document.paragraphs[1].id

    // Act
    let noChange = resizer.updateMetadata(
      alt: "alt", title: "title", forParagraphID: attachmentID, in: model)
    let readOnly = resizer.updateMetadata(
      alt: "x", title: nil, forParagraphID: attachmentID, in: model, isReadOnly: true)
    let nonAttachment = resizer.updateMetadata(
      alt: "x", title: nil, forParagraphID: plainID, in: model)
    let unknownID = resizer.updateMetadata(
      alt: "x", title: nil, forParagraphID: 9999, in: model)
    model.setMarked("へんかん", selected: 0..<4)
    let composing = resizer.updateMetadata(
      alt: "x", title: nil, forParagraphID: attachmentID, in: model)
    model.cancelComposition()

    // Assert
    #expect(noChange == .rejected(.noChange))
    #expect(readOnly == .rejected(.readOnly))
    #expect(nonAttachment == .rejected(.invalidRange))
    #expect(unknownID == .rejected(.invalidRange))
    #expect(composing == .rejected(.composing))
    #expect(!model.history.canUndo)
    #expect(document.export(using: codec) == source)
  }

  @Test func updateMetadata_ActiveResizePreview_ClearsPreviewAndRestoresOriginalOnUndo() {
    // Arrange
    let codec = GFMMarkdownCodec(attachmentAdapters: [ObsidianAttachmentSyntaxAdapter()])
    let source = "![[photo.png|200x100]]"
    let document = NoteDocument(source: source, codec: codec)
    let model = EditorModel(
      document: document, history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 }))
    let resizer = EditorAttachmentResizer()
    let attachmentID = document.paragraphs[0].id

    // Act
    let preview = resizer.previewSize(
      AttachmentSizeHint(width: 400, height: 200), forParagraphID: attachmentID, in: model)
    let updateOutcome = resizer.updateMetadata(
      alt: "cover", title: "Cover", forParagraphID: attachmentID, in: model)
    let hasPreviewAfter = resizer.hasActivePreview
    let updatedRef = EditorAttachmentResizer.attachment(at: 0, in: model)
    model.undo()
    let restoredRef = EditorAttachmentResizer.attachment(at: 0, in: model)
    let restoredExport = document.export(using: codec)

    // Assert
    #expect(preview.isPreviewed)
    #expect(updateOutcome == .applied)
    #expect(!hasPreviewAfter)
    #expect(updatedRef?.sizeHint == AttachmentSizeHint(width: 200, height: 100))
    #expect(updatedRef?.rawOptions == "200x100")
    #expect(updatedRef?.alt == "cover")
    #expect(updatedRef?.title == "Cover")
    #expect(restoredRef?.sizeHint == AttachmentSizeHint(width: 200, height: 100))
    #expect(restoredRef?.alt == "")
    #expect(restoredExport == source)
  }
}
