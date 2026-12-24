import Foundation

public final class NoteDocument {
  public private(set) var paragraphs: [Paragraph]
  public private(set) var lineEnding: LineEnding
  public private(set) var structureVersion = 0
  public private(set) var blockVersion = 0
  public private(set) var contentVersion = 0
  private var nextID: Int
  private var byID: [Int: Paragraph] = [:]
  private var linkReferenceParagraphIDs: Set<Int> = []
  private var potentialDefinitionParagraphIDs: Set<Int> = []
  private var bomParagraphIDs: Set<Int> = []
  private var lineLengths = LengthIndex()
  private var isLineLengthStale = true
  let syntaxAdapter: (any DocumentSyntaxAdapterProtocol)?

  public var count: Int { paragraphs.count }
  public var contents: [LineContent] { paragraphs.map(\.content) }
  public var textLength: Int { lineStart(of: paragraphs.count) - 1 }

  public convenience init(contents: [LineContent], lineEnding: LineEnding = .lf) {
    self.init(contents: contents, lineEnding: lineEnding, syntaxAdapter: nil)
  }

  public convenience init<Codec: DocumentCodecProtocol>(source: Codec.Encoded, codec: Codec) {
    let decoded = codec.decode(source)
    let adapter = codec as? any DocumentSyntaxAdapterProtocol
    self.init(
      contents: decoded.lines,
      lineEnding: decoded.metadata.lineEnding,
      syntaxAdapter: adapter)
  }

  package init(
    contents: [LineContent],
    lineEnding: LineEnding = .lf,
    syntaxAdapter: (any DocumentSyntaxAdapterProtocol)?
  ) {
    self.syntaxAdapter = syntaxAdapter
    let source = contents.isEmpty ? [LineContent()] : contents
    paragraphs = source.enumerated().map { Paragraph(id: $0.offset, content: $0.element) }
    nextID = paragraphs.count
    self.lineEnding = lineEnding
    for paragraph in paragraphs {
      byID[paragraph.id] = paragraph
      trackReferenceMetadata(for: paragraph)
      if paragraph.content.hasLeadingBOM { bomParagraphIDs.insert(paragraph.id) }
    }
    renumber(from: 0)
  }

  public func export<Encoder: DocumentEncoderProtocol>(
    using encoder: Encoder, metadata: Encoder.Metadata
  ) -> Encoder.Encoded {
    encoder.encode(contents, metadata: metadata)
  }

  public func export<Encoder: DocumentEncoderProtocol>(
    using encoder: Encoder
  ) -> Encoder.Encoded where Encoder.Metadata == DefaultDocumentMetadata {
    encoder.encode(contents, metadata: DefaultDocumentMetadata(lineEnding: lineEnding))
  }

  public func setLineEnding(_ newLineEnding: LineEnding) {
    lineEnding = newLineEnding
  }

  public func allocateID() -> Int {
    defer { nextID += 1 }
    return nextID
  }

  public func paragraph(withID id: Int) -> Paragraph? { byID[id] }

  public func indexOf(_ id: Int) -> Int {
    byID[id]?.position ?? -1
  }

  public func lineStart(of index: Int) -> Int {
    refreshLineLengths()
    return lineLengths.prefix(index)
  }

  public func paragraphIndex(atTextOffset offset: Int) -> Int {
    refreshLineLengths()
    return lineLengths.index(atOffset: offset)
  }

