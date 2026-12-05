public protocol AttachmentSyntaxAdapterProtocol: Sendable {
  var syntaxID: String { get }

  func parseBlock(_ units: [UInt16]) -> AttachmentReference?
  func printBlock(_ reference: AttachmentReference) -> [UInt16]?
}
