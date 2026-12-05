import CoreGraphics
import CoreText
import Foundation

public final class NoteLayout {
  private struct Key: Equatable {
    var version: Int
    var width: CGFloat
    var theme: Int
    var marked: MarkedText?
    var table: TableGeometry?
    var number: Int?
    var lastNumber: Int?
    var edges: BlockEdges
    var listParent: BlockStyle?
    var alert: AlertKind?
    var codeLanguage: String
    var codeHighlightGeneration: Int
    var codeHighlightSpans: [CodeHighlightSpan]
    var metricsGeneration: Int
    var isCollapsed: Bool
    var attachmentDescriptor: AttachmentDescriptor?
    var displayMathRole: ParagraphLayout.DisplayMathRole?
  }

  private struct Entry {
    var key: Key
    var layout: ParagraphLayout
  }

  private struct CellKey: Equatable {
    var version: Int
    var theme: Int
    var marked: MarkedText?
  }

  private struct CodeBlockRegion: Equatable {
    var id: Int
    var linePositions: Range<Int>
    var language: String?
  }

  private struct CodeBlockCacheKey: Equatable {
    var paragraphIDs: [Int]
    var lineVersions: [Int]
    var language: String?
    var theme: Int
    var codeHighlightGeneration: Int
    var marked: MarkedText?
  }

  private struct CodeBlockCacheEntry {
    var key: CodeBlockCacheKey
    var validatedContentVersion: Int
    var spansByLine: [[CodeHighlightSpan]]
  }

  private struct OpenCodeBlock {
    var start: Int
    var language: String?
    var quote: Int
    var isFenced: Bool
  }

  public static let windowMargin: CGFloat = 600
  public static let liveLimit = 240
  public static let attachmentResizeHandleSize: CGFloat = 14
  public static let attachmentResizeHandleInset: CGFloat = 4
  public static let headingFoldControlSize: CGFloat = 18
  public static let headingFoldControlGap: CGFloat = 2
  public static let headingFoldTrailingGap: CGFloat = 6
  private static let headingCollapsedPillWidth: CGFloat = 20

  public private(set) var width: CGFloat
  public private(set) var theme: NoteTheme
  public private(set) var lastRebuilt = 0
  public private(set) var lastReused = 0
  public private(set) var collapsedParagraphIDs: Set<Int> = []
  public var attachmentProvider: (any AttachmentProviderProtocol)? {
    didSet {
      live.removeAll()
      providerGeneration += 1
      structureVersion = -1
    }
  }
  public var mathRenderer: (any MathRendererProtocol)? {
    didSet {
      live.removeAll()
      providerGeneration += 1
      structureVersion = -1
      blockVersion = -1
    }
  }
  public var codeHighlighter: (any CodeHighlighterProtocol)? {
    didSet { invalidateCodeHighlighting() }
  }
  public var padding: CGFloat {
    let gutter = min(theme.horizontalPadding, max(0, (width - 40) / 2))
    guard let limit = theme.maximumTextWidth else { return gutter }
    return max(gutter, (width - limit) / 2)
  }
  private var fonts: FontSet
  private var model: EditorModel?
  private weak var source: NoteDocument?
  private var structureVersion = -1
  private var blockVersion = -1
  private var contentVersion = -1
  private var index = HeightIndex()
  private var versions: [Int] = []
  private var live: [Int: Entry] = [:]
  private var lists = ListContext()
  private var blockEdges: [BlockEdges] = []
  private var alerts: [AlertKind?] = []
  private var lastMarkedRange: ClosedRange<Int>?
  private var codeLanguages: [String] = []
  private var codeBlockRegions: [CodeBlockRegion] = []
  private var codeBlockIndices: [Int?] = []
  private var codeHighlightCache: [Int: CodeBlockCacheEntry] = [:]
  private var displayMathRoles: [ParagraphLayout.DisplayMathRole?] = []
  private var lastDisplayMathRoles: [Int: ParagraphLayout.DisplayMathRole] = [:]
  private var cellCache: [Int: (key: CellKey, widths: [CGFloat])] = [:]
  private var tableMemo: [Int: TableGeometry] = [:]
  private var metricsGenerations: [Int: Int] = [:]
  private var providerGeneration = 0
  private var codeHighlightGeneration = 0

  public var count: Int { index.count }
  public var totalHeight: CGFloat { index.total + theme.verticalPadding * 2 }
  public var liveLayoutCount: Int { live.count }

  public var mathDelimiterParagraphIDs: [Int] {
    guard let model, mathRenderer != nil else { return [] }
    let paragraphs = model.document.paragraphs
    return displayMathRoles.indices.compactMap { position in
      guard displayMathRoles[position] == .delimiter, paragraphs.indices.contains(position)
      else { return nil }
      return paragraphs[position].id
    }
  }

  public init(width: CGFloat, theme: NoteTheme) {
    self.width = width
    self.theme = theme
    fonts = FontSet(size: theme.bodySize)
  }

  public static func containsMath(in lines: [LineContent]) -> Bool {
    var hasOpeningFence = false
    for line in lines where line.block.kind == .paragraph {
      if isMathFenceLine(line.text) {
        if hasOpeningFence { return true }
        hasOpeningFence = true
        continue
      }
      let codes = line.spans.compactMap { $0.style == .code ? $0.range : nil }
      if !ParagraphLayout.scanInlineMathTokens(in: line.text, excluding: codes).isEmpty {
        return true
      }
    }
    return false
  }

  public func setWidth(_ value: CGFloat) {
    guard value != width else { return }
    width = value
    structureVersion = -1
  }

  public func setTheme(_ value: NoteTheme) {
    if value.identifier != theme.identifier || value.bodySize != theme.bodySize
      || value.isDark != theme.isDark || value.lineHeightMultiplier != theme.lineHeightMultiplier
      || value.fontFamily != theme.fontFamily
      || value.monospaceFontFamily != theme.monospaceFontFamily
    {
      theme = value
      fonts = FontSet(size: value.bodySize)
      cellCache.removeAll()
      tableMemo.removeAll()
      codeHighlightCache.removeAll()
      blockVersion = -1
      structureVersion = -1
    }
  }

  // MARK: Synchronisation

