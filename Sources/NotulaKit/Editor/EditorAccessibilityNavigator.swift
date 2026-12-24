import Foundation

public enum EditorAccessibilityNavigator {
  public struct StyleSegment: Equatable, Sendable {
    public let range: Range<Int>
    public let isBold: Bool
    public let isItalic: Bool
    public let isCode: Bool

    public init(range: Range<Int>, isBold: Bool, isItalic: Bool, isCode: Bool) {
      self.range = range
      self.isBold = isBold
      self.isItalic = isItalic
      self.isCode = isCode
    }
  }

  public struct ListItemCursor: Sendable {
    private struct LevelState: Sendable {
      var isOrdered: Bool
      var nextIndex: Int
      var firstOrderedNumber: Int
    }

    private var statesByDepth: [Int: LevelState] = [:]
    private var currentQuote: Int?
    private var nextParagraphIndex: Int

    public init(startingAt startParagraph: Int, in document: NoteDocument) {
      nextParagraphIndex = max(0, startParagraph)
      guard startParagraph > 0, startParagraph < document.paragraphs.count else { return }
      let targetQuote = document.paragraphs[startParagraph].content.block.quote
      var seedStart = startParagraph
      while seedStart > 0 {
        let block = document.paragraphs[seedStart - 1].content.block
        guard block.quote == targetQuote else { break }
        if block.kind.isList || (block.kind == .paragraph && block.isListContinuation) {
          seedStart -= 1
          continue
        }
        break
      }
      nextParagraphIndex = seedStart
      for index in seedStart..<startParagraph {
        _ = advance(to: index, in: document)
      }
    }

    public mutating func metadata(
      for paragraphIndex: Int,
      in document: NoteDocument
    ) -> EditorAccessibilityListItemMetadata? {
      guard paragraphIndex >= 0, paragraphIndex < document.paragraphs.count else { return nil }
      if paragraphIndex < nextParagraphIndex {
        self = ListItemCursor(startingAt: paragraphIndex, in: document)
      }
      while nextParagraphIndex < paragraphIndex {
        _ = advance(to: nextParagraphIndex, in: document)
      }
      return advance(to: paragraphIndex, in: document)
    }

    private mutating func advance(
      to paragraphIndex: Int,
      in document: NoteDocument
    ) -> EditorAccessibilityListItemMetadata? {
      nextParagraphIndex = paragraphIndex + 1
      let block = document.paragraphs[paragraphIndex].content.block
      if currentQuote != block.quote {
        statesByDepth.removeAll(keepingCapacity: true)
        currentQuote = block.quote
      }
      guard block.kind.isList else {
        if block.kind == .paragraph, block.isListContinuation {
          pruneStates(deeperThan: block.depth)
          return nil
        }
        statesByDepth.removeAll(keepingCapacity: true)
        return nil
      }

      pruneStates(deeperThan: block.depth)
      let isOrdered = EditorAccessibilityNavigator.isOrderedKind(block.kind)
      let itemIndex: Int
      let firstOrderedNumber: Int
      if var existing = statesByDepth[block.depth], existing.isOrdered == isOrdered {
        itemIndex = existing.nextIndex
        firstOrderedNumber = existing.firstOrderedNumber
        existing.nextIndex += 1
        statesByDepth[block.depth] = existing
      } else {
        itemIndex = 0
        firstOrderedNumber = EditorAccessibilityNavigator.orderedNumber(of: block.kind) ?? 1
        statesByDepth[block.depth] = LevelState(
          isOrdered: isOrdered,
          nextIndex: 1,
          firstOrderedNumber: firstOrderedNumber
        )
      }
      let prefix = EditorAccessibilityNavigator.listPrefix(
        for: block,
        index: itemIndex,
        firstOrderedNumber: firstOrderedNumber
      )
      return EditorAccessibilityListItemMetadata(
        prefix: prefix,
        index: itemIndex,
        level: block.depth
      )
    }

    private mutating func pruneStates(deeperThan depth: Int) {
      for key in Array(statesByDepth.keys) where key > depth {
        statesByDepth.removeValue(forKey: key)
      }
    }
  }

  private struct ListLevelState {
    var isOrdered: Bool
    var nextIndex: Int
  }

  private static let bulletMarkers = ["•", "◦", "▪︎"]

