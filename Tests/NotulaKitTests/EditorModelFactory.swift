import Foundation

@testable import NotulaKit

extension EditorModel {
  convenience init(markdown: String) {
    self.init(
      markdown: markdown,
      history: History(
        groupDelay: 0.5, maxEntries: 200, now: { Date.timeIntervalSinceReferenceDate }))
  }
}
