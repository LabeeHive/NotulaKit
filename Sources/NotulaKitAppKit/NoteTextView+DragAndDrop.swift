import AppKit
import NotulaKit
import UniformTypeIdentifiers

// regula:disable-next-line extension-file -- Drag-and-drop and rich pasteboard helpers are separated from NoteTextView.swift for modularity.
extension NoteTextView {
  package static let supportedDraggedTypes: [NSPasteboard.PasteboardType] = [
    .fileURL,
    .URL,
    .png,
    NSPasteboard.PasteboardType(UTType.jpeg.identifier),
    NSPasteboard.PasteboardType(UTType.heic.identifier),
    NSPasteboard.PasteboardType(UTType.webP.identifier),
    NSPasteboard.PasteboardType(UTType.gif.identifier),
    .tiff,
    .string,
  ]

  private static let supportedImagePasteboardTypes:
    [(type: NSPasteboard.PasteboardType, contentType: String)] = [
      (.png, UTType.png.identifier),
      (NSPasteboard.PasteboardType(UTType.jpeg.identifier), UTType.jpeg.identifier),
      (NSPasteboard.PasteboardType(UTType.heic.identifier), UTType.heic.identifier),
      (NSPasteboard.PasteboardType(UTType.webP.identifier), UTType.webP.identifier),
      (NSPasteboard.PasteboardType(UTType.gif.identifier), UTType.gif.identifier),
      (.tiff, UTType.tiff.identifier),
    ]

  private static let urlNamePasteboardType = NSPasteboard.PasteboardType("public.url-name")

  private static let supportedPasteTypes: [NSPasteboard.PasteboardType] =
    supportedDraggedTypes + [
      .html,
      markdownPasteboardType,
      legacyMarkdownPasteboardType,
      fragmentPasteboardType,
    ]

