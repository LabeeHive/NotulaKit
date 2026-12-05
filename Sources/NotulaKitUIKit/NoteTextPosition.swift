#if canImport(UIKit)
  import UIKit

  public final class NoteTextPosition: UITextPosition {
    public let index: Int

    public override var hash: Int { index.hashValue }

    public init(_ index: Int) {
      self.index = index
      super.init()
    }

    public override func isEqual(_ object: Any?) -> Bool {
      guard let other = object as? NoteTextPosition else { return false }
      return index == other.index
    }
  }
#endif
