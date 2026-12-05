import NotulaKit
import NotulaKitUIKit
import NotulaMarkdownKit
import UIKit

@MainActor
final class SelfTestRunner {
  private let host: UIViewController
  private var lines: [String] = []
  private var failures = 0

  init(host: UIViewController) {
    self.host = host
  }

  // MARK: Run

  func run() -> Int32 {
    emit("SELFTEST start \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
    checkLoadRoundTrip()
    checkInsertUndoRedo()
    checkFrontmatterDelimiter()
    checkMarkedText()
    checkDeleteBackward()
    checkParagraphChanges()
    checkInputAfterBlock()
    checkViewportChanges()
    checkSpellingAfterSplit()
    checkGeometry()
    checkTextInputConsistency()
    checkRendering()
    checkLinkActivation()
    checkStress()
    return finish()
  }

  // MARK: Reporting

  private func emit(_ line: String) {
    lines.append(line)
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
  }

  private func check(_ name: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") {
    if condition {
      emit("PASS \(name)")
    } else {
      failures += 1
      emit("FAIL \(name): \(detail())")
    }
  }

  private func finish() -> Int32 {
    emit(failures == 0 ? "ALL CHECKS PASSED" : "SOME CHECKS FAILED: \(failures)")
    let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let target = directory.appendingPathComponent("selftest.txt")
    do {
      try lines.joined(separator: "\n").appending("\n").write(
        to: target, atomically: true, encoding: .utf8)
    } catch {
      FileHandle.standardError.write(Data("write \(target.path) failed: \(error)\n".utf8))
    }
    return failures == 0 ? 0 : 1
  }

  // MARK: Helpers

  private func makeEditor(_ markdown: String) -> NoteEditorView {
    let editor = NoteEditorView(markdown: markdown, width: host.view.bounds.width)
    editor.frame = host.view.bounds
    for previous in host.view.subviews.compactMap({ $0 as? NoteEditorView }) {
      previous.removeFromSuperview()
    }
    host.view.addSubview(editor)
    editor.layoutIfNeeded()
    return editor
  }

  private func lineEnd(_ editor: NoteEditorView, _ paragraph: Int) -> Int {
    editor.model.linear(
      TextPosition(
        paragraph: paragraph, offset: editor.model.document.paragraphs[paragraph].length))
  }

  private func lineStart(_ editor: NoteEditorView, _ paragraph: Int) -> Int {
    editor.model.linear(TextPosition(paragraph: paragraph, offset: 0))
  }

  private func place(_ editor: NoteEditorView, linear: Int) {
    editor.selectedTextRange = NoteTextRange(linear..<linear)
  }

  private func changedLines(_ before: String, _ after: String) -> [Int] {
    let left = before.split(separator: "\n", omittingEmptySubsequences: false)
    let right = after.split(separator: "\n", omittingEmptySubsequences: false)
    return (0..<max(left.count, right.count)).filter { index in
      (index < left.count ? left[index] : nil) != (index < right.count ? right[index] : nil)
    }
  }

  private func replacingLine(_ source: String, _ index: Int, _ transform: (String) -> String)
    -> String
  {
    var parts = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    parts[index] = transform(parts[index])
    return parts.joined(separator: "\n")
  }

  private func milliseconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000
      + Double(duration.components.attoseconds) / 1_000_000_000_000_000
  }

  // MARK: Checks

  private func checkLoadRoundTrip() {
    for sample in Samples.all {
      let editor = makeEditor(sample.markdown)
      check(
        "load [\(sample.name)] exports byte-identical Markdown",
        editor.exportedMarkdown.utf8.elementsEqual(sample.markdown.utf8),
        "exported \(editor.exportedMarkdown.debugDescription)")
    }
  }

