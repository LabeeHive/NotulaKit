import CoreGraphics
import CoreText
import Foundation

public struct TableGeometry: Equatable {
  public static let padding: CGFloat = 8

  public var columnWidths: [CGFloat]
  public var alignments: [TableAlignment]
  public var explicitColumnWidths: [CGFloat?]

  public var hasExplicitColumnWidths: Bool {
    explicitColumnWidths.contains { $0 != nil }
  }

  public var columnStarts: [CGFloat] {
    var starts: [CGFloat] = []
    var x: CGFloat = 0
    for width in columnWidths {
      starts.append(x)
      x += width + Self.padding * 2
    }
    return starts
  }

  public var totalWidth: CGFloat {
    columnWidths.reduce(0) { $0 + $1 + Self.padding * 2 }
  }

  public init(
    columnWidths: [CGFloat],
    alignments: [TableAlignment],
    explicitColumnWidths: [CGFloat?] = []
  ) {
    self.columnWidths = columnWidths
    self.alignments = alignments
    self.explicitColumnWidths = explicitColumnWidths
  }

  func tabStops(shift: CGFloat) -> [CTTextTab] {
    let starts = columnStarts
    var tabs: [CTTextTab] = []
    for index in columnWidths.indices.dropFirst() {
      let start = starts[index] - shift
      let width = columnWidths[index]
      let alignment = index < alignments.count ? alignments[index] : .none
      switch alignment {
      case .center:
        tabs.append(CTTextTabCreate(.center, Double(start + width / 2), nil))
      case .right:
        tabs.append(CTTextTabCreate(.right, Double(start + width), nil))
      case .none, .left:
        tabs.append(CTTextTabCreate(.left, Double(start), nil))
      }
    }
    return tabs
  }

  func firstColumnShift(cellWidth: CGFloat) -> CGFloat {
    guard let width = columnWidths.first, let alignment = alignments.first else { return 0 }
    switch alignment {
    case .center: return max(0, (width - cellWidth) / 2)
    case .right: return max(0, width - cellWidth)
    case .none, .left: return 0
    }
  }
}
