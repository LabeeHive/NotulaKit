public struct EditMetrics: Equatable, Sendable {
  public var modelMilliseconds = 0.0
  public var layoutMilliseconds = 0.0
  public var exportMilliseconds = 0.0
  public var rebuiltParagraphs = 0
  public var reusedParagraphs = 0

  public var totalMilliseconds: Double {
    modelMilliseconds + layoutMilliseconds + exportMilliseconds
  }

  public init(
    modelMilliseconds: Double = 0.0,
    layoutMilliseconds: Double = 0.0,
    exportMilliseconds: Double = 0.0,
    rebuiltParagraphs: Int = 0,
    reusedParagraphs: Int = 0
  ) {
    self.modelMilliseconds = modelMilliseconds
    self.layoutMilliseconds = layoutMilliseconds
    self.exportMilliseconds = exportMilliseconds
    self.rebuiltParagraphs = rebuiltParagraphs
    self.reusedParagraphs = reusedParagraphs
  }
}
