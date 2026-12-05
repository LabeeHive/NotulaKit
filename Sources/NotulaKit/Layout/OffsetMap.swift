public struct OffsetMap: Equatable, Sendable {
  public struct Entry: Equatable, Sendable {
    public let modelRange: Range<Int>
    public let displayLength: Int

    public init(modelRange: Range<Int>, displayLength: Int) {
      self.modelRange = modelRange
      self.displayLength = displayLength
    }
  }

  public static let identity = OffsetMap(entries: [])

  public let entries: [Entry]

  public var isIdentity: Bool { entries.isEmpty }

  public init(entries: [Entry]) {
    self.entries = entries
  }

  public func modelToDisplay(_ offset: Int) -> Int {
    if entries.isEmpty { return offset }
    var delta = 0
    for entry in entries {
      let modelStart = entry.modelRange.lowerBound
      let modelEnd = entry.modelRange.upperBound
      let displayStart = modelStart + delta
      if offset <= modelStart { return offset + delta }
      if offset < modelEnd { return displayStart }
      delta += entry.displayLength - (modelEnd - modelStart)
    }
    return offset + delta
  }

  public func displayToModel(_ offset: Int) -> Int {
    if entries.isEmpty { return offset }
    var delta = 0
    for entry in entries {
      let modelStart = entry.modelRange.lowerBound
      let modelEnd = entry.modelRange.upperBound
      let displayStart = modelStart + delta
      let displayEnd = displayStart + entry.displayLength
      if offset <= displayStart { return offset - delta }
      if offset < displayEnd { return modelStart }
      delta += entry.displayLength - (modelEnd - modelStart)
    }
    return offset - delta
  }

  public func modelToDisplay(_ range: Range<Int>) -> Range<Int> {
    if entries.isEmpty { return range }
    return modelToDisplay(range.lowerBound)..<modelToDisplay(range.upperBound)
  }

  public func displayToModel(_ range: Range<Int>) -> Range<Int> {
    if entries.isEmpty { return range }
    return displayToModel(range.lowerBound)..<displayToModel(range.upperBound)
  }
}
