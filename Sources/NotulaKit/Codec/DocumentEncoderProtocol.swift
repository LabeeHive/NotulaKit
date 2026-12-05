public protocol DocumentEncoderProtocol: Sendable {
  associatedtype Encoded: Sendable = String
  associatedtype Metadata: DocumentPreservationProtocol = DefaultDocumentMetadata

  static var formatIdentifier: String { get }

  func encode(_ lines: [LineContent], metadata: Metadata) -> Encoded
  func encodeFragment(_ lines: [LineContent]) -> Encoded
}

extension DocumentEncoderProtocol where Metadata == DefaultDocumentMetadata {
  public func encodeFragment(_ lines: [LineContent]) -> Encoded {
    encode(lines, metadata: DefaultDocumentMetadata())
  }
}
