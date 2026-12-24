import AppKit
import NotulaKit

struct AccessibilityLineKey: Equatable {
  struct Environment: Equatable {
    let documentID: ObjectIdentifier
    let width: CGFloat
    let padding: CGFloat
    let themeIdentifier: Int
    let bodySize: CGFloat
    let fontFamily: String?
    let monospaceFontFamily: String?
    let lineHeightMultiplier: CGFloat
    let appearanceGeneration: Int
  }

  struct ParagraphKey: Equatable {
    let version: Int
    let displayedLength: Int
    let marked: MarkedText?
    let isElided: Bool
    let isCollapsed: Bool
  }

  struct ParagraphCache {
    var environment: Environment?
    var entries: [Int: (key: ParagraphKey, relativeStarts: [Int])] = [:]

    mutating func reset() {
      environment = nil
      entries.removeAll()
    }
  }

  let environment: Environment
  let revision: Int
  let marked: MarkedText?
  let collapsedParagraphIDs: Set<Int>
}

extension NoteTextView {
  // MARK: Element

  package override func isAccessibilityElement() -> Bool { true }
  package override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
  package override func accessibilityLabel() -> String? {
    editorAccessibilityLabel
      ?? localization.resolve(
        key: "editor.accessibility.label",
        defaultValue: "Note",
        fallback: String(
          localized: "editor.accessibility.label", defaultValue: "Note", bundle: .module)
      )
  }
  package override func accessibilityValue() -> Any? { model.plainText() }
  package override func accessibilityPlaceholderValue() -> String? {
    layout.isShowingPlaceholder ? placeholder : nil
  }
  package override func accessibilityNumberOfCharacters() -> Int { model.linearLength }
  package override func isAccessibilityEnabled() -> Bool { true }

  package override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
    var actions = super.accessibilityCustomActions() ?? []
    if let headingIndex = foldableHeadingParagraphForCaret() {
      let isCollapsed = layout.isHeadingCollapsed(at: headingIndex, in: model.document)
      let name =
        isCollapsed
        ? localization.resolve(
          key: "editor.accessibility.expandSection",
          defaultValue: "Expand Section",
          fallback: String(
            localized: "editor.accessibility.expandSection",
            defaultValue: "Expand Section",
            bundle: .module)
        )
        : localization.resolve(
          key: "editor.accessibility.collapseSection",
          defaultValue: "Collapse Section",
          fallback: String(
            localized: "editor.accessibility.collapseSection",
            defaultValue: "Collapse Section",
            bundle: .module)
        )
      let action = NSAccessibilityCustomAction(
        name: name, target: self, selector: #selector(toggleFocusedHeadingFoldAction))
      actions.append(action)
    }
    if let taskIndex = toggleableTaskParagraphForCaret(),
      let task = model.document.paragraphs[taskIndex].content.block.kind.task
    {
      let name =
        task == .done
        ? localization.resolve(
          key: "editor.accessibility.markTaskIncomplete",
          defaultValue: "Mark Task Incomplete",
          fallback: String(
            localized: "editor.accessibility.markTaskIncomplete",
            defaultValue: "Mark Task Incomplete",
            bundle: .module)
        )
        : localization.resolve(
          key: "editor.accessibility.markTaskComplete",
          defaultValue: "Mark Task Complete",
          fallback: String(
            localized: "editor.accessibility.markTaskComplete",
            defaultValue: "Mark Task Complete",
            bundle: .module)
        )
      let action = NSAccessibilityCustomAction(
        name: name, target: self, selector: #selector(toggleFocusedTaskAction))
      actions.append(action)
    }
    return actions.isEmpty ? nil : actions
  }

  @objc private func toggleFocusedHeadingFoldAction() -> Bool {
    guard let headingIndex = foldableHeadingParagraphForCaret() else { return false }
    return toggleHeadingFold(at: headingIndex)
  }

  @objc private func toggleFocusedTaskAction() -> Bool {
    guard let taskIndex = toggleableTaskParagraphForCaret() else { return false }
    edit { model.toggleTask(paragraph: taskIndex) }
    return true
  }

  private func toggleableTaskParagraphForCaret() -> Int? {
    guard !isReadOnly else { return nil }
    let index = model.caret.paragraph
    guard index >= 0, index < model.document.count,
      model.document.paragraphs[index].content.block.kind.task != nil
    else { return nil }
    return index
  }

  // MARK: Rotors

  package override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
    let standardTypes: [NSAccessibilityCustomRotor.RotorType] = [
      .heading,
      .headingLevel1,
      .headingLevel2,
      .headingLevel3,
      .headingLevel4,
      .headingLevel5,
      .headingLevel6,
      .link,
      .list,
      .table,
      .image,
      .misspelledWord,
    ]
    var rotors = standardTypes.map {
      NSAccessibilityCustomRotor(rotorType: $0, itemSearchDelegate: self)
    }
    rotors.append(NSAccessibilityCustomRotor(label: tasksRotorLabel(), itemSearchDelegate: self))
    return rotors
  }