  private func checkInsertUndoRedo() {
    for sample in Samples.all {
      let editor = makeEditor(sample.markdown)
      let row = sample.markdown.hasPrefix("---\ntitle:") ? 1 : 0
      let expected = replacingLine(sample.markdown, row) { $0 + "!" }
      place(editor, linear: lineEnd(editor, row))

      editor.insertText("!")
      let edited = editor.exportedMarkdown
      check(
        "insertText [\(sample.name)] changes exactly line \(row + 1)",
        changedLines(sample.markdown, edited) == [row],
        "changed \(changedLines(sample.markdown, edited))"
      )
      check(
        "insertText [\(sample.name)] appends ! to line \(row + 1)",
        edited.utf8.elementsEqual(expected.utf8),
        "exported \(edited.debugDescription)")

      check(
        "undoManager [\(sample.name)] can undo after an edit",
        editor.undoManager?.canUndo == true && editor.undoManager?.canRedo == false)
      editor.undoManager?.undo()
      check(
        "undo [\(sample.name)] restores original bytes",
        editor.exportedMarkdown.utf8.elementsEqual(sample.markdown.utf8),
        "exported \(editor.exportedMarkdown.debugDescription)")

      check(
        "undoManager [\(sample.name)] can redo after undo", editor.undoManager?.canRedo == true)
      editor.undoManager?.redo()
      check(
        "redo [\(sample.name)] reapplies the edit",
        editor.exportedMarkdown.utf8.elementsEqual(expected.utf8),
        "exported \(editor.exportedMarkdown.debugDescription)")
    }
  }

  private func checkFrontmatterDelimiter() {
    let source = Samples.source("media")
    let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
    guard lines.count >= 4, lines[0] == "---", lines[3] == "---" else {
      check("media sample contains the expected frontmatter", false)
      return
    }
    let editor = makeEditor(source)
    place(editor, linear: lineEnd(editor, 0))
    editor.insertText("!")
    let edited = editor.exportedMarkdown
    let unescaped = replacingLine(source, 0) { $0 + "!" }
    let expected = replacingLine(unescaped, 3) { "\\" + $0 }
    check(
      "editing the opener escapes the exposed Setext underline",
      edited.utf8.elementsEqual(expected.utf8), edited.debugDescription)
    let reopened = NoteDocument(markdown: edited)
    check(
      "reopening preserves the literal frontmatter lines",
      reopened.contents.prefix(4).elementsEqual(editor.model.document.contents.prefix(4)))
    editor.undoCommand()
    check(
      "undo restores the original frontmatter",
      editor.exportedMarkdown.utf8.elementsEqual(source.utf8))
    editor.redoCommand()
    check(
      "redo restores the escaped delimiter",
      editor.exportedMarkdown.utf8.elementsEqual(expected.utf8))
  }