  public func update(_ model: EditorModel) {
    let document = model.document
    lastRebuilt = 0
    lastReused = 0
    if self.model !== model || source !== document {
      if self.model != nil || source != nil {
        collapsedParagraphIDs.removeAll()
        providerGeneration += 1
        codeHighlightGeneration += 1
      }
      self.model = model
      source = document
      live.removeAll()
      cellCache.removeAll()
      codeHighlightCache.removeAll()
      codeBlockRegions.removeAll()
      codeBlockIndices.removeAll()
      metricsGenerations.removeAll()
      lastDisplayMathRoles.removeAll()
      structureVersion = -1
      blockVersion = -1
      contentVersion = -1
    }
    var didRebuildBlockContext = false
    var didRebuildDisplayMath = false
    if document.blockVersion != blockVersion {
      rebuildBlockContext(document)
      blockVersion = document.blockVersion
      didRebuildBlockContext = true
      didRebuildDisplayMath = true
    }
    if document.contentVersion != contentVersion {
      tableMemo.removeAll(keepingCapacity: true)
      if !didRebuildDisplayMath {
        rebuildDisplayMathRoles(document)
        didRebuildDisplayMath = true
      }
      contentVersion = document.contentVersion
    }
    let paragraphs = document.paragraphs
    var changedDisplayMathPositions: Set<Int> = []
    if didRebuildDisplayMath {
      var updatedRoles: [Int: ParagraphLayout.DisplayMathRole] = [:]
      for (position, paragraph) in paragraphs.enumerated() {
        let newRole = position < displayMathRoles.count ? displayMathRoles[position] : nil
        if let newRole {
          updatedRoles[paragraph.id] = newRole
        }
        if lastDisplayMathRoles[paragraph.id] != newRole {
          changedDisplayMathPositions.insert(position)
          live.removeValue(forKey: paragraph.id)
          metricsGenerations[paragraph.id, default: 0] += 1
        }
      }
      lastDisplayMathRoles = updatedRoles
    }
    if document.structureVersion != structureVersion || versions.count != paragraphs.count {
      structureVersion = document.structureVersion
      var heights: [CGFloat] = []
      heights.reserveCapacity(paragraphs.count)
      versions.removeAll(keepingCapacity: true)
      for paragraph in paragraphs {
        heights.append(height(of: paragraph))
        versions.append(paragraph.version)
      }
      index.rebuild(heights)
      let ids = Set(paragraphs.lazy.map(\.id))
      live = live.filter { ids.contains($0.key) }
      if !collapsedParagraphIDs.isEmpty {
        collapsedParagraphIDs = collapsedParagraphIDs.intersection(ids)
      }
    } else {
      for position in 0..<paragraphs.count
      where paragraphs[position].version != versions[position]
        || (didRebuildBlockContext
          && paragraphs[position].heightStamp.edges != blockEdges[position])
        || changedDisplayMathPositions.contains(position)
      {
        let paragraph = paragraphs[position]
        versions[position] = paragraph.version
        index.set(position, height(of: paragraph))
      }
    }
    if mathRenderer != nil {
      for position in 0..<paragraphs.count where position < displayMathRoles.count {
        switch displayMathRoles[position] {
        case .body, .singleLine:
          let paragraph = paragraphs[position]
          if !isCollapsed(paragraphID: paragraph.id),
            !isMeasuredWithCurrentStamp(paragraph, at: position)
          {
            _ = layout(position)
          }
        case .delimiter, nil:
          break
        }
      }
    }
    let currentMarkedRange: ClosedRange<Int>?
    if let marked = model.marked, marked.paragraph < count {
      let upper = min(marked.replacedEnd?.paragraph ?? marked.paragraph, count - 1)
      currentMarkedRange = marked.paragraph...max(marked.paragraph, upper)
    } else {
      currentMarkedRange = nil
    }
    if let previousRange = lastMarkedRange, previousRange != currentMarkedRange {
      for position in previousRange where position < count {
        _ = layout(position)
      }
    }
    if let currentMarkedRange {
      for position in currentMarkedRange {
        _ = layout(position)
      }
    }
    lastMarkedRange = currentMarkedRange
  }

  func estimatedHeight(_ content: LineContent, edges: BlockEdges = []) -> CGFloat {
    let block = content.block
    let spec = BlockMetricsSpec(block: block, theme: theme, edges: edges)
    let rawSpacing = spec.spacingBefore + spec.spacingAfter
    let spacing = rawSpacing.isFinite && rawSpacing >= 0 ? rawSpacing : 0
    let rawAvailable = width - padding * 2 - spec.estimatedInset
    let available = rawAvailable.isFinite ? max(40, rawAvailable) : 40
    if case .attachment(let reference) = block.kind {
      let descriptor = attachmentProvider?.cachedDescriptor(for: reference, maxWidth: available)
      let attachmentHeight = ParagraphLayout.attachmentHeight(
        reference: reference, descriptor: descriptor, availableWidth: available)
      let safeAttachmentHeight =
        attachmentHeight.isFinite && attachmentHeight > 0 ? attachmentHeight : 0
      let total = spacing + safeAttachmentHeight
      return total.isFinite && total > 0 ? total : 1
    }
    if let fixedHeight = spec.fixedHeight {
      let total = spacing + fixedHeight
      return total.isFinite && total > 0 ? total : 1
    }
    let size = spec.fontSize.isFinite && spec.fontSize > 0 ? min(spec.fontSize, 512) : 14
    let requestedFamily = spec.isMono ? theme.monospaceFontFamily : theme.fontFamily
    let metrics = fonts.lineMetrics(
      family: requestedFamily, size: size, bold: spec.isBold, mono: spec.isMono,
      gap: spec.lineGapFactor)
    let text = content.text
    if text.isEmpty {
      let latinHeight = metrics.latin.isFinite && metrics.latin > 0 ? metrics.latin : size
      return spacing + latinHeight
    }
    var isWide = false
    var advance: CGFloat = 0
    for unit in text {
      if unit < 0x80 {
        advance += size * 0.55
      } else if unit >= 0xDC00 && unit < 0xE000 {
        continue
      } else {
        isWide = true
        advance += size
      }
    }
    let rawLineHeight = isWide ? metrics.wide : metrics.latin
    let lineHeight = rawLineHeight.isFinite && rawLineHeight > 0 ? rawLineHeight : size
    if block.kind.isTable { return spacing + lineHeight }
    let rawLines = advance / available
    let lineCount: Int
    if rawLines.isFinite, rawLines > 1 {
      let ceiled = ceil(rawLines)
      lineCount = Int(exactly: min(ceiled, 100_000)) ?? 100_000
    } else {
      lineCount = 1
    }
    let total = spacing + CGFloat(lineCount) * lineHeight
    return total.isFinite && total > 0 ? total : max(1, lineHeight)
  }

  // MARK: Paragraph layouts

