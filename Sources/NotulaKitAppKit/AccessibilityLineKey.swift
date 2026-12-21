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
    return actions.isEmpty ? nil : actions
  }

  @objc private func toggleFocusedHeadingFoldAction() -> Bool {
    guard let headingIndex = foldableHeadingParagraphForCaret() else { return false }
    return toggleHeadingFold(at: headingIndex)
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
    var location = 0
    for index in start.paragraph...end.paragraph {
      if model.isElidedByMarked(index) { continue }
      let content = model.document.paragraphs[index].content
      let from = index == start.paragraph ? start.offset : 0
      let to = index == end.paragraph ? end.offset : model.displayedLength(index)
      for span in content.spans {
        let lower = max(span.range.lowerBound, from)
        let upper = min(span.range.upperBound, to)
        guard lower < upper, model.marked?.paragraph != index else { continue }
        let attributeLocation = location + (lower - from)
        let attributeLength = upper - lower
        guard attributeLocation >= 0, attributeLength > 0,
          attributeLocation <= result.length - attributeLength
        else { continue }
        let range = NSRange(location: attributeLocation, length: attributeLength)
        if case .link(let target, _) = span.style, let url = URL(string: target) {
          result.addAttribute(.link, value: url, range: range)
        }
      }
      location += max(0, to - from) + 1
    }
    return result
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
      lineHeightMultiplier: theme.lineHeightMultiplier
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
