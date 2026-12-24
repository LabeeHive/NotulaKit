import Foundation

package struct EditorRawPasteContent: Equatable, Sendable {
  package let plainText: String?
  package let markdown: String?
  package let html: String?
  package let images: [EditorPastedImage]
  package let fileURLs: [URL]
  package let urls: [URL]

  package var hasRichPayload: Bool {
    !images.isEmpty || !fileURLs.isEmpty || !urls.isEmpty
  }

  package var hasAnyContent: Bool {
    hasRichPayload
      || !(plainText?.isEmpty ?? true)
      || !(markdown?.isEmpty ?? true)
      || !(html?.isEmpty ?? true)
  }

  package init(
    plainText: String? = nil,
    markdown: String? = nil,
    html: String? = nil,
    images: [EditorPastedImage] = [],
    fileURLs: [URL] = [],
    urls: [URL] = []
  ) {
    self.plainText = plainText
    self.markdown = markdown
    self.html = html
    self.images = images
    self.fileURLs = fileURLs
    self.urls = urls
  }

  package func payload(anchor: EditorInsertionAnchor) -> EditorPastePayload {
    EditorPastePayload(
      plainText: plainText,
      markdown: markdown,
      html: html,
      images: images,
      fileURLs: fileURLs,
      urls: urls,
      anchor: anchor
    )
  }
}