  public func layout(_ position: Int) -> ParagraphLayout {
    guard let model, position >= 0, position < count, position < model.document.count else {
      return ParagraphLayout(
        units: [], content: LineContent(), marked: nil, width: width - padding * 2, theme: theme,
        fonts: fonts, codeHighlighter: nil, attachmentProvider: nil, displayMathRole: nil,
        mathRenderer: nil)
    }
    let paragraph = model.document.paragraphs[position]
    let marked = model.marked?.paragraph == position ? model.marked : nil
    let table = paragraph.content.block.kind.isTable ? tableGeometry(at: position, model) : nil
    let parent = lists.parents[position]
    let listParent = parent.map { model.document.paragraphs[$0].content.block }
    let marker = parent ?? position
    let number = lists.numbers[marker]
    let lastNumber = number == nil ? nil : lists.lastNumber(at: marker)
    let edges = position < blockEdges.count ? blockEdges[position] : []
    let alert = position < alerts.count ? alerts[position] : nil
    let codeLanguage = position < codeLanguages.count ? codeLanguages[position] : ""
    let isCodeLine = paragraph.content.block.kind == .code
    let lineHighlightGeneration = isCodeLine ? codeHighlightGeneration : 0
    let lineHighlightSpans = isCodeLine ? codeHighlightSpans(at: position, in: model) : []
    let displayMathRole = position < displayMathRoles.count ? displayMathRoles[position] : nil
    let generation = metricsGenerations[paragraph.id] ?? 0
    let isCollapsed = isCollapsed(paragraphID: paragraph.id) || model.isElidedByMarked(position)
    let attachmentDescriptor: AttachmentDescriptor?
    if case .attachment(let reference) = paragraph.content.block.kind {
      let available = max(40, width - padding * 2 - CGFloat(paragraph.content.block.quote) * 14)
      attachmentDescriptor = attachmentProvider?.cachedDescriptor(
        for: reference, maxWidth: available)
    } else {
      attachmentDescriptor = nil
    }
    let key = Key(
      version: paragraph.version, width: width, theme: theme.identifier, marked: marked,
      table: table, number: number, lastNumber: lastNumber, edges: edges, listParent: listParent,
      alert: alert,
      codeLanguage: codeLanguage, codeHighlightGeneration: lineHighlightGeneration,
      codeHighlightSpans: lineHighlightSpans,
      metricsGeneration: generation, isCollapsed: isCollapsed,
      attachmentDescriptor: attachmentDescriptor, displayMathRole: displayMathRole)
    if let entry = live[paragraph.id], entry.key == key {
      lastReused += 1
      return entry.layout
    }
    let listBlock = listParent ?? paragraph.content.block
    let listInset =
      listBlock.kind.isList
      ? ParagraphLayout.listItemInset(
        for: listBlock, displayNumber: lastNumber, theme: theme, fonts: fonts) : 0
    let built = ParagraphLayout(
      units: model.displayedUnits(paragraph: position), content: paragraph.content,
      marked: marked, width: width - padding * 2, theme: theme, fonts: fonts, table: table,
      displayNumber: number, listContinuationInset: listInset, edges: edges, alert: alert,
      codeLanguage: codeLanguage, codeHighlighter: codeHighlighter,
      codeHighlightSpans: isCodeLine ? lineHighlightSpans : nil, isCollapsed: isCollapsed,
      attachmentDescriptor: attachmentDescriptor, attachmentProvider: attachmentProvider,
      displayMathRole: displayMathRole, mathRenderer: mathRenderer)
    lastRebuilt += 1
    live[paragraph.id] = Entry(key: key, layout: built)
    if marked == nil && !isCollapsed {
      paragraph.height = built.height
      paragraph.heightStamp = HeightStamp(
        version: paragraph.version, width: width, theme: theme.identifier, isMeasured: true,
        metricsGeneration: generation, providerGeneration: providerGeneration,
        codeHighlightGeneration: lineHighlightGeneration, edges: edges)
    }
    index.set(position, built.height)
    return built
  }

  // MARK: Viewport

  package func reflow(
    width: CGFloat, visible: CGRect, height: CGFloat? = nil, caret: TextPosition?,
    upstream: Bool = false
  ) -> CGFloat {
    guard let model else {
      setWidth(width)
      return 0
    }
    let anchor: TextPosition
    let isCaretAnchor: Bool
    if let caret, visible.intersects(caretRect(caret, upstream: upstream)) {
      anchor = caret
      isCaretAnchor = true
    } else {
      anchor = position(at: CGPoint(x: padding, y: visible.minY))
      isCaretAnchor = false
    }
    let offset = caretRect(anchor, upstream: isCaretAnchor && upstream).minY - visible.minY
    setWidth(width)
    update(model)
    let rect = caretRect(anchor, upstream: isCaretAnchor && upstream)
    let newHeight = height ?? visible.height
    let target = isCaretAnchor ? min(max(0, offset), max(0, newHeight - rect.height)) : offset
    return min(max(0, rect.minY - target), max(0, totalHeight - newHeight))
  }

  @discardableResult
  public func prepare(visible rect: CGRect, pinned: [Int] = []) -> CGFloat {
    guard count > 0 else { return 0 }
    let anchor = paragraphIndex(atY: rect.minY)
    let offset = rect.minY - top(of: anchor)
    var position = paragraphIndex(atY: max(0, rect.minY - Self.windowMargin))
    let first = position
    while position < count, top(of: position) < rect.maxY + Self.windowMargin {
      if !isCollapsedPosition(position) {
        _ = layout(position)
      }
      position += 1
    }
    let window = first..<max(first, position)
    for pin in pinned where pin >= 0 && pin < count { _ = layout(pin) }
    trim(keeping: window, pinned: pinned)
    notifyVisibleAttachments(visibleRect: rect, window: window)
    return top(of: anchor) + offset - rect.minY
  }

  @discardableResult
  public func invalidateParagraphs(ids: [Int], visible rect: CGRect, pinned: Set<Int> = [])
    -> CGFloat
  {
    guard count > 0, let model, !ids.isEmpty else { return 0 }
    lastRebuilt = 0
    lastReused = 0
    let anchor = paragraphIndex(atY: rect.minY)
    let offset = rect.minY - top(of: anchor)
    let first = paragraphIndex(atY: max(0, rect.minY - Self.windowMargin))
    var end = first
    while end < count, top(of: end) < rect.maxY + Self.windowMargin {
      end += 1
    }
    let window = first..<max(first, end)
    var seen = Set<Int>()
    for id in ids where seen.insert(id).inserted {
      live.removeValue(forKey: id)
      cellCache.removeValue(forKey: id)
      metricsGenerations[id, default: 0] += 1
      let position = model.document.indexOf(id)
      guard position >= 0, position < count else { continue }
      let paragraph = model.document.paragraphs[position]
      if paragraph.content.block.kind.isTable {
        tableMemo.removeAll(keepingCapacity: true)
      }
      if paragraph.content.block.kind == .code, let blockID = codeBlockID(at: position) {
        codeHighlightCache.removeValue(forKey: blockID)
      }
      if window.contains(position) || pinned.contains(position) {
        _ = layout(position)
      } else {
        index.set(position, height(of: paragraph))
      }
    }
    return top(of: anchor) + offset - rect.minY
  }

  public func isCollapsed(paragraphID: Int) -> Bool {
    collapsedParagraphIDs.contains(paragraphID)
  }

  @discardableResult
  public func setCollapsed(
    _ collapsed: Bool, paragraphIDs: [Int], visible rect: CGRect, pinned: Set<Int> = []
  ) -> CGFloat {
    guard !paragraphIDs.isEmpty else { return 0 }
    var changed: [Int] = []
    changed.reserveCapacity(paragraphIDs.count)
    for id in paragraphIDs {
      if collapsed {
        if collapsedParagraphIDs.insert(id).inserted { changed.append(id) }
      } else if collapsedParagraphIDs.remove(id) != nil {
        changed.append(id)
      }
    }
    guard !changed.isEmpty, count > 0, let model else { return 0 }
    lastRebuilt = 0
    lastReused = 0
    let anchor = paragraphIndex(atY: rect.minY)
    let offset = rect.minY - top(of: anchor)
    let first = paragraphIndex(atY: max(0, rect.minY - Self.windowMargin))
    var end = first
    while end < count, top(of: end) < rect.maxY + Self.windowMargin {
      end += 1
    }
    let window = first..<max(first, end)
    for id in changed {
      live.removeValue(forKey: id)
      metricsGenerations[id, default: 0] += 1
      let position = model.document.indexOf(id)
      guard position >= 0, position < count else { continue }
      let paragraph = model.document.paragraphs[position]
      if !collapsed, window.contains(position) || pinned.contains(position) {
        _ = layout(position)
      } else {
        index.set(position, height(of: paragraph))
      }
    }
    return top(of: anchor) + offset - rect.minY
  }

