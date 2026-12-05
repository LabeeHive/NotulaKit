public protocol DocumentCodecProtocol: DocumentEncoderProtocol {
  func decode(_ input: Encoded) -> DecodedDocument<Metadata>
}
