public struct DecodedDocument<Metadata: DocumentPreservationProtocol>: Sendable {
  public var lines: [LineContent]
  public var metadata: Metadata

  public init(lines: [LineContent], metadata: Metadata) {
    self.lines = lines
    self.metadata = metadata
  }
}
