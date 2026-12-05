#if canImport(UIKit)
  import UIKit

  final class NoteSelectionRect: UITextSelectionRect {
    private let frame: CGRect
    private let isAtStart: Bool
    private let isAtEnd: Bool

    override var rect: CGRect { frame }
    override var writingDirection: NSWritingDirection { .leftToRight }
    override var containsStart: Bool { isAtStart }
    override var containsEnd: Bool { isAtEnd }
    override var isVertical: Bool { false }

    init(frame: CGRect, containsStart: Bool, containsEnd: Bool) {
      self.frame = frame
      isAtStart = containsStart
      isAtEnd = containsEnd
      super.init()
    }
  }
#endif