  public func headingBodyParagraphIDs(forHeadingAt index: Int, in document: NoteDocument) -> [Int] {
    let paragraphs = document.paragraphs
    guard index >= 0, index < paragraphs.count,
      case .heading(let level) = paragraphs[index].content.block.kind
    else {
      return []
    }
    var bodyIDs: [Int] = []
    var cursor = index + 1
    while cursor < paragraphs.count {
      if case .heading(let nextLevel) = paragraphs[cursor].content.block.kind,
        nextLevel <= level
      {
        break
      }
      bodyIDs.append(paragraphs[cursor].id)
      cursor += 1
    }
    return bodyIDs
  }

  public func isHeadingCollapsed(at index: Int, in document: NoteDocument) -> Bool {
    let bodyIDs = headingBodyParagraphIDs(forHeadingAt: index, in: document)
    guard !bodyIDs.isEmpty else { return false }
    return bodyIDs.allSatisfy { collapsedParagraphIDs.contains($0) }
  }

  public func calloutBodyParagraphIDs(forHeaderAt index: Int, in document: NoteDocument) -> [Int] {
    let paragraphs = document.paragraphs
    guard index >= 0, index < paragraphs.count, isCalloutHeader(at: index, in: document) else {
      return []
    }
    let headerQuote = paragraphs[index].content.block.quote
    guard headerQuote > 0 else { return [] }
    var bodyIDs: [Int] = []
    var cursor = index + 1
    while cursor < paragraphs.count {
      let candidate = paragraphs[cursor]
      let candidateBlock = candidate.content.block
      if candidateBlock.quote < headerQuote { break }
      if candidateBlock.quote == headerQuote, candidateBlock.kind.isAlert { break }
      bodyIDs.append(candidate.id)
      cursor += 1
    }
    return bodyIDs
  }

  public func isCalloutCollapsed(at index: Int, in document: NoteDocument) -> Bool {
    let bodyIDs = calloutBodyParagraphIDs(forHeaderAt: index, in: document)
    guard !bodyIDs.isEmpty else { return false }
    return bodyIDs.allSatisfy { collapsedParagraphIDs.contains($0) }
  }

  @discardableResult
  public func toggleCalloutFold(
    at index: Int, in document: NoteDocument, viewportTop: CGFloat? = nil
  ) -> CGFloat {
    let shouldCollapse = !isCalloutCollapsed(at: index, in: document)
    return setCalloutCollapsed(shouldCollapse, at: index, in: document, viewportTop: viewportTop)
  }

  @discardableResult
  public func setCalloutCollapsed(
    _ collapsed: Bool, at index: Int, in document: NoteDocument, viewportTop: CGFloat? = nil
  ) -> CGFloat {
    let bodyIDs = calloutBodyParagraphIDs(forHeaderAt: index, in: document)
    guard !bodyIDs.isEmpty else { return 0 }
    let visibleRect = CGRect(x: 0, y: viewportTop ?? 0, width: width, height: 0)
    return setCollapsed(collapsed, paragraphIDs: bodyIDs, visible: visibleRect)
  }

  // MARK: Geometry

  public func top(of position: Int) -> CGFloat { theme.verticalPadding + index.prefix(position) }

  public func paragraphIndex(atY y: CGFloat) -> Int {
    guard count > 0, let model else { return 0 }
    let position = min(index.index(atOffset: y - theme.verticalPadding), model.document.count - 1)
    guard !collapsedParagraphIDs.isEmpty else { return position }
    let paragraphs = model.document.paragraphs
    guard position < paragraphs.count, isCollapsed(paragraphID: paragraphs[position].id) else {
      return position
    }
    if y <= theme.verticalPadding {
      if let forward = (position..<paragraphs.count).first(where: {
        !isCollapsed(paragraphID: paragraphs[$0].id)
      }) {
        return forward
      }
      if let backward = stride(from: position - 1, through: 0, by: -1).first(where: {
        !isCollapsed(paragraphID: paragraphs[$0].id)
      }) {
        return backward
      }
    } else {
      if let backward = stride(from: position - 1, through: 0, by: -1).first(where: {
        !isCollapsed(paragraphID: paragraphs[$0].id)
      }) {
        return backward
      }
      if let forward = ((position + 1)..<paragraphs.count).first(where: {
        !isCollapsed(paragraphID: paragraphs[$0].id)
      }) {
        return forward
      }
    }
    return position
  }

  public func visibleRange(_ rect: CGRect) -> ClosedRange<Int> {
    guard count > 0 else { return 0...0 }
    let first = paragraphIndex(atY: rect.minY)
    let last = paragraphIndex(atY: rect.maxY)
    return first...max(first, last)
  }

  public func position(at point: CGPoint) -> TextPosition { hit(at: point).position }

  public func hit(at point: CGPoint) -> (position: TextPosition, upstream: Bool) {
    let position = paragraphIndex(atY: point.y)
    let paragraphLayout = layout(position)
    let local = CGPoint(x: point.x - padding, y: point.y - top(of: position))
    let result = paragraphLayout.hit(at: local)
    return (TextPosition(paragraph: position, offset: result.offset), result.upstream)
  }

  public func caretRect(_ position: TextPosition, upstream: Bool = false) -> CGRect {
    let clamped = min(max(position.paragraph, 0), max(0, count - 1))
    let rect = layout(clamped).caretRect(at: position.offset, upstream: upstream)
    return rect.offsetBy(dx: padding, dy: top(of: clamped))
  }

  public func selectionRects(
    from start: TextPosition, to end: TextPosition, model: EditorModel, in clip: CGRect? = nil
  ) -> [CGRect] {
    guard count > 0, model.document.count > 0 else { return [] }
    let maxParagraph = min(count, model.document.count) - 1
    let normalizedStart: TextPosition
    let normalizedEnd: TextPosition
    if start.paragraph > end.paragraph
      || (start.paragraph == end.paragraph && start.offset > end.offset)
    {
      normalizedStart = end
      normalizedEnd = start
    } else {
      normalizedStart = start
      normalizedEnd = end
    }
    var lower = max(0, normalizedStart.paragraph)
    var upper = min(maxParagraph, normalizedEnd.paragraph)
    if let clip {
      let visible = visibleRange(clip)
      lower = max(lower, visible.lowerBound)
      upper = min(upper, visible.upperBound)
    }
    guard lower <= upper else { return [] }
    let clampedEndParagraph = min(maxParagraph, normalizedEnd.paragraph)
    var rects: [CGRect] = []
    for position in lower...upper where !isCollapsedPosition(position) {
      let paragraphLayout = layout(position)
      let y = top(of: position)
      let displayedLength = model.displayedLength(position)
      let rawFrom = position == normalizedStart.paragraph ? normalizedStart.offset : 0
      let rawTo = position == normalizedEnd.paragraph ? normalizedEnd.offset : displayedLength
      let from = min(max(0, rawFrom), displayedLength)
      let to = min(max(from, rawTo), displayedLength)
      for rect in paragraphLayout.rects(for: from..<to) {
        rects.append(rect.offsetBy(dx: padding, dy: y))
      }
      if position < clampedEndParagraph {
        let caret = paragraphLayout.caretRect(at: to)
        rects.append(
          CGRect(
            x: caret.minX + padding, y: caret.minY + y - 1, width: 6, height: caret.height + 2))
      }
    }
    return rects
  }

