struct ListContext {
  private struct Level {
    let depth: Int
    let index: Int
    let delimiter: UInt16?
    let first: Int
    let number: Int
  }

  private(set) var numbers: [Int: Int] = [:]
  private(set) var parents: [Int: Int] = [:]
  private var groups: [Int: Int] = [:]
  private var lastNumbers: [Int: Int] = [:]
  private var levels: [Level] = []
  private var quote = 0

  func lastNumber(at index: Int) -> Int? {
    groups[index].flatMap { lastNumbers[$0] }
  }

  mutating func append(_ content: LineContent, at index: Int) {
    let block = content.block
    if block.quote != quote {
      levels.removeAll(keepingCapacity: true)
      quote = block.quote
    }
    let depth = block.depth
    switch block.kind {
    case .ordered(let number, let delimiter, _):
      let first: Int
      let value: Int
      if let previous = popItem(at: depth), previous.delimiter == delimiter {
        first = previous.first
        value = previous.number == .max ? .max : previous.number + 1
      } else {
        first = index
        value = number
      }
      levels.append(
        Level(depth: depth, index: index, delimiter: delimiter, first: first, number: value))
      groups[index] = first
      lastNumbers[first] = value
      numbers[index] = value
    case .bullet:
      _ = popItem(at: depth)
      levels.append(Level(depth: depth, index: index, delimiter: nil, first: index, number: 0))
    case .paragraph where block.isListContinuation:
      while let last = levels.last, last.depth > depth { levels.removeLast() }
      if let last = levels.last, last.depth == depth { parents[index] = last.index }
    case .paragraph where content.isBreakingListContext,
      .heading, .rule, .tableHeader, .tableDelimiter, .tableRow, .alert, .attachment:
      levels.removeAll(keepingCapacity: true)
    default:
      break
    }
  }

  static func renumberOrderedLists(
    in paragraphs: [Paragraph], changes: [Int: BlockStyle]
  ) -> [Int: BlockStyle] {
    guard !changes.isEmpty else { return changes }
    var updated = changes
    var levels: [(depth: Int, delimiter: UInt16?, number: Int)] = []
    var quote = 0
    var hasChangedInCurrentList = false
    for (index, paragraph) in paragraphs.enumerated() {
      let content = paragraph.content
      let block = updated[index] ?? content.block
      if block.quote != quote {
        levels.removeAll(keepingCapacity: true)
        quote = block.quote
        hasChangedInCurrentList = false
      }
      if changes[index] != nil {
        hasChangedInCurrentList = true
      }
      let depth = block.depth
      switch block.kind {
      case .ordered(let number, let delimiter, let task):
        while let last = levels.last, last.depth > depth { levels.removeLast() }
        let previous = levels.last?.depth == depth ? levels.popLast() : nil
        let targetNumber: Int
        if let previous, previous.delimiter == delimiter {
          targetNumber = previous.number == .max ? .max : previous.number + 1
        } else if hasChangedInCurrentList {
          targetNumber = 1
        } else {
          targetNumber = number
        }
        levels.append((depth: depth, delimiter: delimiter, number: targetNumber))
        if hasChangedInCurrentList, targetNumber != number {
          updated[index] = BlockStyle(
            kind: .ordered(number: targetNumber, delimiter: delimiter, task: task),
            depth: depth, quote: block.quote)
        }
      case .bullet:
        while let last = levels.last, last.depth > depth { levels.removeLast() }
        if levels.last?.depth == depth { levels.removeLast() }
        levels.append((depth: depth, delimiter: nil, number: 0))
      case .paragraph where block.isListContinuation:
        while let last = levels.last, last.depth > depth { levels.removeLast() }
      case .paragraph where content.isBreakingListContext,
        .heading, .rule, .tableHeader, .tableDelimiter, .tableRow, .alert, .attachment:
        levels.removeAll(keepingCapacity: true)
        hasChangedInCurrentList = false
      default:
        break
      }
    }
    return updated
  }

  private mutating func popItem(at depth: Int) -> Level? {
    while let last = levels.last, last.depth > depth { levels.removeLast() }
    guard levels.last?.depth == depth else { return nil }
    return levels.popLast()
  }
}
