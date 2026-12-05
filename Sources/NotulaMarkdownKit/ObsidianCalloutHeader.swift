import Foundation
import NotulaKit

public struct ObsidianCalloutHeader: Equatable, Sendable {
  public let type: String
  public let alertKind: AlertKind?
  public let fold: CalloutFoldState
  public let title: String?

  public init(
    type: String,
    alertKind: AlertKind?,
    fold: CalloutFoldState = .none,
    title: String? = nil
  ) {
    self.type = type
    self.alertKind = alertKind
    self.fold = fold
    self.title = title
  }

  public init(type: String, fold: CalloutFoldState = .none, title: String? = nil) {
    self.type = type
    self.alertKind = AlertKind(rawValue: type.uppercased())
    self.fold = fold
    self.title = title
  }

  public static func parse(_ units: [UInt16]) -> ObsidianCalloutHeader? {
    let raw = String(decoding: units, as: UTF16.self)
    guard !raw.contains("\n"), !raw.contains("\r") else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespaces)
    guard trimmed.hasPrefix("[!") else { return nil }
    let afterPrefix = trimmed.dropFirst(2)
    guard let closeBracketIndex = afterPrefix.firstIndex(of: "]") else { return nil }
    let type = String(afterPrefix[..<closeBracketIndex])
    guard isValidType(type) else { return nil }

    var remainder = afterPrefix[afterPrefix.index(after: closeBracketIndex)...]
    let fold: CalloutFoldState
    if remainder.first == "+" {
      fold = .expanded
      remainder = remainder.dropFirst()
    } else if remainder.first == "-" {
      fold = .collapsed
      remainder = remainder.dropFirst()
    } else {
      fold = .none
    }

    let title: String?
    if remainder.isEmpty {
      title = nil
    } else {
      guard let firstAfterFold = remainder.first, firstAfterFold.isWhitespace else { return nil }
      let trimmedTitle = String(remainder).trimmingCharacters(in: .whitespaces)
      title = trimmedTitle.isEmpty ? nil : trimmedTitle
    }

    return ObsidianCalloutHeader(
      type: type,
      alertKind: AlertKind(rawValue: type.uppercased()),
      fold: fold,
      title: title
    )
  }

  public func printMarker() -> [UInt16] {
    var result = "[!\(type)]"
    switch fold {
    case .none:
      break
    case .expanded:
      result.append("+")
    case .collapsed:
      result.append("-")
    }
    if let trimmedTitle = title?.trimmingCharacters(in: .whitespaces), !trimmedTitle.isEmpty {
      result.append(" ")
      result.append(trimmedTitle)
    }
    return Array(result.utf16)
  }

  private static func isValidType(_ type: String) -> Bool {
    guard !type.isEmpty else { return false }
    return type.unicodeScalars.allSatisfy { scalar in
      guard scalar.isASCII else { return false }
      let value = scalar.value
      let isDigit = (0x30...0x39).contains(value)
      let isUpper = (0x41...0x5A).contains(value)
      let isLower = (0x61...0x7A).contains(value)
      return isDigit || isUpper || isLower || value == 0x2D || value == 0x5F
    }
  }
}
