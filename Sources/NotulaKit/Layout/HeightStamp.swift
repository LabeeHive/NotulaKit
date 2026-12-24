import CoreGraphics

struct HeightStamp: Equatable {
  static let none = HeightStamp(version: -1, width: -1, theme: -1, isMeasured: false)

  var version: Int
  var width: CGFloat
  var theme: Int
  var isMeasured: Bool
  var metricsGeneration = 0
  var providerGeneration = 0
  var codeHighlightGeneration = 0
  var edges: BlockEdges = []
  var isBlankLineCompact = false
  var codeFencePresentation: ParagraphLayout.CodeFencePresentation = .raw
}
