import CoreGraphics
import Foundation

public final class EditorAttachmentResizer {
  private struct PreviewEntry {
    let original: LineContent
    let paragraphObjectID: ObjectIdentifier
    let previewVersion: Int
  }

  private enum ValidationResult {
    case valid(paragraph: Paragraph, baseContent: LineContent, updated: AttachmentReference)
    case failure(EditorAttachmentResizeOutcome)
  }

  private var previews: [Int: PreviewEntry] = [:]

  public var hasActivePreview: Bool { !previews.isEmpty }

  public init() {}

  // MARK: - Public methods

  public static func currentAttachment(in model: EditorModel) -> EditorAttachmentInfo? {
    if let selection = model.selection, selection.start.paragraph != selection.end.paragraph {
      return nil
    }
    let index = model.caret.paragraph
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(index) else { return nil }
    let paragraph = paragraphs[index]
    guard case .attachment(let reference) = paragraph.content.block.kind else { return nil }
    return EditorAttachmentInfo(
      paragraph: index, paragraphID: paragraph.id, reference: reference)
  }

  public static func attachment(
    at paragraph: Int,
    in model: EditorModel
  ) -> AttachmentReference? {
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(paragraph) else { return nil }
    guard case .attachment(let reference) = paragraphs[paragraph].content.block.kind else {
      return nil
    }
    return reference
  }

  @discardableResult
  public static func clearSize(
    paragraph: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    guard !isReadOnly else { return .rejected(.readOnly) }
    guard model.marked == nil else { return .rejected(.composing) }
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(paragraph) else { return .rejected(.invalidRange) }
    let target = paragraphs[paragraph]
    guard case .attachment(let reference) = target.content.block.kind else {
      return .rejected(.invalidRange)
    }
    guard reference.sizeHint != nil else { return .rejected(.noChange) }
    let updated = clearedReference(from: reference)
    let clearedContent = target.content.withPreservedLineMetadata(
      text: [], spans: [],
      block: BlockStyle(kind: .attachment(updated), quote: target.content.block.quote))
    guard
      model.run(
        [.setContent(id: target.id, content: clearedContent)], origin: .command,
        caretAfter: nil) != nil
    else {
      return .rejected(.invalidRange)
    }
    return .applied
  }

  @discardableResult
  public static func replaceWithText(
    _ text: String,
    paragraph: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    guard !isReadOnly else { return .rejected(.readOnly) }
    guard model.marked == nil else { return .rejected(.composing) }
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(paragraph) else { return .rejected(.invalidRange) }
    let target = paragraphs[paragraph]
    guard case .attachment = target.content.block.kind else {
      return .rejected(.invalidRange)
    }
    return applyReplacement(
      text: text, linkURL: nil, target: target, baseContent: target.content, in: model)
  }

  @discardableResult
  public static func replaceWithLink(
    title: String,
    url: String,
    paragraph: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    guard !isReadOnly else { return .rejected(.readOnly) }
    guard model.marked == nil else { return .rejected(.composing) }
    guard !url.isEmpty else { return .rejected(.invalidRange) }
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(paragraph) else { return .rejected(.invalidRange) }
    let target = paragraphs[paragraph]
    guard case .attachment = target.content.block.kind else {
      return .rejected(.invalidRange)
    }
    let displayText = title.isEmpty ? url : title
    return applyReplacement(
      text: displayText, linkURL: url, target: target, baseContent: target.content, in: model)
  }

  public func isPreviewing(paragraphID: Int) -> Bool {
    previews[paragraphID] != nil
  }

  public func canResize(paragraphID: Int, in model: EditorModel) -> Bool {
    guard let paragraph = model.document.paragraph(withID: paragraphID) else { return false }
    let baseContent = validOriginal(for: paragraph) ?? paragraph.content
    guard case .attachment(let reference) = baseContent.block.kind else { return false }
    return isSupportedSyntax(reference)
  }

  public func canClearSize(paragraphID: Int, in model: EditorModel) -> Bool {
    guard let paragraph = model.document.paragraph(withID: paragraphID) else { return false }
    let baseContent = validOriginal(for: paragraph) ?? paragraph.content
    guard case .attachment(let reference) = baseContent.block.kind else { return false }
    return reference.sizeHint != nil
  }