  private func tasksRotorLabel() -> String {
    localization.resolve(
      key: "editor.accessibility.rotor.tasks",
      defaultValue: "Tasks",
      fallback: String(
        localized: "editor.accessibility.rotor.tasks",
        defaultValue: "Tasks",
        bundle: .module)
    )
  }

  // MARK: Selection

  package override func accessibilitySelectedTextRange() -> NSRange { selectedRange() }

  package override func setAccessibilitySelectedTextRange(_ range: NSRange) {
    guard let target = adjusted(range) else { return }
    finishMarkedText()
    model.select(
      anchor: model.position(linear: target.lowerBound),
      head: model.position(linear: target.upperBound))
    selectionChanged()
  }

  package override func accessibilitySelectedText() -> String? { model.selectedPlainText() ?? "" }

  package override func setAccessibilitySelectedText(_ text: String?) {
    guard !isReadOnly, let text else { return }
    edit { model.replaceText(linear: model.linearSelection, with: text) }
  }

  package override func accessibilityVisibleCharacterRange() -> NSRange {
    let range = visibleLinearRange()
    return NSRange(location: range.lowerBound, length: range.count)
  }

  // MARK: Text

  package override func accessibilityString(for range: NSRange) -> String? {
    attributedSubstring(forProposedRange: range, actualRange: nil)?.string
  }

