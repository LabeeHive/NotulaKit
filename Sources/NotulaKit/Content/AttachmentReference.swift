public struct AttachmentReference: Hashable, Sendable {
  public var source: String
  public var alt: String
  public var title: String?
  public var sizeHint: AttachmentSizeHint?
  public var syntaxID: String
  public var rawOptions: String?

  public init(
    source: String, alt: String = "", title: String? = nil, sizeHint: AttachmentSizeHint? = nil,
    syntaxID: String = "gfm", rawOptions: String? = nil
  ) {
    self.source = source
    self.alt = alt
    self.title = title
    self.sizeHint = sizeHint
    self.syntaxID = syntaxID
    self.rawOptions = rawOptions
  }
}