  public static func inlineStyleSegments(
    in spans: [InlineSpan],
    length: Int
  ) -> [StyleSegment] {
    guard length > 0 else { return [] }
    struct Event {
      let offset: Int
      let delta: Int
      let kind: Int
    }
    var events: [Event] = []
    events.reserveCapacity(spans.count * 2)
    for span in spans {
      let kind: Int
      switch span.style {
      case .bold: kind = 0
      case .italic: kind = 1
      case .code: kind = 2
      default: continue
      }
      let lower = max(0, min(span.range.lowerBound, length))
      let upper = max(0, min(span.range.upperBound, length))
      guard lower < upper else { continue }
      events.append(Event(offset: lower, delta: 1, kind: kind))
      events.append(Event(offset: upper, delta: -1, kind: kind))
    }
    guard !events.isEmpty else {
      return [StyleSegment(range: 0..<length, isBold: false, isItalic: false, isCode: false)]
    }
    events.sort { $0.offset < $1.offset }

    var segments: [StyleSegment] = []
    var boldCount = 0
    var italicCount = 0
    var codeCount = 0
    var cursor = 0
    var eventIndex = 0

    while eventIndex < events.count {
      let offset = events[eventIndex].offset
      if offset > cursor {
        segments.append(
          StyleSegment(
            range: cursor..<offset,
            isBold: boldCount > 0,
            isItalic: italicCount > 0,
            isCode: codeCount > 0
          )
        )
      }
      while eventIndex < events.count, events[eventIndex].offset == offset {
        let event = events[eventIndex]
        switch event.kind {
        case 0: boldCount += event.delta
        case 1: italicCount += event.delta
        case 2: codeCount += event.delta
        default: break
        }
        eventIndex += 1
      }
      cursor = offset
    }
    if cursor < length {
      segments.append(
        StyleSegment(
          range: cursor..<length,
          isBold: boldCount > 0,
          isItalic: italicCount > 0,
          isCode: codeCount > 0
        )
      )
    }
    return segments
  }

  public static func items(
    in model: EditorModel,
    matching kind: EditorAccessibilityRotorKind,
    misspelledRanges: [Range<Int>] = []
  ) -> [EditorAccessibilityElementInfo] {
    switch kind {
    case .headings:
      return headingItems(in: model, levelFilter: nil)
    case .headingLevel(let level):
      return headingItems(in: model, levelFilter: level)
    case .links:
      return linkItems(in: model)
    case .tasks:
      return taskItems(in: model)
    case .tables:
      return tableItems(in: model)
    case .images:
      return imageItems(in: model)
    case .lists:
      return listItems(in: model)
    case .misspelledWords:
      return misspelledItems(in: model, ranges: misspelledRanges)
    }
  }

  public static func nextItem(
    in items: [EditorAccessibilityElementInfo],
    from currentRange: Range<Int>?,
    forward: Bool,
    filter: String = ""
  ) -> EditorAccessibilityElementInfo? {
    let candidates =
      filter.isEmpty
      ? items
      : items.filter { $0.label.localizedCaseInsensitiveContains(filter) }
    guard !candidates.isEmpty else { return nil }
    guard let currentRange else {
      return forward ? candidates.first : candidates.last
    }
    if forward {
      return candidates.first { $0.linearRange.lowerBound > currentRange.lowerBound }
    }
    return candidates.last { $0.linearRange.lowerBound < currentRange.lowerBound }
  }

  public static func listItemMetadata(
    for paragraphIndex: Int,
    in document: NoteDocument
  ) -> EditorAccessibilityListItemMetadata? {
    let paragraphs = document.paragraphs
    guard paragraphIndex >= 0, paragraphIndex < paragraphs.count else { return nil }
    let block = paragraphs[paragraphIndex].content.block
    guard block.kind.isList else { return nil }

    let isTargetOrdered = isOrderedKind(block.kind)
    let targetDepth = block.depth
    let targetQuote = block.quote
    var precedingCount = 0
    var firstOrderedNumber = orderedNumber(of: block.kind) ?? 1

    if paragraphIndex > 0 {
      for cursor in stride(from: paragraphIndex - 1, through: 0, by: -1) {
        let candidate = paragraphs[cursor].content.block
        guard candidate.quote == targetQuote else { break }
        if candidate.kind.isList {
          if candidate.depth < targetDepth { break }
          if candidate.depth > targetDepth { continue }
          guard isOrderedKind(candidate.kind) == isTargetOrdered else { break }
          precedingCount += 1
          if let candidateNumber = orderedNumber(of: candidate.kind) {
            firstOrderedNumber = candidateNumber
          }
          continue
        }
        if candidate.kind == .paragraph, candidate.isListContinuation,
          candidate.depth >= targetDepth
        {
          continue
        }
        break
      }
    }

    let prefix = listPrefix(
      for: block,
      index: precedingCount,
      firstOrderedNumber: firstOrderedNumber
    )
    return EditorAccessibilityListItemMetadata(
      prefix: prefix,
      index: precedingCount,
      level: targetDepth
    )
  }

