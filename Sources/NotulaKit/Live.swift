import Foundation

public enum Live {
  public static func now() -> Double { Date.timeIntervalSinceReferenceDate }

  public static func makeHistory() -> History {
    History(groupDelay: 0.5, maxEntries: 200, now: now)
  }

  public static func makeDocumentID() -> UUID { UUID() }
}
