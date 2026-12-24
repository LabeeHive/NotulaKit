import Foundation

public struct EditorPastePayload: Equatable, Sendable {
  public let plainText: String?
  public let markdown: String?
  public let html: String?
  public let images: [EditorPastedImage]
  public let fileURLs: [URL]
  public let urls: [URL]
  public let anchor: EditorInsertionAnchor

  public var hasRichPayload: Bool {
    !images.isEmpty || !fileURLs.isEmpty || !urls.isEmpty
  }

  public init(
    plainText: String? = nil,
    markdown: String? = nil,
    html: String? = nil,
    images: [EditorPastedImage] = [],
    fileURLs: [URL] = [],
    urls: [URL] = [],
    anchor: EditorInsertionAnchor
  ) {
    self.plainText = plainText
    self.markdown = markdown
    self.html = html
    self.images = images
    self.fileURLs = fileURLs
    self.urls = urls
    self.anchor = anchor
  }
}