  @discardableResult
  public func apply(_ specification: TransactionSpecification) throws -> AppliedTransaction {
    let enforcesLeadingBOM =
      specification.origin != .external && specification.origin != .undo
    let hadLeadingBOM = paragraphs.first?.content.hasLeadingBOM == true
    var recordedSpecification = specification
    var applied: [AppliedOperation] = []
    var inverse: [Operation] = []
    var needsReferenceRefresh = false
    do {
      for operation in specification.operations {
        let result = try applyOperation(operation)
        applied.append(result.applied)
        inverse.append(result.inverse)
        if result.needsReferenceRefresh { needsReferenceRefresh = true }
      }
      if enforcesLeadingBOM, !specification.operations.isEmpty, !paragraphs.isEmpty {
        if hadLeadingBOM, !paragraphs[0].content.hasLeadingBOM {
          var updated = paragraphs[0].content
          updated.hasLeadingBOM = true
          let operation = Operation.setContent(id: paragraphs[0].id, content: updated)
          let result = try applyOperation(operation)
          applied.append(result.applied)
          inverse.append(result.inverse)
          recordedSpecification.operations.append(operation)
          if result.needsReferenceRefresh { needsReferenceRefresh = true }
        }
        let strayBOMIDs =
          bomParagraphIDs
          .compactMap { byID[$0] }
          .filter { $0.position > 0 }
          .sorted { $0.position < $1.position }
          .map(\.id)
        for id in strayBOMIDs {
          guard let paragraph = byID[id], paragraph.content.hasLeadingBOM else { continue }
          var updated = paragraph.content
          updated.hasLeadingBOM = false
          let operation = Operation.setContent(id: id, content: updated)
          let result = try applyOperation(operation)
          applied.append(result.applied)
          inverse.append(result.inverse)
          recordedSpecification.operations.append(operation)
          if result.needsReferenceRefresh { needsReferenceRefresh = true }
        }
      }
    } catch {
      for operation in inverse.reversed() {
        do {
          _ = try applyOperation(operation)
        } catch {
          continue
        }
      }
      throw error
    }
    if needsReferenceRefresh {
      refreshLinkReferences()
    }
    return AppliedTransaction(
      specification: recordedSpecification, applied: applied, inverse: inverse.reversed())
  }

  func normalizeTableRow(_ content: LineContent, columnCount: Int) -> LineContent {
    syntaxAdapter?.normalizeTableRow(content, columnCount: columnCount)
      ?? TableCellLayout.normalizedRow(content, columnCount: columnCount)
  }

  func demoteTableLine(_ content: LineContent) -> LineContent {
    var result = syntaxAdapter?.demoteTableLine(content) ?? StructureRules.demoted(content)
    result.hasLeadingBOM = content.hasLeadingBOM
    result.originalLineEnding = content.originalLineEnding
    return result
  }

  func stripUnresolvedLinkReferences(in lines: [LineContent]) -> [LineContent] {
    syntaxAdapter?.stripUnresolvedLinkReferences(in: lines) ?? lines
  }