  public static func tableCellInfo(
    at position: TextPosition,
    in document: NoteDocument
  ) -> EditorAccessibilityTableCellInfo? {
    let paragraphs = document.paragraphs
    guard position.paragraph >= 0, position.paragraph < paragraphs.count else { return nil }
    let current = paragraphs[position.paragraph].content
    guard current.block.kind.isTableCells else { return nil }

    let quote = current.block.quote
    let startParagraph: Int
    switch current.block.kind {
    case .tableHeader:
      startParagraph = position.paragraph
    case .tableRow:
      var cursor = position.paragraph
      while cursor > 0,
        paragraphs[cursor].content.block.kind == .tableRow,
        paragraphs[cursor].content.block.quote == quote
      {
        cursor -= 1
      }
      guard cursor > 0,
        case .tableDelimiter = paragraphs[cursor].content.block.kind,
        paragraphs[cursor].content.block.quote == quote,
        paragraphs[cursor - 1].content.block.kind == .tableHeader,
        paragraphs[cursor - 1].content.block.quote == quote
      else {
        return nil
      }
      startParagraph = cursor - 1
    default:
      return nil
    }

    guard let metrics = tableMetrics(startingAt: startParagraph, in: paragraphs) else {
      return nil
    }
    let isHeader = position.paragraph == startParagraph
    let row = isHeader ? 0 : position.paragraph - startParagraph - 1
    let ranges = TableCellLayout.cellRanges(current.text)
    let rawColumn =
      ranges.firstIndex { $0.lowerBound <= position.offset && position.offset <= $0.upperBound }
      ?? 0
    let column = min(max(rawColumn, 0), metrics.columnCount - 1)
    return EditorAccessibilityTableCellInfo(
      row: row,
      rowCount: metrics.rowCount,
      column: column,
      columnCount: metrics.columnCount,
      isHeader: isHeader
    )
  }

  public static func structuralDescription(
    at position: TextPosition,
    in document: NoteDocument
  ) -> EditorAccessibilityParagraphStructure? {
    let paragraphs = document.paragraphs
    guard position.paragraph >= 0, position.paragraph < paragraphs.count else { return nil }
    let block = paragraphs[position.paragraph].content.block
    let headingLevel: Int?
    if case .heading(let level) = block.kind {
      headingLevel = level
    } else {
      headingLevel = nil
    }
    let listItem = listItemMetadata(for: position.paragraph, in: document)
    let taskIsCompleted = block.kind.task.map { $0 == .done }
    let tableCell = tableCellInfo(at: position, in: document)
    let attachment: EditorAccessibilityAttachmentInfo?
    if case .attachment(let reference) = block.kind {
      attachment = EditorAccessibilityAttachmentInfo(
        alt: reference.alt,
        title: reference.title,
        source: reference.source,
        label: attachmentLabel(for: reference)
      )
    } else {
      attachment = nil
    }
    return EditorAccessibilityParagraphStructure(
      headingLevel: headingLevel,
      listItem: listItem,
      taskIsCompleted: taskIsCompleted,
      tableCell: tableCell,
      attachment: attachment
    )
  }

  public static func attachmentLabel(for reference: AttachmentReference) -> String {
    let alt = reference.alt.trimmingCharacters(in: .whitespacesAndNewlines)
    if !alt.isEmpty { return alt }
    let title = reference.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !title.isEmpty { return title }
    return reference.source
  }

  // MARK: - Private methods

  private static func headingItems(
    in model: EditorModel,
    levelFilter: Int?
  ) -> [EditorAccessibilityElementInfo] {
    var result: [EditorAccessibilityElementInfo] = []
    for (index, paragraph) in model.document.paragraphs.enumerated() {
      if model.isElidedByMarked(index) { continue }
      guard case .heading(let level) = paragraph.content.block.kind else { continue }
      if let levelFilter, level != levelFilter { continue }
      let start = model.linearStart(of: index)
      let end = start + model.displayedLength(index)
      result.append(
        EditorAccessibilityElementInfo(
          paragraphIndex: index,
          linearRange: start..<end,
          kind: .heading(level: level),
          label: paragraph.content.string
        )
      )
    }
    return result
  }

