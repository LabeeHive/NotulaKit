import Foundation

enum CharacterClass {
  static func isWhitespace(_ unit: UInt16?) -> Bool {
    guard let unit else { return true }
    switch unit {
    case 0x20, 0x09, 0x0A, 0x0D, 0x0C, 0x3000, 0xA0: return true
    default:
      if UTF16.isLeadSurrogate(unit) || UTF16.isTrailSurrogate(unit) { return false }
      return Unicode.Scalar(unit)?.properties.isWhitespace ?? false
    }
  }

  static func isASCIIPunctuation(_ unit: UInt16) -> Bool {
    (0x21...0x2F).contains(unit) || (0x3A...0x40).contains(unit) || (0x5B...0x60).contains(unit)
      || (0x7B...0x7E).contains(unit)
  }

  static func isPunctuation(_ unit: UInt16?) -> Bool {
    guard let unit else { return false }
    if unit < 0x80 { return isASCIIPunctuation(unit) }
    if UTF16.isLeadSurrogate(unit) || UTF16.isTrailSurrogate(unit) { return false }
    guard let scalar = Unicode.Scalar(unit) else { return false }
    switch scalar.properties.generalCategory {
    case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
      .initialPunctuation, .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol,
      .modifierSymbol, .otherSymbol:
      return true
    default:
      return false
    }
  }

  static func isCJK(_ unit: UInt16?) -> Bool {
    guard let unit else { return false }
    return (0x2E80...0x9FFF).contains(unit) || (0xAC00...0xD7AF).contains(unit)
      || (0xF900...0xFAFF).contains(unit) || (0xFE30...0xFE4F).contains(unit)
      || (0xFF00...0xFFEF).contains(unit)
  }

  static func isDigit(_ unit: UInt16) -> Bool { (0x30...0x39).contains(unit) }

  static func isAlphanumeric(_ unit: UInt16) -> Bool {
    isDigit(unit) || (0x41...0x5A).contains(unit) || (0x61...0x7A).contains(unit)
  }
}
