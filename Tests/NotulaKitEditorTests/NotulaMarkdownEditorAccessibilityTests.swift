#if os(macOS)
  import AppKit
  import Foundation
  import NotulaKit
  import NotulaKitEditor
  import NotulaMarkdownKit
  import Observation
  import SwiftUI
  import Testing

  @testable import NotulaKitAppKit

  @MainActor
  @Observable
  private final class AccessibilityHostState {
    var markdown: String
    let session: NotulaEditorSession

    init(markdown: String, documentID: UUID) {
      self.markdown = markdown
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct AccessibilityHostView: View {
    @Bindable var state: AccessibilityHostState
    var attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []

    var body: some View {
      NotulaMarkdownEditor(
        markdown: Binding(
          get: { state.markdown },
          set: { state.markdown = $0 }
        ),
        accessibilityLabel: "Accessibility Editor"
      )
      .attachmentAdapters(attachmentAdapters)
      .editorSession(state.session)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorAccessibilityTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x01))

    @Test func editor_EditingUnwrappedParagraphs_UpdatesAccessibilityLinesAndRanges() throws {
      // Arrange
      let state = AccessibilityHostState(markdown: "alpha\nbeta\ngamma", documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting))
      let textClient = try #require(editorView as? NSTextInputClient)
      host.window.makeFirstResponder(editorView)

      // Act
      let initialLine0 = editorView.accessibilityRange(forLine: 0)
      let initialLine1 = editorView.accessibilityRange(forLine: 1)
      let initialLine2 = editorView.accessibilityRange(forLine: 2)
      let initialLineOfGamma = editorView.accessibilityLine(for: 11)
      editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      textClient.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
      let afterInsertLine0 = editorView.accessibilityRange(forLine: 0)
      let afterInsertLine2 = editorView.accessibilityRange(forLine: 2)
      let insertionLineAfterTyping = editorView.accessibilityInsertionPointLineNumber()
      editorView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      let insertionLineAfterNewline = editorView.accessibilityInsertionPointLineNumber()
      let lineCountAfterNewline = editorView.accessibilityLine(for: 17)
      editorView.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
      let insertionLineAfterDelete = editorView.accessibilityInsertionPointLineNumber()
      let finalLine2 = editorView.accessibilityRange(forLine: 2)

      // Assert
      #expect(initialLine0 == NSRange(location: 0, length: 6))
      #expect(initialLine1 == NSRange(location: 6, length: 5))
      #expect(initialLine2 == NSRange(location: 11, length: 5))
      #expect(initialLineOfGamma == 2)
      #expect(afterInsertLine0 == NSRange(location: 0, length: 7))
      #expect(afterInsertLine2 == NSRange(location: 12, length: 5))
      #expect(insertionLineAfterTyping == 0)
      #expect(insertionLineAfterNewline == 1)
      #expect(lineCountAfterNewline == 3)
      #expect(insertionLineAfterDelete == 0)
      #expect(finalLine2 == NSRange(location: 12, length: 5))
    }

    @Test func editor_WrappingParagraphAndChangingWidth_UpdatesAccessibilityLineNumbers() {
      // Arrange
      let longParagraph = String(repeating: "word ", count: 24).trimmingCharacters(in: .whitespaces)
      let markdown = "\(longParagraph)\ntail"
      let state = AccessibilityHostState(markdown: markdown, documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 180)
      defer { host.window.orderOut(nil) }
      let editorView = findEditorView(in: host.hosting)
      let tailStart = (longParagraph as NSString).length + 1

      // Act
      let narrowTailLine = editorView?.accessibilityLine(for: tailStart) ?? -1
      let narrowFirstRange = editorView?.accessibilityRange(forLine: 0)
      let narrowSecondRange = editorView?.accessibilityRange(forLine: 1)
      host.window.setContentSize(NSSize(width: 960, height: 320))
      host.hosting.frame = NSRect(x: 0, y: 0, width: 960, height: 320)
      pump(host.hosting)
      let wideTailLine = editorView?.accessibilityLine(for: tailStart) ?? -1
      let wideFirstRange = editorView?.accessibilityRange(forLine: 0)
      let wideTailRange = editorView?.accessibilityRange(forLine: wideTailLine)

      // Assert
      #expect(editorView != nil)
      #expect(narrowTailLine >= 2)
      #expect(narrowFirstRange?.location == 0)
      #expect((narrowFirstRange?.length ?? 0) > 0)
      #expect(narrowSecondRange?.location == narrowFirstRange?.length)
      #expect(wideTailLine < narrowTailLine)
      #expect(wideFirstRange == NSRange(location: 0, length: tailStart))
      #expect(wideTailRange == NSRange(location: tailStart, length: 4))
    }

    @Test func editor_ComposingMarkedText_UpdatesAccessibilityLineRangesAndInsertionLine() throws {
      // Arrange
      let state = AccessibilityHostState(markdown: "abc\ndef", documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting))
      let textClient = try #require(editorView as? NSTextInputClient)
      host.window.makeFirstResponder(editorView)
      editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))

      // Act
      let line1BeforeMarked = editorView.accessibilityRange(forLine: 1)
      textClient.setMarkedText(
        "へんかん",
        selectedRange: NSRange(location: 4, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let line0DuringMarked = editorView.accessibilityRange(forLine: 0)
      let line1DuringMarked = editorView.accessibilityRange(forLine: 1)
      let caretLineDuringMarked = editorView.accessibilityInsertionPointLineNumber()
      textClient.insertText("変換", replacementRange: NSRange(location: NSNotFound, length: 0))
      let line0AfterCommit = editorView.accessibilityRange(forLine: 0)
      let line1AfterCommit = editorView.accessibilityRange(forLine: 1)

      // Assert
      #expect(line1BeforeMarked == NSRange(location: 4, length: 3))
      #expect(line0DuringMarked == NSRange(location: 0, length: 8))
      #expect(line1DuringMarked == NSRange(location: 8, length: 3))
      #expect(caretLineDuringMarked == 0)
      #expect(line0AfterCommit == NSRange(location: 0, length: 6))
      #expect(line1AfterCommit == NSRange(location: 6, length: 3))
    }

    @Test func editor_TypingInLargeDocument_ReusesCachedParagraphLineStarts() throws {
      // Arrange
      let paragraphCount = 600
      let lines = (0..<paragraphCount).map { String(format: "line-%04d", $0) }
      let markdown = lines.joined(separator: "\n")
      let state = AccessibilityHostState(markdown: markdown, documentID: Self.docID)
      let host = mount(
        AccessibilityHostView(state: state, attachmentAdapters: [GFMAttachmentSyntaxAdapter()]),
        width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting))
      let textClient = try #require(editorView as? NSTextInputClient)
      let layout = try #require(extractLayout(from: editorView))
      host.window.makeFirstResponder(editorView)
      let lastLineStartBeforeEdit = (paragraphCount - 1) * 10
      let initialLastLine = editorView.accessibilityLine(for: lastLineStartBeforeEdit)

      // Act
      editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      textClient.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
      let rebuiltBeforeAX = layout.lastRebuilt
      let lastLineAfterEdit = editorView.accessibilityLine(for: lastLineStartBeforeEdit + 1)
      let lastRangeAfterEdit = editorView.accessibilityRange(forLine: paragraphCount - 1)
      let rebuiltAfterAX = layout.lastRebuilt
      let liveCountAfterAX = layout.liveLayoutCount

      // Assert
      #expect(initialLastLine == paragraphCount - 1)
      #expect(lastLineAfterEdit == paragraphCount - 1)
      #expect(lastRangeAfterEdit == NSRange(location: lastLineStartBeforeEdit + 1, length: 9))
      #expect(rebuiltAfterAX - rebuiltBeforeAX <= 2)
      #expect(liveCountAfterAX <= NoteLayout.liveLimit)
    }

    @Test
    func editor_MultiParagraphMarkedTextWithTrailingLink_ReturnsValidAccessibilityAttributedString()
      throws
    {
      // Arrange
      let state = AccessibilityHostState(
        markdown: "Hello\nWorld\na https://example.com",
        documentID: Self.docID
      )
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      editorView.model.select(
        anchor: TextPosition(paragraph: 0, offset: 3),
        head: TextPosition(paragraph: 1, offset: 0)
      )
      editorView.setMarkedText(
        "あ",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )

      // Act
      let attributed = try #require(
        editorView.accessibilityAttributedString(
          for: NSRange(location: 0, length: editorView.model.linearLength)
        )
      )
      var linkRange = NSRange(location: NSNotFound, length: 0)
      let link =
        attributed.length > 12
        ? attributed.attribute(.link, at: 12, effectiveRange: &linkRange) as? URL
        : nil

      // Assert
      #expect(attributed.string == "HelあWorld\na https://example.com")
      #expect(link == URL(string: "https://example.com"))
      #expect(linkRange == NSRange(location: 12, length: 19))
    }

    @Test func editor_HeadingFormattingAndListMetadata_ExposesAccessibilityAttributes() throws {
      // Arrange
      let markdown = """
        # Title
        **bold** *italic* ~~gone~~ `code` [site](https://example.com)
        - alpha
        - beta
        """
      let state = AccessibilityHostState(markdown: markdown, documentID: Self.docID)
      let host = mount(
        AccessibilityHostView(state: state, attachmentAdapters: [GFMAttachmentSyntaxAdapter()]),
        width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      let fullRange = NSRange(location: 0, length: editorView.model.linearLength)

      // Act
      let attributed = try #require(editorView.accessibilityAttributedString(for: fullRange))
      let headingFont =
        attributed.attribute(.accessibilityFont, at: 0, effectiveRange: nil)
        as? [NSAccessibility.FontAttributeKey: Any]
      let bodyFont =
        attributed.attribute(.accessibilityFont, at: 6, effectiveRange: nil)
        as? [NSAccessibility.FontAttributeKey: Any]
      let strikeValue =
        attributed.attribute(.accessibilityStrikethrough, at: 18, effectiveRange: nil) as? NSNumber
      let underlineValue =
        attributed.attribute(.accessibilityUnderline, at: 28, effectiveRange: nil) as? NSNumber
      let listStart = editorView.model.linearStart(of: 2)
      let secondListStart = editorView.model.linearStart(of: 3)
      let firstPrefix =
        attributed.attribute(.accessibilityListItemPrefix, at: listStart, effectiveRange: nil)
        as? NSAttributedString
      let firstIndex =
        attributed.attribute(.accessibilityListItemIndex, at: listStart, effectiveRange: nil)
        as? NSNumber
      let firstLevel =
        attributed.attribute(.accessibilityListItemLevel, at: listStart, effectiveRange: nil)
        as? NSNumber
      let secondIndex =
        attributed.attribute(.accessibilityListItemIndex, at: secondListStart, effectiveRange: nil)
        as? NSNumber

      // Assert
      let headingSize = (headingFont?[.fontSize] as? NSNumber)?.doubleValue ?? 0
      let bodySize = (bodyFont?[.fontSize] as? NSNumber)?.doubleValue ?? 0
      #expect(headingFont?[.fontName] is String)
      #expect(headingSize > bodySize)
      #expect(strikeValue?.boolValue == true)
      #expect(underlineValue?.intValue == NSUnderlineStyle.single.rawValue)
      #expect(firstPrefix?.string == "•")
      #expect(firstIndex?.intValue == 0)
      #expect(firstLevel?.intValue == 0)
      #expect(secondIndex?.intValue == 1)
      if #available(macOS 26.0, *) {
        let headingBold =
          attributed.attribute(.accessibilityFontBoldAttribute, at: 0, effectiveRange: nil)
          as? NSNumber
        let italicAttr =
          attributed.attribute(.accessibilityFontItalicAttribute, at: 11, effectiveRange: nil)
          as? NSNumber
        #expect(headingBold?.boolValue == true)
        #expect(italicAttr?.boolValue == true)
      }
    }

    @Test func editor_MisspelledAnnotationAndAttachment_ExposesAccessibilityAttributes() throws {
      // Arrange
      let state = AccessibilityHostState(markdown: "hello wrng world", documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      editorView.annotations.set(
        [
          NSAttributedString.Key.spellingState.rawValue: String(
            NSAttributedString.SpellingState.spelling.rawValue)
        ],
        in: 6..<10,
        model: editorView.model
      )

      // Act
      let attributed = try #require(
        editorView.accessibilityAttributedString(
          for: NSRange(location: 0, length: editorView.model.linearLength)
        )
      )
      let misspelled =
        attributed.attribute(.accessibilityMisspelled, at: 6, effectiveRange: nil) as? NSNumber
      let markedMisspelled =
        attributed.attribute(.accessibilityMarkedMisspelled, at: 6, effectiveRange: nil)
        as? NSNumber
      let clean =
        attributed.attribute(.accessibilityMisspelled, at: 0, effectiveRange: nil) as? NSNumber

      // Assert
      #expect(misspelled?.boolValue == true)
      #expect(markedMisspelled?.boolValue == true)
      #expect(clean == nil)
    }

    @Test func editor_AttachmentParagraph_ExposesAccessibilityAttachmentElement() throws {
      // Arrange
      let state = AccessibilityHostState(
        markdown: "![Logo](logo.png)\nAfter", documentID: Self.docID)
      let host = mount(
        AccessibilityHostView(state: state, attachmentAdapters: [GFMAttachmentSyntaxAdapter()]),
        width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)

      // Act
      let attributed = try #require(
        editorView.accessibilityAttributedString(
          for: NSRange(location: 0, length: editorView.model.linearLength)
        )
      )
      let attachment =
        attributed.attribute(.accessibilityAttachment, at: 0, effectiveRange: nil)
        as? NSAccessibilityElement

      // Assert
      #expect(attachment?.accessibilityRole() == .image)
      #expect(attachment?.accessibilityLabel() == "Logo")
      #expect(attachment?.accessibilityIdentifier() == "logo.png")
    }

    @Test func editor_CustomRotors_NavigatesHeadingsLinksTasksTablesAndImages() throws {
      // Arrange
      let markdown = """
        # Intro
        See [Docs](https://example.com)
        - [ ] Todo one
        - [x] Done two
        | A | B |
        | --- | --- |
        | 1 | 2 |

        ![Banner](banner.png)
        """
      let state = AccessibilityHostState(markdown: markdown, documentID: Self.docID)
      let host = mount(
        AccessibilityHostView(state: state, attachmentAdapters: [GFMAttachmentSyntaxAdapter()]),
        width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)

      // Act
      let rotors = editorView.accessibilityCustomRotors()
      let headingRotor = try #require(rotors.first { $0.type == .heading })
      let linkRotor = try #require(rotors.first { $0.type == .link })
      let taskRotor = try #require(rotors.first { $0.type == .custom && $0.label == "Tasks" })
      let tableRotor = try #require(rotors.first { $0.type == .table })
      let imageRotor = try #require(rotors.first { $0.type == .image })

      let firstHeading = headingRotor.itemSearchDelegate?.rotor(
        headingRotor, resultFor: makeRotorSearch(direction: .next))
      let firstLink = linkRotor.itemSearchDelegate?.rotor(
        linkRotor, resultFor: makeRotorSearch(direction: .next))
      let firstTask = taskRotor.itemSearchDelegate?.rotor(
        taskRotor, resultFor: makeRotorSearch(direction: .next))
      let secondTask = taskRotor.itemSearchDelegate?.rotor(
        taskRotor, resultFor: makeRotorSearch(direction: .next, current: firstTask))
      let firstTable = tableRotor.itemSearchDelegate?.rotor(
        tableRotor, resultFor: makeRotorSearch(direction: .next))
      let firstImage = imageRotor.itemSearchDelegate?.rotor(
        imageRotor, resultFor: makeRotorSearch(direction: .next))

      // Assert
      #expect(firstHeading?.customLabel == "Intro")
      #expect(firstLink?.customLabel == "Docs")
      #expect(firstTask?.customLabel == "Todo one")
      #expect(secondTask?.customLabel == "Done two")
      #expect(firstTable?.customLabel == "A | B")
      #expect(firstImage?.customLabel == "Banner")
    }

    @Test func editor_TaskCustomAction_TogglesTaskAndRespectsReadOnly() throws {
      // Arrange
      let state = AccessibilityHostState(markdown: "- [ ] Write tests", documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      editorView.model.setCaret(TextPosition(paragraph: 0, offset: 0))

      // Act
      let editableActions = editorView.accessibilityCustomActions() ?? []
      let toggleAction = try #require(
        editableActions.first { $0.name == "Mark Task Complete" }
      )
      let didToggle = invokeCustomAction(toggleAction)
      let taskAfterToggle = editorView.model.document.paragraphs[0].content.block.kind.task
      let actionsAfterToggle = editorView.accessibilityCustomActions() ?? []
      editorView.isReadOnly = true
      let readOnlyActions = editorView.accessibilityCustomActions() ?? []

      // Assert
      #expect(didToggle)
      #expect(taskAfterToggle == .done)
      #expect(actionsAfterToggle.contains { $0.name == "Mark Task Incomplete" })
      #expect(!readOnlyActions.contains { $0.name.contains("Task") })
    }

    @Test func editor_LocalizedTasksRotorAndOverflowRange_WorksSafely() throws {
      // Arrange
      let state = AccessibilityHostState(
        markdown: "- [ ] First task\n- [x] Second task", documentID: Self.docID)
      let host = mount(AccessibilityHostView(state: state), width: 480)
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      editorView.localization = .custom { key, _ in
        key == "editor.accessibility.rotor.tasks" ? "タスク" : nil
      }

      // Act
      let rotors = editorView.accessibilityCustomRotors()
      let taskRotor = try #require(rotors.first { $0.type == .custom && $0.label == "タスク" })
      let first = taskRotor.itemSearchDelegate?.rotor(
        taskRotor, resultFor: makeRotorSearch(direction: .next))
      let overflowCurrent = NSAccessibilityCustomRotor.ItemResult(targetElement: editorView)
      overflowCurrent.targetRange = NSRange(location: Int.max - 1, length: 100)
      let afterOverflow = taskRotor.itemSearchDelegate?.rotor(
        taskRotor, resultFor: makeRotorSearch(direction: .next, current: overflowCurrent))

      // Assert
      #expect(first?.customLabel == "First task")
      #expect(afterOverflow?.customLabel == "First task")
    }

    private func makeRotorSearch(
      direction: NSAccessibilityCustomRotor.SearchDirection,
      current: NSAccessibilityCustomRotor.ItemResult? = nil,
      filter: String = ""
    ) -> NSAccessibilityCustomRotor.SearchParameters {
      let parameters = NSAccessibilityCustomRotor.SearchParameters()
      parameters.searchDirection = direction
      parameters.currentItem = current
      parameters.filterString = filter
      return parameters
    }

    private func invokeCustomAction(_ action: NSAccessibilityCustomAction) -> Bool {
      if let handler = action.handler {
        return handler()
      }
      guard let target = action.target as? NSObject, let selector = action.selector,
        let imp = target.method(for: selector)
      else { return false }
      typealias Function = @convention(c) (AnyObject, Selector) -> Bool
      let function = unsafeBitCast(imp, to: Function.self)
      return function(target, selector)
    }

    private func mount<V: View>(_ view: V, width: CGFloat) -> (
      window: NSWindow, hosting: NSHostingView<V>
    ) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: width, height: 320)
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

    private func extractLayout(from editorView: NSView) -> NoteLayout? {
      for child in Mirror(reflecting: editorView).children where child.label == "layout" {
        if let layout = child.value as? NoteLayout {
          return layout
        }
      }
      return nil
    }
  }
#endif
