import Foundation

public enum AlertKind: String, Hashable, Sendable, CaseIterable {
  case note = "NOTE"
  case tip = "TIP"
  case important = "IMPORTANT"
  case warning = "WARNING"
  case caution = "CAUTION"

  public var marker: String { "[!\(rawValue)]" }

  public var title: String {
    switch self {
    case .note: "Note"
    case .tip: "Tip"
    case .important: "Important"
    case .warning: "Warning"
    case .caution: "Caution"
    }
  }

  public static func parse(_ units: [UInt16]) -> AlertKind? {
    let text = String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespaces)
    guard text.hasPrefix("[!"), text.hasSuffix("]") else { return nil }
    return AlertKind(rawValue: String(text.dropFirst(2).dropLast()).uppercased())
  }
}
