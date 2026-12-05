public struct MarkedText: Equatable, Sendable {
  public var paragraph: Int
  public var offset: Int
  public var units: [UInt16]
  public var selected: Range<Int>
  public var replacedEnd: TextPosition?

  public var range: Range<Int> { offset..<(offset + units.count) }
  public var selectedRange: Range<Int> {
    (offset + selected.lowerBound)..<(offset + selected.upperBound)
  }

  public init(
    paragraph: Int,
    offset: Int,
    units: [UInt16],
    selected: Range<Int>,
    replacedEnd: TextPosition? = nil
  ) {
    self.paragraph = paragraph
    self.offset = offset
    self.units = units
    self.selected = selected
    self.replacedEnd = replacedEnd
  }
}
