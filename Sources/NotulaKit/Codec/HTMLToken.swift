import Foundation

package enum HTMLToken: Equatable, Sendable {
  case startTag(name: String, attributes: [String: String], isSelfClosing: Bool)
  case endTag(name: String)
  case text(String)
}