  private static func linkItems(in model: EditorModel) -> [EditorAccessibilityElementInfo] {
    var result: [EditorAccessibilityElementInfo] = []
    for (index, paragraph) in model.document.paragraphs.enumerated() {
      if model.isElidedByMarked(index) || model.marked?.paragraph == index { continue }
      let base = model.linearStart(of: index)
      let maxOffset = model.displayedLength(index)
      let units = paragraph.content.text
      for span in paragraph.content.spans {
        guard case .link(let target, _) = span.style else { continue }
        let lower = max(0, min(span.range.lowerBound, maxOffset))
        let upper = max(0, min(span.range.upperBound, maxOffset))
        guard lower < upper else { continue }
        let textEnd = min(upper, units.count)
        let textStart = min(lower, textEnd)
        let slice = String(decoding: units[textStart..<textEnd], as: UTF16.self)
        let label = slice.isEmpty ? target : slice
        result.append(
          EditorAccessibilityElementInfo(
            paragraphIndex: index,
            linearRange: (base + lower)..<(base + upper),
            kind: .link(target: target),
            label: label
          )
        )
      }
    }
    return result
  }

  private static func taskItems(in model: EditorModel) -> [EditorAccessibilityElementInfo] {
    var result: [EditorAccessibilityElementInfo] = []
    for (index, paragraph) in model.document.paragraphs.enumerated() {
      if model.isElidedByMarked(index) { continue }
      guard let task = paragraph.content.block.kind.task else { continue }
      let start = model.linearStart(of: index)
      let end = start + model.displayedLength(index)
      result.append(
        EditorAccessibilityElementInfo(
          paragraphIndex: index,
          linearRange: start..<end,
          kind: .task(isCompleted: task == .done),
          label: paragraph.content.string
        )
      )
    }
    return result
  }

  private static func tableItems(in model: EditorModel) -> [EditorAccessibilityElementInfo] {
    let paragraphs = model.document.paragraphs
    var result: [EditorAccessibilityElementInfo] = []
    for (index, paragraph) in paragraphs.enumerated() {
      if model.isElidedByMarked(index) { continue }
      guard paragraph.content.block.kind == .tableHeader,
        let metrics = tableMetrics(startingAt: index, in: paragraphs)
      else { continue }
      let start = model.linearStart(of: index)
      let end = start + model.displayedLength(index)
      let units = paragraph.content.text
      let cellLabels = TableCellLayout.cellRanges(units).map { range in
        String(decoding: units[range], as: UTF16.self).trimmingCharacters(in: .whitespaces)
      }
      let label = cellLabels.joined(separator: " | ")
      result.append(
        EditorAccessibilityElementInfo(
          paragraphIndex: index,
          linearRange: start..<end,
          kind: .table(rowCount: metrics.rowCount, columnCount: metrics.columnCount),
          label: label
        )
      )
    }
    return result
  }

  private static func imageItems(in model: EditorModel) -> [EditorAccessibilityElementInfo] {
    var result: [EditorAccessibilityElementInfo] = []
    for (index, paragraph) in model.document.paragraphs.enumerated() {
      if model.isElidedByMarked(index) { continue }
      guard case .attachment(let reference) = paragraph.content.block.kind else { continue }
      let start = model.linearStart(of: index)
      let end = start + model.displayedLength(index)
      result.append(
        EditorAccessibilityElementInfo(
          paragraphIndex: index,
          linearRange: start..<end,
          kind: .image(alt: reference.alt, source: reference.source),
          label: attachmentLabel(for: reference)
        )
      )
    }
    return result
  }