  public func currentAttachment(in model: EditorModel) -> EditorAttachmentInfo? {
    if let selection = model.selection, selection.start.paragraph != selection.end.paragraph {
      return nil
    }
    let index = model.caret.paragraph
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(index) else { return nil }
    let paragraph = paragraphs[index]
    let baseContent = validOriginal(for: paragraph) ?? paragraph.content
    guard case .attachment(let reference) = baseContent.block.kind else { return nil }
    return EditorAttachmentInfo(
      paragraph: index, paragraphID: paragraph.id, reference: reference)
  }

  public func attachment(
    at paragraph: Int,
    in model: EditorModel
  ) -> AttachmentReference? {
    let paragraphs = model.document.paragraphs
    guard paragraphs.indices.contains(paragraph) else { return nil }
    let target = paragraphs[paragraph]
    let baseContent = validOriginal(for: target) ?? target.content
    guard case .attachment(let reference) = baseContent.block.kind else { return nil }
    return reference
  }

  public func committedContents(in document: NoteDocument) -> [LineContent] {
    guard !previews.isEmpty else { return document.contents }
    return document.paragraphs.map {
      validOriginal(for: $0) ?? $0.content
    }
  }

  @discardableResult
  public func previewSize(
    _ sizeHint: AttachmentSizeHint,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout,
    visibleRect: CGRect,
    isReadOnly: Bool = false
  ) -> EditorAttachmentResizeOutcome {
    applyPreview(
      sizeHint, forParagraphID: paragraphID, in: model, layout: layout, visibleRect: visibleRect,
      isReadOnly: isReadOnly)
  }

