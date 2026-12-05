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
  private final class CompositionHostState {
    var markdown: String
    var recordedChanges: [String] = []
    let session: NotulaEditorSession

    init(markdown: String, documentID: UUID) {
      self.markdown = markdown
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct CompositionHostView: View {
    @Bindable var state: CompositionHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: Binding(
          get: { state.markdown },
          set: {
            state.markdown = $0
            state.recordedChanges.append($0)
          }
        ),
        accessibilityLabel: "Composition Editor"
      )
      .editorSession(state.session)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorCompositionTests {
    private static let docID = UUID(uuidString: "00000000-0000-0000-0000-000000000601")!

    @Test
    func
      editor_ReplacingSelectionWithIMEAfterDelay_SuppressesMidCompositionChangesAndUndoesInOneStep()
    {
      // Arrange
      let initial = "前**選択**後"
      let state = CompositionHostState(markdown: initial, documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = findEditorView(in: host.hosting)
      let textClient = editorView as? NSTextInputClient
      if let editorView {
        host.window.makeFirstResponder(editorView)
      }
      editorView?.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      editorView?.doCommand(by: #selector(NSResponder.moveRight(_:)))
      for _ in 0..<2 {
        editorView?.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
      }
      state.recordedChanges.removeAll()

      // Act
      textClient?.setMarkedText(
        "へんかん",
        selectedRange: NSRange(location: 0, length: 4),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let changesImmediatelyAfterMarked = state.recordedChanges
      let hasMarkedDuringComposition = textClient?.hasMarkedText()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.7))
      let changesAfterDelayWhileMarked = state.recordedChanges
      textClient?.insertText("変換", replacementRange: NSRange(location: NSNotFound, length: 0))
      let changesAfterCommit = state.recordedChanges
      let markdownAfterCommit = state.markdown
      editorView?.perform(NSSelectorFromString("undo:"), with: nil)
      let markdownAfterUndo = state.markdown
      let selectedTextAfterUndo = editorView?.accessibilitySelectedText()
      let stylesAfterUndo = state.session.selection?.activeStyles

      // Assert
      #expect(editorView != nil)
      #expect(hasMarkedDuringComposition == true)
      #expect(changesImmediatelyAfterMarked.isEmpty)
      #expect(changesAfterDelayWhileMarked.isEmpty)
      #expect(changesAfterCommit == ["前変換後"])
      #expect(markdownAfterCommit == "前変換後")
      #expect(markdownAfterUndo == initial)
      #expect(selectedTextAfterUndo == "選択")
      #expect(stylesAfterUndo == [.bold])
    }

    @Test func editor_ReplacingMultiParagraphSelectionWithIME_SuppressesChangesAndUndoesInOneStep()
    {
      // Arrange
      let initial = "第一**段落**\n第二*段落*"
      let state = CompositionHostState(markdown: initial, documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = findEditorView(in: host.hosting)
      let textClient = editorView as? NSTextInputClient
      if let editorView {
        host.window.makeFirstResponder(editorView)
      }
      editorView?.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      for _ in 0..<2 {
        editorView?.doCommand(by: #selector(NSResponder.moveRight(_:)))
      }
      for _ in 0..<5 {
        editorView?.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
      }
      state.recordedChanges.removeAll()

      // Act
      textClient?.setMarkedText(
        "ちかん",
        selectedRange: NSRange(location: 0, length: 3),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.7))
      let changesWhileMarked = state.recordedChanges
      textClient?.unmarkText()
      let changesAfterUnmark = state.recordedChanges
      let markdownAfterUnmark = state.markdown
      editorView?.perform(NSSelectorFromString("undo:"), with: nil)
      let markdownAfterUndo = state.markdown
      let selectedTextAfterUndo = editorView?.accessibilitySelectedText()

      // Assert
      #expect(editorView != nil)
      #expect(changesWhileMarked.isEmpty)
      #expect(changesAfterUnmark == ["第一ちかん*段落*"])
      #expect(markdownAfterUnmark == "第一ちかん*段落*")
      #expect(markdownAfterUndo == initial)
      #expect(selectedTextAfterUndo == "段落\n第二")
    }

    @Test
    func
      editor_CommittingMarkedTextWithNewline_SuppressesMidCompositionChangesAndNotifiesFinalText()
    {
      // Arrange
      let initial = "前選択後"
      let state = CompositionHostState(markdown: initial, documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = findEditorView(in: host.hosting)
      let textClient = editorView as? NSTextInputClient
      if let editorView {
        host.window.makeFirstResponder(editorView)
      }
      editorView?.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      editorView?.doCommand(by: #selector(NSResponder.moveRight(_:)))
      for _ in 0..<2 {
        editorView?.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
      }
      state.recordedChanges.removeAll()

      // Act
      textClient?.setMarkedText(
        "変換",
        selectedRange: NSRange(location: 0, length: 2),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let changesWhileMarked = state.recordedChanges
      editorView?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
      let changesAfterNewline = state.recordedChanges

      // Assert
      #expect(editorView != nil)
      #expect(changesWhileMarked.isEmpty)
      #expect(!changesAfterNewline.contains("前後"))
      #expect(state.markdown == "前変換\n後")
    }

    @Test
    func
      editor_AnnotatedSubstringDuringMultiParagraphMarkedText_ExcludesElidedParagraphAndKeepsTrailingAnnotations()
      throws
    {
      // Arrange
      let state = CompositionHostState(markdown: "a\nmisspelledword\nb", documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      let spellingValue = String(NSAttributedString.SpellingState.spelling.rawValue)
      let grammarValue = String(NSAttributedString.SpellingState.grammar.rawValue)
      editorView.setAnnotations(
        [.spellingState: spellingValue],
        range: NSRange(location: 2, length: 14)
      )
      editorView.setAnnotations(
        [.spellingState: grammarValue],
        range: NSRange(location: 17, length: 1)
      )
      editorView.model.select(
        anchor: TextPosition(paragraph: 0, offset: 0),
        head: TextPosition(paragraph: 1, offset: 14)
      )
      editorView.setMarkedText(
        "x",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )

      // Act
      let annotated = try #require(
        editorView.annotatedSubstring(
          forProposedRange: NSRange(location: 0, length: 3),
          actualRange: nil
        )
      )
      let markedPositionAnnotation =
        annotated.length > 0
        ? annotated.attribute(.spellingState, at: 0, effectiveRange: nil) as? String
        : nil
      let newlineAnnotation =
        annotated.length > 1
        ? annotated.attribute(.spellingState, at: 1, effectiveRange: nil) as? String
        : nil
      var trailingRange = NSRange(location: NSNotFound, length: 0)
      let trailingAnnotation =
        annotated.length > 2
        ? annotated.attribute(.spellingState, at: 2, effectiveRange: &trailingRange) as? String
        : nil

      // Assert
      #expect(annotated.string == "x\nb")
      #expect(markedPositionAnnotation == nil)
      #expect(newlineAnnotation == nil)
      #expect(trailingAnnotation == grammarValue)
      #expect(trailingRange == NSRange(location: 2, length: 1))
    }

    @Test func editor_QueryingRangesWithOverflowOrNegativeLength_ReturnsSafelyWithoutCrashing()
      throws
    {
      // Arrange
      let state = CompositionHostState(markdown: "Hello\nWorld", documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      let extremeRanges = [
        NSRange(location: 1, length: Int.max),
        NSRange(location: NSNotFound, length: 1),
        NSRange(location: 0, length: -1),
      ]

      // Act
      var attributedActualRanges: [NSRange] = []
      var rectResults: [NSRect] = []
      var rectActualRanges: [NSRange] = []
      var annotatedResults: [NSAttributedString?] = []
      var annotatedActualRanges: [NSRange] = []
      for range in extremeRanges {
        var attributedActual = NSRange(location: 0, length: 0)
        _ = editorView.attributedSubstring(
          forProposedRange: range,
          actualRange: &attributedActual
        )
        attributedActualRanges.append(attributedActual)

        var rectActual = NSRange(location: 0, length: 0)
        let rect = editorView.firstRect(forCharacterRange: range, actualRange: &rectActual)
        rectResults.append(rect)
        rectActualRanges.append(rectActual)

        var annotatedActual = NSRange(location: 0, length: 0)
        let annotated = editorView.annotatedSubstring(
          forProposedRange: range,
          actualRange: &annotatedActual
        )
        annotatedResults.append(annotated)
        annotatedActualRanges.append(annotatedActual)
      }

      // Assert
      let total = editorView.model.linearLength
      #expect(attributedActualRanges.count == extremeRanges.count)
      #expect(rectResults.allSatisfy { $0.origin.x.isFinite && $0.origin.y.isFinite })
      #expect(annotatedResults.count == extremeRanges.count)
      for actual in attributedActualRanges + rectActualRanges + annotatedActualRanges {
        #expect(actual.length >= 0)
        if actual.location != NSNotFound {
          #expect(actual.location >= 0)
          #expect(actual.location <= total)
          #expect(actual.length <= total - actual.location)
        }
      }
      #expect(editorView.model.plainText() == "Hello\nWorld")
    }

    @Test
    func editor_EditingAndMarkingWithOverflowOrNegativeLength_HandlesRangesSafelyWithoutCrashing()
      throws
    {
      // Arrange
      let state = CompositionHostState(markdown: "Hello\nWorld", documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      let extremeRanges = [
        NSRange(location: 1, length: Int.max),
        NSRange(location: NSNotFound, length: 1),
        NSRange(location: 0, length: -1),
      ]

      // Act
      for range in extremeRanges {
        editorView.insertText("A", replacementRange: range)
      }
      for range in extremeRanges {
        editorView.setMarkedText(
          "あ",
          selectedRange: NSRange(location: 1, length: 0),
          replacementRange: range
        )
        editorView.unmarkText()
      }
      for range in extremeRanges {
        editorView.setMarkedText(
          "い",
          selectedRange: range,
          replacementRange: NSRange(location: NSNotFound, length: 0)
        )
      }
      let hasMarkedDuringExtremeSelection = editorView.hasMarkedText()
      let markedRangeDuringExtremeSelection = editorView.markedRange()
      let selectedRangeDuringExtremeSelection = editorView.selectedRange()
      let linearLengthDuringMarked = editorView.model.linearLength
      editorView.unmarkText()

      // Assert
      if hasMarkedDuringExtremeSelection {
        #expect(markedRangeDuringExtremeSelection.location != NSNotFound)
        #expect(markedRangeDuringExtremeSelection.length == 1)
      }
      #expect(selectedRangeDuringExtremeSelection.location != NSNotFound)
      #expect(selectedRangeDuringExtremeSelection.length >= 0)
      #expect(
        selectedRangeDuringExtremeSelection.location
          + selectedRangeDuringExtremeSelection.length <= linearLengthDuringMarked
      )
      #expect(editorView.model.linearLength >= 0)
      #expect(!editorView.hasMarkedText())
    }

    @Test
    func model_DeleteForwardDuringMultiParagraphMarkedText_MaintainsDocumentAndMarkedConsistency() {
      // Arrange
      let document = NoteDocument(contents: [LineContent(""), LineContent("bc")])
      let model = EditorModel(
        document: document,
        history: History(groupDelay: 0.5, maxEntries: 200, now: { 0 })
      )
      model.select(
        anchor: TextPosition(paragraph: 0, offset: 0),
        head: TextPosition(paragraph: 1, offset: 1)
      )
      model.setMarked("あ", selected: 1..<1)

      // Act
      model.deleteForward()
      let units = model.displayedUnits(paragraph: 0)
      let displayedLength = model.displayedLength(0)
      let linearLength = model.linearLength

      // Assert
      #expect(model.marked == nil)
      #expect(units.count == displayedLength)
      #expect(linearLength == (model.plainText() as NSString).length)
      #expect(model.document.count >= 1)
    }

    @Test
    func editor_LoadAndApplyExternalDuringIMEAndWritingTools_DiscardsMarkedTextAndStaleContexts()
      throws
    {
      // Arrange
      let state = CompositionHostState(markdown: "Old", documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      let coordinator =
        editorView.writingToolsCoordinator ?? NSWritingToolsCoordinator(delegate: editorView)
      var loadContexts: [NSWritingToolsCoordinator.Context] = []
      editorView.writingToolsCoordinator(coordinator, requestsContextsFor: .userSelection) {
        loadContexts = $0
      }
      let staleLoadContext = try #require(loadContexts.first)
      editorView.setMarkedText(
        "あ",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )

      // Act
      editorView.load(markdown: "New")
      let hasMarkedAfterLoad = editorView.hasMarkedText()
      let markedAfterLoad = editorView.model.marked
      let isWritingContextsEmptyAfterLoad = editorView.writingContexts.isEmpty
      var staleLoadReplaceResult: NSAttributedString?
      editorView.writingToolsCoordinator(
        coordinator,
        replace: staleLoadContext.range,
        in: staleLoadContext,
        proposedText: NSAttributedString(string: "StaleLoad"),
        reason: .noninteractive,
        animationParameters: nil
      ) {
        staleLoadReplaceResult = $0
      }
      let textAfterStaleLoadReplace = editorView.model.plainText()

      var externalContexts: [NSWritingToolsCoordinator.Context] = []
      editorView.writingToolsCoordinator(coordinator, requestsContextsFor: .userSelection) {
        externalContexts = $0
      }
      let staleExternalContext = try #require(externalContexts.first)
      editorView.setMarkedText(
        "い",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      editorView.applyExternal(markdown: "External")
      let hasMarkedAfterApplyExternal = editorView.hasMarkedText()
      let markedAfterApplyExternal = editorView.model.marked
      let isWritingContextsEmptyAfterApplyExternal = editorView.writingContexts.isEmpty
      var staleExternalReplaceResult: NSAttributedString?
      editorView.writingToolsCoordinator(
        coordinator,
        replace: staleExternalContext.range,
        in: staleExternalContext,
        proposedText: NSAttributedString(string: "StaleExternal"),
        reason: .noninteractive,
        animationParameters: nil
      ) {
        staleExternalReplaceResult = $0
      }
      let textAfterStaleExternalReplace = editorView.model.plainText()

      // Assert
      #expect(!hasMarkedAfterLoad)
      #expect(markedAfterLoad == nil)
      #expect(isWritingContextsEmptyAfterLoad)
      #expect(staleLoadReplaceResult == nil)
      #expect(textAfterStaleLoadReplace == "New")
      #expect(!hasMarkedAfterApplyExternal)
      #expect(markedAfterApplyExternal == nil)
      #expect(isWritingContextsEmptyAfterApplyExternal)
      #expect(staleExternalReplaceResult == nil)
      #expect(textAfterStaleExternalReplace == "External")
    }

    @Test
    func editor_EndingMarkedTextViaNonInputCommands_ClearsMarkedStateAndAllowsSubsequentInput()
      throws
    {
      // Arrange
      let state = CompositionHostState(markdown: "Alpha\nBeta", documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)

      // Act
      editorView.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 2, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      editorView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
      let hasMarkedAfterCancel = editorView.hasMarkedText()
      let markedRangeAfterCancel = editorView.markedRange()
      let textAfterCancel = editorView.model.plainText()

      editorView.model.setCaret(TextPosition(paragraph: 1, offset: 4))
      editorView.setMarkedText(
        "あ",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      editorView.doCommand(by: #selector(NSResponder.moveUp(_:)))
      let hasMarkedAfterMoveUp = editorView.hasMarkedText()
      let markedRangeAfterMoveUp = editorView.markedRange()
      let caretParagraphAfterMoveUp = editorView.model.caret.paragraph
      let textAfterMoveUp = editorView.model.plainText()

      editorView.setMarkedText(
        "い",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      editorView.setAccessibilitySelectedTextRange(NSRange(location: 0, length: 2))
      let hasMarkedAfterAccessibilitySelect = editorView.hasMarkedText()
      let selectedRangeAfterAccessibilitySelect = editorView.selectedRange()

      editorView.setMarkedText(
        "う",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      editorView.selectAndShow(NSRange(location: 0, length: 1))
      let hasMarkedAfterSelectAndShow = editorView.hasMarkedText()
      let selectedRangeAfterSelectAndShow = editorView.selectedRange()

      editorView.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
      let textAfterSubsequentInsert = editorView.model.plainText()

      // Assert
      #expect(!hasMarkedAfterCancel)
      #expect(markedRangeAfterCancel.location == NSNotFound)
      #expect(textAfterCancel == "Alpha\nBeta")
      #expect(!hasMarkedAfterMoveUp)
      #expect(markedRangeAfterMoveUp.location == NSNotFound)
      #expect(caretParagraphAfterMoveUp == 0)
      #expect(textAfterMoveUp == "Alpha\nBetaあ")
      #expect(!hasMarkedAfterAccessibilitySelect)
      #expect(selectedRangeAfterAccessibilitySelect == NSRange(location: 0, length: 2))
      #expect(!hasMarkedAfterSelectAndShow)
      #expect(selectedRangeAfterSelectAndShow == NSRange(location: 0, length: 1))
      #expect(!editorView.hasMarkedText())
      #expect(textAfterSubsequentInsert.hasPrefix("Z"))
    }

    @Test
    func editor_WritingToolsReplaceWithExtremeNSRanges_RejectsInvalidAndClampsOverflowSafely()
      throws
    {
      // Arrange
      let state = CompositionHostState(markdown: "Hello\nWorld", documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      host.window.makeFirstResponder(editorView)
      let coordinator =
        editorView.writingToolsCoordinator ?? NSWritingToolsCoordinator(delegate: editorView)
      let context = NSWritingToolsCoordinator.Context(
        attributedString: NSAttributedString(string: "World"),
        range: NSRange(location: 0, length: 5)
      )
      editorView.writingContexts[context.identifier] = 6
      let invalidRanges = [
        NSRange(location: NSNotFound, length: 1),
        NSRange(location: -1, length: 2),
        NSRange(location: 0, length: -1),
        NSRange(location: Int.max, length: 0),
        NSRange(location: Int.max - 1, length: 1),
        NSRange(location: 100, length: 1),
      ]

      // Act
      var invalidResults: [NSAttributedString?] = []
      for range in invalidRanges {
        var result: NSAttributedString?
        editorView.writingToolsCoordinator(
          coordinator,
          replace: range,
          in: context,
          proposedText: NSAttributedString(string: "X"),
          reason: .noninteractive,
          animationParameters: nil
        ) {
          result = $0
        }
        invalidResults.append(result)
      }
      let textAfterInvalidRanges = editorView.model.plainText()

      var clampedResult: NSAttributedString?
      editorView.writingToolsCoordinator(
        coordinator,
        replace: NSRange(location: 1, length: Int.max),
        in: context,
        proposedText: NSAttributedString(string: "Z"),
        reason: .noninteractive,
        animationParameters: nil
      ) {
        clampedResult = $0
      }
      let textAfterClampedReplace = editorView.model.plainText()

      // Assert
      #expect(invalidResults.allSatisfy { $0 == nil })
      #expect(textAfterInvalidRanges == "Hello\nWorld")
      #expect(clampedResult?.string == "Z")
      #expect(textAfterClampedReplace == "Hello\nWZ")
    }

    @Test func editor_RangeClampingHelpersWithBoundaryInputs_ReturnsSafeRangesWithoutOverflow()
      throws
    {
      // Arrange
      let state = CompositionHostState(markdown: "Hello", documentID: Self.docID)
      let host = mount(CompositionHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)

      // Act
      let adjustedNotFound = editorView.adjusted(NSRange(location: NSNotFound, length: 1))
      let adjustedNegativeLocation = editorView.adjusted(NSRange(location: -2, length: 4))
      let adjustedOutOfBounds = editorView.adjusted(NSRange(location: 6, length: 0))
      let adjustedNegativeLength = editorView.adjusted(NSRange(location: 2, length: -5))
      let adjustedOverflow = editorView.adjusted(NSRange(location: 1, length: Int.max))
      let clampedLinearNotFound = editorView.clampedLinearRange(
        NSRange(location: NSNotFound, length: 1))
      let clampedLinearNegative = editorView.clampedLinearRange(NSRange(location: -3, length: 2))
      let clampedLinearOverflow = editorView.clampedLinearRange(
        NSRange(location: 2, length: Int.max))
      let clampedSelectionNegativeLength = editorView.clampedSelectionRange(
        NSRange(location: 2, length: -1), maxLength: 4)
      let clampedSelectionOverflow = editorView.clampedSelectionRange(
        NSRange(location: 1, length: Int.max), maxLength: 4)
      let clampedSelectionNotFound = editorView.clampedSelectionRange(
        NSRange(location: NSNotFound, length: 1), maxLength: 4)

      // Assert
      #expect(adjustedNotFound == 0..<5)
      #expect(adjustedNegativeLocation == nil)
      #expect(adjustedOutOfBounds == nil)
      #expect(adjustedNegativeLength == 2..<2)
      #expect(adjustedOverflow == 1..<5)
      #expect(clampedLinearNotFound == 5..<5)
      #expect(clampedLinearNegative == 0..<0)
      #expect(clampedLinearOverflow == 2..<5)
      #expect(clampedSelectionNegativeLength == 2..<2)
      #expect(clampedSelectionOverflow == 1..<4)
      #expect(clampedSelectionNotFound == 4..<4)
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