  public func vertical(
    from position: TextPosition, upstream: Bool = false, up: Bool, goalX: CGFloat
  ) -> (position: TextPosition, upstream: Bool) {
    let current = position.paragraph
    let paragraphLayout = layout(current)
    let localX = goalX - padding
    if let found = paragraphLayout.verticalNeighbor(
      of: position.offset, upstream: upstream, up: up, goalX: localX)
    {
      return (TextPosition(paragraph: current, offset: found.offset), found.upstream)
    }
    let step = up ? -1 : 1
    var target = current + step
    while target >= 0, target < count {
      if isCollapsedPosition(target) {
        target += step
        continue
      }
      if case .tableDelimiter = layout(target).tableKind {
        target += step
        continue
      }
      break
    }
    guard target >= 0, target < count else {
      return (
        TextPosition(paragraph: current, offset: up ? 0 : paragraphLayout.length), false
      )
    }
    let found = layout(target).edgeLine(top: !up, goalX: localX)
    return (TextPosition(paragraph: target, offset: found.offset), found.upstream)
  }

  public func lineBoundary(of position: TextPosition, upstream: Bool = false, end: Bool) -> (
    position: TextPosition, upstream: Bool
  ) {
    let paragraphLayout = layout(position.paragraph)
    let range = paragraphLayout.lineBounds(at: position.offset, upstream: upstream)
    let offset = end ? range.upperBound : range.lowerBound
    return (
      TextPosition(paragraph: position.paragraph, offset: offset),
      end && range.upperBound < paragraphLayout.length
    )
  }

  public func draw(in context: CGContext, rect: CGRect) {
    guard count > 0 else { return }
    for position in visibleRange(rect) where !isCollapsedPosition(position) {
      let paragraphLayout = layout(position)
      paragraphLayout.draw(
        in: context, origin: CGPoint(x: padding, y: top(of: position)),
        fullWidth: width - padding * 2)
      drawHeadingFoldDecorations(forParagraph: position, in: context)
    }
  }

