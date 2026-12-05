import AppKit
import NotulaKit

@MainActor
final class TextCheckingClient: NSObject, @preconcurrency NSTextCheckingClient {
  unowned let view: NoteTextView

  @objc var spellCheckingType: NSTextInputTraitType {
    get { view.spellCheckingType }
    set { view.spellCheckingType = newValue }
  }
  @objc var grammarCheckingType: NSTextInputTraitType {
    get { view.grammarCheckingType }
    set { view.grammarCheckingType = newValue }
  }
  @objc var autocorrectionType: NSTextInputTraitType {
    get { view.autocorrectionType }
    set { view.autocorrectionType = newValue }
  }
  @objc var smartQuotesType: NSTextInputTraitType {
    get { view.smartQuotesType }
    set { view.smartQuotesType = newValue }
  }
  @objc var smartDashesType: NSTextInputTraitType {
    get { view.smartDashesType }
    set { view.smartDashesType = newValue }
  }
  @objc var smartInsertDeleteType: NSTextInputTraitType {
    get { view.smartInsertDeleteType }
    set { view.smartInsertDeleteType = newValue }
  }
  @objc var textReplacementType: NSTextInputTraitType {
    get { view.textReplacementType }
    set { view.textReplacementType = newValue }
  }
  @objc var dataDetectionType: NSTextInputTraitType {
    get { view.dataDetectionType }
    set { view.dataDetectionType = newValue }
  }
  @objc var linkDetectionType: NSTextInputTraitType {
    get { view.linkDetectionType }
    set { view.linkDetectionType = newValue }
  }
  @objc var textCompletionType: NSTextInputTraitType {
    get { view.textCompletionType }
    set { view.textCompletionType = newValue }
  }

  init(view: NoteTextView) { self.view = view }

  func doCommand(by selector: Selector) { view.doCommand(by: selector) }

  func insertText(_ string: Any, replacementRange: NSRange) {
    view.insertText(string, replacementRange: replacementRange)
  }
  func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    view.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
  }
  func unmarkText() { view.unmarkText() }
  func selectedRange() -> NSRange { view.selectedRange() }
  func markedRange() -> NSRange { view.markedRange() }
  func hasMarkedText() -> Bool { view.hasMarkedText() }
  func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?)
    -> NSAttributedString?
  {
    view.attributedSubstring(forProposedRange: range, actualRange: actualRange)
  }
  func validAttributesForMarkedText() -> [NSAttributedString.Key] {
    view.validAttributesForMarkedText()
  }
  func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
    view.firstRect(forCharacterRange: range, actualRange: actualRange)
  }
  func characterIndex(for point: NSPoint) -> Int { view.characterIndex(for: point) }

  func annotatedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?)
    -> NSAttributedString?
  {
    view.annotatedSubstring(forProposedRange: range, actualRange: actualRange)
  }
  func setAnnotations(_ annotations: [NSAttributedString.Key: String], range: NSRange) {
    view.setAnnotations(annotations, range: range)
  }
  func addAnnotations(_ annotations: [NSAttributedString.Key: String], range: NSRange) {
    view.addAnnotations(annotations, range: range)
  }
  func removeAnnotation(_ annotationName: NSAttributedString.Key, range: NSRange) {
    view.removeAnnotation(annotationName, range: range)
  }
  func replaceCharacters(in range: NSRange, withAnnotatedString annotatedString: NSAttributedString)
  {
    view.replaceCharacters(in: range, withAnnotatedString: annotatedString)
  }
  func selectAndShow(_ range: NSRange) { view.selectAndShow(range) }
  func view(for range: NSRange, firstRect: NSRectPointer?, actualRange: NSRangePointer?) -> NSView?
  {
    view.view(for: range, firstRect: firstRect, actualRange: actualRange)
  }
  func candidateListTouchBarItem() -> NSCandidateListTouchBarItem<AnyObject>? { nil }
}

extension NoteTextView {
  // MARK: Range policy

  func adjusted(_ range: NSRange) -> Range<Int>? {
    let total = model.linearLength
    if range.location == NSNotFound { return 0..<total }
    guard range.location >= 0, range.location <= total else { return nil }
    let lower = range.location
    let length = max(0, range.length)
    let (end, isOverflow) = lower.addingReportingOverflow(length)
    let upper = isOverflow ? total : min(total, end)
    return lower..<upper
  }

  func paragraphAligned(_ range: Range<Int>) -> Range<Int> {
    let lower = model.position(linear: range.lowerBound)
    let upper = model.position(linear: range.upperBound)
    let start = model.linearStart(of: lower.paragraph)
    let end = model.linearStart(of: upper.paragraph) + model.displayedLength(upper.paragraph)
    return start..<end
  }

  // MARK: - NSTextCheckingClient

