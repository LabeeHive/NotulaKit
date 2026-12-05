import Foundation

package enum LinkDefinitionLineState: Equatable {
  case resets
  case list(quote: Int)
  case paragraph(quote: Int)
  case definitionCandidate
}