  public func headingFoldRect(forParagraph index: Int) -> CGRect? {
    guard let model, index >= 0, index < count, index < model.document.count,
      !isCollapsedPosition(index),
      !headingBodyParagraphIDs(forHeadingAt: index, in: model.document).isEmpty
    else { return nil }
    let paragraphLayout = layout(index)
    guard let firstLine = paragraphLayout.lines.first else { return nil }
    let controlSize = Self.headingFoldControlSize
    let x: CGFloat
    if padding >= controlSize + Self.headingFoldControlGap {
      x = padding - controlSize - Self.headingFoldControlGap
    } else {
      let lineWidth =
        firstLine.line.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) } ?? 0
      let textEndX = padding + paragraphLayout.inset + firstLine.x + lineWidth
      let maxX = max(0, width - controlSize)
      x = min(textEndX + Self.headingFoldTrailingGap, maxX)
    }
    let lineTop = top(of: index) + firstLine.top
    let y = lineTop + round((firstLine.height - controlSize) / 2)
    return CGRect(x: x, y: y, width: controlSize, height: controlSize)
  }

  public func headingCollapsedIndicatorRect(forParagraph index: Int) -> CGRect? {
    guard let model, index >= 0, index < count, index < model.document.count,
      !isCollapsedPosition(index),
      isHeadingCollapsed(at: index, in: model.document),
      let foldRect = headingFoldRect(forParagraph: index)
    else { return nil }
    let paragraphLayout = layout(index)
    guard let lastLine = paragraphLayout.lines.last else { return nil }
    let lineWidth =
      lastLine.line.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) } ?? 0
    let textEndX = padding + paragraphLayout.inset + lastLine.x + lineWidth
    let pillWidth = Self.headingCollapsedPillWidth
    let pillHeight = min(16, max(12, round(lastLine.height * 0.65)))
    let rawX: CGFloat
    if paragraphLayout.lines.count == 1, foldRect.minX >= textEndX {
      rawX = foldRect.maxX + 4
    } else {
      rawX = textEndX + Self.headingFoldTrailingGap
    }
    guard rawX + pillWidth <= width else { return nil }
    let lineTop = top(of: index) + lastLine.top
    let pillY = lineTop + round((lastLine.height - pillHeight) / 2)
    return CGRect(x: rawX, y: pillY, width: pillWidth, height: pillHeight)
  }

  public func headingFoldHit(at point: CGPoint) -> Int? {
    guard let model, count > 0 else { return nil }
    let half = Self.headingFoldControlSize / 2
    let candidates = [
      paragraphIndex(atY: point.y),
      paragraphIndex(atY: point.y - half),
      paragraphIndex(atY: point.y + half),
    ]
    var checked: [Int] = []
    checked.reserveCapacity(3)
    for position in candidates {
      guard position >= 0, position < model.document.count, !checked.contains(position) else {
        continue
      }
      checked.append(position)
      if let rect = headingFoldRect(forParagraph: position), rect.contains(point) {
        return position
      }
    }
    return nil
  }

  public func checkboxRects(in rect: CGRect) -> [CGRect] {
    guard count > 0 else { return [] }
    return visibleRange(rect).compactMap { position in
      guard !isCollapsedPosition(position) else { return nil }
      return layout(position).checkboxRect()?.offsetBy(dx: padding, dy: top(of: position))
    }
  }

  public func attachmentHit(at point: CGPoint) -> AttachmentHit? {
    guard let model, count > 0 else { return nil }
    let position = paragraphIndex(atY: point.y)
    let paragraph = model.document.paragraphs[position]
    guard case .attachment(let reference) = paragraph.content.block.kind,
      let rect = layout(position).attachmentRect()
    else { return nil }
    let globalRect = rect.offsetBy(dx: padding, dy: top(of: position))
    guard globalRect.contains(point) else { return nil }
    return AttachmentHit(
      paragraphIndex: position, paragraphID: paragraph.id, reference: reference, rect: globalRect)
  }

  public func attachmentResizeHandleRect(forParagraph position: Int) -> CGRect? {
    guard let model, position >= 0, position < count, position < model.document.count,
      !isCollapsedPosition(position)
    else { return nil }
    let paragraph = model.document.paragraphs[position]
    guard case .attachment(let reference) = paragraph.content.block.kind,
      isImageAttachment(reference, quoteDepth: paragraph.content.block.quote),
      let rect = layout(position).attachmentRect()
    else { return nil }
    let globalRect = rect.offsetBy(dx: padding, dy: top(of: position))
    let handleSize = min(Self.attachmentResizeHandleSize, globalRect.width, globalRect.height)
    guard handleSize > 0 else { return nil }
    let insetX = min(Self.attachmentResizeHandleInset, max(0, (globalRect.width - handleSize) / 2))
    let insetY = min(Self.attachmentResizeHandleInset, max(0, (globalRect.height - handleSize) / 2))
    return CGRect(
      x: globalRect.maxX - handleSize - insetX,
      y: globalRect.maxY - handleSize - insetY,
      width: handleSize,
      height: handleSize)
  }

  public func attachmentResizeHandleHit(at point: CGPoint) -> AttachmentHit? {
    guard let model, count > 0 else { return nil }
    let position = paragraphIndex(atY: point.y)
    guard position >= 0, position < model.document.count, !isCollapsedPosition(position),
      let handleRect = attachmentResizeHandleRect(forParagraph: position)
    else { return nil }
    guard handleRect.insetBy(dx: -4, dy: -4).contains(point) else { return nil }
    let paragraph = model.document.paragraphs[position]
    guard case .attachment(let reference) = paragraph.content.block.kind,
      let rect = layout(position).attachmentRect()
    else { return nil }
    let globalRect = rect.offsetBy(dx: padding, dy: top(of: position))
    return AttachmentHit(
      paragraphIndex: position, paragraphID: paragraph.id, reference: reference, rect: globalRect)
  }

  public func checkboxHit(at point: CGPoint) -> Int? {
    let position = paragraphIndex(atY: point.y)
    guard let box = layout(position).checkboxRect() else { return nil }
    let local = CGPoint(x: point.x - padding, y: point.y - top(of: position))
    return box.contains(local) ? position : nil
  }

  public func codeLanguage(at position: Int) -> String {
    position >= 0 && position < codeLanguages.count ? codeLanguages[position] : ""
  }

  private func notifyVisibleAttachments(visibleRect: CGRect, window: Range<Int>) {
    guard let attachmentProvider, let model, !window.isEmpty else { return }
    let visible = visibleRange(visibleRect)
    var visibleRequests: [AttachmentRequest] = []
    var prefetchRequests: [AttachmentRequest] = []
    let paragraphs = model.document.paragraphs
    for position in window where !isCollapsedPosition(position) {
      let paragraph = paragraphs[position]
      guard case .attachment(let reference) = paragraph.content.block.kind else { continue }
      let maxWidth = max(40, width - padding * 2 - CGFloat(paragraph.content.block.quote) * 14)
      let request = AttachmentRequest(
        paragraphID: paragraph.id, reference: reference, maxWidth: maxWidth)
      if visible.contains(position) {
        visibleRequests.append(request)
      } else {
        prefetchRequests.append(request)
      }
    }
    attachmentProvider.updateVisibleAttachments(
      visible: visibleRequests, prefetch: prefetchRequests)
  }

  private func isImageAttachment(_ reference: AttachmentReference, quoteDepth: Int) -> Bool {
    guard let attachmentProvider else { return true }
    let available = max(40, width - padding * 2 - CGFloat(quoteDepth) * 14)
    return attachmentProvider.cachedDescriptor(for: reference, maxWidth: available).kind == .image
  }

  private func drawHeadingFoldDecorations(forParagraph position: Int, in context: CGContext) {
    guard let model, let foldRect = headingFoldRect(forParagraph: position) else { return }
    let isCollapsed = isHeadingCollapsed(at: position, in: model.document)
    drawHeadingChevron(in: context, rect: foldRect, isCollapsed: isCollapsed)
    if isCollapsed, let indicatorRect = headingCollapsedIndicatorRect(forParagraph: position) {
      drawHeadingCollapsedIndicator(in: context, rect: indicatorRect)
    }
  }

  private func drawHeadingChevron(in context: CGContext, rect: CGRect, isCollapsed: Bool) {
    context.saveGState()
    defer { context.restoreGState() }
    let cx = rect.midX
    let cy = rect.midY
    context.setStrokeColor(theme.secondaryColor)
    context.setLineWidth(1.5)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    if isCollapsed {
      context.move(to: CGPoint(x: cx - 2, y: cy - 3.5))
      context.addLine(to: CGPoint(x: cx + 2.5, y: cy))
      context.addLine(to: CGPoint(x: cx - 2, y: cy + 3.5))
    } else {
      context.move(to: CGPoint(x: cx - 3.5, y: cy - 2))
      context.addLine(to: CGPoint(x: cx, y: cy + 2.5))
      context.addLine(to: CGPoint(x: cx + 3.5, y: cy - 2))
    }
    context.strokePath()
  }

  private func drawHeadingCollapsedIndicator(in context: CGContext, rect: CGRect) {
    context.saveGState()
    defer { context.restoreGState() }
    let radius = min(rect.width, rect.height) / 2
    let pill = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    context.setFillColor(theme.codeBackground)
    context.addPath(pill)
    context.fillPath()

    context.setFillColor(theme.secondaryColor)
    let dotDiameter: CGFloat = 2
    let dotSpacing: CGFloat = 4.5
    let centerY = rect.midY - dotDiameter / 2
    for offset in [-dotSpacing, 0, dotSpacing] {
      let dotRect = CGRect(
        x: rect.midX + offset - dotDiameter / 2,
        y: centerY,
        width: dotDiameter,
        height: dotDiameter)
      context.fillEllipse(in: dotRect)
    }
  }

  private func isCollapsedPosition(_ position: Int) -> Bool {
    guard !collapsedParagraphIDs.isEmpty, let model, position >= 0,
      position < model.document.paragraphs.count
    else { return false }
    return isCollapsed(paragraphID: model.document.paragraphs[position].id)
  }

  private func isCalloutHeader(at index: Int, in document: NoteDocument) -> Bool {
    let paragraphs = document.paragraphs
    let block = paragraphs[index].content.block
    if block.kind.isAlert { return true }
    guard block.quote > 0 else { return false }
    let isQuoteStart = index == 0 || paragraphs[index - 1].content.block.quote < block.quote
    guard isQuoteStart else { return false }
    return document.syntaxAdapter?.parseCalloutHeader(paragraphs[index].content.text) != nil
  }

  private func isMeasuredWithCurrentStamp(_ paragraph: Paragraph, at position: Int) -> Bool {
    let stamp = paragraph.heightStamp
    let generation = metricsGenerations[paragraph.id] ?? 0
    let edges = position < blockEdges.count ? blockEdges[position] : []
    let expectedHighlightGeneration = expectedCodeHighlightGeneration(for: paragraph)
    return stamp.isMeasured && stamp.version == paragraph.version && stamp.width == width
      && stamp.theme == theme.identifier && stamp.metricsGeneration == generation
      && stamp.providerGeneration == providerGeneration
      && stamp.codeHighlightGeneration == expectedHighlightGeneration && stamp.edges == edges
  }

  private func height(of paragraph: Paragraph) -> CGFloat {
    if isCollapsed(paragraphID: paragraph.id) { return 0 }
    let stamp = paragraph.heightStamp
    let generation = metricsGenerations[paragraph.id] ?? 0
    let edges = paragraph.position < blockEdges.count ? blockEdges[paragraph.position] : []
    let expectedHighlightGeneration = expectedCodeHighlightGeneration(for: paragraph)
    if stamp.version == paragraph.version, stamp.width == width, stamp.theme == theme.identifier,
      stamp.metricsGeneration == generation, stamp.providerGeneration == providerGeneration,
      stamp.codeHighlightGeneration == expectedHighlightGeneration,
      stamp.edges == edges
    {
      return paragraph.height
    }
    let estimate = estimatedHeight(paragraph.content, edges: edges)
    paragraph.height = estimate
    paragraph.heightStamp = HeightStamp(
      version: paragraph.version, width: width, theme: theme.identifier, isMeasured: false,
      metricsGeneration: generation, providerGeneration: providerGeneration,
      codeHighlightGeneration: expectedHighlightGeneration, edges: edges)
    return estimate
  }

  private func invalidateCodeHighlighting() {
    codeHighlightGeneration += 1
    codeHighlightCache.removeAll()
    if let paragraphs = model?.document.paragraphs {
      for paragraph in paragraphs where paragraph.content.block.kind == .code {
        live.removeValue(forKey: paragraph.id)
      }
    } else {
      live.removeAll()
    }
    structureVersion = -1
  }

  private func expectedCodeHighlightGeneration(for paragraph: Paragraph) -> Int {
    paragraph.content.block.kind == .code ? codeHighlightGeneration : 0
  }

  private func codeBlockID(at position: Int) -> Int? {
    guard position >= 0, position < codeBlockIndices.count,
      let regionIndex = codeBlockIndices[position],
      regionIndex < codeBlockRegions.count
    else { return nil }
    return codeBlockRegions[regionIndex].id
  }

  private func codeHighlightSpans(at position: Int, in model: EditorModel) -> [CodeHighlightSpan] {
    guard let codeHighlighter, position >= 0, position < codeBlockIndices.count,
      let regionIndex = codeBlockIndices[position],
      regionIndex < codeBlockRegions.count
    else { return [] }
    let region = codeBlockRegions[regionIndex]
    let paragraphs = model.document.paragraphs
    guard region.linePositions.upperBound <= paragraphs.count else { return [] }
    let blockMarked: MarkedText?
    if let marked = model.marked {
      let markedEnd = marked.replacedEnd?.paragraph ?? marked.paragraph
      let markedRange = marked.paragraph..<(max(marked.paragraph, markedEnd) + 1)
      blockMarked = markedRange.overlaps(region.linePositions) ? marked : nil
    } else {
      blockMarked = nil
    }
    let spansByLine: [[CodeHighlightSpan]]
    if let cached = codeHighlightCache[region.id],
      cached.key.language == region.language,
      cached.key.theme == theme.identifier,
      cached.key.codeHighlightGeneration == codeHighlightGeneration,
      cached.key.marked == blockMarked
    {
      if cached.validatedContentVersion == model.document.contentVersion {
        spansByLine = cached.spansByLine
      } else if matchesCodeBlockCacheKey(
        cached.key, region: region, paragraphs: paragraphs, marked: blockMarked)
      {
        codeHighlightCache[region.id]?.validatedContentVersion = model.document.contentVersion
        spansByLine = cached.spansByLine
      } else {
        spansByLine = highlightAndCacheCodeBlock(
          region: region, paragraphs: paragraphs, model: model, marked: blockMarked,
          highlighter: codeHighlighter)
      }
    } else {
      spansByLine = highlightAndCacheCodeBlock(
        region: region, paragraphs: paragraphs, model: model, marked: blockMarked,
        highlighter: codeHighlighter)
    }
    let lineOffset = position - region.linePositions.lowerBound
    return lineOffset >= 0 && lineOffset < spansByLine.count ? spansByLine[lineOffset] : []
  }

  private func matchesCodeBlockCacheKey(
    _ key: CodeBlockCacheKey, region: CodeBlockRegion, paragraphs: [Paragraph], marked: MarkedText?
  ) -> Bool {
    guard key.language == region.language,
      key.theme == theme.identifier,
      key.codeHighlightGeneration == codeHighlightGeneration,
      key.marked == marked,
      key.paragraphIDs.count == region.linePositions.count
    else { return false }
    for (offset, linePosition) in region.linePositions.enumerated() {
      let paragraph = paragraphs[linePosition]
      if key.paragraphIDs[offset] != paragraph.id || key.lineVersions[offset] != paragraph.version {
        return false
      }
    }
    return true
  }

  private func highlightAndCacheCodeBlock(
    region: CodeBlockRegion, paragraphs: [Paragraph], model: EditorModel, marked: MarkedText?,
    highlighter: any CodeHighlighterProtocol
  ) -> [[CodeHighlightSpan]] {
    var paragraphIDs: [Int] = []
    var lineVersions: [Int] = []
    var lines: [String] = []
    let lineCount = region.linePositions.count
    paragraphIDs.reserveCapacity(lineCount)
    lineVersions.reserveCapacity(lineCount)
    lines.reserveCapacity(lineCount)
    for linePosition in region.linePositions {
      let lineParagraph = paragraphs[linePosition]
      paragraphIDs.append(lineParagraph.id)
      lineVersions.append(lineParagraph.version)
      lines.append(String(decoding: model.displayedUnits(paragraph: linePosition), as: UTF16.self))
    }
    let spansByLine = highlighter.highlightBlock(
      lines: lines, language: region.language, theme: theme)
    let key = CodeBlockCacheKey(
      paragraphIDs: paragraphIDs, lineVersions: lineVersions, language: region.language,
      theme: theme.identifier, codeHighlightGeneration: codeHighlightGeneration, marked: marked)
    codeHighlightCache[region.id] = CodeBlockCacheEntry(
      key: key, validatedContentVersion: model.document.contentVersion, spansByLine: spansByLine)
    return spansByLine
  }

  private func rebuildBlockContext(_ document: NoteDocument) {
    let paragraphs = document.paragraphs
    lists = ListContext()
    blockEdges = Array(repeating: [], count: paragraphs.count)
    alerts = [AlertKind?](repeating: nil, count: paragraphs.count)
    codeLanguages = [String](repeating: "", count: paragraphs.count)
    codeBlockRegions = []
    codeBlockIndices = [Int?](repeating: nil, count: paragraphs.count)
    var currentAlert: AlertKind?
    var currentAlertQuote = 0
    var currentCode: (opener: LineContent, language: String)?
    var openCodeBlock: OpenCodeBlock?
    func flushCodeBlock(endingAt end: Int) {
      guard let open = openCodeBlock, open.start < end else {
        openCodeBlock = nil
        return
      }
      let regionIndex = codeBlockRegions.count
      let region = CodeBlockRegion(
        id: paragraphs[open.start].id, linePositions: open.start..<end, language: open.language)
      codeBlockRegions.append(region)
      for index in region.linePositions {
        codeBlockIndices[index] = regionIndex
      }
      openCodeBlock = nil
    }
    for (position, paragraph) in paragraphs.enumerated() {
      let content = paragraph.content
      let block = content.block
      if let opener = currentCode?.opener, StructureRules.leavesContainer(content, openedBy: opener)
      {
        currentCode = nil
      }
      let previous = position > 0 ? paragraphs[position - 1].content.block : nil
      let next = position + 1 < paragraphs.count ? paragraphs[position + 1].content.block : nil
      if block.kind.isVerbatim {
        let startsFence = currentCode == nil && block.kind != .code
        if startsFence || previous?.kind.isVerbatim != true || previous?.quote != block.quote
          || (position > 0 && blockEdges[position - 1].contains(.endsCode))
        {
          blockEdges[position].insert(.startsCode)
          if position > 0, previous?.kind.isVerbatim == true {
            blockEdges[position - 1].insert(.endsCode)
          }
        }
        if next?.kind.isVerbatim != true || next?.quote != block.quote
          || (currentCode != nil && block.kind != .code)
        {
          blockEdges[position].insert(.endsCode)
        }
      }
      switch block.kind {
      case .fence:
        flushCodeBlock(endingAt: position)
        if currentCode != nil {
          currentCode = nil
        } else {
          let token = content.string.split(whereSeparator: { $0 == " " || $0 == "\t" }).first
          currentCode = (content, token.map(String.init) ?? "")
        }
      case .code:
        let language = currentCode?.language ?? ""
        codeLanguages[position] = language
        let normalizedLanguage: String? = language.isEmpty ? nil : language
        let isFenced = currentCode != nil
        if let open = openCodeBlock {
          let isContinuingBlock =
            open.isFenced == isFenced && open.quote == block.quote
            && open.language == normalizedLanguage && !blockEdges[position].contains(.startsCode)
          if !isContinuingBlock {
            flushCodeBlock(endingAt: position)
          }
        }
        if openCodeBlock == nil {
          openCodeBlock = OpenCodeBlock(
            start: position, language: normalizedLanguage, quote: block.quote, isFenced: isFenced)
        }
        if blockEdges[position].contains(.endsCode) {
          flushCodeBlock(endingAt: position + 1)
        }
      default:
        flushCodeBlock(endingAt: position)
        currentCode = nil
      }
      if case .alert(let kind) = block.kind {
        currentAlert = kind
        currentAlertQuote = max(1, block.quote)
        blockEdges[position].insert(.startsAlert)
      } else if block.quote == 0 || block.quote < currentAlertQuote {
        currentAlert = nil
        currentAlertQuote = 0
      }
      alerts[position] = block.quote > 0 ? currentAlert : nil
      if currentAlert != nil,
        (next?.quote ?? 0) < currentAlertQuote || next?.kind.isAlert == true
      {
        blockEdges[position].insert(.endsAlert)
      }
      lists.append(content, at: position)
    }
    flushCodeBlock(endingAt: paragraphs.count)
    if !codeHighlightCache.isEmpty {
      let activeIDs = Set(codeBlockRegions.lazy.map(\.id))
      codeHighlightCache = codeHighlightCache.filter { activeIDs.contains($0.key) }
    }
    rebuildDisplayMathRoles(document)
  }

  private func rebuildDisplayMathRoles(_ document: NoteDocument) {
    let paragraphs = document.paragraphs
    displayMathRoles = [ParagraphLayout.DisplayMathRole?](repeating: nil, count: paragraphs.count)
    var index = 0
    while index < paragraphs.count {
      let content = paragraphs[index].content
      let block = content.block
      guard block.kind == .paragraph else {
        index += 1
        continue
      }
      if Self.isMathFenceLine(content.text) {
        let quote = block.quote
        var closeIndex: Int?
        var cursor = index + 1
        while cursor < paragraphs.count {
          let candidate = paragraphs[cursor].content
          if candidate.block.kind != .paragraph || candidate.block.quote != quote { break }
          if Self.isMathFenceLine(candidate.text) {
            closeIndex = cursor
            break
          }
          cursor += 1
        }
        if let close = closeIndex {
          displayMathRoles[index] = .delimiter
          displayMathRoles[close] = .delimiter
          if close > index + 1 {
            let bodyLines = ((index + 1)..<close).map { paragraphs[$0].content.string }
            let joined = bodyLines.joined(separator: "\n")
              .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
              displayMathRoles[index + 1] = .body(joined)
              for extra in (index + 2)..<close {
                displayMathRoles[extra] = .delimiter
              }
            }
          }
          index = close + 1
          continue
        }
      }
      if let single = Self.extractSingleLineDisplayMath(content.text) {
        displayMathRoles[index] = .singleLine(single)
      }
      index += 1
    }
  }

  private static func isMathFenceLine(_ units: [UInt16]) -> Bool {
    var start = 0
    while start < units.count, start < 3, units[start] == 0x20 { start += 1 }
    guard start + 1 < units.count, units[start] == 0x24, units[start + 1] == 0x24 else {
      return false
    }
    var cursor = start + 2
    while cursor < units.count {
      if units[cursor] != 0x20 && units[cursor] != 0x09 { return false }
      cursor += 1
    }
    return true
  }

  private static func extractSingleLineDisplayMath(_ units: [UInt16]) -> String? {
    var start = 0
    while start < units.count, units[start] == 0x20 || units[start] == 0x09 { start += 1 }
    var end = units.count
    while end > start, units[end - 1] == 0x20 || units[end - 1] == 0x09 { end -= 1 }
    guard end - start >= 5 else { return nil }
    guard units[start] == 0x24, units[start + 1] == 0x24,
      units[end - 2] == 0x24, units[end - 1] == 0x24
    else { return nil }
    var cursor = start + 2
    while cursor + 1 < end - 2 {
      if units[cursor] == 0x24, units[cursor + 1] == 0x24, !isEscaped(units, at: cursor) {
        return nil
      }
      cursor += 1
    }
    guard !isEscaped(units, at: end - 2) else { return nil }
    let inner = String(decoding: units[(start + 2)..<(end - 2)], as: UTF16.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return inner.isEmpty ? nil : inner
  }

  private static func isEscaped(_ units: [UInt16], at index: Int) -> Bool {
    var backslashes = 0
    var cursor = index - 1
    while cursor >= 0, units[cursor] == 0x5C {
      backslashes += 1
      cursor -= 1
    }
    return backslashes % 2 == 1
  }

  // MARK: Estimation

  private func tableGeometry(at position: Int, _ model: EditorModel) -> TableGeometry {
    let paragraphs = model.document.paragraphs
    var header = position
    while header > 0, paragraphs[header].content.block.kind != .tableHeader,
      paragraphs[header - 1].content.block.kind.isTable
    {
      header -= 1
    }
    let headerID = paragraphs[header].id
    if model.marked == nil, let memo = tableMemo[headerID] { return memo }
    var widths: [CGFloat] = []
    var alignments: [TableAlignment] = []
    var cursor = header
    while cursor < paragraphs.count, paragraphs[cursor].content.block.kind.isTable {
      if cursor > header, paragraphs[cursor].content.block.kind == .tableHeader { break }
      let paragraph = paragraphs[cursor]
      if case .tableDelimiter(let found) = paragraph.content.block.kind { alignments = found }
      if paragraph.content.block.kind.isTableCells {
        let marked = model.marked?.paragraph == cursor ? model.marked : nil
        let key = CellKey(version: paragraph.version, theme: theme.identifier, marked: marked)
        let cells: [CGFloat]
        if let cached = cellCache[paragraph.id], cached.key == key {
          cells = cached.widths
        } else {
          cells = ParagraphLayout.cellWidths(
            units: model.displayedUnits(paragraph: cursor), content: paragraph.content,
            marked: marked, theme: theme, fonts: fonts)
          cellCache[paragraph.id] = (key, cells)
        }
        for (column, width) in cells.enumerated() {
          if column < widths.count {
            widths[column] = max(widths[column], width)
          } else {
            widths.append(width)
          }
        }
      }
      cursor += 1
    }
    let geometry = TableGeometry(columnWidths: widths.map { max(28, $0) }, alignments: alignments)
    if model.marked == nil { tableMemo[headerID] = geometry }
    return geometry
  }

  private func trim(keeping window: Range<Int>, pinned: [Int]) {
    guard live.count > Self.liveLimit, let model else { return }
    let paragraphs = model.document.paragraphs
    var kept = Set<Int>()
    for position in window where position < paragraphs.count {
      kept.insert(paragraphs[position].id)
    }
    for pin in pinned where pin >= 0 && pin < paragraphs.count { kept.insert(paragraphs[pin].id) }
    if let marked = model.marked, marked.paragraph < paragraphs.count {
      kept.insert(paragraphs[marked.paragraph].id)
    }
    live = live.filter { kept.contains($0.key) }
  }
}
