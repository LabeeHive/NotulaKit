import AppKit
import NotulaKit
import NotulaKitAppKit
import NotulaMarkdownKit
import SwiftUI

@MainActor
enum SelfTest {
  @MainActor
  enum Live {
    static let application = NSApplication.shared
    static let processInfo = ProcessInfo.processInfo
    static let fileManager = FileManager.default
    static let standardOutput = FileHandle.standardOutput
    static let standardError = FileHandle.standardError

    static func now() -> Date { Date() }
  }

  private static var report: [String] = []
  private static var failures = 0

  private static var eventCounter = 100

  static func run(outputDirectory: String) {
    Live.application.setActivationPolicy(.accessory)
    let directory = URL(fileURLWithPath: outputDirectory, isDirectory: true)
    do {
      try Live.fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      reportFailure("create \(outputDirectory)", error)
    }

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 620), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .aqua)
    let scrollView = NSScrollView(frame: window.contentLayoutRect)
    scrollView.hasVerticalScroller = true
    scrollView.drawsBackground = true
    scrollView.backgroundColor = .textBackgroundColor
    let shopping = sampleMarkdown("shopping")
    let textView = NoteTextView(markdown: shopping)
    scrollView.documentView = textView
    window.contentView = scrollView
    window.makeFirstResponder(textView)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    var lastMetrics = EditMetrics()
    textView.onMetrics = { lastMetrics = $0 }

    check(
      "shopping sample exports byte-identical",
      textView.model.document.exportMarkdown().utf8.elementsEqual(shopping.utf8)
    )
    render(scrollView, to: directory.appendingPathComponent("01-shopping.png"))

    let cjk = SampleNotes.cjkIME.markdown
    textView.load(markdown: cjk)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    check(
      "CJK sample exports byte-identical",
      textView.model.document.exportMarkdown().utf8.elementsEqual(cjk.utf8))

    textView.load(markdown: "")
    textView.widthDidChange(scrollView.contentView.bounds.width)
    typeIME(textView, readings: ["き", "きょ", "きょう"], commit: "今日", prefix: "# ")
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    type(textView, "- ")
    typeIME(textView, readings: ["ぎゅ", "ぎゅう", "ぎゅうにゅ", "ぎゅうにゅう"], commit: "牛乳")
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    type(textView, "[ ] ")
    typeIME(textView, readings: ["た", "たま", "たまご"], commit: "卵")
    type(textView, " **2パック** と `M` ")
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
    type(textView, "*Lサイズ*でも可")
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    type(textView, "> 引用 [link](https://example.com) 。")
    let typed = textView.model.document.exportMarkdown()
    let expected =
      "# 今日\n- 牛乳\n- [ ] 卵 **2パック** と `M` \n  - [ ] *Lサイズ*でも可\n> 引用 [link](https://example.com) 。"
    check("typed scenario exports expected Markdown", typed == expected, detail: typed)
    report.append("typed markdown:\n\(typed)")
    render(scrollView, to: directory.appendingPathComponent("02-typed.png"))

    textView.setMarkedText(
      "にほんご", selectedRange: NSRange(location: 4, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    check("marked text is not in the document", textView.model.document.exportMarkdown() == typed)
    check("hasMarkedText while composing", textView.hasMarkedText())
    let marked = textView.markedRange()
    let firstRect = textView.firstRect(forCharacterRange: marked, actualRange: nil)
    check("firstRect for marked range is on screen", firstRect.width > 0 && firstRect.height > 0)
    checkWrappedComposition(scrollView: scrollView)
    render(scrollView, to: directory.appendingPathComponent("03-composing.png"))
    textView.insertText("日本語", replacementRange: NSRange(location: NSNotFound, length: 0))
    let withIME = textView.model.document.exportMarkdown()
    check("committed composition lands in the document", withIME.hasSuffix("。日本語"), detail: withIME)
    textView.undo(nil)
    check(
      "undo removes the committed composition",
      !textView.model.document.exportMarkdown().contains("日本語"),
      detail: textView.model.document.exportMarkdown())
    textView.redo(nil)
    check("redo restores it", textView.model.document.exportMarkdown() == withIME)

    let selected = textView.attributedSubstring(
      forProposedRange: NSRange(location: 0, length: 2), actualRange: nil)?.string
    check("attributedSubstring returns displayed text", selected == "今日", detail: selected ?? "nil")

    textView.model.select(
      anchor: TextPosition(paragraph: 1, offset: 0), head: TextPosition(paragraph: 1, offset: 2))
    textView.toggle(.bold)
    check(
      "toggle bold on selection", textView.model.document.exportMarkdown().contains("- **牛乳**"))
    textView.undo(nil)
    check("undo bold", textView.model.document.exportMarkdown() == withIME)

    let source = sampleMarkdown("foreign")
    textView.load(markdown: source)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    textView.model.setCaret(TextPosition(paragraph: 0, offset: 3))
    type(textView, "!")
    let foreign = textView.model.document.exportMarkdown()
    let expectedForeign = "* sta!r " + source.dropFirst("* star ".count)
    check(
      "editing one line of a foreign note leaves other lines byte-identical",
      source.hasPrefix("* star ") && foreign.utf8.elementsEqual(expectedForeign.utf8),
      detail: foreign)
    render(scrollView, to: directory.appendingPathComponent("04-foreign.png"))
    textView.undo(nil)
    check(
      "undo restores the foreign note byte-for-byte",
      textView.model.document.exportMarkdown().utf8.elementsEqual(source.utf8))
    textView.redo(nil)
    check(
      "redo restores only the first line edit",
      textView.model.document.exportMarkdown().utf8.elementsEqual(foreign.utf8))

    let stress = sampleMarkdown("stress")
    let clock = ContinuousClock()
    let openStart = clock.now
    textView.load(markdown: stress)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    let openMs = (clock.now - openStart).milliseconds
    let renderStart = clock.now
    render(scrollView, to: directory.appendingPathComponent("05-stress.png"))
    let firstDrawMs = (clock.now - renderStart).milliseconds
    textView.model.setCaret(TextPosition(paragraph: 1500, offset: 5))
    var samples: [EditMetrics] = []
    for character in "追記テキストabc" {
      textView.insertText(
        String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
      samples.append(lastMetrics)
    }
    let totals = samples.map(\.totalMilliseconds).sorted()
    report.append(
      String(
        format:
          "stress 3000 lines: open (import+layout) %.2f ms, first render %.2f ms, keystroke median %.3f ms, max %.3f ms (model %.3f, layout %.3f, export %.3f; rebuilt %d reused %d)",
        openMs, firstDrawMs, totals[totals.count / 2], totals.last ?? 0,
        samples.last?.modelMilliseconds ?? 0, samples.last?.layoutMilliseconds ?? 0,
        samples.last?.exportMilliseconds ?? 0, samples.last?.rebuiltParagraphs ?? 0,
        samples.last?.reusedParagraphs ?? 0))
    let originalSize = scrollView.frame.size
    window.makeFirstResponder(textView)
    for size in [
      NSSize(width: 900, height: originalSize.height), NSSize(width: 900, height: 200),
      NSSize(width: 380, height: 200), originalSize,
    ] {
      window.setContentSize(size)
      scrollView.layoutSubtreeIfNeeded()
      textView.widthDidChange(scrollView.contentView.bounds.width)
      check(
        "resize to \(size) keeps the editing position visible",
        textView.visibleRect.intersects(textView.caretRect)
          && textView.model.caret.paragraph == 1500,
        detail: "visible \(textView.visibleRect), caret \(textView.caretRect)")
    }
    runAccessibilityLineCache(textView: textView)
    runControllerRefreshes(textView: textView)

    window.appearance = NSAppearance(named: .darkAqua)
    scrollView.backgroundColor = .textBackgroundColor
    textView.load(markdown: sampleMarkdown("meeting"))
    textView.viewDidChangeEffectiveAppearance()
    textView.widthDidChange(scrollView.contentView.bounds.width)
    render(scrollView, to: directory.appendingPathComponent("06-dark-meeting.png"))

    runGFM(textView: textView, scrollView: scrollView, window: window, directory: directory)
    window.appearance = NSAppearance(named: .aqua)
    textView.viewDidChangeEffectiveAppearance()
    runUndoWithTextChecking(textView: textView, scrollView: scrollView)
    runTypedSpelling(textView: textView, scrollView: scrollView)
    runFlagsKeptWhileTyping(textView: textView, scrollView: scrollView)
    runSpelling(textView: textView, scrollView: scrollView, window: window, directory: directory)
    runAccessibility(textView: textView, scrollView: scrollView)
    runWritingTools(textView: textView, scrollView: scrollView)
    runThemeSwitching(textView: textView, scrollView: scrollView)
    runSwiftUIShell(directory: directory)

    report.append(failures == 0 ? "ALL CHECKS PASSED" : "\(failures) CHECK(S) FAILED")
    let text = report.joined(separator: "\n")
    Live.standardOutput.write(Data((text + "\n").utf8))
    do {
      try text.write(
        to: directory.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
    } catch {
      reportFailure("write report.txt", error)
    }
    exit(failures == 0 ? 0 : 1)
  }

  private static func runThemeSwitching(textView: NoteTextView, scrollView: NSScrollView) {
    textView.load(markdown: "# Theme Heading\n\nBody paragraph with **bold** and `code`.")
    textView.widthDidChange(scrollView.contentView.bounds.width)
    let standard = NoteTheme.standard(dark: false, bodySize: 14)
    textView.customTheme = standard
    let standardHeight = textView.layout.totalHeight
    let standardColor = textView.layout.theme.textColor
    let standardSize = textView.layout.theme.bodySize

    let editorial = NoteTheme.editorial(dark: true, bodySize: 20)
    textView.customTheme = editorial
    let editorialHeight = textView.layout.totalHeight
    let editorialColor = textView.layout.theme.textColor
    let editorialSize = textView.layout.theme.bodySize

    check(
      "switching theme updates body font size and layout height",
      editorialSize == 20 && editorialSize != standardSize && editorialHeight > standardHeight,
      detail:
        "standard=\(standardSize)/\(standardHeight) editorial=\(editorialSize)/\(editorialHeight)"
    )
    check(
      "switching theme updates text color and appearance",
      textView.layout.theme.isDark && editorialColor != standardColor,
      detail: "isDark=\(textView.layout.theme.isDark)"
    )
    textView.customTheme = nil
  }

  private static func sampleMarkdown(_ id: String) -> String {
    guard let sample = SampleNotes.all.first(where: { $0.id == id }) else {
      Live.standardError.write(Data("FAIL missing sample \(id)\n".utf8))
      exit(1)
    }
    return sample.markdown
  }

  private static func reportFailure(_ context: String, _ error: any Error) {
    Live.standardError.write(Data("\(context) failed: \(error)\n".utf8))
  }

  private static func deadline(after timeout: TimeInterval) -> Date {
    Live.now().addingTimeInterval(timeout)
  }

  private static func wait(timeout: TimeInterval, until condition: () -> Bool) -> Bool {
    let deadline = deadline(after: timeout)
    while Live.now() < deadline {
      if condition() { return true }
      RunLoop.main.run(until: Live.now().addingTimeInterval(0.05))
    }
    return condition()
  }

  private static func systemMisspellings(_ text: String, tag: Int) -> Set<Range<Int>> {
    Set(
      NSSpellChecker.shared.check(
        text, range: NSRange(location: 0, length: (text as NSString).length),
        types: NSTextCheckingResult.CheckingType.spelling.rawValue, options: nil,
        inSpellDocumentWithTag: tag, orthography: nil, wordCount: nil
      ).map { $0.range.location..<($0.range.location + $0.range.length) })
  }

  private static func flaggedSpelling(_ textView: NoteTextView, paragraph: Int) -> Set<Range<Int>> {
    let key = NSAttributedString.Key.spellingState.rawValue
    return Set(
      textView.annotations.runs(paragraph: paragraph, model: textView.model)
        .filter { $0.values[key].flatMap(Int.init).map { $0 & 1 != 0 } ?? false }
        .map(\.range))
  }

  private static func runUndoWithTextChecking(textView: NoteTextView, scrollView: NSScrollView) {
    let source = "* star の箇条書き（`-` に書き換えない）\n\nPlain line.\n"
    textView.load(markdown: source)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    let history = textView.model.history
    let edited = 2
    textView.model.setCaret(
      TextPosition(paragraph: edited, offset: textView.model.document.paragraphs[edited].length))
    check("history starts empty", history.depth == 0 && !history.canUndo && !history.canRedo)

    textView.insertText(
      " It has a wrng word.", replacementRange: NSRange(location: NSNotFound, length: 0))
    textView.flushExport()
    let typed = "* star の箇条書き（`-` に書き換えない）\n\nPlain line. It has a wrng word.\n"
    check(
      "insertText edits only the caret line", textView.model.document.exportMarkdown() == typed,
      detail: textView.model.document.exportMarkdown())
    check(
      "one insertion records exactly one history entry", history.depth == 1,
      detail: "depth \(history.depth)")

    let paragraphText = textView.model.document.paragraphs[edited].content.string
    let expected = systemMisspellings(
      paragraphText, tag: textView.textChecking.spellCheckerDocumentTag)
    check(
      "the system spell checker itself reports a misspelling in the typed line",
      !expected.isEmpty, detail: paragraphText)
    let matched = wait(timeout: 10) {
      !expected.isEmpty && flaggedSpelling(textView, paragraph: edited) == expected
    }
    textView.flushExport()
    check(
      "typing schedules a check that flags exactly what the spell checker reports", matched,
      detail: "expected \(expected) got \(flaggedSpelling(textView, paragraph: edited))")
    check(
      "spell checking leaves the text unchanged",
      textView.model.document.exportMarkdown() == typed,
      detail: textView.model.document.exportMarkdown())
    check(
      "spell checking adds no history entry", history.depth == 1,
      detail: "depth \(history.depth)")

    textView.undo(nil)
    textView.flushExport()
    check(
      "undo restores the original bytes", textView.model.document.exportMarkdown() == source,
      detail: textView.model.document.exportMarkdown())
    check(
      "after undo the history is empty and redo is possible",
      history.depth == 0 && !history.canUndo && history.canRedo,
      detail: "depth \(history.depth) redo \(history.canRedo)")
    let spellingKey = NSAttributedString.Key.spellingState.rawValue
    let drawnAfterUndo = textView.annotations.runs(paragraph: edited, model: textView.model)
      .filter { ($0.values[spellingKey].flatMap(Int.init) ?? 0) != 0 }
    check(
      "no spelling or grammar flag of the undone text is shown",
      drawnAfterUndo.isEmpty, detail: "\(drawnAfterUndo)")

    textView.redo(nil)
    textView.flushExport()
    check(
      "redo reapplies the insertion", textView.model.document.exportMarkdown() == typed,
      detail: textView.model.document.exportMarkdown())
    check(
      "after redo one entry is undoable and nothing is redoable",
      history.depth == 1 && !history.canRedo, detail: "depth \(history.depth)")
  }

  private static func runControllerRefreshes(textView: NoteTextView) {
    let controller = NoteEditorController()
    controller.view = textView
    var callbackTimes: [Double] = []
    var pending = 0.0
    let clock = ContinuousClock()
    let onMetrics = textView.onMetrics
    let onSelectionChange = textView.onSelectionChange
    textView.onMetrics = { metrics in
      let start = clock.now
      controller.record(metrics)
      pending += (clock.now - start).milliseconds
    }
    textView.onSelectionChange = {
      let start = clock.now
      controller.refresh()
      callbackTimes.append(pending + (clock.now - start).milliseconds)
      pending = 0
    }
    let paragraphs = textView.model.document.count
    for _ in 0..<21 {
      textView.insertText("y", replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    textView.onMetrics = onMetrics
    textView.onSelectionChange = onSelectionChange
    check(
      "the editor panel reflects the keystrokes",
      controller.paragraphCount == paragraphs && controller.canUndo
        && controller.editedLines >= 1,
      detail: "paragraphs \(controller.paragraphCount) edited \(controller.editedLines)")
    callbackTimes.sort()
    report.append(
      String(
        format: "editor panel callbacks per keystroke on %d paragraphs: median %.3f ms (21 keys)",
        paragraphs, callbackTimes[callbackTimes.count / 2]))
  }

  private static func runAccessibilityLineCache(textView: NoteTextView) {
    let before = footprintMB()
    let clock = ContinuousClock()
    let start = clock.now
    let line = textView.accessibilityLine(for: textView.model.linearLength / 2)
    let elapsed = (clock.now - start).milliseconds
    let live = textView.layout.liveLayoutCount
    check(
      "accessibility line lookup on 3000 lines leaves the layout cache bounded",
      live <= NoteLayout.liveLimit, detail: "\(live) live layouts")
    report.append(
      String(
        format:
          "accessibility line lookup on 3000 lines: line %d, %.2f ms, %d live layouts after, footprint %+.2f MB",
        line, elapsed, live, footprintMB() - before))
  }

  private static func footprintMB() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
  }

  private static func runTypedSpelling(textView: NoteTextView, scrollView: NSScrollView) {
    let cases = [
      ("prose typed one key at a time", "", "Typed wrng text here"),
      ("a task item formed by input rules while typing", "", "- [ ] buy wrng milk"),
      ("a word typed inside an existing line", "Start end", "wrng "),
    ]
    for (name, initial, keys) in cases {
      textView.load(markdown: initial)
      textView.widthDidChange(scrollView.contentView.bounds.width)
      let line = 0
      textView.model.setCaret(TextPosition(paragraph: line, offset: initial.isEmpty ? 0 : 6))
      textView.selectionChanged()
      type(textView, keys)
      let text = textView.model.document.paragraphs[line].content.string
      let expected = systemMisspellings(text, tag: textView.textChecking.spellCheckerDocumentTag)
      let matched = wait(timeout: 10) {
        !expected.isEmpty && flaggedSpelling(textView, paragraph: line) == expected
      }
      check(
        "typing key by key flags exactly the spell checker's ranges: \(name)", matched,
        detail:
          "text \(text.debugDescription) expected \(expected) got \(flaggedSpelling(textView, paragraph: line))"
      )
    }
  }

  private static func runFlagsKeptWhileTyping(textView: NoteTextView, scrollView: NSScrollView) {
    let line = "A speling line is fine"
    textView.load(markdown: line)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    let flaggedWord = 2..<9
    let isFlagged = wait(timeout: 10) {
      flaggedSpelling(textView, paragraph: 0).contains(flaggedWord)
    }
    check("the misspelled first word is flagged after opening", isFlagged)
    textView.model.setCaret(TextPosition(paragraph: 0, offset: (line as NSString).length))
    textView.selectionChanged()
    textView.insertText("s", replacementRange: NSRange(location: NSNotFound, length: 0))
    let afterKey = flaggedSpelling(textView, paragraph: 0)
    check(
      "a flag on another word stays visible right after a keystroke in the same paragraph",
      afterKey.contains(flaggedWord), detail: "\(afterKey)")
  }

  private static func runSpelling(
    textView: NoteTextView, scrollView: NSScrollView, window: NSWindow, directory: URL
  ) {
    let markdown =
      "# Notes\n\nThis has a speling mistake and `speling` in code.\n\n```\nspeling in fence\n```\n\n- [ ] keep **this** line\n"
    textView.load(markdown: markdown)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    let sentence = 2
    let content = textView.model.document.paragraphs[sentence].content
    let text = content.string as NSString
    let plainWord = text.range(of: "speling")
    let plainRange = plainWord.location..<(plainWord.location + plainWord.length)
    let codeSpan = content.spans.first { $0.style == .code }?.range
    let reported = systemMisspellings(
      content.string, tag: textView.textChecking.spellCheckerDocumentTag)
    check(
      "the system spell checker reports the word both in prose and in the code span",
      reported.contains(plainRange)
        && codeSpan.map { code in reported.contains { code.contains($0.lowerBound) } } == true,
      detail: "reported \(reported) code \(String(describing: codeSpan))")
    let expected = reported.filter { range in codeSpan.map { !$0.overlaps(range) } ?? true }
    let matched = wait(timeout: 10) {
      flaggedSpelling(textView, paragraph: sentence) == expected
    }
    let flagged = flaggedSpelling(textView, paragraph: sentence)
    check(
      "spell checker flags exactly the prose misspellings after opening", matched,
      detail: "expected \(expected) got \(flagged)")
    check("spell checker flags the misspelled word in prose", flagged.contains(plainRange))
    check(
      "spell checker skips the inline code span",
      codeSpan.map { code in !flagged.contains { $0.overlaps(code) } } ?? false,
      detail: "code \(String(describing: codeSpan)) flagged \(flagged)")
    let fenceFlags = (0..<textView.model.document.count).filter {
      if case .fence = textView.model.document.paragraphs[$0].content.block.kind { return true }
      if case .code = textView.model.document.paragraphs[$0].content.block.kind { return true }
      return false
    }.flatMap { textView.annotations.runs(paragraph: $0, model: textView.model) }
    check("spell checker skips the fenced code block", fenceFlags.isEmpty, detail: "\(fenceFlags)")
    render(scrollView, to: directory.appendingPathComponent("10-spelling.png"))

    let wordRect =
      textView.layout.selectionRects(
        from: TextPosition(paragraph: sentence, offset: plainWord.location + 2),
        to: TextPosition(paragraph: sentence, offset: plainWord.location + 3), model: textView.model
      ).first ?? .zero
    let point = textView.convert(CGPoint(x: wordRect.midX, y: wordRect.midY), to: nil)
    let event = NSEvent.mouseEvent(
      with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    let menu = event.flatMap { textView.menu(for: $0) }
    let titles = menu?.items.map(\.title) ?? []
    let guess = menu?.items.first { $0.title == "spelling" }
    check("context menu offers the spelling guess", guess != nil, detail: "\(titles)")
    if let guess, let action = guess.action {
      Live.application.sendAction(action, to: guess.target, from: guess)
      textView.flushExport()
    }
    let corrected = textView.model.document.exportMarkdown()
    check(
      "choosing the guess corrects only that word",
      corrected
        == markdown.replacingOccurrences(
          of: "has a speling mistake", with: "has a spelling mistake"),
      detail: corrected)
    textView.undo(nil)
    check(
      "undo after a spelling correction restores the original bytes",
      textView.model.document.exportMarkdown() == markdown)
  }

  private static func runAccessibility(textView: NoteTextView, scrollView: NSScrollView) {
    let markdown =
      "# Title\n\n" + String(repeating: "折り返しを含む長い段落のテキストです。", count: 8)
      + "\n\n- [ ] item **bold** [link](https://example.com)\n\n短い行\n"
    textView.load(markdown: markdown)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    let total = textView.accessibilityNumberOfCharacters()
    var isConsistent = true
    var lastLine = -1
    for index in 0..<total {
      let line = textView.accessibilityLine(for: index)
      let range = textView.accessibilityRange(forLine: line)
      if !(range.location <= index && index < range.location + range.length) || line < lastLine {
        isConsistent = false
        report.append("  line mismatch at \(index): line \(line) range \(range)")
        break
      }
      lastLine = line
    }
    check("every character lies in the range of its accessibility line", isConsistent)
    let lineCount = lastLine + 1
    check(
      "wrapped paragraph exposes several visual lines",
      lineCount > textView.model.document.count, detail: "lines \(lineCount)")
    var covered = 0
    for line in 0..<lineCount {
      let range = textView.accessibilityRange(forLine: line)
      if range.location != covered { break }
      covered += range.length
    }
    check(
      "line ranges are contiguous and cover the text", covered == total,
      detail: "\(covered)/\(total)")
    let caretLine = textView.accessibilityInsertionPointLineNumber()
    check(
      "insertion point line matches the caret",
      caretLine == textView.accessibilityLine(for: textView.model.linear(textView.model.caret)))
    let titleRange = textView.accessibilityRange(forLine: 0)
    check(
      "string for the first line is the heading text",
      textView.accessibilityString(for: titleRange)?.hasPrefix("Title") == true)
    let frame = textView.accessibilityFrame(for: textView.accessibilityRange(forLine: 1))
    check("frame for a line is on screen and non-empty", frame.width > 0 && frame.height > 0)
    let plain = textView.model.plainText() as NSString
    let linkWord = plain.range(of: "link")
    let attributed = textView.accessibilityAttributedString(for: linkWord)
    let url = attributed?.attribute(.link, at: 0, effectiveRange: nil) as? URL
    check(
      "attributed string carries the link URL", url?.absoluteString == "https://example.com",
      detail: "\(String(describing: url))")
    let bold = plain.range(of: "bold")
    let style = textView.accessibilityStyleRange(for: bold.location + 1)
    check("style range covers the bold run", style == bold, detail: "\(style) vs \(bold)")
    textView.setAccessibilitySelectedTextRange(NSRange(location: bold.location, length: 4))
    check(
      "setting the accessibility selection selects the text",
      textView.accessibilitySelectedText() == "bold")
  }

  private static func runWritingTools(textView: NoteTextView, scrollView: NSScrollView) {
    report.append(
      "writing tools available on this Mac: \(NSWritingToolsCoordinator.isWritingToolsAvailable)")
    guard let coordinator = textView.writingToolsCoordinator else {
      check(
        "writing tools coordinator is attached when available",
        !NSWritingToolsCoordinator.isWritingToolsAvailable)
      return
    }
    check("writing tools coordinator is attached", coordinator.delegate === textView)
    let markdown = "# Plan\n\nWe has a meeting tomorow.\n\n- [ ] keep this\n"
    textView.load(markdown: markdown)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    let sentence = textView.model.plainText() as NSString
    let target = sentence.range(of: "We has a meeting tomorow.")
    textView.setAccessibilitySelectedTextRange(target)
    var contexts: [NSWritingToolsCoordinator.Context] = []
    textView.writingToolsCoordinator(coordinator, requestsContextsFor: .userSelection) {
      contexts = $0
    }
    guard let context = contexts.first else {
      check("writing tools receives a context", false)
      return
    }
    check(
      "writing tools context covers the selected sentence",
      (context.attributedString.string as NSString).substring(with: context.range)
        == "We has a meeting tomorow.",
      detail: context.attributedString.string)
    var paths: [NSBezierPath] = []
    textView.writingToolsCoordinator(
      coordinator, requestsBoundingBezierPathsFor: context.range, in: context
    ) {
      paths = $0
    }
    check("writing tools gets bounding paths for the range", !paths.isEmpty)
    var preview: NSTextPreview?
    textView.writingToolsCoordinator(
      coordinator, requestsPreviewFor: .anticipate, of: context.range, in: context
    ) {
      preview = $0?.first
    }
    check("writing tools gets a preview image", preview != nil)
    textView.writingToolsCoordinator(
      coordinator, replace: context.range, in: context,
      proposedText: NSAttributedString(string: "We have a meeting tomorrow."),
      reason: .noninteractive,
      animationParameters: nil
    ) { _ in }
    textView.flushExport()
    check(
      "writing tools replacement edits only that sentence",
      textView.model.document.exportMarkdown()
        == "# Plan\n\nWe have a meeting tomorrow.\n\n- [ ] keep this\n",
      detail: textView.model.document.exportMarkdown())
    textView.undo(nil)
    check(
      "undo after a writing tools replacement restores the original bytes",
      textView.model.document.exportMarkdown() == markdown)
  }

  private static func checkWrappedComposition(scrollView: NSScrollView) {
    let probe = NoteTextView(markdown: String(repeating: "あ", count: 30))
    let probeScroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
    probeScroll.documentView = probe
    probe.widthDidChange(280)
    let lineEnd = probe.layout.layout(0).lineBounds(at: 0).upperBound
    probe.model.setCaret(TextPosition(paragraph: 0, offset: lineEnd - 3))
    probe.setMarkedText(
      String(repeating: "か", count: 12), selectedRange: NSRange(location: 12, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    let marked = probe.markedRange()
    let located = probe.firstLineRect(marked)
    let startCaret = probe.layout.caretRect(probe.model.position(linear: marked.location))
    check(
      "firstRect of a wrapped composition covers only its first line",
      located.actual.length == 3 && located.actual.location == marked.location
        && abs(located.rect.midY - startCaret.midY) < 1,
      detail:
        "marked \(marked), actual \(located.actual), rect \(located.rect), caret \(startCaret)")
    let union = probe.unionRectInVisibleSelectedRange
    check(
      "unionRectInVisibleSelectedRange spans the whole composition",
      union.height > located.rect.height, detail: "\(union) vs \(located.rect)")
  }

  private static func runGFM(
    textView: NoteTextView, scrollView: NSScrollView, window: NSWindow, directory: URL
  ) {
    window.appearance = NSAppearance(named: .aqua)
    textView.viewDidChangeEffectiveAppearance()
    let gfm = SampleNotes.gfm.markdown
    textView.load(markdown: gfm)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    check("GFM sample exports byte-identical", textView.model.document.exportMarkdown() == gfm)
    let kinds = textView.model.document.paragraphs.map(\.content.block.kind)
    check("GFM sample has a table", kinds.contains(.tableHeader) && kinds.contains(.tableRow))
    let links = textView.model.document.paragraphs.flatMap(\.content.spans).filter {
      if case .link = $0.style { true } else { false }
    }
    check("GFM sample has autolinks", links.count >= 3, detail: "\(links)")
    render(scrollView, to: directory.appendingPathComponent("08-gfm.png"))

    textView.load(markdown: "")
    textView.widthDidChange(scrollView.contentView.bounds.width)
    type(textView, "| 品目 | 数量 | 備考 |")
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    typeIME(textView, readings: ["ぎゅ", "ぎゅう", "ぎゅうにゅう"], commit: "牛乳")
    textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
    type(textView, "2")
    textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
    type(textView, "**低脂肪**")
    textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
    type(textView, "卵")
    textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
    type(textView, "10")
    textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
    type(textView, "https://example.com/egg")
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    type(textView, "表のあと")
    let table = textView.model.document.exportMarkdown()
    let expected =
      "| 品目 | 数量 | 備考 |\n| --- | --- | --- |\n| 牛乳 | 2 | **低脂肪** |\n| 卵 | 10 | https://example.com/egg |\n\n表のあと"
    check("typing a table with Tab exports GFM", table == expected, detail: table)
    render(scrollView, to: directory.appendingPathComponent("09-table-typing.png"))

    let alerts = SampleNotes.alerts.markdown
    textView.load(markdown: alerts)
    textView.widthDidChange(scrollView.contentView.bounds.width)
    check(
      "alert sample exports byte-identical", textView.model.document.exportMarkdown() == alerts)
    let alertKinds = textView.model.document.paragraphs.compactMap { paragraph -> AlertKind? in
      if case .alert(let kind) = paragraph.content.block.kind { return kind }
      return nil
    }
    check(
      "alert sample has all five alerts", alertKinds == AlertKind.allCases, detail: "\(alertKinds)")
    render(scrollView, to: directory.appendingPathComponent("12-alerts.png"))

    textView.load(markdown: "")
    textView.widthDidChange(scrollView.contentView.bounds.width)
    type(textView, "> [!WARNING]")
    textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    typeIME(textView, readings: ["ちゅ", "ちゅうい"], commit: "注意")
    type(textView, "して")
    let typedAlert = textView.model.document.exportMarkdown()
    check(
      "typing an alert marker then Enter exports a GitHub alert",
      typedAlert == "> [!WARNING]\n> 注意して", detail: typedAlert)
    render(scrollView, to: directory.appendingPathComponent("13-alert-typing.png"))
  }

  private static func runSwiftUIShell(directory: URL) {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1100, height: 640), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .aqua)
    let host = NSHostingView(rootView: ContentView())
    window.contentView = host
    pump()
    guard let textView = find(NoteTextView.self, in: host) else {
      check("SwiftUI shell hosts NoteTextView", false)
      return
    }
    check("SwiftUI shell hosts NoteTextView", true)
    window.makeFirstResponder(textView)
    textView.model.setCaret(
      TextPosition(paragraph: 0, offset: textView.model.document.paragraphs[0].length))
    type(textView, " (edited)")
    pump()
    let pane = allTexts(in: host)
    check(
      "Markdown pane follows the binding", textView.lastExported.hasPrefix("# GFM sample (edited)"),
      detail: textView.lastExported)
    report.append("SwiftUI accessibility texts found: \(pane.count)")
    render(host, to: directory.appendingPathComponent("07-swiftui-shell.png"))
    runRealEvents(window: window, host: host, textView: textView, directory: directory)
    runDocumentSwitchDuringDebounce()
  }

  private static func runDocumentSwitchDuringDebounce() {
    let library = NoteLibrary()
    guard library.files.count >= 2 else {
      check("document switch regression has at least two files", false)
      return
    }
    let fileAID = library.files[0].id
    let fileBID = library.files[1].id
    let originalA = library.files[0].original
    let originalB = library.files[1].original
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1100, height: 640), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .aqua)
    let host = NSHostingView(rootView: ContentView(library: library))
    window.contentView = host
    pump()
    guard let textView = find(NoteTextView.self, in: host) else {
      check("document switch regression hosts NoteTextView", false)
      return
    }
    window.makeFirstResponder(textView)
    textView.model.setCaret(
      TextPosition(paragraph: 0, offset: textView.model.document.paragraphs[0].length))
    type(textView, " (debounced)")
    library.selection = fileBID
    pump()
    let storedB = library.files.first { $0.id == fileBID }?.current ?? ""
    let storedA = library.files.first { $0.id == fileAID }?.current ?? ""
    let editorAfterSwitch = textView.model.document.exportMarkdown()
    check(
      "switching documents during debounce leaves target file unchanged",
      storedB.utf8.elementsEqual(originalB.utf8)
        && editorAfterSwitch.utf8.elementsEqual(originalB.utf8),
      detail: "storedB=\(storedB.prefix(80)) editor=\(editorAfterSwitch.prefix(80))"
    )
    check(
      "switching documents during debounce flushes edit to source file",
      storedA.contains(" (debounced)"),
      detail: "storedA=\(storedA.prefix(80))"
    )
    library.selection = fileAID
    pump()
    let restoredA = library.files.first { $0.id == fileAID }?.current ?? ""
    check(
      "switching back preserves the flushed edit on source file",
      restoredA.contains(" (debounced)")
        && textView.model.document.exportMarkdown().contains(" (debounced)"),
      detail: "restoredA=\(restoredA.prefix(80))"
    )
    textView.model.setCaret(
      TextPosition(paragraph: 0, offset: textView.model.document.paragraphs[0].length))
    type(textView, " (before revert)")
    library.revert()
    pump()
    let revertedA = library.files.first { $0.id == fileAID }?.current ?? ""
    let editorAfterRevert = textView.model.document.exportMarkdown()
    check(
      "reverting during debounce discards the stale edit",
      revertedA.utf8.elementsEqual(originalA.utf8)
        && editorAfterRevert.utf8.elementsEqual(originalA.utf8),
      detail: "revertedA=\(revertedA.prefix(80)) editor=\(editorAfterRevert.prefix(80))"
    )
  }

  private static func runRealEvents(
    window: NSWindow, host: NSView, textView: NoteTextView, directory: URL
  ) {
    window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(textView)
    pump()
    if let context = textView.inputContext {
      let sources = context.keyboardInputSources ?? []
      let latin =
        sources.first { $0 == "com.apple.keylayout.ABC" }
        ?? sources.first { $0 == "com.apple.keylayout.US" }
      if let latin { context.selectedKeyboardInputSource = latin }
      report.append("input source for key events: \(context.selectedKeyboardInputSource ?? "nil")")
    }
    let model = { textView.model }

    let heading = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 0))
    click(window, textView, CGPoint(x: textView.bounds.width - 10, y: heading.midY))
    check(
      "click right of heading puts caret at its end",
      model().caret == TextPosition(paragraph: 0, offset: model().document.paragraphs[0].length),
      detail: "\(model().caret)")
    keys(window, " ok")
    check(
      "typed key events land in the document",
      model().document.paragraphs[0].content.string.hasSuffix("(edited) ok"),
      detail: model().document.paragraphs[0].content.string)
    let undone = window.firstResponder?.tryToPerform(#selector(NoteTextView.undo(_:)), with: nil)
    report.append("undo dispatched through responder chain: \(undone == true)")
    check(
      "menu-style undo through the responder chain",
      !model().document.paragraphs[0].content.string.contains(" ok"),
      detail: model().document.paragraphs[0].content.string)

    let boxes = textView.layout.checkboxRects(in: textView.bounds)
    if let box = boxes.first {
      report.append(
        "checkbox \(box) hit-test: \(String(describing: textView.layout.checkboxHit(at: CGPoint(x: box.midX, y: box.midY)))), caret before: \(model().caret)"
      )
      let before = model().document.exportMarkdown()
      click(window, textView, CGPoint(x: box.midX, y: box.midY))
      let after = model().document.exportMarkdown()
      report.append(
        "caret after checkbox click: \(model().caret), history \(model().history.depth)")
      check(
        "clicking a checkbox toggles the task",
        before.contains("- [x] Check the spec") && after.contains("- [ ] Check the spec"),
        detail: after)
    } else {
      check("clicking a checkbox toggles the task", false, detail: "no checkbox found")
    }

    let wordPoint = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 1))
    click(window, textView, CGPoint(x: wordPoint.midX + 2, y: wordPoint.midY), count: 2)
    let selected = model().selectedPlainText() ?? ""
    check("double-click selects a word", !selected.isEmpty, detail: selected)
    key(window, "b", keyCode: 11, flags: .command)
    check(
      "⌘B key event bolds the selection",
      model().document.paragraphs[0].content.spans.contains { $0.style == .bold },
      detail: model().document.exportMarkdown())

    let from = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 0))
    let to = textView.layout.caretRect(TextPosition(paragraph: 4, offset: 0))
    drag(
      window, textView, from: CGPoint(x: from.minX + 1, y: from.midY),
      to: CGPoint(x: to.minX + 1, y: to.midY))
    check(
      "dragging selects across paragraphs",
      model().selection.map { $0.start.paragraph == 0 && $0.end.paragraph >= 3 } == true,
      detail: "\(String(describing: model().selection))")
    key(window, "\u{F701}", keyCode: 125, flags: [.shift, .function, .numericPad])
    check(
      "⇧↓ extends the selection",
      model().selection.map { $0.end.paragraph >= 4 } == true,
      detail: "\(String(describing: model().selection))")

    let long = String(repeating: "吾輩は猫である。名前はまだ無い。", count: 12)
    textView.load(markdown: long)
    pump()
    let first = textView.layout.caretRect(TextPosition(paragraph: 0, offset: 0))
    click(window, textView, CGPoint(x: first.minX + 1, y: first.midY))
    key(window, "\u{F703}", keyCode: 124, flags: [.command, .function, .numericPad])
    let lineEnd = textView.caretRect
    check(
      "⌘→ on a wrapped line keeps the caret on that line",
      abs(lineEnd.midY - first.midY) < 1 && lineEnd.minX > first.minX + 100,
      detail: "\(lineEnd) vs \(first)")
    keys(window, "X")
    let text = model().document.paragraphs[0].content.string
    let firstLine = textView.layout.layout(0).lineBounds(at: 0)
    let inserted = (text as NSString).range(of: "X").location
    check(
      "typing after ⌘→ inserts at the end of that visual line",
      inserted == firstLine.upperBound - 1 || inserted == firstLine.upperBound,
      detail: "X at \(inserted), first line \(firstLine)")

    if let pane = find(NSTextView.self, in: host) {
      textView.load(markdown: "# before")
      pump()
      window.makeFirstResponder(pane)
      pane.selectAll(nil)
      pane.insertText("# after\n- [ ] from pane", replacementRange: pane.selectedRange())
      pump()
      check(
        "editing the Markdown pane updates the editor",
        textView.model.document.paragraphs.map(\.content.string) == ["after", "from pane"],
        detail: textView.model.document.exportMarkdown())
    } else {
      check("editing the Markdown pane updates the editor", false, detail: "pane not found")
    }
    textView.load(markdown: "# before")
    textView.setMarkedText(
      "変換中", selectedRange: NSRange(location: 0, length: 3),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    textView.applyExternal(markdown: "# after\n\nExternal update")
    check("External Markdown replaces the draft during IME", !textView.hasMarkedText())
    textView.model.setCaret(TextPosition(paragraph: 0, offset: 5))
    type(textView, "!")
    textView.flushExport()
    check(
      "Typing after IME replacement preserves the external update",
      textView.lastExported == "# after!\n\nExternal update", detail: textView.lastExported)
    render(host, to: directory.appendingPathComponent("10-real-events.png"))

    let plainWindow = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 400), styleMask: [.titled],
      backing: .buffered, defer: false)
    let plainScroll = NSScrollView(frame: plainWindow.contentLayoutRect)
    let textView = NoteTextView(
      markdown: "1. 一\n3. 二\n   - 子\n9. 三\n\n検索対象 と 検索対象\n[旧リンク](https://old.example)")
    plainScroll.documentView = textView
    plainWindow.contentView = plainScroll
    plainWindow.makeFirstResponder(textView)
    textView.widthDidChange(plainScroll.contentView.bounds.width)
    let controller = NoteEditorController()
    controller.view = textView
    controller.findQuery = "検索対象"
    controller.find()
    let firstFind = controller.findStatus
    controller.find()
    check(
      "find through the controller walks matches",
      firstFind == "1 / 2" && controller.findStatus == "2 / 2",
      detail: "\(firstFind), \(controller.findStatus)")
    textView.model.setCaret(TextPosition(paragraph: 6, offset: 1))
    controller.requestLink()
    check(
      "⌘K on a link opens the sheet with its URL",
      controller.isLinkSheetPresented && controller.linkURL == "https://old.example",
      detail: "\(controller.isLinkSheetPresented) \(controller.linkURL)")
    controller.applyLink("https://new.example")
    textView.flushExport()
    check(
      "applying the link sheet rewrites the link",
      textView.lastExported.hasSuffix("[旧リンク](https://new.example)"),
      detail: textView.lastExported)
    check(
      "ordered lists display 1, 2, 3 while keeping the stored numbers",
      textView.model.displayNumbers()[3] == 3
        && textView.lastExported.hasPrefix("1. 一\n3. 二\n   - 子\n9. 三"),
      detail: textView.lastExported)
    render(plainScroll, to: directory.appendingPathComponent("11-commands.png"))
  }

  private static func click(
    _ window: NSWindow, _ view: NSView, _ point: CGPoint, count: Int = 1,
    flags: NSEvent.ModifierFlags = []
  ) {
    let location = view.convert(point, to: nil)
    let hit =
      window.contentView?.superview?.hitTest(location) ?? window.contentView?.hitTest(location)
    report.append(
      "click \(point) -> hit \(hit.map { $0.className } ?? "nil"), key window: \(window.isKeyWindow)"
    )
    for clickIndex in 1...count {
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        if let event = NSEvent.mouseEvent(
          with: type, location: location, modifierFlags: flags,
          timestamp: Live.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: nextEventNumber(), clickCount: clickIndex, pressure: 1)
        {
          window.sendEvent(event)
        }
      }
    }
  }

  private static func nextEventNumber() -> Int {
    eventCounter += 1
    return eventCounter
  }

  private static func drag(_ window: NSWindow, _ view: NSView, from: CGPoint, to: CGPoint) {
    let steps: [(NSEvent.EventType, CGPoint)] = [
      (.leftMouseDown, from),
      (.leftMouseDragged, CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)),
      (.leftMouseDragged, to), (.leftMouseUp, to),
    ]
    for (type, point) in steps {
      if let event = NSEvent.mouseEvent(
        with: type, location: view.convert(point, to: nil), modifierFlags: [],
        timestamp: Live.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: nextEventNumber(), clickCount: 1, pressure: 1)
      {
        window.sendEvent(event)
      }
    }
  }

  private static func keys(_ window: NSWindow, _ text: String) {
    let codes: [Character: UInt16] = [" ": 49, "o": 31, "k": 40, "X": 7]
    for character in text {
      let flags: NSEvent.ModifierFlags = character.isUppercase ? .shift : []
      key(window, String(character), keyCode: codes[character] ?? 0, flags: flags)
    }
  }

  private static func key(
    _ window: NSWindow, _ characters: String, keyCode: UInt16, flags: NSEvent.ModifierFlags
  ) {
    guard
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags,
        timestamp: Live.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, characters: characters,
        charactersIgnoringModifiers: flags.contains(.shift) ? characters : characters.lowercased(),
        isARepeat: false, keyCode: keyCode)
    else { return }
    if flags.contains(.command), window.performKeyEquivalent(with: event) { return }
    window.sendEvent(event)
  }

  private static func pump() {
    for _ in 0..<10 { RunLoop.main.run(until: Live.now().addingTimeInterval(0.05)) }
  }

  private static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
    if let match = view as? T { return match }
    for subview in view.subviews {
      if let match = find(type, in: subview) { return match }
    }
    return nil
  }

  private static func allTexts(in view: NSView) -> [String] {
    var result: [String] = []
    if let value = view.accessibilityValue() as? String { result.append(value) }
    for subview in view.subviews { result += allTexts(in: subview) }
    return result
  }

  private static func type(_ view: NoteTextView, _ text: String) {
    for character in text {
      view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
    }
  }

  private static func typeIME(
    _ view: NoteTextView, readings: [String], commit: String, prefix: String = ""
  ) {
    type(view, prefix)
    for reading in readings {
      let length = (reading as NSString).length
      view.setMarkedText(
        reading, selectedRange: NSRange(location: length, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    view.insertText(commit, replacementRange: NSRange(location: NSNotFound, length: 0))
  }

  private static func check(_ name: String, _ condition: Bool, detail: String = "") {
    if condition {
      report.append("PASS \(name)")
    } else {
      failures += 1
      report.append("FAIL \(name)\n\(detail)")
    }
  }

  private static func render(_ view: NSView, to url: URL) {
    view.layoutSubtreeIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    if let data = bitmap.representation(using: .png, properties: [:]) {
      do {
        try data.write(to: url)
      } catch {
        reportFailure("render \(url.lastPathComponent)", error)
      }
    }
  }
}
