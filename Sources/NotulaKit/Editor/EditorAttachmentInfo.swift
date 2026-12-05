public struct EditorAttachmentInfo: Equatable, Hashable, Sendable {
  // MARK: - Properties

  public let paragraph: Int
  public let paragraphID: Int
  public let reference: AttachmentReference

  // MARK: - Initialization

  public init(
    paragraph: Int,
    paragraphID: Int,
    reference: AttachmentReference
  ) {
    self.paragraph = paragraph
    self.paragraphID = paragraphID
    self.reference = reference
  }
}
