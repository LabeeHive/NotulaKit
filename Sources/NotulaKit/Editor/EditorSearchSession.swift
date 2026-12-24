import Foundation

public final class EditorSearchSession {
  // MARK: - Properties

  public let model: EditorModel
  public var headingOutline: EditorHeadingOutline?
  public private(set) var query = ""
  public private(set) var options = FindOptions.default
  public private(set) var matches: [FindMatch] = []
  public private(set) var currentIndex: Int?
  public private(set) var revision: Int
  public private(set) var lastReplacedCount = 0

  public var currentMatch: FindMatch? {
    guard let currentIndex, matches.indices.contains(currentIndex) else { return nil }
    return matches[currentIndex]
  }

  public var isStale: Bool {
    revision != model.revision
  }

  public var hasMatches: Bool {
    !matches.isEmpty
  }

  public var matchCount: Int {
    matches.count
  }

  // MARK: - Initialization

  public init(model: EditorModel) {
    self.model = model
    self.headingOutline = nil
    self.revision = model.revision
  }

  public init(model: EditorModel, headingOutline: EditorHeadingOutline) {
    self.model = model
    self.headingOutline = headingOutline
    self.revision = model.revision
  }

  // MARK: - Public methods

  @discardableResult
  public func search(_ query: String) -> [FindMatch] {
    search(query, options: .default)
  }

  @discardableResult
  public func search(_ query: String, options: FindOptions) -> [FindMatch] {
    self.query = query
    self.options = options
    revision = model.revision
    matches = model.matches(of: query, options: options)
    currentIndex = preferredIndex(in: matches)
    return matches
  }

  @discardableResult
  public func refresh() -> [FindMatch] {
    revision = model.revision
    matches = model.matches(of: query, options: options)
    currentIndex = preferredIndex(in: matches)
    return matches
  }

  public func clear() {
    query = ""
    options = .default
    matches = []
    currentIndex = nil
    revision = model.revision
    lastReplacedCount = 0
  }

  @discardableResult
  public func next() -> FindMatch? {
    navigate(backwards: false)
  }

  @discardableResult
  public func previous() -> FindMatch? {
    navigate(backwards: true)
  }

  @discardableResult
  public func selectMatch(at index: Int) -> FindMatch? {
    guard matches.indices.contains(index) else { return nil }
    let match = matches[index]
    currentIndex = index
    model.select(anchor: match.start, head: match.end)
    expandHeadingSections(for: [match])
    return match
  }