  @discardableResult
  public func previewSize(
    _ sizeHint: AttachmentSizeHint,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorAttachmentResizeOutcome {
    applyPreview(
      sizeHint, forParagraphID: paragraphID, in: model, layout: nil, visibleRect: .zero,
      isReadOnly: isReadOnly)
  }

  @discardableResult
  public func commitSize(
    _ sizeHint: AttachmentSizeHint,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout,
    visibleRect: CGRect,
    isReadOnly: Bool = false
  ) -> EditorAttachmentResizeOutcome {
    applyCommit(
      sizeHint, forParagraphID: paragraphID, in: model, layout: layout, visibleRect: visibleRect,
      isReadOnly: isReadOnly)
  }

  @discardableResult
  public func commitSize(
    _ sizeHint: AttachmentSizeHint,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorAttachmentResizeOutcome {
    applyCommit(
      sizeHint, forParagraphID: paragraphID, in: model, layout: nil, visibleRect: .zero,
      isReadOnly: isReadOnly)
  }

  @discardableResult
  public func clearSize(
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout,
    visibleRect: CGRect,
    isReadOnly: Bool = false
  ) -> EditorAttachmentResizeOutcome {
    applyClear(
      forParagraphID: paragraphID, in: model, layout: layout, visibleRect: visibleRect,
      isReadOnly: isReadOnly)
  }

  @discardableResult
  public func clearSize(
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorAttachmentResizeOutcome {
    applyClear(
      forParagraphID: paragraphID, in: model, layout: nil, visibleRect: .zero,
      isReadOnly: isReadOnly)
  }

  @discardableResult
  public func cancelPreview(
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout,
    visibleRect: CGRect
  ) -> EditorAttachmentResizeOutcome {
    applyCancel(
      forParagraphID: paragraphID, in: model, layout: layout, visibleRect: visibleRect)
  }

  @discardableResult
  public func cancelPreview(
    forParagraphID paragraphID: Int,
    in model: EditorModel
  ) -> EditorAttachmentResizeOutcome {
    applyCancel(forParagraphID: paragraphID, in: model, layout: nil, visibleRect: .zero)
  }

  @discardableResult
  public func replaceWithText(
    _ text: String,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    applyReplace(
      text: text, linkURL: nil, forParagraphID: paragraphID, in: model, isReadOnly: isReadOnly)
  }

  @discardableResult
  public func replaceWithLink(
    title: String,
    url: String,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    let displayText = title.isEmpty ? url : title
    return applyReplace(
      text: displayText, linkURL: url, forParagraphID: paragraphID, in: model,
      isReadOnly: isReadOnly)
  }

  @discardableResult
  public func updateMetadata(
    alt: String,
    title: String?,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout,
    visibleRect: CGRect,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    applyUpdateMetadata(
      alt: alt, title: title, forParagraphID: paragraphID, in: model, layout: layout,
      visibleRect: visibleRect, isReadOnly: isReadOnly)
  }

  @discardableResult
  public func updateMetadata(
    alt: String,
    title: String?,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    applyUpdateMetadata(
      alt: alt, title: title, forParagraphID: paragraphID, in: model, layout: nil,
      visibleRect: .zero, isReadOnly: isReadOnly)
  }

  // MARK: - Private methods

  private static func applyReplacement(
    text: String,
    linkURL: String?,
    target: Paragraph,
    baseContent: LineContent,
    in model: EditorModel
  ) -> EditorCommandOutcome {
    let sanitizedText = sanitizeSingleLine(text)
    let units = Array(sanitizedText.utf16)
    let spans: [InlineSpan]
    if let linkURL {
      let sanitizedURL = sanitizeSingleLine(linkURL)
      guard !sanitizedURL.isEmpty else { return .rejected(.invalidRange) }
      spans = [InlineSpan(0..<units.count, .link(sanitizedURL))]
    } else {
      spans = []
    }
    let replacement = baseContent.withPreservedLineMetadata(
      text: units,
      spans: spans,
      block: BlockStyle(kind: .paragraph, quote: baseContent.block.quote))
    let caretAfter = ModelPosition(id: target.id, offset: units.count)
    guard
      model.run(
        [.setContent(id: target.id, content: replacement)], origin: .command,
        caretAfter: caretAfter) != nil
    else {
      return .rejected(.invalidRange)
    }
    return .applied
  }

  private static func sanitizeSingleLine(_ string: String) -> String {
    string
      .replacingOccurrences(of: "\r\n", with: " ")
      .replacingOccurrences(of: "\r", with: " ")
      .replacingOccurrences(of: "\n", with: " ")
  }

  private func applyUpdateMetadata(
    alt: String,
    title: String?,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout?,
    visibleRect: CGRect,
    isReadOnly: Bool
  ) -> EditorCommandOutcome {
    guard !isReadOnly else { return .rejected(.readOnly) }
    guard model.marked == nil else { return .rejected(.composing) }
    guard let paragraph = model.document.paragraph(withID: paragraphID) else {
      return .rejected(.invalidRange)
    }
    let baseContent = validOriginal(for: paragraph) ?? paragraph.content
    guard case .attachment(let reference) = baseContent.block.kind else {
      return .rejected(.invalidRange)
    }
    guard alt != reference.alt || title != reference.title else {
      if let original = takeValidOriginal(for: paragraph) {
        paragraph.content = original
        paragraph.version += 1
        if let layout {
          _ = layout.invalidateParagraphs(ids: [paragraphID], visible: visibleRect)
        }
      }
      return .rejected(.noChange)
    }
    if let original = takeValidOriginal(for: paragraph) {
      paragraph.content = original
    }
    let updated = Self.updatedMetadataReference(from: reference, alt: alt, title: title)
    let updatedContent = baseContent.withPreservedLineMetadata(
      text: [], spans: [],
      block: BlockStyle(kind: .attachment(updated), quote: baseContent.block.quote))
    guard
      model.run(
        [.setContent(id: paragraphID, content: updatedContent)], origin: .command,
        caretAfter: nil) != nil
    else {
      return .rejected(.invalidRange)
    }
    if let layout {
      layout.update(model)
      _ = layout.invalidateParagraphs(ids: [paragraphID], visible: visibleRect)
    }
    return .applied
  }

  private func applyReplace(
    text: String,
    linkURL: String?,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    isReadOnly: Bool
  ) -> EditorCommandOutcome {
    guard !isReadOnly else { return .rejected(.readOnly) }
    guard model.marked == nil else { return .rejected(.composing) }
    if let linkURL, linkURL.isEmpty { return .rejected(.invalidRange) }
    guard let paragraph = model.document.paragraph(withID: paragraphID) else {
      return .rejected(.invalidRange)
    }
    let baseContent = validOriginal(for: paragraph) ?? paragraph.content
    guard case .attachment = baseContent.block.kind else {
      return .rejected(.invalidRange)
    }
    if let original = takeValidOriginal(for: paragraph) {
      paragraph.content = original
    }
    return Self.applyReplacement(
      text: text, linkURL: linkURL, target: paragraph, baseContent: baseContent, in: model)
  }

  private func applyPreview(
    _ sizeHint: AttachmentSizeHint,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout?,
    visibleRect: CGRect,
    isReadOnly: Bool
  ) -> EditorAttachmentResizeOutcome {
    switch validate(
      sizeHint: sizeHint, paragraphID: paragraphID, in: model, isReadOnly: isReadOnly)
    {
    case .failure(let outcome):
      return outcome
    case .valid(let paragraph, let baseContent, let updated):
      let original = validOriginal(for: paragraph) ?? paragraph.content
      let previewContent = baseContent.withPreservedLineMetadata(
        text: [], spans: [],
        block: BlockStyle(kind: .attachment(updated), quote: baseContent.block.quote))
      paragraph.content = previewContent
      paragraph.version += 1
      previews[paragraphID] = PreviewEntry(
        original: original,
        paragraphObjectID: ObjectIdentifier(paragraph),
        previewVersion: paragraph.version)
      if let layout {
        _ = layout.invalidateParagraphs(ids: [paragraphID], visible: visibleRect)
      }
      return .previewed(updated)
    }
  }

  private func applyCommit(
    _ sizeHint: AttachmentSizeHint,
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout?,
    visibleRect: CGRect,
    isReadOnly: Bool
  ) -> EditorAttachmentResizeOutcome {
    switch validate(
      sizeHint: sizeHint, paragraphID: paragraphID, in: model, isReadOnly: isReadOnly)
    {
    case .failure(let outcome):
      return outcome
    case .valid(let paragraph, let baseContent, let updated):
      if case .attachment(let originalReference) = baseContent.block.kind,
        originalReference == updated
      {
        if let original = takeValidOriginal(for: paragraph) {
          paragraph.content = original
          paragraph.version += 1
          if let layout {
            _ = layout.invalidateParagraphs(ids: [paragraphID], visible: visibleRect)
          }
        }
        return .rejected(.noChange)
      }
      if let original = takeValidOriginal(for: paragraph) {
        paragraph.content = original
      }
      let committedContent = baseContent.withPreservedLineMetadata(
        text: [], spans: [],
        block: BlockStyle(kind: .attachment(updated), quote: baseContent.block.quote))
      guard
        model.run(
          [.setContent(id: paragraphID, content: committedContent)], origin: .command,
          caretAfter: nil) != nil
      else {
        return .rejected(.invalidRange)
      }
      if let layout {
        layout.update(model)
        _ = layout.invalidateParagraphs(ids: [paragraphID], visible: visibleRect)
      }
      return .applied(updated)
    }
  }

  private static func clearedReference(
    from reference: AttachmentReference
  ) -> AttachmentReference {
    let clearedRawOptions = reference.syntaxID == "obsidian" ? nil : reference.rawOptions
    return AttachmentReference(
      source: reference.source,
      alt: reference.alt,
      title: reference.title,
      sizeHint: nil,
      syntaxID: reference.syntaxID,
      rawOptions: clearedRawOptions)
  }

  private static func updatedMetadataReference(
    from reference: AttachmentReference,
    alt: String,
    title: String?
  ) -> AttachmentReference {
    let nextRawOptions: String?
    if reference.syntaxID == "obsidian", reference.sizeHint == nil,
      reference.rawOptions == reference.alt
    {
      nextRawOptions = alt.isEmpty ? nil : alt
    } else {
      nextRawOptions = reference.rawOptions
    }
    return AttachmentReference(
      source: reference.source,
      alt: alt,
      title: title,
      sizeHint: reference.sizeHint,
      syntaxID: reference.syntaxID,
      rawOptions: nextRawOptions)
  }

  private func applyClear(
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout?,
    visibleRect: CGRect,
    isReadOnly: Bool
  ) -> EditorAttachmentResizeOutcome {
    guard !isReadOnly else { return .rejected(.readOnly) }
    guard model.marked == nil else { return .rejected(.composing) }
    guard let paragraph = model.document.paragraph(withID: paragraphID) else {
      return .notAttachment
    }
    let baseContent = validOriginal(for: paragraph) ?? paragraph.content
    guard case .attachment(let reference) = baseContent.block.kind else {
      return .notAttachment
    }
    guard reference.sizeHint != nil else {
      if let original = takeValidOriginal(for: paragraph) {
        paragraph.content = original
        paragraph.version += 1
        if let layout {
          _ = layout.invalidateParagraphs(ids: [paragraphID], visible: visibleRect)
        }
      }
      return .rejected(.noChange)
    }
    if let original = takeValidOriginal(for: paragraph) {
      paragraph.content = original
    }
    let updated = Self.clearedReference(from: reference)
    let clearedContent = baseContent.withPreservedLineMetadata(
      text: [], spans: [],
      block: BlockStyle(kind: .attachment(updated), quote: baseContent.block.quote))
    guard
      model.run(
        [.setContent(id: paragraphID, content: clearedContent)], origin: .command,
        caretAfter: nil) != nil
    else {
      return .rejected(.invalidRange)
    }
    if let layout {
      layout.update(model)
      _ = layout.invalidateParagraphs(ids: [paragraphID], visible: visibleRect)
    }
    return .applied(updated)
  }

  private func applyCancel(
    forParagraphID paragraphID: Int,
    in model: EditorModel,
    layout: NoteLayout?,
    visibleRect: CGRect
  ) -> EditorAttachmentResizeOutcome {
    guard let entry = previews.removeValue(forKey: paragraphID) else {
      return .rejected(.noChange)
    }
    guard let paragraph = model.document.paragraph(withID: paragraphID),
      ObjectIdentifier(paragraph) == entry.paragraphObjectID,
      paragraph.version == entry.previewVersion
    else {
      return .rejected(.noChange)
    }
    paragraph.content = entry.original
    paragraph.version += 1
    if let layout {
      _ = layout.invalidateParagraphs(ids: [paragraphID], visible: visibleRect)
    }
    return .cancelled
  }

  private func validOriginal(for paragraph: Paragraph) -> LineContent? {
    guard let entry = previews[paragraph.id],
      ObjectIdentifier(paragraph) == entry.paragraphObjectID,
      paragraph.version == entry.previewVersion
    else {
      return nil
    }
    return entry.original
  }

  private func takeValidOriginal(for paragraph: Paragraph) -> LineContent? {
    guard let entry = previews.removeValue(forKey: paragraph.id),
      ObjectIdentifier(paragraph) == entry.paragraphObjectID,
      paragraph.version == entry.previewVersion
    else {
      return nil
    }
    return entry.original
  }

  private func validate(
    sizeHint: AttachmentSizeHint,
    paragraphID: Int,
    in model: EditorModel,
    isReadOnly: Bool
  ) -> ValidationResult {
    guard !isReadOnly else { return .failure(.rejected(.readOnly)) }
    guard model.marked == nil else { return .failure(.rejected(.composing)) }
    guard let paragraph = model.document.paragraph(withID: paragraphID) else {
      return .failure(.notAttachment)
    }
    let baseContent: LineContent
    if let valid = validOriginal(for: paragraph) {
      baseContent = valid
    } else {
      previews.removeValue(forKey: paragraphID)
      baseContent = paragraph.content
    }
    guard case .attachment(let reference) = baseContent.block.kind else {
      return .failure(.notAttachment)
    }
    guard isSupportedSyntax(reference) else {
      return .failure(.unsupportedSyntax)
    }
    guard let roundedWidth = sizeHint.width.flatMap(AttachmentSizeHint.dimension) else {
      return .failure(.invalidSize)
    }

    let roundedHeight: Int?
    if let height = sizeHint.height {
      guard let value = AttachmentSizeHint.dimension(height) else {
        return .failure(.invalidSize)
      }
      roundedHeight = value
    } else {
      roundedHeight = nil
    }

    let rawOptions: String
    let normalizedHint: AttachmentSizeHint
    if let roundedHeight {
      rawOptions = "\(roundedWidth)x\(roundedHeight)"
      normalizedHint = AttachmentSizeHint(
        width: CGFloat(roundedWidth), height: CGFloat(roundedHeight))
    } else {
      rawOptions = "\(roundedWidth)"
      normalizedHint = AttachmentSizeHint(width: CGFloat(roundedWidth), height: nil)
    }

    let updated = AttachmentReference(
      source: reference.source,
      alt: reference.alt,
      title: reference.title,
      sizeHint: normalizedHint,
      syntaxID: reference.syntaxID,
      rawOptions: rawOptions)
    return .valid(paragraph: paragraph, baseContent: baseContent, updated: updated)
  }

  private func isSupportedSyntax(_ reference: AttachmentReference) -> Bool {
    guard reference.syntaxID == "obsidian" else { return false }
    if let rawOptions = reference.rawOptions,
      !rawOptions.trimmingCharacters(in: .whitespaces).isEmpty,
      reference.sizeHint == nil
    {
      return false
    }
    return true
  }
}
