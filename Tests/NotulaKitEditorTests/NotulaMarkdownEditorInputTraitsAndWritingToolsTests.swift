#if os(macOS)
  import AppKit
  import Foundation
  import NotulaKit
  import NotulaKitEditor
  import SwiftUI
  import Testing

  @testable import NotulaKitAppKit

  @MainActor
  struct NotulaMarkdownEditorInputTraitsAndWritingToolsTests {
    @Test func applyInputTraits_DefaultTraits_MapsAutomaticToPlatformDefault() {
      // Arrange
      let view = NoteTextView(markdown: "Hello world")

      // Act
      view.applyInputTraits(.default)

      // Assert
      #expect(view.spellCheckingType == .default)
      #expect(view.grammarCheckingType == .default)
      #expect(view.autocorrectionType == .default)
      #expect(view.smartQuotesType == .no)
      #expect(view.smartDashesType == .no)
      #expect(view.smartInsertDeleteType == .no)
      #expect(view.textReplacementType == .no)
      #expect(view.inlinePredictionType == .no)
    }

    @Test func applyInputTraits_AutomaticValues_MapsEveryTraitToDefault() {
      // Arrange
      let view = NoteTextView(markdown: "Hello")
      let traits = EditorInputTraits(
        spellChecking: .automatic,
        grammarChecking: .automatic,
        autocorrection: .automatic,
        smartQuotes: .automatic,
        smartDashes: .automatic,
        smartInsertDelete: .automatic,
        textReplacement: .automatic,
        inlinePrediction: .automatic
      )

      // Act
      view.applyInputTraits(traits)

      // Assert
      #expect(view.spellCheckingType == .default)
      #expect(view.grammarCheckingType == .default)
      #expect(view.autocorrectionType == .default)
      #expect(view.smartQuotesType == .default)
      #expect(view.smartDashesType == .default)
      #expect(view.smartInsertDeleteType == .default)
      #expect(view.textReplacementType == .default)
      #expect(view.inlinePredictionType == .default)
    }

    @Test func swiftUIModifier_EditorInputTraits_PropagatesToNoteTextView() throws {
      // Arrange
      let customTraits = EditorInputTraits(
        spellChecking: .disabled,
        grammarChecking: .disabled,
        autocorrection: .enabled,
        smartQuotes: .enabled,
        smartDashes: .enabled,
        smartInsertDelete: .enabled,
        textReplacement: .enabled,
        inlinePrediction: .enabled
      )
      let view = NotulaMarkdownEditor(markdown: .constant("Hello"), accessibilityLabel: "Traits")
        .editorInputTraits(customTraits)
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 200)
      let window = NSWindow(
        contentRect: hosting.frame,
        styleMask: [.titled],
        backing: .buffered,
        defer: false
      )
      defer { window.orderOut(nil) }
      window.contentView = hosting
      window.layoutIfNeeded()
      hosting.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
      hosting.layoutSubtreeIfNeeded()

      // Act
      let editorView = try #require(findNoteTextView(in: hosting))

      // Assert
      #expect(editorView.inputTraits == customTraits)
      #expect(editorView.spellCheckingType == .no)
      #expect(editorView.autocorrectionType == .yes)
      #expect(editorView.smartQuotesType == .yes)
      #expect(editorView.smartDashesType == .yes)
      #expect(editorView.inlinePredictionType == .yes)
    }

    @Test func applyInputTraits_CustomTraits_UpdatesAllTraitPropertiesAndCheckingAnnotations() {
      // Arrange
      let view = NoteTextView(markdown: "Helo world")
      view.applyInputTraits(
        EditorInputTraits(spellChecking: .enabled, grammarChecking: .enabled))
      view.annotations.set(["state": "1"], in: 0..<4, model: view.model)

      // Act
      view.applyInputTraits(
        EditorInputTraits(
          spellChecking: .enabled,
          grammarChecking: .enabled,
          autocorrection: .enabled,
          smartQuotes: .enabled,
          smartDashes: .enabled,
          smartInsertDelete: .enabled,
          textReplacement: .enabled,
          inlinePrediction: .enabled
        )
      )
      let enabledSpell = view.spellCheckingType
      let enabledGrammar = view.grammarCheckingType
      let enabledAutocorrection = view.autocorrectionType
      let enabledQuotes = view.smartQuotesType
      let enabledDashes = view.smartDashesType
      let enabledInsertDelete = view.smartInsertDeleteType
      let enabledReplacement = view.textReplacementType
      let enabledPrediction = view.inlinePredictionType
      let runsAfterUnrelatedChange = view.annotations.runs(paragraph: 0, model: view.model)

      view.applyInputTraits(EditorInputTraits(spellChecking: .disabled, grammarChecking: .disabled))
      let runsAfterDisablingChecking = view.annotations.runs(paragraph: 0, model: view.model)

      // Assert
      #expect(enabledSpell == .yes)
      #expect(enabledGrammar == .yes)
      #expect(enabledAutocorrection == .yes)
      #expect(enabledQuotes == .yes)
      #expect(enabledDashes == .yes)
      #expect(enabledInsertDelete == .yes)
      #expect(enabledReplacement == .yes)
      #expect(enabledPrediction == .yes)
      #expect(!runsAfterUnrelatedChange.isEmpty)
      #expect(view.spellCheckingType == .no)
      #expect(view.grammarCheckingType == .no)
      #expect(runsAfterDisablingChecking.isEmpty)
    }

    @Test func makeWritingToolsAttributedString_InlineStyles_PreservesAttributes() throws {
      // Arrange
      let markdown =
        "Start **bold** *italic* ***both*** ~~strike~~ `code` [site](https://example.com)"
      let view = NoteTextView(markdown: markdown)
      let span = 0..<view.model.linearLength

      // Act
      let attributed = view.makeWritingToolsAttributedString(for: span)
      let text = attributed.string as NSString
      let boldFont = try #require(
        attributed.attribute(.font, at: text.range(of: "bold").location, effectiveRange: nil)
          as? NSFont)
      let italicFont = try #require(
        attributed.attribute(.font, at: text.range(of: "italic").location, effectiveRange: nil)
          as? NSFont)
      let bothFont = try #require(
        attributed.attribute(.font, at: text.range(of: "both").location, effectiveRange: nil)
          as? NSFont)
      let strikeValue =
        attributed.attribute(
          .strikethroughStyle, at: text.range(of: "strike").location, effectiveRange: nil) as? Int
      let codeFont = try #require(
        attributed.attribute(.font, at: text.range(of: "code").location, effectiveRange: nil)
          as? NSFont)
      let linkValue =
        attributed.attribute(.link, at: text.range(of: "site").location, effectiveRange: nil)
        as? URL

      // Assert
      #expect(boldFont.fontDescriptor.symbolicTraits.contains(.bold))
      #expect(italicFont.fontDescriptor.symbolicTraits.contains(.italic))
      #expect(bothFont.fontDescriptor.symbolicTraits.contains(.bold))
      #expect(bothFont.fontDescriptor.symbolicTraits.contains(.italic))
      #expect(strikeValue == NSUnderlineStyle.single.rawValue)
      #expect(codeFont.fontDescriptor.symbolicTraits.contains(.monoSpace) || codeFont.isFixedPitch)
      #expect(linkValue == URL(string: "https://example.com"))
    }

    @Test func makeWritingToolsAttributedString_CodeBlock_OmitsInlineAttributes() throws {
      // Arrange
      let view = NoteTextView(markdown: "```\n**not bold**\n```")
      let codeStart = view.model.linearStart(of: 1)
      let codeLength = view.model.displayedLength(1)

      // Act
      let attributed = view.makeWritingToolsAttributedString(
        for: codeStart..<(codeStart + codeLength))
      let font = try #require(attributed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)

      // Assert
      #expect(!font.fontDescriptor.symbolicTraits.contains(.bold))
      #expect(attributed.string == "**not bold**")
    }

    @Test func applyWritingToolsReplacement_StyledText_PreservesStylesWithSingleUndo() throws {
      // Arrange
      let view = NoteTextView(markdown: "Hello world")
      let proposed = NSMutableAttributedString(string: "bold link")
      let boldDescriptor = NSFont.systemFont(ofSize: view.layout.theme.bodySize).fontDescriptor
        .withSymbolicTraits(.bold)
      let boldFont = try #require(
        NSFont(descriptor: boldDescriptor, size: view.layout.theme.bodySize))
      proposed.addAttribute(.font, value: boldFont, range: NSRange(location: 0, length: 4))
      proposed.addAttribute(
        .strikethroughStyle, value: NSUnderlineStyle.single.rawValue,
        range: NSRange(location: 0, length: 4))
      let url = try #require(URL(string: "https://example.com"))
      proposed.addAttribute(.link, value: url, range: NSRange(location: 5, length: 4))

      // Act
      view.applyWritingToolsReplacement(proposed, to: 6..<11)
      let spansAfterReplace = view.model.document.paragraphs[0].content.spans
      let textAfterReplace = view.model.plainText()
      view.edit { view.model.undo() }
      let textAfterUndo = view.model.plainText()

      // Assert
      #expect(textAfterReplace == "Hello bold link")
      #expect(spansAfterReplace.contains(InlineSpan(6..<10, .bold)))
      #expect(spansAfterReplace.contains(InlineSpan(6..<10, .strike)))
      #expect(
        spansAfterReplace.contains(InlineSpan(11..<15, .link("https://example.com", title: nil))))
      #expect(textAfterUndo == "Hello world")
    }

    @Test func applyWritingToolsReplacement_MultiLineStyledText_PreservesStylesWithSingleUndo()
      throws
    {
      // Arrange
      let view = NoteTextView(markdown: "Intro target end")
      let proposed = NSMutableAttributedString(string: "first\nsecond")
      let boldDescriptor = NSFont.systemFont(ofSize: view.layout.theme.bodySize).fontDescriptor
        .withSymbolicTraits(.bold)
      let boldFont = try #require(
        NSFont(descriptor: boldDescriptor, size: view.layout.theme.bodySize))
      let italicDescriptor = NSFont.systemFont(ofSize: view.layout.theme.bodySize).fontDescriptor
        .withSymbolicTraits(.italic)
      let italicFont = try #require(
        NSFont(descriptor: italicDescriptor, size: view.layout.theme.bodySize))
      proposed.addAttribute(.font, value: boldFont, range: NSRange(location: 0, length: 5))
      proposed.addAttribute(.font, value: italicFont, range: NSRange(location: 6, length: 6))

      // Act
      view.applyWritingToolsReplacement(proposed, to: 6..<12)
      let firstSpans = view.model.document.paragraphs[0].content.spans
      let secondSpans = view.model.document.paragraphs[1].content.spans
      let textAfterReplace = view.model.plainText()
      view.edit { view.model.undo() }
      let textAfterUndo = view.model.plainText()

      // Assert
      #expect(textAfterReplace == "Intro first\nsecond end")
      #expect(firstSpans.contains(InlineSpan(6..<11, .bold)))
      #expect(secondSpans.contains(InlineSpan(0..<6, .italic)))
      #expect(textAfterUndo == "Intro target end")
    }

    @Test func applyWritingToolsReplacement_CodeBlock_ReplacesAsPlainTextOnly() throws {
      // Arrange
      let view = NoteTextView(markdown: "```\nold code\n```")
      let codeStart = view.model.linearStart(of: 1)
      let proposed = NSMutableAttributedString(string: "new code")
      let boldDescriptor = NSFont.systemFont(ofSize: view.layout.theme.bodySize).fontDescriptor
        .withSymbolicTraits(.bold)
      let boldFont = try #require(
        NSFont(descriptor: boldDescriptor, size: view.layout.theme.bodySize))
      proposed.addAttribute(.font, value: boldFont, range: NSRange(location: 0, length: 8))

      // Act
      view.applyWritingToolsReplacement(proposed, to: codeStart..<(codeStart + 8))
      let paragraph = view.model.document.paragraphs[1].content

      // Assert
      #expect(paragraph.string == "new code")
      #expect(paragraph.spans.isEmpty)
    }

    @Test func applyWritingToolsReplacement_ReadOnly_RejectsReplacement() {
      // Arrange
      let view = NoteTextView(markdown: "Immutable")
      view.isReadOnly = true
      let proposed = NSAttributedString(string: "Changed")

      // Act
      view.applyWritingToolsReplacement(proposed, to: 0..<9)

      // Assert
      #expect(view.model.plainText() == "Immutable")
    }

    @Test func writingToolsCoordinator_RequestsContexts_HonorsReadOnly() {
      // Arrange
      let view = NoteTextView(markdown: "Hello **world**")
      let coordinator = view.writingToolsCoordinator ?? NSWritingToolsCoordinator(delegate: view)
      var editableContexts: [NSWritingToolsCoordinator.Context] = []
      var readOnlyContexts: [NSWritingToolsCoordinator.Context] = []

      // Act
      view.writingToolsCoordinator(coordinator, requestsContextsFor: .fullDocument) {
        editableContexts = $0
      }
      view.isReadOnly = true
      view.writingToolsCoordinator(coordinator, requestsContextsFor: .fullDocument) {
        readOnlyContexts = $0
      }

      // Assert
      #expect(editableContexts.count == 1)
      #expect(readOnlyContexts.isEmpty)
    }

    @Test func writingToolsCoordinator_DefaultOptions_IncludesRichTextAndSyncsChanges() {
      // Arrange
      let view = NoteTextView(markdown: "Hello world")

      // Act
      let initialOptions = view.allowedWritingToolsResultOptions
      view.writingToolsBehavior = .limited
      view.allowedWritingToolsResultOptions = [.plainText]

      // Assert
      #expect(initialOptions.contains(.plainText))
      #expect(initialOptions.contains(.richText))
      #expect(view.writingToolsBehavior == .limited)
      #expect(view.allowedWritingToolsResultOptions == [.plainText])
      #expect(view.writingToolsCoordinator?.preferredBehavior != .complete)
      #expect(view.writingToolsCoordinator?.preferredResultOptions != [.plainText, .richText])
    }

    @Test func applyWritingToolsReplacement_AlertTableTabAndSurrogate_MaintainsInvariants() throws {
      // Arrange
      let alertView = NoteTextView(markdown: "> [!NOTE]\n> Body")
      let tableView = NoteTextView(markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |")
      let emojiView = NoteTextView(markdown: "a😀b")
      let boldDescriptor = NSFont.systemFont(ofSize: alertView.layout.theme.bodySize).fontDescriptor
        .withSymbolicTraits(.bold)
      let boldFont = try #require(
        NSFont(descriptor: boldDescriptor, size: alertView.layout.theme.bodySize))
      let boldTab = NSMutableAttributedString(string: "x\ty")
      boldTab.addAttribute(.font, value: boldFont, range: NSRange(location: 0, length: 3))
      let boldEmoji = NSMutableAttributedString(string: "Z")
      boldEmoji.addAttribute(.font, value: boldFont, range: NSRange(location: 0, length: 1))

      // Act
      _ = alertView.applyWritingToolsReplacement(boldEmoji, to: 0..<0)
      let alertKind = alertView.model.document.paragraphs[0].content.block.kind
      let headerCellColumnsBefore = TableCellLayout.cellRanges(
        tableView.model.document.paragraphs[0].content.text
      ).count
      _ = tableView.applyWritingToolsReplacement(boldTab, to: 0..<1)
      let headerCellColumnsAfter = TableCellLayout.cellRanges(
        tableView.model.document.paragraphs[0].content.text
      ).count
      let emojiApplied = emojiView.applyWritingToolsReplacement(boldEmoji, to: 2..<3)
      let delimiterStart = tableView.model.linearStart(of: 1)
      let delimiterApplied = tableView.applyWritingToolsReplacement(
        NSAttributedString(string: "ignored"), to: delimiterStart..<delimiterStart)

      // Assert
      #expect(alertKind.isAlert)
      #expect(headerCellColumnsAfter == headerCellColumnsBefore)
      #expect(emojiApplied)
      #expect(emojiView.model.plainText() == "aZb")
      #expect(!delimiterApplied)
    }

    private func findNoteTextView(in root: NSView) -> NoteTextView? {
      if let scrollView = root as? NSScrollView,
        let editor = scrollView.documentView as? NoteTextView
      {
        return editor
      }
      for subview in root.subviews {
        if let found = findNoteTextView(in: subview) {
          return found
        }
      }
      return nil
    }
  }
#endif
