public struct AnnotationRun: Equatable, Sendable {
  public let paragraph: Int
  public let range: Range<Int>
  public let values: [String: String]
}
