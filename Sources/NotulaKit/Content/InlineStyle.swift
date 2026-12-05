import Foundation

public enum InlineStyle: Hashable, Sendable, Comparable {
  case link(String, title: String? = nil)
  case bold
  case italic
  case strike
  case highlight
  case code

  var rank: Int {
    switch self {
    case .link: 0
    case .bold: 1
    case .italic: 2
    case .strike: 3
    case .highlight: 4
    case .code: 5
    }
  }

  var shouldExtendAtEnd: Bool {
    switch self {
    case .bold, .italic, .strike, .highlight: true
    case .link, .code: false
    }
  }

  package var shouldAvoidEdgeWhitespace: Bool {
    switch self {
    case .bold, .italic, .strike, .highlight: true
    case .link, .code: false
    }
  }

  package var isContainer: Bool {
    switch self {
    case .link, .code: true
    case .bold, .italic, .strike, .highlight: false
    }
  }

  public static func < (lhs: InlineStyle, rhs: InlineStyle) -> Bool {
    if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
    if case .link(let lhsURL, let lhsTitle) = lhs, case .link(let rhsURL, let rhsTitle) = rhs {
      if lhsURL != rhsURL { return lhsURL < rhsURL }
      switch (lhsTitle, rhsTitle) {
      case (nil, .some): return true
      case (.some, nil): return false
      case (let a?, let b?): return a < b
      case (nil, nil): return false
      }
    }
    return false
  }
}

extension Range where Bound == Int {
  package func shifted(by distance: Int) -> Range<Int> {
    (lowerBound + distance)..<(upperBound + distance)
  }

  func overlaps(partially other: Range<Int>) -> Bool {
    overlaps(other) && !(lowerBound <= other.lowerBound && other.upperBound <= upperBound)
      && !(other.lowerBound <= lowerBound && upperBound <= other.upperBound)
  }
}
