public struct DefaultDocumentMetadata: DocumentPreservationProtocol, Equatable, Sendable {
  public var lineEnding: LineEnding

  public init(lineEnding: LineEnding = .lf) {
    self.lineEnding = lineEnding
  }
}