  package override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
    guard let target = adjusted(range) else { return nil }
    let start = model.position(linear: target.lowerBound)
    let end = model.position(linear: target.upperBound)
    let units = model.text(from: start, to: end)
    let result = NSMutableAttributedString(string: String(decoding: units, as: UTF16.self))
    let theme = layout.theme
    var listCursor = EditorAccessibilityNavigator.ListItemCursor(
      startingAt: start.paragraph, in: model.document)
    var fontAttributeCache: [AccessibilityFontStyleKey: [NSAccessibility.FontAttributeKey: Any]] =
      [:]
    let hasAnnotations = annotations.storedEntryCount > 0
    var location = 0
    for index in start.paragraph...end.paragraph {
      if model.isElidedByMarked(index) { continue }
      let paragraph = model.document.paragraphs[index]
      let content = paragraph.content
      let block = content.block
      let from = index == start.paragraph ? start.offset : 0
      let to = index == end.paragraph ? end.offset : model.displayedLength(index)
      let paragraphLength = max(0, to - from)
      let hasParagraphRange =
        location >= 0 && paragraphLength > 0 && location <= result.length - paragraphLength
      let paragraphRange = NSRange(location: location, length: paragraphLength)

      let listMetadata = listCursor.metadata(for: index, in: model.document)
      if hasParagraphRange, let listMetadata {
        result.addAttribute(
          .accessibilityListItemPrefix,
          value: NSAttributedString(string: listMetadata.prefix),
          range: paragraphRange
        )
        result.addAttribute(
          .accessibilityListItemIndex,
          value: NSNumber(value: listMetadata.index),
          range: paragraphRange
        )
        result.addAttribute(
          .accessibilityListItemLevel,
          value: NSNumber(value: listMetadata.level),
          range: paragraphRange
        )
      }

      if case .attachment(let reference) = block.kind {
        let attachmentRange: NSRange?
        if hasParagraphRange {
          attachmentRange = paragraphRange
        } else if location >= 0, location < result.length {
          attachmentRange = NSRange(location: location, length: 1)
        } else {
          attachmentRange = nil
        }
        if let attachmentRange {
          let element = makeAttachmentAccessibilityElement(for: reference)
          result.addAttribute(.accessibilityAttachment, value: element, range: attachmentRange)
        }
      }

      if hasParagraphRange {
        applyAccessibilityFontAttributes(
          to: result,
          content: content,
          from: from,
          to: to,
          location: location,
          theme: theme,
          hasMarkedText: model.marked?.paragraph == index,
          fontAttributeCache: &fontAttributeCache
        )
      }

      if model.marked?.paragraph != index {
        for span in content.spans {
          let lower = max(span.range.lowerBound, from)
          let upper = min(span.range.upperBound, to)
          guard lower < upper else { continue }
          let attributeLocation = location + (lower - from)
          let attributeLength = upper - lower
          guard attributeLocation >= 0, attributeLength > 0,
            attributeLocation <= result.length - attributeLength
          else { continue }
          let spanRange = NSRange(location: attributeLocation, length: attributeLength)
          switch span.style {
          case .link(let target, _):
            if let url = URL(string: target) {
              result.addAttribute(.link, value: url, range: spanRange)
            }
            result.addAttribute(
              .accessibilityUnderline,
              value: NSNumber(value: NSUnderlineStyle.single.rawValue),
              range: spanRange
            )
          case .strike:
            result.addAttribute(
              .accessibilityStrikethrough,
              value: NSNumber(value: true),
              range: spanRange
            )
          case .bold, .italic, .highlight, .code:
            break
          }
        }

        if hasAnnotations {
          let spellingKey = NSAttributedString.Key.spellingState.rawValue
          let spellingFlag = NSAttributedString.SpellingState.spelling.rawValue
          for run in annotations.runs(paragraph: index, model: model) {
            guard let raw = run.values[spellingKey],
              let flags = Int(raw),
              flags & spellingFlag != 0
            else { continue }
            let lower = max(run.range.lowerBound, from)
            let upper = min(run.range.upperBound, to)
            guard lower < upper else { continue }
            let attributeLocation = location + (lower - from)
            let attributeLength = upper - lower
            guard attributeLocation >= 0, attributeLength > 0,
              attributeLocation <= result.length - attributeLength
            else { continue }
            let spellRange = NSRange(location: attributeLocation, length: attributeLength)
            result.addAttribute(
              .accessibilityMisspelled, value: NSNumber(value: true), range: spellRange)
            result.addAttribute(
              .accessibilityMarkedMisspelled, value: NSNumber(value: true), range: spellRange)
          }
        }
      }
      location += paragraphLength + 1
    }
    return result
  }

  private struct AccessibilityFontStyleKey: Hashable {
    let size: CGFloat
    let isBold: Bool
    let isItalic: Bool
    let isMono: Bool
  }

  private func blockTypography(for block: BlockStyle, theme: NoteTheme) -> (
    fontSize: CGFloat, isBold: Bool, isMono: Bool
  ) {
    switch block.kind {
    case .heading(let level):
      return (
        theme.resolvedHeadingSize(for: level),
        theme.resolvedHeadingWeight(for: level).isBold,
        false
      )
    case .fence:
      return (theme.bodySize * 0.85, false, true)
    case .code:
      return (theme.bodySize, false, true)
    case .alert, .tableHeader:
      return (theme.bodySize, true, false)
    default:
      return (theme.bodySize, false, false)
    }
  }

  private func applyAccessibilityFontAttributes(
    to attributed: NSMutableAttributedString,
    content: LineContent,
    from: Int,
    to: Int,
    location: Int,
    theme: NoteTheme,
    hasMarkedText: Bool,
    fontAttributeCache: inout [AccessibilityFontStyleKey: [NSAccessibility.FontAttributeKey: Any]]
  ) {
    let base = blockTypography(for: content.block, theme: theme)
    if hasMarkedText || content.spans.isEmpty {
      let range = NSRange(location: location, length: to - from)
      addFontAttributes(
        to: attributed,
        range: range,
        key: AccessibilityFontStyleKey(
          size: base.fontSize, isBold: base.isBold, isItalic: false, isMono: base.isMono),
        theme: theme,
        cache: &fontAttributeCache
      )
      return
    }

    let segments = EditorAccessibilityNavigator.inlineStyleSegments(
      in: content.spans, length: max(to, content.length))
    for segment in segments {
      let lower = max(segment.range.lowerBound, from)
      let upper = min(segment.range.upperBound, to)
      guard lower < upper else { continue }
      let attributeLocation = location + (lower - from)
      let attributeLength = upper - lower
      guard attributeLocation >= 0, attributeLength > 0,
        attributeLocation <= attributed.length - attributeLength
      else { continue }
      addFontAttributes(
        to: attributed,
        range: NSRange(location: attributeLocation, length: attributeLength),
        key: AccessibilityFontStyleKey(
          size: base.fontSize,
          isBold: base.isBold || segment.isBold,
          isItalic: segment.isItalic,
          isMono: base.isMono || segment.isCode
        ),
        theme: theme,
        cache: &fontAttributeCache
      )
    }
  }

  private func addFontAttributes(
    to attributed: NSMutableAttributedString,
    range: NSRange,
    key: AccessibilityFontStyleKey,
    theme: NoteTheme,
    cache: inout [AccessibilityFontStyleKey: [NSAccessibility.FontAttributeKey: Any]]
  ) {
    let fontInfo: [NSAccessibility.FontAttributeKey: Any]
    if let cached = cache[key] {
      fontInfo = cached
    } else {
      let font = resolvedAccessibilityFont(
        size: key.size, isBold: key.isBold, isItalic: key.isItalic, isMono: key.isMono, theme: theme
      )
      var built: [NSAccessibility.FontAttributeKey: Any] = [
        .fontName: font.fontName,
        .fontSize: NSNumber(value: Double(font.pointSize)),
      ]
      if let familyName = font.familyName {
        built[.fontFamily] = familyName
      }
      if let displayName = font.displayName {
        built[.visibleName] = displayName
      }
      cache[key] = built
      fontInfo = built
    }
    attributed.addAttribute(.accessibilityFont, value: fontInfo, range: range)
    if #available(macOS 26.0, *) {
      if key.isBold {
        attributed.addAttribute(
          .accessibilityFontBoldAttribute, value: NSNumber(value: true), range: range)
      }
      if key.isItalic {
        attributed.addAttribute(
          .accessibilityFontItalicAttribute, value: NSNumber(value: true), range: range)
      }
    }
  }

  private func resolvedAccessibilityFont(
    size: CGFloat,
    isBold: Bool,
    isItalic: Bool,
    isMono: Bool,
    theme: NoteTheme
  ) -> NSFont {
    let targetSize = isMono ? size * 0.92 : size
    let requestedFamily = isMono ? theme.monospaceFontFamily : theme.fontFamily
    let base: NSFont
    if let family = requestedFamily?.trimmingCharacters(in: .whitespacesAndNewlines),
      !family.isEmpty,
      let custom = NSFont(name: family, size: targetSize)
    {
      base = custom
    } else if isMono {
      base = NSFont.monospacedSystemFont(ofSize: targetSize, weight: isBold ? .bold : .regular)
    } else {
      base = NSFont.systemFont(ofSize: targetSize, weight: isBold ? .bold : .regular)
    }
    var traits = NSFontDescriptor.SymbolicTraits()
    if isBold { traits.insert(.bold) }
    if isItalic { traits.insert(.italic) }
    guard !traits.isEmpty else { return base }
    let manager = NSFontManager.shared
    var result = base
    if isBold { result = manager.convert(result, toHaveTrait: .boldFontMask) }
    if isItalic { result = manager.convert(result, toHaveTrait: .italicFontMask) }
    return result
  }

  private func makeAttachmentAccessibilityElement(
    for reference: AttachmentReference
  ) -> NSAccessibilityElement {
    let element = NSAccessibilityElement()
    let label = EditorAccessibilityNavigator.attachmentLabel(for: reference)
    element.setAccessibilityRole(.image)
    element.setAccessibilityParent(self)
    element.setAccessibilityLabel(label)
    if let title = reference.title?.trimmingCharacters(in: .whitespacesAndNewlines),
      !title.isEmpty,
      title != label
    {
      element.setAccessibilityHelp(title)
    }
    element.setAccessibilityIdentifier(reference.source)
    return element
  }

  private func misspelledLinearRanges() -> [Range<Int>] {
    guard annotations.storedEntryCount > 0 else { return [] }
    let spellingKey = NSAttributedString.Key.spellingState.rawValue
    let spellingFlag = NSAttributedString.SpellingState.spelling.rawValue
    var ranges: [Range<Int>] = []
    for index in 0..<model.document.count {
      if model.isElidedByMarked(index) || model.marked?.paragraph == index { continue }
      let base = model.linearStart(of: index)
      let maxOffset = model.displayedLength(index)
      for run in annotations.runs(paragraph: index, model: model) {
        guard let raw = run.values[spellingKey],
          let flags = Int(raw),
          flags & spellingFlag != 0
        else { continue }
        let lower = max(0, min(run.range.lowerBound, maxOffset))
        let upper = max(0, min(run.range.upperBound, maxOffset))
        guard lower < upper else { continue }
        ranges.append((base + lower)..<(base + upper))
      }
    }
    return ranges
  }

  private func rotorKind(for rotor: NSAccessibilityCustomRotor) -> EditorAccessibilityRotorKind? {
    switch rotor.type {
    case .heading: return .headings
    case .headingLevel1: return .headingLevel(1)
    case .headingLevel2: return .headingLevel(2)
    case .headingLevel3: return .headingLevel(3)
    case .headingLevel4: return .headingLevel(4)
    case .headingLevel5: return .headingLevel(5)
    case .headingLevel6: return .headingLevel(6)
    case .link: return .links
    case .list: return .lists
    case .table: return .tables
    case .image: return .images
    case .misspelledWord: return .misspelledWords
    case .custom:
      return rotor.label == tasksRotorLabel() ? .tasks : nil
    default:
      return nil
    }
  }

  package override func accessibilityRange(for index: Int) -> NSRange {
    let total = model.linearLength
    guard total > 0 else { return NSRange(location: 0, length: 0) }
    let clamped = min(max(0, index), total - 1)
    let position = model.position(linear: clamped)
    let units = model.text(
      from: TextPosition(paragraph: position.paragraph, offset: 0),
      to: TextPosition(
        paragraph: position.paragraph, offset: model.displayedLength(position.paragraph)))
    let text = String(decoding: units, as: UTF16.self) as NSString
    guard position.offset < text.length else { return NSRange(location: clamped, length: 1) }
    let composed = text.rangeOfComposedCharacterSequence(at: position.offset)
    return NSRange(
      location: model.linearStart(of: position.paragraph) + composed.location,
      length: composed.length)
  }

  package override func accessibilityRange(for point: NSPoint) -> NSRange {
    let index = characterIndex(for: point)
    guard index != NSNotFound else { return NSRange(location: NSNotFound, length: 0) }
    return accessibilityRange(for: index)
  }

  package override func accessibilityStyleRange(for index: Int) -> NSRange {
    let position = model.position(linear: index)
    let content = model.document.paragraphs[position.paragraph].content
    let start = model.linearStart(of: position.paragraph)
    let length = content.length
    let styles = content.styles(at: position.offset)
    var lower = position.offset
    while lower > 0, content.styles(at: lower - 1) == styles { lower -= 1 }
    var upper = min(position.offset + 1, length)
    while upper < length, content.styles(at: upper) == styles { upper += 1 }
    return NSRange(location: start + lower, length: max(0, upper - lower))
  }

  package override func accessibilityFrame(for range: NSRange) -> NSRect {
    guard let target = adjusted(range) else { return .zero }
    let start = model.position(linear: target.lowerBound)
    let end = model.position(linear: target.upperBound)
    let rects =
      start == end
      ? [layout.caretRect(start)] : layout.selectionRects(from: start, to: end, model: model)
    guard let first = rects.first else { return .zero }
    return screenRect(rects.dropFirst().reduce(first) { $0.union($1) })
  }

  // MARK: Lines

  private func lineStarts() -> [Int] {
    let theme = layout.theme
    let environment = AccessibilityLineKey.Environment(
      documentID: ObjectIdentifier(model.document),
      width: layout.width,
      padding: layout.padding,
      themeIdentifier: theme.identifier,
      bodySize: theme.bodySize,
      fontFamily: theme.fontFamily,
      monospaceFontFamily: theme.monospaceFontFamily,
      lineHeightMultiplier: theme.lineHeightMultiplier,
      appearanceGeneration: layout.appearanceGeneration
    )
    let key = AccessibilityLineKey(
      environment: environment,
      revision: model.revision,
      marked: model.marked,
      collapsedParagraphIDs: layout.collapsedParagraphIDs
    )
    if let cache = accessibilityLineCache, cache.key == key { return cache.starts }
    if accessibilityParagraphLineCache.environment != environment {
      accessibilityParagraphLineCache.environment = environment
      accessibilityParagraphLineCache.entries.removeAll(keepingCapacity: true)
    }
    let paragraphs = model.document.paragraphs
    let marked = model.marked
    let elidedRange: ClosedRange<Int>? =
      if let marked, let end = marked.replacedEnd, end.paragraph > marked.paragraph {
        (marked.paragraph + 1)...end.paragraph
      } else {
        nil
      }
    var starts: [Int] = []
    starts.reserveCapacity(paragraphs.count)
    var base = 0
    var didLayoutAny = false
    for index in 0..<paragraphs.count {
      let paragraph = paragraphs[index]
      let displayedLength = model.displayedLength(index)
      let paragraphKey = AccessibilityLineKey.ParagraphKey(
        version: paragraph.version,
        displayedLength: displayedLength,
        marked: marked?.paragraph == index ? marked : nil,
        isElided: elidedRange?.contains(index) == true,
        isCollapsed: layout.isCollapsed(paragraphID: paragraph.id)
      )
      let relativeStarts: [Int]
      if let cached = accessibilityParagraphLineCache.entries[paragraph.id],
        cached.key == paragraphKey
      {
        relativeStarts = cached.relativeStarts
      } else {
        let paragraphLayout = layout.layout(index)
        var computed: [Int] = []
        paragraphLayout.appendLineStarts(to: &computed, base: 0)
        relativeStarts = computed
        accessibilityParagraphLineCache.entries[paragraph.id] = (paragraphKey, computed)
        didLayoutAny = true
      }
      for offset in relativeStarts {
        let start = base + offset
        if starts.last != start { starts.append(start) }
      }
      base += displayedLength + 1
    }
    if accessibilityParagraphLineCache.entries.count > paragraphs.count {
      let activeIDs = Set(paragraphs.lazy.map(\.id))
      accessibilityParagraphLineCache.entries = accessibilityParagraphLineCache.entries.filter {
        activeIDs.contains($0.key)
      }
    }
    if didLayoutAny {
      prepareVisible()
    }
    accessibilityLineCache = (key, starts)
    return starts
  }

  package override func accessibilityLine(for index: Int) -> Int {
    let starts = lineStarts()
    var low = 0
    var high = starts.count - 1
    while low < high {
      let middle = (low + high + 1) / 2
      if starts[middle] <= index { low = middle } else { high = middle - 1 }
    }
    return low
  }

  package override func accessibilityRange(forLine line: Int) -> NSRange {
    let starts = lineStarts()
    guard line >= 0, line < starts.count else { return NSRange(location: NSNotFound, length: 0) }
    let start = starts[line]
    let end = line + 1 < starts.count ? starts[line + 1] : model.linearLength
    return NSRange(location: start, length: end - start)
  }

  package override func accessibilityInsertionPointLineNumber() -> Int {
    accessibilityLine(for: model.linear(model.caret))
  }
}

extension NoteTextView: @MainActor NSAccessibilityCustomRotorItemSearchDelegate {
  package func rotor(
    _ rotor: NSAccessibilityCustomRotor,
    resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters
  ) -> NSAccessibilityCustomRotor.ItemResult? {
    guard let kind = rotorKind(for: rotor) else { return nil }
    let misspelled = kind == .misspelledWords ? misspelledLinearRanges() : []
    let items = EditorAccessibilityNavigator.items(
      in: model, matching: kind, misspelledRanges: misspelled)
    let currentRange: Range<Int>?
    if let currentItem = searchParameters.currentItem,
      currentItem.targetRange.location != NSNotFound
    {
      currentRange = adjusted(currentItem.targetRange)
    } else {
      currentRange = nil
    }
    let forward = searchParameters.searchDirection == .next
    guard
      let match = EditorAccessibilityNavigator.nextItem(
        in: items,
        from: currentRange,
        forward: forward,
        filter: searchParameters.filterString
      )
    else { return nil }
    let result = NSAccessibilityCustomRotor.ItemResult(targetElement: self)
    result.targetRange = NSRange(
      location: match.linearRange.lowerBound,
      length: match.linearRange.count
    )
    result.customLabel = match.label
    return result
  }
}
