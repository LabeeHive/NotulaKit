import AppKit
import NotulaKit
import NotulaKitAppKit
import NotulaMarkdownKit
import Observation

@MainActor
@Observable
final class NoteEditorController {
  var metrics = EditMetrics()
  var openMilliseconds = 0.0
  var activeStyles: Set<InlineStyle> = []
  var paragraphCount = 0
  var editedLines = 0
  var historyDepth = 0
  var canUndo = false
  var canRedo = false
  var worstMilliseconds = 0.0
  var isRoundTripMatching = true
  var findQuery = ""
  var findStatus = ""
  var findFocusToken = 0
  var isLinkSheetPresented = false
  var linkURL = ""
  @ObservationIgnored weak var view: NoteTextView?

  func toggle(_ style: InlineStyle) {
    view?.toggle(style)
    focus()
  }

  func setHeading(_ level: Int) {
    view?.setBlock { block in
      if case .heading(let current) = block.kind, current == level {
        return BlockStyle(kind: .paragraph, quote: block.quote)
      }
      return BlockStyle(kind: .heading(level: level), quote: block.quote)
    }
    focus()
  }

  func toggleList(ordered: Bool, task: Bool) {
    view?.setBlock { block in
      let target: BlockKind =
        ordered
        ? .ordered(number: 1, delimiter: 0x2E, task: task ? .open : nil)
        : .bullet(marker: 0x2D, task: task ? .open : nil)
      let isSame: Bool
      switch (block.kind, ordered) {
      case (.ordered(_, _, let mark), true), (.bullet(_, let mark), false):
        isSame = (mark != nil) == task
      default:
        isSame = false
      }
      if isSame { return BlockStyle(kind: .paragraph, quote: block.quote) }
      return BlockStyle(kind: target, depth: block.depth, quote: block.quote)
    }
    focus()
  }

  func insertTable() {
    view?.insertTable()
    focus()
  }

  func setAlert(_ kind: AlertKind) {
    view?.setAlert(kind)
    focus()
  }

  func toggleQuote() {
    view?.setBlock { block in
      BlockStyle(kind: block.kind, depth: block.depth, quote: block.quote > 0 ? 0 : 1)
    }
    focus()
  }

  func indent(_ delta: Int) {
    view?.doCommand(
      by: delta > 0
        ? #selector(NSResponder.insertTab(_:)) : #selector(NSResponder.insertBacktab(_:)))
    focus()
  }

  func undo() {
    view?.undo(nil)
    focus()
  }

  func redo() {
    view?.redo(nil)
    focus()
  }

  func requestFind() { findFocusToken += 1 }

  func find(backwards: Bool = false) {
    guard let view, !findQuery.isEmpty else {
      findStatus = ""
      return
    }
    let total = view.model.matches(of: findQuery).count
    if view.find(findQuery, backwards: backwards) {
      let range = view.model.selection
      let index =
        view.model.matches(of: findQuery).firstIndex {
          $0.start == range?.start && $0.end == range?.end
        } ?? 0
      findStatus = "\(index + 1) / \(total)"
    } else {
      findStatus = "Not found"
    }
  }

  func requestLink() {
    guard let view else { return }
    let clipboard = NSPasteboard.general.string(forType: .string) ?? ""
    let looksLikeURL = clipboard.hasPrefix("http://") || clipboard.hasPrefix("https://")
    linkURL = view.model.selectedLinkURL ?? (looksLikeURL ? clipboard : "")
    if view.model.selection == nil {
      let caret = view.model.caret
      let content = view.model.document.paragraphs[caret.paragraph].content
      let linkRange = content.spans.first { span in
        if case .link = span.style {
          return span.range.contains(caret.offset)
            || (caret.offset > 0 && span.range.contains(caret.offset - 1))
        }
        return false
      }?.range
      let range = linkRange ?? view.model.wordRange(at: caret)
      guard !range.isEmpty else { return }
      view.model.select(
        anchor: TextPosition(paragraph: caret.paragraph, offset: range.lowerBound),
        head: TextPosition(paragraph: caret.paragraph, offset: range.upperBound))
    }
    isLinkSheetPresented = true
  }

  func applyLink(_ url: String?) {
    guard let view else { return }
    view.setLink(url)
    isLinkSheetPresented = false
    focus()
  }

  func refresh() {
    guard let view else { return }
    let model = view.model
    activeStyles = model.activeStyles
    paragraphCount = model.document.count
    editedLines = model.document.paragraphs.filter { $0.content.original == nil }.count
    historyDepth = model.history.depth
    canUndo = model.history.canUndo
    canRedo = model.history.canRedo
  }

  func exported(_ markdown: String) {
    guard let view else { return }
    isRoundTripMatching =
      MarkdownCodec.importMarkdown(markdown, attachmentAdapters: view.attachmentAdapters).lines
      == view.model.document.contents
    refresh()
  }

  func record(_ value: EditMetrics) {
    metrics = value
    worstMilliseconds = max(worstMilliseconds, value.modelMilliseconds + value.layoutMilliseconds)
  }

  func resetMetrics() {
    worstMilliseconds = 0
    isRoundTripMatching = true
    findStatus = ""
  }

  func focus() {
    guard let view else { return }
    view.window?.makeFirstResponder(view)
  }
}