  private static func listItems(in model: EditorModel) -> [EditorAccessibilityElementInfo] {
    var result: [EditorAccessibilityElementInfo] = []
    var statesByDepth: [Int: ListLevelState] = [:]
    var currentQuote: Int?

    for (index, paragraph) in model.document.paragraphs.enumerated() {
      if model.isElidedByMarked(index) { continue }
      let block = paragraph.content.block
      if currentQuote != block.quote {
        statesByDepth.removeAll(keepingCapacity: true)
        currentQuote = block.quote
      }
      guard block.kind.isList else {
        if block.kind == .paragraph, block.isListContinuation {
          for key in Array(statesByDepth.keys) where key > block.depth {
            statesByDepth.removeValue(forKey: key)
          }
          continue
        }
        statesByDepth.removeAll(keepingCapacity: true)
        continue
      }

      for key in Array(statesByDepth.keys) where key > block.depth {
        statesByDepth.removeValue(forKey: key)
      }
      let isOrdered = isOrderedKind(block.kind)
      let itemIndex: Int
      if var existing = statesByDepth[block.depth], existing.isOrdered == isOrdered {
        itemIndex = existing.nextIndex
        existing.nextIndex += 1
        statesByDepth[block.depth] = existing
      } else {
        itemIndex = 0
        statesByDepth[block.depth] = ListLevelState(isOrdered: isOrdered, nextIndex: 1)
      }

      let start = model.linearStart(of: index)
      let end = start + model.displayedLength(index)
      result.append(
        EditorAccessibilityElementInfo(
          paragraphIndex: index,
          linearRange: start..<end,
          kind: .listItem(isOrdered: isOrdered, index: itemIndex, level: block.depth),
          label: paragraph.content.string
        )
      )
    }
    return result
  }

  private static func misspelledItems(
    in model: EditorModel,
    ranges: [Range<Int>]
  ) -> [EditorAccessibilityElementInfo] {
    let totalLength = model.linearLength
    guard totalLength > 0, !ranges.isEmpty else { return [] }
    let normalized =
      ranges
      .compactMap { range -> Range<Int>? in
        let lower = max(0, min(range.lowerBound, totalLength))
        let upper = max(0, min(range.upperBound, totalLength))
        return lower < upper ? lower..<upper : nil
      }
      .sorted { lhs, rhs in
        if lhs.lowerBound != rhs.lowerBound { return lhs.lowerBound < rhs.lowerBound }
        return lhs.upperBound < rhs.upperBound
      }

    var result: [EditorAccessibilityElementInfo] = []
    result.reserveCapacity(normalized.count)
    for range in normalized {
      let startPosition = model.position(linear: range.lowerBound)
      let endPosition = model.position(linear: range.upperBound)
      let units = model.text(from: startPosition, to: endPosition)
      result.append(
        EditorAccessibilityElementInfo(
          paragraphIndex: startPosition.paragraph,
          linearRange: range,
          kind: .misspelledWord,
          label: String(decoding: units, as: UTF16.self)
        )
      )
    }
    return result
  }

  private static func tableMetrics(
    startingAt startParagraph: Int,
    in paragraphs: [Paragraph]
  ) -> (rowCount: Int, columnCount: Int)? {
    let quote = paragraphs[startParagraph].content.block.quote
    let delimiterIndex = startParagraph + 1
    guard delimiterIndex < paragraphs.count,
      case .tableDelimiter = paragraphs[delimiterIndex].content.block.kind,
      paragraphs[delimiterIndex].content.block.quote == quote
    else {
      return nil
    }
    var endParagraph = delimiterIndex
    while endParagraph + 1 < paragraphs.count,
      paragraphs[endParagraph + 1].content.block.kind == .tableRow,
      paragraphs[endParagraph + 1].content.block.quote == quote
    {
      endParagraph += 1
    }
    let headerColumns = TableCellLayout.cellRanges(paragraphs[startParagraph].content.text).count
    let columnCount = max(1, headerColumns)
    let rowCount = endParagraph - startParagraph
    return (rowCount, columnCount)
  }

  private static func isOrderedKind(_ kind: BlockKind) -> Bool {
    if case .ordered = kind { return true }
    return false
  }

  private static func orderedNumber(of kind: BlockKind) -> Int? {
    if case .ordered(let number, _, _) = kind { return number }
    return nil
  }

  private static func listPrefix(
    for block: BlockStyle,
    index: Int,
    firstOrderedNumber: Int
  ) -> String {
    if let task = block.kind.task {
      return task == .done ? "☑" : "☐"
    }
    if case .ordered(_, let delimiter, _) = block.kind {
      let displayNumber =
        firstOrderedNumber <= Int.max - index ? firstOrderedNumber + index : Int.max
      let delimiterCharacter = Unicode.Scalar(delimiter).map(Character.init) ?? "."
      return "\(displayNumber)\(delimiterCharacter)"
    }
    return bulletMarkers[block.depth % bulletMarkers.count]
  }
}
