package struct EditMetrics: Equatable {
  package var modelMilliseconds = 0.0
  package var layoutMilliseconds = 0.0
  package var exportMilliseconds = 0.0
  package var rebuiltParagraphs = 0
  package var reusedParagraphs = 0

  package var totalMilliseconds: Double {
    modelMilliseconds + layoutMilliseconds + exportMilliseconds
  }

  package init() {}

  init(
    modelMilliseconds: Double, layoutMilliseconds: Double, exportMilliseconds: Double,
    rebuiltParagraphs: Int, reusedParagraphs: Int
  ) {
    self.modelMilliseconds = modelMilliseconds
    self.layoutMilliseconds = layoutMilliseconds
    self.exportMilliseconds = exportMilliseconds
    self.rebuiltParagraphs = rebuiltParagraphs
    self.reusedParagraphs = reusedParagraphs
  }
}