  @discardableResult
  public func replaceCurrent(with replacement: String, isReadOnly: Bool) -> EditorCommandOutcome {
    if let rejection = preflightRejection(isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard let currentIndex else {
      return .rejected(.emptySelection)
    }
    return replace(at: currentIndex, with: replacement, isReadOnly: isReadOnly)
  }

  @discardableResult
  public func replace(
    at index: Int, with replacement: String, isReadOnly: Bool
  ) -> EditorCommandOutcome {
    if let rejection = preflightRejection(isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard !matches.isEmpty else {
      return .rejected(.emptySelection)
    }
    guard matches.indices.contains(index) else {
      return .rejected(.invalidRange)
    }
    let regexContext: (regex: NSRegularExpression, joinedText: String)?
    if options.isRegularExpression {
      guard let built = makeRegexContext() else {
        return .rejected(.unsupportedContext)
      }
      regexContext = built
    } else {
      regexContext = nil
    }
    let match = matches[index]
    guard
      let resolved = resolveReplacement(replacement, for: match, regexContext: regexContext),
      let prepared = prepareReplaceOperations(for: match, replacement: resolved)
    else {
      return .rejected(.unsupportedContext)
    }
    guard model.run(prepared.operations, origin: .command, caretAfter: prepared.caretAfter) != nil
    else {
      return .rejected(.noChange)
    }
    expandHeadingSections(for: [match])
    lastReplacedCount = 1
    updateAfterReplace(anchor: model.caret)
    return .applied
  }

  @discardableResult
  public func replaceAll(with replacement: String, isReadOnly: Bool) -> EditorCommandOutcome {
    if let rejection = preflightRejection(isReadOnly: isReadOnly) {
      return .rejected(rejection)
    }
    guard !matches.isEmpty else {
      return .rejected(.emptySelection)
    }
    let regexContext: (regex: NSRegularExpression, joinedText: String)?
    if options.isRegularExpression {
      guard let built = makeRegexContext() else {
        return .rejected(.unsupportedContext)
      }
      regexContext = built
    } else {
      regexContext = nil
    }
    let ordered = matches.sorted { lhs, rhs in
      if lhs.start != rhs.start { return lhs.start > rhs.start }
      return lhs.end > rhs.end
    }
    var operations: [Operation] = []
    operations.reserveCapacity(ordered.count)
    for match in ordered {
      guard
        let resolved = resolveReplacement(replacement, for: match, regexContext: regexContext),
        let prepared = prepareReplaceOperations(for: match, replacement: resolved)
      else {
        return .rejected(.unsupportedContext)
      }
      operations.append(contentsOf: prepared.operations)
    }
    guard model.run(operations, origin: .command, caretAfter: nil) != nil else {
      return .rejected(.noChange)
    }
    expandHeadingSections(for: ordered)
    lastReplacedCount = ordered.count
    revision = model.revision
    matches = model.matches(of: query, options: options)
    currentIndex = matches.isEmpty ? nil : 0
    return .applied
  }

  // MARK: - Private methods

  private func navigate(backwards: Bool) -> FindMatch? {
    guard !query.isEmpty else {
      matches = []
      currentIndex = nil
      revision = model.revision
      return nil
    }
    guard let match = model.findNext(query, options: options, backwards: backwards) else {
      matches = []
      currentIndex = nil
      revision = model.revision
      return nil
    }
    revision = model.revision
    matches = model.matches(of: query, options: options)
    currentIndex = matches.firstIndex(of: match)
    expandHeadingSections(for: [match])
    return match
  }

  private func expandHeadingSections(for targetMatches: [FindMatch]) {
    guard let headingOutline, !targetMatches.isEmpty, model.document.count > 0 else { return }
    let maxParagraph = model.document.count - 1
    var paragraphs: Set<Int> = []
    for match in targetMatches {
      let lower = min(max(match.start.paragraph, 0), maxParagraph)
      let upper = min(max(match.end.paragraph, lower), maxParagraph)
      for paragraph in lower...upper {
        paragraphs.insert(paragraph)
      }
    }
    headingOutline.expandSections(containing: paragraphs)
  }

  private func preflightRejection(isReadOnly: Bool) -> EditorCommandRejection? {
    if isReadOnly { return .readOnly }
    if model.marked != nil { return .composing }
    if revision != model.revision { return .staleRevision }
    return nil
  }

  private func containsLineBreak(_ text: String) -> Bool {
    text.contains("\n") || text.contains("\r")
  }

  private func makeRegexContext() -> (regex: NSRegularExpression, joinedText: String)? {
    guard let regex = model.makeRegularExpression(for: query, options: options) else { return nil }
    let joinedText = String(decoding: model.joinedDocumentUTF16(), as: UTF16.self)
    return (regex, joinedText)
  }

  private func resolveReplacement(
    _ replacement: String,
    for match: FindMatch,
    regexContext: (regex: NSRegularExpression, joinedText: String)?
  ) -> String? {
    guard let regexContext else { return replacement }
    guard
      let checkingResult = model.regularExpressionCheckingResult(
        for: match, regex: regexContext.regex, in: regexContext.joinedText)
    else {
      return nil
    }
    return regexContext.regex.replacementString(
      for: checkingResult,
      in: regexContext.joinedText,
      offset: 0,
      template: replacement
    )
  }

  private func prepareReplaceOperations(
    for match: FindMatch, replacement: String
  ) -> (operations: [Operation], caretAfter: ModelPosition)? {
    let startParagraphIndex = match.start.paragraph
    let endParagraphIndex = match.end.paragraph
    guard startParagraphIndex >= 0,
      startParagraphIndex <= endParagraphIndex,
      endParagraphIndex < model.document.count
    else {
      return nil
    }
    let startParagraph = model.document.paragraphs[startParagraphIndex]
    let endParagraph = model.document.paragraphs[endParagraphIndex]
    guard match.start.offset >= 0, match.start.offset <= startParagraph.length,
      match.end.offset >= 0, match.end.offset <= endParagraph.length
    else {
      return nil
    }
    let hasLineBreak = containsLineBreak(replacement)
    if startParagraphIndex == endParagraphIndex {
      guard match.start.offset <= match.end.offset else { return nil }
      let content = startParagraph.content
      switch content.block.kind {
      case .tableDelimiter, .attachment, .rule, .alert, .fence:
        return nil
      default:
        break
      }
      if content.block.kind.isTableCells {
        if hasLineBreak { return nil }
        if content.text[match.start.offset..<match.end.offset].contains(TableCellLayout.separator) {
          return nil
        }
      }
      let sanitized =
        content.block.kind.isTableCells
        ? replacement.replacingOccurrences(of: "\t", with: " ") : replacement
      let inherited = content.styles(at: match.start.offset)
      let styles: Set<InlineStyle>? = inherited.isEmpty ? nil : inherited
      if !hasLineBreak {
        let units = Array(sanitized.utf16)
        let operation = Operation.replaceText(
          id: startParagraph.id,
          from: match.start.offset,
          to: match.end.offset,
          insert: units,
          styles: styles
        )
        let caretAfter = ModelPosition(
          id: startParagraph.id, offset: match.start.offset + units.count)
        return ([operation], caretAfter)
      }
      let startPosition = ModelPosition(id: startParagraph.id, offset: match.start.offset)
      var operations: [Operation] = []
      if match.start.offset < match.end.offset {
        operations.append(
          .replaceText(
            id: startParagraph.id,
            from: match.start.offset,
            to: match.end.offset,
            insert: [],
            styles: nil
          ))
      }
      let insertion = Edits.insertPlain(
        model.document, at: startPosition, sanitized, styles: styles)
      operations.append(contentsOf: insertion.operations)
      return (operations, insertion.caret)
    }

    for paragraphIndex in startParagraphIndex...endParagraphIndex {
      let kind = model.document.paragraphs[paragraphIndex].content.block.kind
      switch kind {
      case .tableDelimiter, .attachment, .rule, .alert, .fence:
        return nil
      default:
        if kind.isTable { return nil }
      }
    }
    let startPosition = ModelPosition(id: startParagraph.id, offset: match.start.offset)
    let endPosition = ModelPosition(id: endParagraph.id, offset: match.end.offset)
    let inherited = startParagraph.content.styles(at: match.start.offset)
    let styles: Set<InlineStyle>? = inherited.isEmpty ? nil : inherited
    var operations = Edits.deleteRange(
      model.document, ModelSelection(anchor: startPosition, head: endPosition))
    let insertion = Edits.insertPlain(
      model.document, at: startPosition, replacement, styles: styles)
    operations.append(contentsOf: insertion.operations)
    return (operations, insertion.caret)
  }

  private func preferredIndex(in list: [FindMatch]) -> Int? {
    guard !list.isEmpty else { return nil }
    if let selection = model.selection,
      let exact = list.firstIndex(where: { $0.start == selection.start && $0.end == selection.end })
    {
      return exact
    }
    let cursor = model.selection?.start ?? model.caret
    return list.firstIndex(where: { $0.start >= cursor }) ?? 0
  }

  private func updateAfterReplace(anchor: TextPosition) {
    revision = model.revision
    matches = model.matches(of: query, options: options)
    guard !matches.isEmpty else {
      currentIndex = nil
      return
    }
    currentIndex = matches.firstIndex(where: { $0.start >= anchor }) ?? 0
  }
}
