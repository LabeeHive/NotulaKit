import Foundation

package enum UTF16Class {
  package static func isWhitespace(_ unit: UInt16?) -> Bool {
    guard let unit else { return true }
    switch unit {
    case 0x20, 0x09, 0x0A, 0x0D, 0x0C, 0x3000, 0xA0: return true
    default:
      if UTF16.isLeadSurrogate(unit) || UTF16.isTrailSurrogate(unit) { return false }
      return Unicode.Scalar(unit)?.properties.isWhitespace ?? false
    }
  }

  package static func isDigit(_ unit: UInt16) -> Bool {
    (0x30...0x39).contains(unit)
  }
}
