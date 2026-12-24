#if canImport(UIKit)
  import NotulaKit
  import UIKit
  import UniformTypeIdentifiers

  // regula:disable-next-line extension-file -- Drag-and-drop and rich pasteboard helpers are separated from NoteEditorView.swift for modularity.
  extension NoteEditorView: UIDropInteractionDelegate {
    @MainActor
    private final class DropItemBatch {
      private var results: [EditorDropItem?]
      private var recorded: [Bool]
      private var remaining: Int
      private var onComplete: (@MainActor ([EditorDropItem]) -> Void)?

      init(count: Int, onComplete: @escaping @MainActor ([EditorDropItem]) -> Void) {
        results = Array(repeating: nil, count: count)
        recorded = Array(repeating: false, count: count)
        remaining = count
        self.onComplete = onComplete
      }

      func record(_ item: EditorDropItem?, at index: Int) {
        guard index >= 0, index < results.count, !recorded[index], remaining > 0 else { return }
        recorded[index] = true
        results[index] = item
        remaining -= 1
        guard remaining == 0 else { return }
        let callback = onComplete
        let deduplicated = Self.deduplicate(results.compactMap { $0 })
        onComplete = nil
        results.removeAll()
        recorded.removeAll()
        callback?(deduplicated)
      }

      private static func deduplicate(_ items: [EditorDropItem]) -> [EditorDropItem] {
        var result: [EditorDropItem] = []
        result.reserveCapacity(items.count)
        var seenFileURLs: Set<URL> = []
        var seenURLs: Set<URL> = []
        for item in items {
          switch item {
          case .fileURL(let url):
            if seenFileURLs.insert(url).inserted {
              result.append(item)
            }
          case .url(let url):
            if seenURLs.insert(url).inserted {
              result.append(item)
            }
          case .image, .text:
            result.append(item)
          }
        }
        return result
      }
    }

    private static let supportedImageTypes: [UTType] = [
      .png,
      .jpeg,
      .heic,
      .webP,
      .gif,
      .tiff,
    ]

    private static let supportedDropTypeIdentifiers: [String] = [
      UTType.image.identifier,
      UTType.fileURL.identifier,
      UTType.url.identifier,
      UTType.plainText.identifier,
    ]

    private static let supportedPasteTypeIdentifiers: [String] =
      supportedDropTypeIdentifiers + supportedImageTypes.map(\.identifier) + [
        UTType.html.identifier,
        markdownPasteboardType,
        legacyMarkdownPasteboardType,
        fragmentPasteboardType,
      ]

    public func dropInteraction(
      _ interaction: UIDropInteraction,
      canHandle session: any UIDropSession
    ) -> Bool {
      guard !isReadOnly, model.marked == nil else { return false }
      if hasDropHandler {
        return session.hasItemsConforming(toTypeIdentifiers: Self.supportedDropTypeIdentifiers)
          || session.canLoadObjects(ofClass: URL.self)
          || session.canLoadObjects(ofClass: String.self)
      }
      return Self.hasFallbackDroppableItems(in: session)
    }

    public func dropInteraction(
      _ interaction: UIDropInteraction,
      sessionDidUpdate session: any UIDropSession
    ) -> UIDropProposal {
      guard !isReadOnly, model.marked == nil,
        hasDropHandler || Self.hasFallbackDroppableItems(in: session)
      else {
        dropIndicatorPosition = nil
        return UIDropProposal(operation: .forbidden)
      }
      let point = session.location(in: self)
      dropIndicatorPosition = layout.position(at: point)
      let proposal = UIDropProposal(operation: .copy)
      proposal.isPrecise = true
      return proposal
    }

    public func dropInteraction(
      _ interaction: UIDropInteraction,
      sessionDidExit session: any UIDropSession
    ) {
      dropIndicatorPosition = nil
    }

    public func dropInteraction(
      _ interaction: UIDropInteraction,
      sessionDidEnd session: any UIDropSession
    ) {
      dropIndicatorPosition = nil
    }

    public func dropInteraction(
      _ interaction: UIDropInteraction,
      performDrop session: any UIDropSession
    ) {
      dropIndicatorPosition = nil
      guard !isReadOnly, model.marked == nil else { return }
      let providers = session.items.map(\.itemProvider)
      guard !providers.isEmpty else { return }
      let targetPosition = model.clamped(layout.position(at: session.location(in: self)))
      let capturedDocumentID = bridgeDocumentID
      let capturedRevision = model.revision
      let batch = DropItemBatch(count: providers.count) {
        [weak self, weak capturedModel = model] items in
        guard let self, let capturedModel else { return }
        guard !self.isReadOnly,
          self.model.marked == nil,
          self.bridgeDocumentID == capturedDocumentID,
          self.model === capturedModel,
          self.model.revision == capturedRevision,
          !items.isEmpty
        else { return }
        _ = self.performDropItems(items, at: targetPosition)
      }
      for (index, provider) in providers.enumerated() {
        Self.loadDropItem(from: provider, at: index, into: batch)
      }
    }

    package func extractRawPasteContent(from pasteboard: UIPasteboard) -> EditorRawPasteContent {
      let plainText = pasteboard.string
      let markdown = Self.pasteboardMarkdownString(from: pasteboard)
      let html = Self.pasteboardHTMLString(from: pasteboard)
      var images: [EditorPastedImage] = []
      var fileURLs: [URL] = []
      var urls: [URL] = []
      var seenFileURLs: Set<URL> = []
      var seenURLs: Set<URL> = []

      for url in pasteboard.urls ?? [] {
        Self.appendURL(
          url,
          fileURLs: &fileURLs,
          urls: &urls,
          seenFileURLs: &seenFileURLs,
          seenURLs: &seenURLs
        )
      }

      for item in pasteboard.items {
        if let fileURL = Self.resolvedURL(from: item[UTType.fileURL.identifier]), fileURL.isFileURL
        {
          let standardized = fileURL.standardizedFileURL
          if seenFileURLs.insert(standardized).inserted {
            fileURLs.append(standardized)
          }
          continue
        }
        if let image = Self.resolvedImage(from: item) {
          images.append(image)
        }
        if let url = Self.resolvedURL(from: item[UTType.url.identifier]) {
          Self.appendURL(
            url,
            fileURLs: &fileURLs,
            urls: &urls,
            seenFileURLs: &seenFileURLs,
            seenURLs: &seenURLs
          )
        }
      }

      if images.isEmpty, fileURLs.isEmpty {
        for image in pasteboard.images ?? [] {
          if let pngData = image.pngData(), !pngData.isEmpty {
            images.append(EditorPastedImage(data: pngData, contentType: UTType.png.identifier))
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

    package func hasInterceptablePasteContent(in pasteboard: UIPasteboard) -> Bool {
      pasteboard.hasStrings
        || pasteboard.hasImages
        || pasteboard.hasURLs
        || pasteboard.contains(pasteboardTypes: Self.supportedPasteTypeIdentifiers)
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
      inputDelegate?.textWillChange(self)
      inputDelegate?.selectionWillChange(self)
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
      inputDelegate?.selectionDidChange(self)
      inputDelegate?.textDidChange(self)
      return outcome.isApplied
    }

    private static func hasFallbackDroppableItems(in session: any UIDropSession) -> Bool {
      for item in session.items {
        let provider = item.itemProvider
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
          continue
        }
        if matchedImageContentType(for: provider) != nil {
          continue
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
          || provider.canLoadObject(ofClass: URL.self)
          || provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
          || provider.canLoadObject(ofClass: String.self)
        {
          return true
        }
      }
      return false
    }

    private static func loadDropItem(
      from provider: NSItemProvider,
      at index: Int,
      into batch: DropItemBatch
    ) {
      let suggestedFilename = provider.suggestedName
      if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
        if provider.canLoadObject(ofClass: URL.self) {
          _ = provider.loadObject(ofClass: URL.self) { url, _ in
            if let url {
              let item: EditorDropItem? =
                url.isFileURL
                ? .fileURL(url.standardizedFileURL)
                : (url.scheme != nil ? .url(url) : nil)
              Task { @MainActor in
                batch.record(item, at: index)
              }
              return
            }
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) {
              data, _ in
              let item: EditorDropItem? =
                if let data, let url = Self.urlFromData(data), url.isFileURL {
                  .fileURL(url.standardizedFileURL)
                } else {
                  nil
                }
              Task { @MainActor in
                batch.record(item, at: index)
              }
            }
          }
          return
        }
        _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) {
          data, _ in
          let item: EditorDropItem? =
            if let data, let url = Self.urlFromData(data), url.isFileURL {
              .fileURL(url.standardizedFileURL)
            } else {
              nil
            }
          Task { @MainActor in
            batch.record(item, at: index)
          }
        }
        return
      }

      if let imageContentType = matchedImageContentType(for: provider) {
        _ = provider.loadDataRepresentation(forTypeIdentifier: imageContentType) { data, _ in
          let item: EditorDropItem? =
            if let data, !data.isEmpty {
              .image(
                data: data,
                contentType: imageContentType,
                suggestedFilename: suggestedFilename
              )
            } else {
              nil
            }
          Task { @MainActor in
            batch.record(item, at: index)
          }
        }
        return
      }

      if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
        || provider.canLoadObject(ofClass: URL.self)
      {
        if provider.canLoadObject(ofClass: URL.self) {
          _ = provider.loadObject(ofClass: URL.self) { url, _ in
            if let url {
              let item: EditorDropItem? =
                url.isFileURL
                ? .fileURL(url.standardizedFileURL)
                : (url.scheme != nil ? .url(url) : nil)
              Task { @MainActor in
                batch.record(item, at: index)
              }
              return
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
              _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.url.identifier) {
                data, _ in
                let item: EditorDropItem? =
                  if let data, let url = Self.urlFromData(data) {
                    url.isFileURL
                      ? .fileURL(url.standardizedFileURL)
                      : (url.scheme != nil ? .url(url) : nil)
                  } else {
                    nil
                  }
                Task { @MainActor in
                  batch.record(item, at: index)
                }
              }
              return
            }
            Task { @MainActor in
              batch.record(nil, at: index)
            }
          }
          return
        }
        _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.url.identifier) { data, _ in
          let item: EditorDropItem? =
            if let data, let url = Self.urlFromData(data) {
              url.isFileURL
                ? .fileURL(url.standardizedFileURL)
                : (url.scheme != nil ? .url(url) : nil)
            } else {
              nil
            }
          Task { @MainActor in
            batch.record(item, at: index)
          }
        }
        return
      }

      if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
        || provider.canLoadObject(ofClass: String.self)
      {
        if provider.canLoadObject(ofClass: String.self) {
          _ = provider.loadObject(ofClass: String.self) { text, _ in
            if let text, !text.isEmpty {
              Task { @MainActor in
                batch.record(.text(text), at: index)
              }
              return
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
              _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.plainText.identifier) {
                data, _ in
                let item: EditorDropItem? =
                  if let data, let text = String(data: data, encoding: .utf8), !text.isEmpty {
                    .text(text)
                  } else {
                    nil
                  }
                Task { @MainActor in
                  batch.record(item, at: index)
                }
              }
              return
            }
            Task { @MainActor in
              batch.record(nil, at: index)
            }
          }
          return
        }
        _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.plainText.identifier) {
          data, _ in
          let item: EditorDropItem? =
            if let data, let text = String(data: data, encoding: .utf8), !text.isEmpty {
              .text(text)
            } else {
              nil
            }
          Task { @MainActor in
            batch.record(item, at: index)
          }
        }
        return
      }

      batch.record(nil, at: index)
    }

    private static func matchedImageContentType(for provider: NSItemProvider) -> String? {
      for imageType in supportedImageTypes {
        if provider.hasItemConformingToTypeIdentifier(imageType.identifier) {
          return imageType.identifier
        }
      }
      if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
        return UTType.image.identifier
      }
      return nil
    }

    private static func resolvedImage(from item: [String: Any]) -> EditorPastedImage? {
      for imageType in supportedImageTypes {
        if let data = item[imageType.identifier] as? Data, !data.isEmpty {
          return EditorPastedImage(data: data, contentType: imageType.identifier)
        }
        if let image = item[imageType.identifier] as? UIImage,
          let pngData = image.pngData(),
          !pngData.isEmpty
        {
          return EditorPastedImage(data: pngData, contentType: UTType.png.identifier)
        }
      }
      return nil
    }

    private static func resolvedURL(from rawValue: Any?) -> URL? {
      if let url = rawValue as? URL {
        return url
      }
      if let string = rawValue as? String {
        return URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines))
      }
      if let data = rawValue as? Data {
        return urlFromData(data)
      }
      return nil
    }

    private nonisolated static func urlFromData(_ data: Data) -> URL? {
      if let url = URL(dataRepresentation: data, relativeTo: nil) {
        return url
      }
      if let raw = String(data: data, encoding: .utf8) {
        return URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines))
      }
      return nil
    }

    private static func appendURL(
      _ url: URL,
      fileURLs: inout [URL],
      urls: inout [URL],
      seenFileURLs: inout Set<URL>,
      seenURLs: inout Set<URL>
    ) {
      if url.isFileURL {
        let standardized = url.standardizedFileURL
        if seenFileURLs.insert(standardized).inserted {
          fileURLs.append(standardized)
        }
        return
      }
      guard url.scheme != nil else { return }
      if seenURLs.insert(url).inserted {
        urls.append(url)
      }
    }
  }
#endif
