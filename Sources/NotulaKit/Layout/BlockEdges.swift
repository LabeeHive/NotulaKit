struct BlockEdges: OptionSet {
  static let startsCode = Self(rawValue: 1)
  static let endsCode = Self(rawValue: 2)
  static let startsAlert = Self(rawValue: 4)
  static let endsAlert = Self(rawValue: 8)

  let rawValue: UInt8

  var topInset: Int {
    (contains(.startsCode) ? 6 : 0) + (contains(.startsAlert) ? 6 : 0)
  }

  var bottomInset: Int {
    (contains(.endsCode) ? 6 : 0) + (contains(.endsAlert) ? 6 : 0)
  }
}
