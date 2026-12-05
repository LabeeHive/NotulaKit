import CoreGraphics

public struct AttachmentHit: Equatable, Sendable {
  public var paragraphIndex: Int
  public var paragraphID: Int
  public var reference: AttachmentReference
  public var rect: CGRect

  public init(
    paragraphIndex: Int, paragraphID: Int, reference: AttachmentReference, rect: CGRect
  ) {
    self.paragraphIndex = paragraphIndex
    self.paragraphID = paragraphID
    self.reference = reference
    self.rect = rect
  }
}
