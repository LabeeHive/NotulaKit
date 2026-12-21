#if os(macOS)
  import AppKit
  import Foundation
  import NotulaKit
  import NotulaKitEditor
  import Observation
  import SwiftUI
  import Testing

  @testable import NotulaKitAppKit

  @MainActor
  @Observable
  private final class ClipboardHostState {
    var markdown: String
    let session: NotulaEditorSession

    init(markdown: String, documentID: UUID) {
      self.markdown = markdown
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct ClipboardHostView: View {
    @Bindable var state: ClipboardHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Clipboard Editor"
      )
      .editorSession(state.session)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorClipboardTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x05, 0x01))
    private static let markdownType = NSPasteboard.PasteboardType("jp.labee.NotulaKit.markdown")

    @Test func editor_CopyAndCutRichSelection_WritesPlainTextAndRestoresMarkdownOnPaste() throws {
      // Arrange
      let initial =
        "前**太字***斜体*~~取消~~==強調==[資料](https://example.org)😀🎉\n次段落**後半**"
      let state = ClipboardHostState(markdown: initial, documentID: Self.docID)
      let host = mount(ClipboardHostView(state: state))
      defer { host.window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      editorView.pasteboard = pasteboard

      // Act
      editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      editorView.doCommand(by: #selector(NSResponder.moveRight(_:)))
      for _ in 0..<10 {
        editorView.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
      }
      editorView.perform(#selector(NSText.copy(_:)), with: nil)
      let partialPlain = pasteboard.string(forType: .string)
      let partialMarkdown = pasteboard.string(forType: Self.markdownType)

      editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      editorView.doCommand(by: #selector(NSResponder.moveRight(_:)))
      editorView.doCommand(by: #selector(NSResponder.moveToEndOfDocumentAndModifySelection(_:)))
      editorView.perform(#selector(NSText.copy(_:)), with: nil)
      let crossParagraphPlain = pasteboard.string(forType: .string)
      let crossParagraphMarkdown = pasteboard.string(forType: Self.markdownType)

      editorView.doCommand(by: #selector(NSResponder.moveToEndOfDocument(_:)))
      editorView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      editorView.perform(#selector(NSText.paste(_:)), with: nil)
      let markdownAfterRichPaste = state.markdown

      state.markdown = "先頭**絵文字😀🎉**末尾"
      pump(host.hosting)
      editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      for _ in 0..<2 {
        editorView.doCommand(by: #selector(NSResponder.moveRight(_:)))
      }
      for _ in 0..<5 {
        editorView.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
      }
      editorView.perform(#selector(NSText.cut(_:)), with: nil)
      let cutPlain = pasteboard.string(forType: .string)
      let cutMarkdown = pasteboard.string(forType: Self.markdownType)
      let markdownAfterCut = state.markdown
      editorView.perform(#selector(NSText.paste(_:)), with: nil)
      let markdownAfterCutPaste = state.markdown

      // Assert
      #expect(partialPlain == "太字斜体取消強調資料")
      #expect(partialMarkdown?.contains("**太字**") == true)
      #expect(partialMarkdown?.contains("[資料](https://example.org)") == true)
      #expect(crossParagraphPlain == "太字斜体取消強調資料😀🎉\n次段落後半")
      #expect(crossParagraphMarkdown?.contains("**後半**") == true)
      #expect(markdownAfterRichPaste.contains("[資料](https://example.org)"))
      #expect(markdownAfterRichPaste.hasSuffix("\n次段落**後半**"))
      #expect(cutPlain == "絵文字😀🎉")
      #expect(cutMarkdown == "**絵文字😀🎉**")
      #expect(markdownAfterCut == "先頭末尾")
      #expect(markdownAfterCutPaste == "先頭**絵文字😀🎉**末尾")
    }

    @Test func editor_PasteAsPlainText_PreservesMarkdownTriggersAndRevertsInSingleUndo() throws {
      // Arrange
      let samples = [
        "# ",
        "- ",
        "1. ",
        "**太字** ",
        "[資料](https://example.org)",
      ]
      let state = ClipboardHostState(markdown: "", documentID: Self.docID)
      let host = mount(ClipboardHostView(state: state))
      defer { host.window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      editorView.pasteboard = pasteboard
      var pastedPlainTexts: [String] = []
      var pastedHeadingCounts: [Int] = []
      var pastedLinkURLs: [String?] = []
      var pastedActiveStyles: [Set<InlineStyle>?] = []
      var markdownsAfterUndo: [String] = []

      // Act
      for sample in samples {
        state.markdown = ""
        pump(host.hosting)
        pasteboard.clearContents()
        pasteboard.setString(sample, forType: .string)
        editorView.perform(NSSelectorFromString("pasteAsPlainText:"), with: nil)
        editorView.selectAll(nil)
        pastedPlainTexts.append(editorView.accessibilitySelectedText() ?? "")
        pastedHeadingCounts.append(state.session.outline.headings().count)
        pastedLinkURLs.append(state.session.selection?.selectedLinkURL)
        pastedActiveStyles.append(state.session.selection?.activeStyles)
        editorView.perform(NSSelectorFromString("undo:"), with: nil)
        markdownsAfterUndo.append(state.markdown)
      }

      // Assert
      #expect(pastedPlainTexts == samples)
      #expect(pastedHeadingCounts == Array(repeating: 0, count: samples.count))
      #expect(pastedLinkURLs == Array(repeating: nil, count: samples.count))
      #expect(pastedActiveStyles == Array(repeating: Set<InlineStyle>(), count: samples.count))
      #expect(markdownsAfterUndo == Array(repeating: "", count: samples.count))
    }

    @Test
    func editor_CutWithEmptyAndValidSelection_PreservesClipboardWhenEmptyAndCutsSelectedText()
      throws
    {
      // Arrange
      let initial = "Alpha\nBeta"
      let state = ClipboardHostState(markdown: initial, documentID: Self.docID)
      let host = mount(ClipboardHostView(state: state))
      defer { host.window.orderOut(nil) }
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      pasteboard.clearContents()
      pasteboard.setString("EXISTING", forType: .string)
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      editorView.pasteboard = pasteboard

      // Act
      editorView.perform(#selector(NSText.cut(_:)), with: nil)
      let clipboardAfterEmptyCut = pasteboard.string(forType: .string)
      let markdownAfterEmptyCut = state.markdown

      editorView.model.select(
        anchor: TextPosition(paragraph: 0, offset: 0),
        head: TextPosition(paragraph: 0, offset: 5)
      )
      editorView.perform(#selector(NSText.cut(_:)), with: nil)
      let clipboardPlainAfterCut = pasteboard.string(forType: .string)
      let clipboardMarkdownAfterCut = pasteboard.string(forType: Self.markdownType)
      let textAfterCut = editorView.model.plainText()
      editorView.perform(NSSelectorFromString("undo:"), with: nil)
      let textAfterUndo = editorView.model.plainText()

      // Assert
      #expect(clipboardAfterEmptyCut == "EXISTING")
      #expect(markdownAfterEmptyCut == initial)
      #expect(clipboardPlainAfterCut == "Alpha")
      #expect(clipboardMarkdownAfterCut == "Alpha")
      #expect(textAfterCut == "\nBeta")
      #expect(textAfterUndo == initial)
    }

    private func mount<V: View>(_ view: V) -> (window: NSWindow, hosting: NSHostingView<V>) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
      let window = NSWindow(
        contentRect: hosting.frame,
        styleMask: [.titled, .resizable],
        backing: .buffered,
        defer: false
      )
      window.contentView = hosting
      window.layoutIfNeeded()
      pump(hosting)
      return (window, hosting)
    }

    private func pump(_ view: NSView) {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      view.layoutSubtreeIfNeeded()
    }

    private func findEditorView(in root: NSView) -> NSView? {
      if let scrollView = root as? NSScrollView, let doc = scrollView.documentView {
        return doc
      }
      for subview in root.subviews {
        if let found = findEditorView(in: subview) {
          return found
        }
      }
      return nil
    }
  }
#endif