  private func checkMarkedText() {
    let source = Samples.source("bold")
    let committed = "a **太字日本の中** b\n2行目はそのまま"
    let insertion = "a 太字".utf16.count

    let unmarkRoute = makeEditor(source)
    place(unmarkRoute, linear: insertion)
    unmarkRoute.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0))
    check(
      "marked [unmark route] markedTextRange covers the composition",
      (unmarkRoute.markedTextRange as? NoteTextRange)?.range == insertion..<(insertion + 2),
      "range \(String(describing: (unmarkRoute.markedTextRange as? NoteTextRange)?.range))")
    check(
      "marked [unmark route] export unchanged during composition",
      unmarkRoute.exportedMarkdown == source, unmarkRoute.exportedMarkdown.debugDescription)
    check(
      "marked [unmark route] text(in:) shows the composition",
      unmarkRoute.text(in: NoteTextRange(0..<(insertion + 2))) == "a 太字にほ",
      "text \(unmarkRoute.text(in: NoteTextRange(0..<(insertion + 2))) ?? "nil")")
    let markedRect = unmarkRoute.markedTextRange.map { unmarkRoute.firstRect(for: $0) } ?? .zero
    check(
      "marked [unmark route] firstRect of composition is non-empty",
      markedRect.width > 0 && markedRect.height > 0, "rect \(markedRect)")
    unmarkRoute.setMarkedText("日本", selectedRange: NSRange(location: 2, length: 0))
    check(
      "marked [unmark route] export unchanged after re-conversion",
      unmarkRoute.exportedMarkdown == source, unmarkRoute.exportedMarkdown.debugDescription)
    unmarkRoute.unmarkText()
    check(
      "marked [unmark route] commit exports converted text",
      unmarkRoute.exportedMarkdown == committed, unmarkRoute.exportedMarkdown.debugDescription)
    check(
      "marked [unmark route] no marked text remains", unmarkRoute.markedTextRange == nil)
    unmarkRoute.undoCommand()
    check(
      "marked [unmark route] undo restores original bytes",
      unmarkRoute.exportedMarkdown == source, unmarkRoute.exportedMarkdown.debugDescription)

    let insertRoute = makeEditor(source)
    place(insertRoute, linear: insertion)
    insertRoute.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0))
    insertRoute.insertText("日本")
    check(
      "marked [insert route] insertText replaces the composition",
      insertRoute.exportedMarkdown == committed, insertRoute.exportedMarkdown.debugDescription)
    insertRoute.undoCommand()
    check(
      "marked [insert route] undo restores original bytes",
      insertRoute.exportedMarkdown == source, insertRoute.exportedMarkdown.debugDescription)
  }

  private func checkDeleteBackward() {
    let source = Samples.source("bold")
    let reference = EditorModel(markdown: source, history: Live.makeHistory())
    reference.setCaret(TextPosition(paragraph: 1, offset: 0))
    reference.deleteBackward()
    let expected = reference.document.exportMarkdown()

    let editor = makeEditor(source)
    place(editor, linear: lineStart(editor, 1))
    editor.deleteBackward()
    check(
      "deleteBackward joins paragraphs like the engine",
      editor.exportedMarkdown == expected, editor.exportedMarkdown.debugDescription)
    check(
      "deleteBackward result is the literal joined line",
      editor.exportedMarkdown == "a **太字の中** b2行目はそのまま",
      editor.exportedMarkdown.debugDescription)
    let join = "a 太字の中 b".utf16.count
    check(
      "deleteBackward leaves the caret at the join",
      editor.model.linearSelection == join..<join,
      "selection \(editor.model.linearSelection)")
    editor.undoCommand()
    check(
      "deleteBackward undo restores original bytes", editor.exportedMarkdown == source,
      editor.exportedMarkdown.debugDescription)
    editor.redoCommand()
    check(
      "deleteBackward redo restores the join and caret",
      editor.exportedMarkdown == expected && editor.model.linearSelection == join..<join)
  }

  private func checkParagraphChanges() {
    let source = "alpha\n日本語\nomega"
    for spelling in [UITextSpellCheckingType.yes, .no] {
      let editor = makeEditor(source)
      editor.spellCheckingType = spelling
      let mode = spelling == .yes ? "on" : "off"
      func verify(_ action: String, _ markdown: String, _ count: Int) {
        let model = editor.model
        let layout = editor.layout
        check(
          "\(action) [spelling \(mode)] keeps text and layout in sync",
          model.lastError == nil && model.document.count == count && layout.count == count
            && editor.exportedMarkdown.utf8.elementsEqual(markdown.utf8),
          "\(model.document.count) paragraphs, \(layout.count) layouts, \(editor.exportedMarkdown.debugDescription)"
        )
        check(
          "\(action) [spelling \(mode)] maps the viewport to valid paragraphs",
          layout.paragraphIndex(atY: editor.bounds.maxY) == count - 1
            && editor.caretFrame.height > 0)
      }

      editor.replace(NoteTextRange(0..<editor.model.linearLength), withText: "done")
      verify("replace across paragraphs", "done", 1)
      editor.undoCommand()
      verify("undo replacement", source, 3)
      editor.redoCommand()
      verify("redo replacement", "done", 1)
      place(editor, linear: 2)
      editor.insertText("\n")
      verify("split", "do\nne", 2)
      editor.undoCommand()
      verify("undo split", "done", 1)
      editor.redoCommand()
      verify("redo split", "do\nne", 2)
      editor.selectedTextRange = NoteTextRange(0..<editor.model.linearLength)
      editor.deleteBackward()
      verify("delete selection", "", 1)
      editor.undoCommand()
      verify("undo deletion", "do\nne", 2)
      editor.redoCommand()
      verify("redo deletion", "", 1)
    }
  }

  private func checkInputAfterBlock() {
    for source in ["~~~swift\nlet x = 1\n~~~", "title\n\n---"] {
      let editor = makeEditor(source)
      place(editor, linear: editor.model.linearLength)
      for key in ["X", "Y", "Z"] { editor.insertText(key) }
      check(
        "typing after a structural block preserves input order",
        editor.exportedMarkdown == source + "\nXYZ"
          && editor.model.linearSelection.lowerBound == editor.model.linearLength,
        editor.exportedMarkdown.debugDescription)
    }
  }

  private func checkViewportChanges() {
    let editor = makeEditor(Samples.stress(lines: 300))
    _ = editor.becomeFirstResponder()
    defer { _ = editor.resignFirstResponder() }
    let original = editor.frame
    place(editor, linear: editor.model.linearLength)
    editor.frame.size.height = original.height * 0.55
    editor.layoutIfNeeded()
    check(
      "shrinking for the keyboard reveals the caret before the first keystroke",
      editor.isFirstResponder && editor.bounds.contains(editor.caretFrame),
      "bounds \(editor.bounds), caret \(editor.caretFrame)")
    editor.contentOffset = .zero
    editor.layoutIfNeeded()
    editor.frame = original
    editor.layoutIfNeeded()
    check("browsing away from the caret survives a height change", editor.contentOffset.y == 0)
    let source =
      "| 作業 | 担当 | 予定 | 備考 | 進捗 |\n| --- | --- | ---: | --- | ---: |\n| 実装 | 田中 | 12月23日 | iPhone・iPad と macOS の両方を検証する | 45% |"
    editor.load(markdown: source)
    editor.frame.size.width = 320
    editor.layoutIfNeeded()
    place(editor, linear: editor.model.linearLength)
    editor.insertText("!")
    let caret = editor.caretFrame
    check(
      "typing in the last column of a narrow table keeps the caret visible",
      editor.bounds.contains(caret) && editor.exportedMarkdown.contains("45%!"),
      "bounds \(editor.bounds), caret \(caret)")
    editor.undoCommand()
    check("undo restores the narrow table", editor.exportedMarkdown == source)
  }

  private func checkSpellingAfterSplit() {
    let editor = makeEditor("hello wrngg")
    editor.spellCheckingType = .yes
    func runs() -> [AnnotationRun] {
      var annotations = editor.annotations
      return annotations.runs(paragraph: 1, model: editor.model)
    }

    place(editor, linear: "hello ".utf16.count)
    editor.insertText("\n")
    let afterSplit = runs()
    editor.spellCheckingType = .no
    check("disabling spelling clears the new paragraph's annotations", runs().isEmpty)
    editor.spellCheckingType = .yes
    let rescanned = runs()
    check(
      "a split checks the new paragraph just like a fresh spelling scan",
      editor.model.document.count == 2 && afterSplit == rescanned,
      "after split \(afterSplit), rescanned \(rescanned)")
    editor.undoCommand()
    editor.redoCommand()
    check("redo restores the new paragraph's spelling annotations", runs() == rescanned)
  }

  private func paragraphIndex(_ editor: NoteEditorView, containing text: String) -> Int? {
    editor.model.plainText().split(separator: "\n", omittingEmptySubsequences: false)
      .firstIndex { $0.contains(text) }
  }

  private func checkGeometry() {
    let editor = makeEditor(Samples.source("gfm"))
    let count = editor.model.document.count
    let tops = (0...count).map { editor.layout.top(of: $0) }
    let targets = [
      ("heading", paragraphIndex(editor, containing: "GFM のサンプル")),
      ("task", paragraphIndex(editor, containing: "仕様を確認する")),
      ("nested task", paragraphIndex(editor, containing: "入れ子のタスク")),
      ("alert body", paragraphIndex(editor, containing: "補足")),
    ]
    for (name, found) in targets {
      guard let paragraph = found else {
        check("geometry [\(name)] paragraph located", false, "not found")
        continue
      }
      let start = lineStart(editor, paragraph)
      let caret = editor.caretRect(for: NoteTextPosition(start + 1))
      check(
        "caretRect [\(name)] is non-empty and on line \(paragraph + 1)",
        caret.height > 0 && caret.midY >= tops[paragraph] && caret.midY < tops[paragraph + 1],
        "rect \(caret) band \(tops[paragraph])..<\(tops[paragraph + 1])")
      let range = NoteTextRange(start..<(start + 3))
      let first = editor.firstRect(for: range)
      check(
        "firstRect [\(name)] is non-empty and on line \(paragraph + 1)",
        first.width > 0 && first.height > 0 && first.midY >= tops[paragraph]
          && first.midY < tops[paragraph + 1],
        "rect \(first) band \(tops[paragraph])..<\(tops[paragraph + 1])")
    }

    guard let first = targets[1].1, let last = targets[2].1 else { return }
    let span = NoteTextRange(lineStart(editor, first)..<lineEnd(editor, last))
    let rects = editor.selectionRects(for: span).map(\.rect)
    check(
      "selectionRects spans \(last - first + 1) lines with non-empty rects",
      rects.count >= last - first + 1 && rects.allSatisfy { $0.width > 0 && $0.height > 0 },
      "rects \(rects)")
    check(
      "selectionRects descend from the first to the last line",
      zip(rects, rects.dropFirst()).allSatisfy { $0.minY <= $1.minY }
        && (rects.first?.midY ?? -1) >= tops[first] && (rects.first?.midY ?? -1) < tops[first + 1]
        && (rects.last?.midY ?? -1) >= tops[last] && (rects.last?.midY ?? -1) < tops[last + 1],
      "rects \(rects)")
    let flags = editor.selectionRects(for: span)
    check(
      "selectionRects flag start on the first and end on the last",
      flags.first?.containsStart == true && flags.last?.containsEnd == true
        && flags.dropFirst().allSatisfy { !$0.containsStart },
      "flags \(flags.map { ($0.containsStart, $0.containsEnd) })")

    if let task = targets[1].1 {
      let offset = 3
      let caret = editor.caretRect(for: NoteTextPosition(lineStart(editor, task) + offset))
      let hit = editor.closestPosition(to: CGPoint(x: caret.minX + 0.5, y: caret.midY))
      check(
        "closestPosition at a caret rect returns that offset",
        (hit as? NoteTextPosition)?.index == lineStart(editor, task) + offset,
        "hit \(String(describing: (hit as? NoteTextPosition)?.index))")
    }
    let empty = editor.selectionRects(for: NoteTextRange(5..<5))
    check("selectionRects of an empty range is empty", empty.isEmpty)
  }

  private func checkTextInputConsistency() {
    for sample in Samples.all {
      let editor = makeEditor(sample.markdown)
      let plain = Array(editor.model.plainText().utf16)
      let total = plain.count
      let begin = editor.beginningOfDocument
      let end = editor.endOfDocument
      var problems: [String] = []
      for offset in 0...total {
        guard let position = editor.position(from: begin, offset: offset) else {
          problems.append("position(from:offset:) nil at \(offset)")
          continue
        }
        if editor.offset(from: begin, to: position) != offset {
          problems.append("offset(from:to:) mismatch at \(offset)")
        }
        if editor.model.linear(editor.model.position(linear: offset)) != offset {
          problems.append("linear round trip mismatch at \(offset)")
        }
        if let range = editor.textRange(from: begin, to: position),
          let text = editor.text(in: range), text.utf16.count != offset
        {
          problems.append("text(in: 0..<\(offset)) has \(text.utf16.count) units")
        }
        if offset < total, let next = editor.position(from: position, offset: 1),
          let range = editor.textRange(from: position, to: next),
          Array((editor.text(in: range) ?? "").utf16) != [plain[offset]]
        {
          problems.append("text(in: \(offset)..<\(offset + 1)) differs from plain text")
        }
        if let back = editor.position(from: end, offset: offset - total),
          editor.compare(back, to: position) != .orderedSame
        {
          problems.append("position(from: end, offset:) disagrees at \(offset)")
        }
      }
      let whole = editor.textRange(from: begin, to: end).flatMap { editor.text(in: $0) }
      check(
        "textInput [\(sample.name)] all \(total + 1) offsets round-trip",
        problems.isEmpty, problems.prefix(3).joined(separator: "; "))
      check(
        "textInput [\(sample.name)] text(in: whole document) equals plain text",
        whole == String(decoding: plain, as: UTF16.self), "text \(String(describing: whole))")
      check(
        "textInput [\(sample.name)] positions past either end are nil",
        editor.position(from: end, offset: 1) == nil
          && editor.position(from: begin, offset: -1) == nil)
      check(
        "textInput [\(sample.name)] newline units sit at paragraph boundaries",
        (1..<editor.model.document.count).allSatisfy {
          plain[lineStart(editor, $0) - 1] == 0x0A
        })
    }
  }

  private func inkPixels(_ image: CGImage?) -> Int {
    guard let image, let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else {
      return -1
    }
    let count = CFDataGetLength(data)
    var ink = 0
    var index = 0
    while index + 3 < count {
      if bytes[index + 3] > 128,
        bytes[index] < 128 || bytes[index + 1] < 128 || bytes[index + 2] < 128
      {
        ink += 1
      }
      index += 4
    }
    return ink
  }

  private func checkRendering() {
    let editor = makeEditor(Samples.source("gfm"))
    let rect = CGRect(x: 0, y: 0, width: editor.bounds.width, height: 300)
    let ink = inkPixels(editor.snapshot(of: rect, scale: 1))
    check("render [gfm] visible bitmap contains ink", ink > 500, "ink pixels \(ink)")
    check(
      "render [gfm] contents are set on the content layer",
      editor.layer.sublayers?.contains { $0.contents != nil } == true)
    let blank = makeEditor("")
    let blankInk = inkPixels(blank.snapshot(of: rect, scale: 1))
    check("render [empty] visible bitmap contains no ink", blankInk == 0, "ink pixels \(blankInk)")
    emit("INFO render [gfm] ink pixels \(ink)")
  }

  private func checkLinkActivation() {
    let source = "Visit [Example](https://example.com/path) today"
    let editor = makeEditor(source)
    var activations: [LinkActivation] = []
    editor.onLinkActivate = { activation in
      activations.append(activation)
      return true
    }

    let linkOffset = "Visit ".utf16.count + 2
    let linkPosition = TextPosition(paragraph: 0, offset: linkOffset)
    let plainPosition = TextPosition(paragraph: 0, offset: 1)

    let didActivatePlain = editor.activateLink(at: plainPosition)
    check(
      "link [plain] does not activate outside link",
      !didActivatePlain && activations.isEmpty)

    let didActivateLink = editor.activateLink(at: linkPosition)
    check(
      "link [activate] invokes handler with expected metadata",
      didActivateLink && activations.count == 1
        && activations[0].url.absoluteString == "https://example.com/path"
        && activations[0].rawURL == "https://example.com/path"
        && activations[0].displayText == "Example"
        && activations[0].paragraphIndex == 0
        && activations[0].range == 6..<13,
      "activations \(activations)")

    activations.removeAll()
    place(editor, linear: linkOffset)
    let menuInteraction = UIEditMenuInteraction(delegate: editor)
    let menuConfig = UIEditMenuConfiguration(identifier: nil, sourcePoint: .zero)
    let menuOnLink = editor.editMenuInteraction(
      menuInteraction, menuFor: menuConfig, suggestedActions: [])
    check(
      "link [editMenu] includes Open Link when caret is on link",
      menuOnLink?.children.contains(where: { $0.title == "Open Link" }) == true)
    check(
      "link [command] canPerformAction true on link",
      editor.canPerformAction(#selector(NoteEditorView.openLinkCommand), withSender: nil))
    editor.openLinkCommand()
    check("link [command] openLinkCommand activates link", activations.count == 1)

    activations.removeAll()
    editor.selectedTextRange = NoteTextRange(linkOffset..<(linkOffset + 2))
    let didActivateWithSelection = editor.activateLink(at: linkPosition)
    check(
      "link [selection] does not activate when selecting while editing",
      !didActivateWithSelection && activations.isEmpty)
    check(
      "link [editMenu] omits Open Link when selecting while editing",
      editor.editMenuInteraction(menuInteraction, menuFor: menuConfig, suggestedActions: []) == nil)

    editor.isReadOnly = true
    let didActivateReadOnly = editor.activateLink(at: linkPosition)
    check(
      "link [readOnly] activates link even when selection exists",
      didActivateReadOnly && activations.count == 1)

    editor.isReadOnly = false
    activations.removeAll()
    place(editor, linear: linkOffset)
    editor.setMarkedText("あ", selectedRange: NSRange(location: 1, length: 0))
    let didActivateMarked = editor.activateLink(at: linkPosition)
    check(
      "link [ime] does not activate while marked text is active",
      !didActivateMarked && activations.isEmpty)
    check(
      "link [command] canPerformAction false while marked text is active",
      !editor.canPerformAction(#selector(NoteEditorView.openLinkCommand), withSender: nil))
    editor.unmarkText()
  }

  private func checkStress() {
    let count = 3000
    let source = Samples.stress(lines: count)
    let clock = ContinuousClock()
    var opens: [Double] = []
    var editor = makeEditor(source)
    for _ in 0..<3 {
      let start = clock.now
      editor = makeEditor(source)
      opens.append(milliseconds(clock.now - start))
    }
    let live = editor.layout.liveLayoutCount
    emit(
      "INFO stress open (create+layout+first render) ms: \(opens.map { String(format: "%.2f", $0) }.joined(separator: ", "))"
    )
    emit(
      "INFO stress live layouts after open: \(live) of \(editor.model.document.count) paragraphs")
    check(
      "stress [\(count) lines] document has \(count) paragraphs",
      editor.model.document.count == count, "count \(editor.model.document.count)")
    check(
      "stress [\(count) lines] open lays out only visible paragraphs (live < 300)",
      live > 0 && live < 300, "live \(live)")
    check(
      "stress [\(count) lines] load exports byte-identical Markdown",
      editor.exportedMarkdown.utf8.elementsEqual(source.utf8), "differs")

    let target = count / 2
    place(editor, linear: lineEnd(editor, target))
    emit("INFO stress live layouts after caret jump: \(editor.layout.liveLayoutCount)")
    var keys: [Double] = []
    for _ in 0..<40 {
      let start = clock.now
      editor.insertText("a")
      keys.append(milliseconds(clock.now - start))
    }
    let sorted = keys.sorted()
    emit(
      String(
        format:
          "INFO stress 40 keystrokes (insertText + render) ms: median %.2f, p90 %.2f, max %.2f",
        sorted[sorted.count / 2], sorted[sorted.count * 9 / 10], sorted.last ?? 0))
    emit("INFO stress live layouts after typing: \(editor.layout.liveLayoutCount)")
    let expected = replacingLine(source, target) { $0 + String(repeating: "a", count: 40) }
    check(
      "stress [\(count) lines] 40 keystrokes change exactly line \(target + 1)",
      editor.exportedMarkdown == expected,
      "changed \(changedLines(source, editor.exportedMarkdown))"
    )
    check(
      "stress [\(count) lines] live layouts stay small while typing (< 300)",
      editor.layout.liveLayoutCount < 300, "live \(editor.layout.liveLayoutCount)")

    place(editor, linear: editor.model.linearLength)
    check("stress reaches a scrolled viewport", editor.contentOffset.y > 0)
    editor.replace(NoteTextRange(0..<editor.model.linearLength), withText: "short")
    check(
      "replacing the scrolled note keeps the first heading and resets the viewport",
      editor.layout.count == 1 && editor.exportedMarkdown == "## short"
        && editor.contentOffset.y == 0)
    editor.undoCommand()
    check(
      "undo restores the entire scrolled note",
      editor.layout.count == count && editor.exportedMarkdown.utf8.elementsEqual(expected.utf8))
    editor.redoCommand()
    check(
      "redo shrinks the scrolled note again",
      editor.layout.count == 1 && editor.exportedMarkdown == "## short")
  }
}