  package override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    guard canAcceptDrag(sender) else {
      dropIndicatorPosition = nil
      return []
    }
    dropIndicatorPosition = dropPosition(for: sender)
    return .copy
  }

  package override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
    guard canAcceptDrag(sender) else {
      dropIndicatorPosition = nil
      return []
    }
    dropIndicatorPosition = dropPosition(for: sender)
    return .copy
  }

  package override func draggingExited(_ sender: (any NSDraggingInfo)?) {
    dropIndicatorPosition = nil
  }

  package override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    guard canAcceptDrag(sender) else {
      dropIndicatorPosition = nil
      return false
    }
    return true
  }

  package override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    defer { dropIndicatorPosition = nil }
    guard !isReadOnly, model.marked == nil else { return false }
    let items = extractDropItems(from: sender.draggingPasteboard)
    guard !items.isEmpty else { return false }
    let position = dropPosition(for: sender)
    return performDropItems(items, at: position)
  }

  package override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
    dropIndicatorPosition = nil
  }

  package func extractDropItems(from pasteboard: NSPasteboard) -> [EditorDropItem] {
    guard let pasteboardItems = pasteboard.pasteboardItems, !pasteboardItems.isEmpty else {
      return []
    }
    var items: [EditorDropItem] = []
    var seenFileURLs: Set<URL> = []
    var seenURLs: Set<URL> = []
    for item in pasteboardItems {
      if let fileURL = Self.resolvedFileURL(from: item) {
        if seenFileURLs.insert(fileURL).inserted {
          items.append(.fileURL(fileURL))
        }
        continue
      }
      if let image = Self.resolvedImage(from: item) {
        items.append(
          .image(
            data: image.data,
            contentType: image.contentType,
            suggestedFilename: image.suggestedFilename
          )
        )
        continue
      }
      if let url = Self.resolvedURL(from: item) {
        if url.isFileURL {
          let resolved = Self.standardizedFileURL(url)
          if seenFileURLs.insert(resolved).inserted {
            items.append(.fileURL(resolved))
          }
        } else if seenURLs.insert(url).inserted {
          items.append(.url(url))
        }
        continue
      }
      if let text = item.string(forType: .string), !text.isEmpty {
        items.append(.text(text))
      }
    }
    return items
  }

  package func extractRawPasteContent(from pasteboard: NSPasteboard) -> EditorRawPasteContent {
    let plainText = pasteboard.string(forType: .string)
    let markdown =
      pasteboard.string(forType: Self.markdownPasteboardType)
      ?? pasteboard.string(forType: Self.legacyMarkdownPasteboardType)
    let html = pasteboard === self.pasteboard ? pasteboardHTML() : Self.htmlString(from: pasteboard)
    var images: [EditorPastedImage] = []
    var fileURLs: [URL] = []
    var urls: [URL] = []
    var seenFileURLs: Set<URL> = []
    var seenURLs: Set<URL> = []
    for item in pasteboard.pasteboardItems ?? [] {
      if let fileURL = Self.resolvedFileURL(from: item) {
        if seenFileURLs.insert(fileURL).inserted {
          fileURLs.append(fileURL)
        }
        continue
      }
      if let image = Self.resolvedImage(from: item) {
        images.append(image)
      }
      if let url = Self.resolvedURL(from: item) {
        if url.isFileURL {
          let resolved = Self.standardizedFileURL(url)
          if seenFileURLs.insert(resolved).inserted {
            fileURLs.append(resolved)
          }
        } else if seenURLs.insert(url).inserted {
          urls.append(url)
        }
      }
    }
    return EditorRawPasteContent(
      plainText: plainText,
      markdown: markdown,
      html: html,
      images: images,
      fileURLs: fileURLs,
      urls: urls
    )
  }

  package func hasInterceptablePasteContent(in pasteboard: NSPasteboard) -> Bool {
    guard let types = pasteboard.types, !types.isEmpty else { return false }
    return pasteboard.availableType(from: Self.supportedPasteTypes) != nil
  }

  @discardableResult
  package func performDropItems(_ items: [EditorDropItem], at position: TextPosition) -> Bool {
    guard !isReadOnly, model.marked == nil, !items.isEmpty else { return false }
    let clampedPosition = model.clamped(position)
    if let onDropItems, onDropItems(items, clampedPosition) {
      return true
    }
    if let onDirectDrop {
      let anchor = EditorInsertionCoordinator.capture(
        from: model,
        documentID: bridgeDocumentID,
        at: clampedPosition
      )
      if onDirectDrop(EditorDropPayload(items: items, anchor: anchor)) {
        return true
      }
    }
    guard let fallbackPayload = EditorDropFallback.insertionPayload(for: items) else {
      return false
    }
    if case .tableDelimiter = model.document.paragraphs[clampedPosition.paragraph].content.block
      .kind
    {
      return false
    }
    let anchor = EditorInsertionCoordinator.capture(
      from: model,
      documentID: bridgeDocumentID,
      at: clampedPosition
    )
    var outcome: EditorCommandOutcome = .rejected(.noChange)
    edit {
      outcome = EditorInsertionCoordinator.apply(
        fallbackPayload,
        at: anchor,
        in: model,
        documentID: bridgeDocumentID,
        adapters: attachmentAdapters,
        isReadOnly: isReadOnly
      )
    }
    return outcome.isApplied
  }

  private func canAcceptDrag(_ sender: any NSDraggingInfo) -> Bool {
    guard !isReadOnly, model.marked == nil else { return false }
    if hasDropHandler {
      return sender.draggingPasteboard.availableType(from: Self.supportedDraggedTypes) != nil
    }
    return Self.hasFallbackDroppableContent(in: sender.draggingPasteboard)
  }

  private static func hasFallbackDroppableContent(in pasteboard: NSPasteboard) -> Bool {
    guard let items = pasteboard.pasteboardItems, !items.isEmpty else { return false }
    let imageTypes = Set(supportedImagePasteboardTypes.map(\.type))
    for item in items {
      if resolvedFileURL(from: item) != nil {
        continue
      }
      if item.types.contains(where: { imageTypes.contains($0) }) {
        continue
      }
      if let url = resolvedURL(from: item) {
        if !url.isFileURL, !url.absoluteString.isEmpty {
          return true
        }
        continue
      }
      if let text = item.string(forType: .string), !text.isEmpty {
        return true
      }
    }
    return false
  }

  private func dropPosition(for sender: any NSDraggingInfo) -> TextPosition {
    let point = convert(sender.draggingLocation, from: nil)
    return layout.position(at: point)
  }

  private static func resolvedFileURL(from item: NSPasteboardItem) -> URL? {
    let candidate: URL?
    if let raw = item.string(forType: .fileURL) {
      candidate = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    } else if let data = item.data(forType: .fileURL) {
      candidate = URL(dataRepresentation: data, relativeTo: nil)
    } else {
      candidate = nil
    }
    guard let url = candidate, url.isFileURL else { return nil }
    return standardizedFileURL(url)
  }

  private static func resolvedURL(from item: NSPasteboardItem) -> URL? {
    let candidate: URL?
    if let raw = item.string(forType: .URL) {
      candidate = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    } else if let data = item.data(forType: .URL) {
      candidate = URL(dataRepresentation: data, relativeTo: nil)
    } else {
      candidate = nil
    }
    guard let url = candidate, url.scheme != nil else { return nil }
    return url
  }

  private static func resolvedImage(from item: NSPasteboardItem) -> EditorPastedImage? {
    let filename = suggestedFilename(from: item)
    for entry in supportedImagePasteboardTypes {
      if let data = item.data(forType: entry.type), !data.isEmpty {
        return EditorPastedImage(
          data: data,
          contentType: entry.contentType,
          suggestedFilename: filename
        )
      }
    }
    return nil
  }

  private static func suggestedFilename(from item: NSPasteboardItem) -> String? {
    guard let name = item.string(forType: urlNamePasteboardType) else { return nil }
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func standardizedFileURL(_ url: URL) -> URL {
    let nsURL = url as NSURL
    if nsURL.isFileReferenceURL(), let filePathURL = nsURL.filePathURL {
      return filePathURL.standardizedFileURL
    }
    return url.standardizedFileURL
  }

  private static func htmlString(from pasteboard: NSPasteboard) -> String? {
    if let html = pasteboard.string(forType: .html), !html.isEmpty {
      return html
    }
    if let data = pasteboard.data(forType: .html),
      let html = String(data: data, encoding: .utf8),
      !html.isEmpty
    {
      return html
    }
    return nil
  }
}
