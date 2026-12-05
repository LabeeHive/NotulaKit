import Foundation

package enum HTMLURLValidator {
  package static func isSafeLinkURL(_ url: String) -> Bool {
    hasAllowedSchemeOrRelativePath(url, allowedSchemes: ["http", "https", "mailto"])
  }

  package static func isSafeImageURL(_ url: String) -> Bool {
    hasAllowedSchemeOrRelativePath(url, allowedSchemes: ["http", "https"])
  }

  private static func hasAllowedSchemeOrRelativePath(
    _ url: String,
    allowedSchemes: Set<String>
  ) -> Bool {
    var prefix = ""
    for scalar in url.unicodeScalars {
      if scalar.value <= 0x20 || scalar.value == 0x7F {
        continue
      }
      if scalar == ":" {
        return allowedSchemes.contains(prefix.lowercased())
      }
      if scalar == "/" || scalar == "?" || scalar == "#" {
        return true
      }
      prefix.unicodeScalars.append(scalar)
    }
    return true
  }
}
