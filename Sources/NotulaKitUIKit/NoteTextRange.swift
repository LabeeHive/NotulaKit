#if canImport(UIKit)
  import UIKit

  public final class NoteTextRange: UITextRange {
    public let range: Range<Int>

    public override var start: UITextPosition { NoteTextPosition(range.lowerBound) }
    public override var end: UITextPosition { NoteTextPosition(range.upperBound) }
    public override var isEmpty: Bool { range.isEmpty }
    public override var hash: Int { range.hashValue }

    public init(_ range: Range<Int>) {
      self.range = range
      super.init()
    }

    public override func isEqual(_ object: Any?) -> Bool {
      guard let other = object as? NoteTextRange else { return false }
      return range == other.range
    }
  }
#endif