  func annotatedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?)
    -> NSAttributedString?
  {
    guard let proposed = adjusted(range) else { return nil }
    let aligned = paragraphAligned(proposed)
    actualRange?.pointee = NSRange(location: aligned.lowerBound, length: aligned.count)
    let units = model.text(
      from: model.position(linear: aligned.lowerBound),
      to: model.position(linear: aligned.upperBound))
    let result = NSMutableAttributedString(string: String(decoding: units, as: UTF16.self))
    for run in annotations.runs(linear: aligned, model: model) {
      let start = model.linearStart(of: run.paragraph) + run.range.lowerBound - aligned.lowerBound
      let length = run.range.count
      guard start >= 0, length > 0, start <= result.length - length else { continue }
      let attributes = Dictionary(
        uniqueKeysWithValues: run.values.map { (NSAttributedString.Key($0.key), $0.value as Any) })
      result.addAttributes(attributes, range: NSRange(location: start, length: length))
    }
    return result
  }

  func setAnnotations(_ annotations: [NSAttributedString.Key: String], range: NSRange) {
    guard let target = adjusted(range), !target.isEmpty else { return }
    let values = checkedValues(annotations)
    for part in checkableParts(of: target) {
      self.annotations.set(values, in: part, model: model)
    }
    for part in excludedParts(of: target) {
      self.annotations.set([:], in: part, model: model)
    }
    needsDisplay = true
  }

  func addAnnotations(_ annotations: [NSAttributedString.Key: String], range: NSRange) {
    guard let target = adjusted(range), !target.isEmpty else { return }
    let values = checkedValues(annotations)
    for part in checkableParts(of: target) {
      self.annotations.add(values, in: part, model: model)
    }
    needsDisplay = true
  }

  func removeAnnotation(_ annotationName: NSAttributedString.Key, range: NSRange) {
    guard let target = adjusted(range), !target.isEmpty else { return }
    annotations.remove(annotationName.rawValue, in: target, model: model)
    needsDisplay = true
  }

  func replaceCharacters(in range: NSRange, withAnnotatedString annotatedString: NSAttributedString)
  {
    guard !isReadOnly, let target = adjusted(range) else { return }
    edit { model.replaceText(linear: target, with: annotatedString.string) }
    let inserted =
      target.lowerBound..<(target.lowerBound + (annotatedString.string as NSString).length)
    annotatedString.enumerateAttributes(
      in: NSRange(location: 0, length: annotatedString.length)
    ) { attributes, subrange, _ in
      let values = attributes.compactMapValues { $0 as? String }
      guard !values.isEmpty else { return }
      setAnnotations(
        values,
        range: NSRange(location: inserted.lowerBound + subrange.location, length: subrange.length))
    }
  }

  func selectAndShow(_ range: NSRange) {
    guard let target = adjusted(range) else { return }
    finishMarkedText()
    model.select(
      anchor: model.position(linear: target.lowerBound),
      head: model.position(linear: target.upperBound))
    selectionChanged()
  }

  func view(for range: NSRange, firstRect: NSRectPointer?, actualRange: NSRangePointer?) -> NSView?
  {
    guard let target = adjusted(range) else { return nil }
    let located = firstLineRect(NSRange(location: target.lowerBound, length: target.count))
    firstRect?.pointee = located.rect
    actualRange?.pointee = located.actual
    return self
  }

  // MARK: Markdown-aware filtering

  private func checkedValues(_ annotations: [NSAttributedString.Key: String]) -> [String: String] {
    Dictionary(uniqueKeysWithValues: annotations.map { ($0.key.rawValue, $0.value) })
  }

  private func isCodeBlock(_ paragraph: Int) -> Bool {
    switch model.document.paragraphs[paragraph].content.block.kind {
    case .fence, .code, .tableDelimiter, .rule: return true
    default: return false
    }
  }

  func checkableParts(of range: Range<Int>) -> [Range<Int>] {
    partition(range).checkable
  }

  private func excludedParts(of range: Range<Int>) -> [Range<Int>] {
    partition(range).excluded
  }

  private func partition(_ range: Range<Int>) -> (checkable: [Range<Int>], excluded: [Range<Int>]) {
    var checkable: [Range<Int>] = []
    var excluded: [Range<Int>] = []
    let lower = model.position(linear: range.lowerBound)
    let upper = model.position(linear: range.upperBound)
    for index in lower.paragraph...upper.paragraph {
      let start = model.linearStart(of: index)
      let length = model.document.paragraphs[index].length
      let from = index == lower.paragraph ? lower.offset : 0
      let to = index == upper.paragraph ? min(upper.offset, length) : length
      guard from < to else { continue }
      if isCodeBlock(index) || model.marked?.paragraph == index {
        excluded.append((start + from)..<(start + to))
        continue
      }
      let codes = model.document.paragraphs[index].content.spans
        .filter { $0.style == .code }
        .map { $0.range.clamped(to: from..<to) }
        .filter { !$0.isEmpty }
        .sorted { $0.lowerBound < $1.lowerBound }
      var cursor = from
      for code in codes {
        if cursor < code.lowerBound {
          checkable.append((start + cursor)..<(start + code.lowerBound))
        }
        excluded.append((start + code.lowerBound)..<(start + code.upperBound))
        cursor = max(cursor, code.upperBound)
      }
      if cursor < to { checkable.append((start + cursor)..<(start + to)) }
    }
    return (checkable, excluded)
  }

  // MARK: Driving the controller

  var isTextCheckingEnabled: Bool {
    spellCheckingType != .no || grammarCheckingType != .no
  }

  func visibleLinearRange() -> Range<Int> {
    let visible =
      enclosingScrollView.map { convert($0.contentView.bounds, from: $0.contentView) }
      ?? visibleRect
    let top = model.linear(layout.position(at: CGPoint(x: 0, y: visible.minY)))
    let bottom = model.linear(layout.position(at: CGPoint(x: visible.maxX, y: visible.maxY)))
    return paragraphAligned(min(top, bottom)..<max(top, bottom))
  }

  func considerVisibleTextChecking() {
    guard isTextCheckingEnabled else { return }
    let range = visibleLinearRange()
    textChecking.considerTextChecking(for: NSRange(location: range.lowerBound, length: range.count))
  }

  func textDidChangeForChecking() {
    guard isTextCheckingEnabled, model.marked == nil else { return }
    let paragraph = model.caret.paragraph
    let start = model.linearStart(of: paragraph)
    let range = NSRange(location: start, length: model.displayedLength(paragraph))
    textChecking.didChangeText(in: range)
    textChecking.considerTextChecking(for: range)
  }

  func appendTextCheckingItems(to menu: NSMenu, at point: CGPoint) {
    guard isTextCheckingEnabled else { return }
    let index = model.linear(layout.position(at: point))
    let selection = model.linearSelection
    let onSelection = !selection.isEmpty && selection.contains(index)
    var effective = NSRange(location: index, length: 0)
    guard
      let checkingMenu = textChecking.menu(
        at: index, clickedOnSelection: onSelection, effectiveRange: &effective),
      !checkingMenu.items.isEmpty
    else { return }
    for item in checkingMenu.items {
      checkingMenu.removeItem(item)
      menu.addItem(item)
    }
    menu.addItem(.separator())
  }

  // MARK: Drawing

  func drawTextCheckingMarks(in context: CGContext, rect: CGRect) {
    guard isTextCheckingEnabled else { return }
    let first = layout.position(at: CGPoint(x: 0, y: rect.minY)).paragraph
    let last = layout.position(at: CGPoint(x: rect.maxX, y: rect.maxY)).paragraph
    guard first <= last else { return }
    let key = NSAttributedString.Key.spellingState.rawValue
    for paragraph in first...last where model.marked?.paragraph != paragraph {
      for run in annotations.runs(paragraph: paragraph, model: model) {
        guard let raw = run.values[key], let flags = Int(raw), flags != 0 else { continue }
        let color: NSColor =
          flags & NSAttributedString.SpellingState.spelling.rawValue != 0
          ? .systemRed : .systemGreen
        let rects = layout.selectionRects(
          from: TextPosition(paragraph: paragraph, offset: run.range.lowerBound),
          to: TextPosition(paragraph: paragraph, offset: run.range.upperBound), model: model,
          in: rect)
        for line in rects where line.intersects(rect) {
          drawDottedUnderline(
            in: context, from: line.minX, to: line.maxX, y: line.maxY - 2, color: color)
        }
      }
    }
  }

  private func drawDottedUnderline(
    in context: CGContext, from x0: CGFloat, to x1: CGFloat, y: CGFloat, color: NSColor
  ) {
    context.saveGState()
    effectiveAppearance.performAsCurrentDrawingAppearance {
      context.setStrokeColor(color.cgColor)
    }
    context.setLineWidth(2)
    context.setLineCap(.round)
    context.setLineDash(phase: 0, lengths: [0.01, 4])
    context.move(to: CGPoint(x: x0 + 1, y: y))
    context.addLine(to: CGPoint(x: x1, y: y))
    context.strokePath()
    context.restoreGState()
  }

  // MARK: Menu actions

  @objc func checkSpelling(_ sender: Any?) { textChecking.checkSpelling(sender) }
  @objc func showGuessPanel(_ sender: Any?) { textChecking.showGuessPanel(sender) }
  @objc func changeSpelling(_ sender: Any?) {
    guard !isReadOnly else { return }
    textChecking.changeSpelling(sender)
  }
  @objc func ignoreSpelling(_ sender: Any?) { textChecking.ignoreSpelling(sender) }
  @objc func checkTextInDocument(_ sender: Any?) { textChecking.checkTextInDocument(sender) }

  @objc func toggleContinuousSpellChecking(_ sender: Any?) {
    spellCheckingType = spellCheckingType == .no ? .yes : .no
    refreshAfterCheckingToggle()
  }

  @objc func toggleGrammarChecking(_ sender: Any?) {
    grammarCheckingType = grammarCheckingType == .no ? .yes : .no
    refreshAfterCheckingToggle()
  }

  private func refreshAfterCheckingToggle() {
    annotations.removeAll()
    needsDisplay = true
    considerVisibleTextChecking()
  }
}