  func parseAttachmentLine(
    _ source: String,
    adapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> LineContent? {
    syntaxAdapter?.parseAttachmentLine(source, adapters: adapters)
  }

  func applyBlockOrInlineInputRule(to content: LineContent, caret: Int) -> InputRuleResult? {
    syntaxAdapter?.applyBlockOrInlineInputRule(to: content, caret: caret)
  }

  func applyPendingInputRule(to content: LineContent, at caret: Int) -> InputRuleResult? {
    syntaxAdapter?.applyPendingInputRule(to: content, at: caret)
  }

  func applyFenceInputRule(to content: LineContent) -> (marker: String, info: String)? {
    syntaxAdapter?.applyFenceInputRule(to: content)
  }

  func makeTableHeaderRow(
    fromPipeText text: [UInt16],
    quote: Int
  ) -> (content: LineContent, columnCount: Int)? {
    syntaxAdapter?.makeTableHeaderRow(fromPipeText: text, quote: quote)
  }

  private func applyOperation(_ operation: Operation) throws -> (
    applied: AppliedOperation, inverse: Operation, needsReferenceRefresh: Bool
  ) {
    switch operation {
    case .replaceText(let id, let from, let to, let insert, let styles):
      let paragraph = try requireParagraph(id)
      guard 0 <= from, from <= to, to <= paragraph.length else {
        throw ModelError("replaceText: \(from)..<\(to) outside paragraph \(id)")
      }
      if insert.contains(0x0A) || insert.contains(0x0D) {
        throw ModelError("paragraph text cannot contain a newline")
      }
      let before = paragraph.content
      let beforeState = definitionLineState(for: before)
      let invertible =
        styles == nil && before.isInvertibleReplace(from..<to, insertCount: insert.count)
      rewrite(paragraph) { $0.replace(from..<to, with: insert, styles: styles) }
      let afterState = definitionLineState(for: paragraph.content)
      updateReferenceMetadata(for: paragraph, state: afterState)
      let needsRefresh =
        beforeState == .definitionCandidate || afterState == .definitionCandidate
        || (beforeState != afterState && hasFollowingDefinitionCandidate(after: paragraph.position))
      let inverse: Operation =
        invertible && paragraph.content.spans == before.spans
        ? .replaceText(
          id: id, from: from, to: from + insert.count, insert: Array(before.text[from..<to]),
          styles: nil)
        : .setContent(id: id, content: before)
      return (applied(operation), inverse, needsRefresh)
    case .split(let id, let at, let newID, let parts):
      let index = try requireIndex(id)
      let paragraph = paragraphs[index]
      guard 0 <= at, at <= paragraph.length else {
        throw ModelError("split: offset \(at) outside paragraph \(id)")
      }
      try requireUnused(newID)
      let before = paragraph.content
      let wasDefinition = potentialDefinitionParagraphIDs.contains(id)
      let pieces =
        parts.map { ($0.head, $0.tail) }
        ?? before.split(at: at, tailBlock: before.block.continuation)
      rewrite(paragraph) { $0 = pieces.0 }
      let headState = definitionLineState(for: paragraph.content)
      updateReferenceMetadata(for: paragraph, state: headState)
      let added = Paragraph(id: newID, content: pieces.1)
      insertAt(index + 1, [added])
      let isDefinition =
        headState == .definitionCandidate || potentialDefinitionParagraphIDs.contains(newID)
      let hasAddedReferences =
        !potentialDefinitionParagraphIDs.isEmpty
        && (!paragraph.content.linkReferences.isEmpty || !added.content.linkReferences.isEmpty)
      let needsRefresh =
        wasDefinition || isDefinition || hasAddedReferences
        || hasFollowingDefinitionCandidate(after: index + 1)
      return (
        applied(operation), .join(id: id, nextID: newID, restoring: before), needsRefresh
      )
    case .join(let id, let nextID, let restoring):
      let index = try requireIndex(id)
      guard index + 1 < paragraphs.count, paragraphs[index + 1].id == nextID else {
        throw ModelError("join: paragraph \(nextID) does not follow \(id)")
      }
      let paragraph = paragraphs[index]
      let next = paragraphs[index + 1]
      let joinedAt = paragraph.length
      let head = paragraph.content
      let tail = next.content
      let wasDefinition =
        potentialDefinitionParagraphIDs.contains(id)
        || potentialDefinitionParagraphIDs.contains(nextID)
      removeAt(index + 1, 1)
      rewrite(paragraph) {
        if let restoring {
          $0 = restoring
        } else {
          $0.append(tail)
        }
      }
      let mergedState = definitionLineState(for: paragraph.content)
      updateReferenceMetadata(for: paragraph, state: mergedState)
      let needsRefresh =
        wasDefinition || mergedState == .definitionCandidate
        || (!potentialDefinitionParagraphIDs.isEmpty && !paragraph.content.linkReferences.isEmpty)
        || hasFollowingDefinitionCandidate(after: index)
      return (
        applied(operation, joinedAt: joinedAt),
        .split(id: id, at: joinedAt, newID: nextID, parts: SplitParts(head: head, tail: tail)),
        needsRefresh
      )
    case .insertParagraphs(let afterID, let items):
      if items.isEmpty { throw ModelError("insertParagraphs: no paragraphs") }
      var seen = Set<Int>()
      for item in items {
        try requireUnused(item.id)
        if !seen.insert(item.id).inserted { throw ModelError("insertParagraphs: repeated id") }
      }
      let at = try afterID.map { try requireIndex($0) + 1 } ?? 0
      let added = items.map { Paragraph(id: $0.id, content: $0.content) }
      insertAt(at, added)
      let addedDefinition = added.contains { potentialDefinitionParagraphIDs.contains($0.id) }
      let addedReferences =
        !potentialDefinitionParagraphIDs.isEmpty
        && added.contains { !$0.content.linkReferences.isEmpty }
      let needsRefresh =
        addedDefinition || addedReferences
        || hasFollowingDefinitionCandidate(after: at + added.count - 1)
      return (applied(operation), .removeParagraphs(ids: items.map(\.id)), needsRefresh)
    case .removeParagraphs(let ids):
      guard let firstID = ids.first else { throw ModelError("removeParagraphs: no paragraphs") }
      let first = try requireIndex(firstID)
      let isBroken = (1..<max(1, ids.count)).contains {
        first + $0 >= paragraphs.count || paragraphs[first + $0].id != ids[$0]
      }
      if isBroken {
        throw ModelError("removeParagraphs: paragraphs are not consecutive")
      }
      if ids.count >= paragraphs.count {
        throw ModelError("removeParagraphs: the document must keep a paragraph")
      }
      let last = first + ids.count - 1
      let items = paragraphs[first...last].map { ParagraphItem(id: $0.id, content: $0.content) }
      let removedDefinition = paragraphs[first...last].contains {
        potentialDefinitionParagraphIDs.contains($0.id)
      }
      let previous = first > 0 ? paragraphs[first - 1] : nil
      let next = last + 1 < paragraphs.count ? paragraphs[last + 1] : nil
      let landing: ModelPosition
      if let next {
        landing = ModelPosition(id: next.id, offset: 0)
      } else if let previous {
        landing = ModelPosition(id: previous.id, offset: previous.length)
      } else {
        throw ModelError("removeParagraphs: the document must keep a paragraph")
      }
      removeAt(first, ids.count)
      let needsRefresh =
        removedDefinition || hasFollowingDefinitionCandidate(after: first - 1)
      return (
        applied(operation, landing: landing),
        .insertParagraphs(afterID: previous?.id, items: items),
        needsRefresh
      )
    case .setContent(let id, let content):
      let paragraph = try requireParagraph(id)
      let before = paragraph.content
      let beforeState = definitionLineState(for: before)
      rewrite(paragraph) { $0 = content }
      let afterState = definitionLineState(for: paragraph.content)
      updateReferenceMetadata(for: paragraph, state: afterState)
      let hasReferences =
        !potentialDefinitionParagraphIDs.isEmpty && !paragraph.content.linkReferences.isEmpty
      let needsRefresh =
        beforeState == .definitionCandidate || afterState == .definitionCandidate || hasReferences
        || (beforeState != afterState && hasFollowingDefinitionCandidate(after: paragraph.position))
      return (
        applied(operation, resultLength: content.length), .setContent(id: id, content: before),
        needsRefresh
      )
    }
  }

  private func applied(
    _ operation: Operation, joinedAt: Int = 0, landing: ModelPosition? = nil,
    resultLength: Int = 0
  ) -> AppliedOperation {
    AppliedOperation(
      operation: operation, joinedAt: joinedAt, landing: landing, resultLength: resultLength)
  }

  private func rewrite(_ paragraph: Paragraph, _ change: (inout LineContent) -> Void) {
    let block = paragraph.content.block
    let wasBreakingList = paragraph.content.isBreakingListContext
    change(&paragraph.content)
    if paragraph.content.hasLeadingBOM {
      bomParagraphIDs.insert(paragraph.id)
    } else {
      bomParagraphIDs.remove(paragraph.id)
    }
    paragraph.version += 1
    contentVersion += 1
    if paragraph.content.block != block || isFenceBlock(paragraph.content.block.kind)
      || wasBreakingList != paragraph.content.isBreakingListContext
    {
      blockVersion += 1
    }
    if !isLineLengthStale { lineLengths.set(indexOf(paragraph.id), paragraph.length + 1) }
  }

  private func isFenceBlock(_ kind: BlockKind) -> Bool {
    if case .fence = kind { return true }
    return false
  }

  private func refreshLineLengths() {
    guard isLineLengthStale else { return }
    lineLengths.rebuild(paragraphs.map { $0.length + 1 })
    isLineLengthStale = false
  }

  private func renumber(from start: Int) {
    for position in start..<paragraphs.count { paragraphs[position].position = position }
  }

  private func insertAt(_ index: Int, _ added: [Paragraph]) {
    paragraphs.insert(contentsOf: added, at: index)
    for paragraph in added {
      byID[paragraph.id] = paragraph
      trackReferenceMetadata(for: paragraph)
      if paragraph.content.hasLeadingBOM { bomParagraphIDs.insert(paragraph.id) }
    }
    renumber(from: index)
    isLineLengthStale = true
    structureVersion += 1
    blockVersion += 1
    contentVersion += 1
  }

  private func removeAt(_ index: Int, _ count: Int) {
    for paragraph in paragraphs[index..<(index + count)] {
      byID[paragraph.id] = nil
      linkReferenceParagraphIDs.remove(paragraph.id)
      potentialDefinitionParagraphIDs.remove(paragraph.id)
      bomParagraphIDs.remove(paragraph.id)
    }
    paragraphs.removeSubrange(index..<(index + count))
    renumber(from: index)
    isLineLengthStale = true
    structureVersion += 1
    blockVersion += 1
    contentVersion += 1
  }

  private func definitionLineState(for line: LineContent) -> LinkDefinitionLineState {
    syntaxAdapter?.definitionLineState(for: line) ?? .resets
  }

  private func trackReferenceMetadata(for paragraph: Paragraph) {
    let state = definitionLineState(for: paragraph.content)
    updateReferenceMetadata(for: paragraph, state: state)
  }

  private func updateReferenceMetadata(
    for paragraph: Paragraph, state: LinkDefinitionLineState
  ) {
    if paragraph.content.linkReferences.isEmpty {
      linkReferenceParagraphIDs.remove(paragraph.id)
    } else {
      linkReferenceParagraphIDs.insert(paragraph.id)
    }
    if state == .definitionCandidate {
      potentialDefinitionParagraphIDs.insert(paragraph.id)
    } else {
      potentialDefinitionParagraphIDs.remove(paragraph.id)
    }
  }

  private func hasFollowingDefinitionCandidate(after index: Int) -> Bool {
    guard !potentialDefinitionParagraphIDs.isEmpty else { return false }
    var cursor = index + 1
    while cursor < paragraphs.count {
      let paragraph = paragraphs[cursor]
      if potentialDefinitionParagraphIDs.contains(paragraph.id) { return true }
      if definitionLineState(for: paragraph.content) == .resets {
        return false
      }
      cursor += 1
    }
    return false
  }

  private func refreshLinkReferences() {
    guard let adapter = syntaxAdapter,
      !linkReferenceParagraphIDs.isEmpty,
      !potentialDefinitionParagraphIDs.isEmpty
    else {
      return
    }
    let targets = linkReferenceParagraphIDs.compactMap { byID[$0] }
    guard !targets.isEmpty else { return }
    for (id, updated) in adapter.resolveSpans(in: paragraphs, for: targets) {
      guard let paragraph = byID[id], updated != paragraph.content.spans else { continue }
      paragraph.content.replaceSpans(updated)
      paragraph.version += 1
      contentVersion += 1
    }
  }

  private func requireParagraph(_ id: Int) throws -> Paragraph {
    guard let paragraph = byID[id] else { throw ModelError("no paragraph \(id)") }
    return paragraph
  }

  private func requireIndex(_ id: Int) throws -> Int {
    _ = try requireParagraph(id)
    return indexOf(id)
  }

  private func requireUnused(_ id: Int) throws {
    guard byID[id] == nil else { throw ModelError("id \(id) is in use") }
    if id >= nextID { nextID = id + 1 }
  }
}

public func mapPosition(_ position: ModelPosition, _ applied: AppliedOperation) -> ModelPosition {
  var position = position
  switch applied.operation {
  case .replaceText(let id, let from, let to, let insert, _):
    if position.id != id || position.offset < from { return position }
    if position.offset > to {
      position.offset += insert.count - (to - from)
    } else {
      position.offset = position.association < 0 ? from : from + insert.count
    }
    return position
  case .split(let id, let at, let newID, _):
    if position.id != id { return position }
    if position.offset > at || (position.offset == at && position.association > 0) {
      return ModelPosition(
        id: newID, offset: position.offset - at, association: position.association)
    }
    return position
  case .join(let id, let nextID, _):
    if position.id != nextID { return position }
    return ModelPosition(
      id: id, offset: applied.joinedAt + position.offset, association: position.association)
  case .insertParagraphs:
    return position
  case .removeParagraphs(let ids):
    guard ids.contains(position.id), var landing = applied.landing else { return position }
    landing.association = position.association
    return landing
  case .setContent(let id, _):
    if position.id == id { position.offset = min(position.offset, applied.resultLength) }
    return position
  }
}

public func mapSelection(_ selection: ModelSelection, _ applied: [AppliedOperation])
  -> ModelSelection
{
  var anchor = selection.anchor
  var head = selection.head
  for item in applied {
    anchor = mapPosition(anchor, item)
    head = mapPosition(head, item)
  }
  return ModelSelection(anchor: anchor, head: head)
}
