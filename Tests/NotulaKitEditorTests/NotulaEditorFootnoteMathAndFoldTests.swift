#if os(macOS)
  import AppKit
  import Foundation
  import NotulaKit
  import Observation
  import SwiftUI
  import Testing

  @testable import NotulaKitEditor

  @MainActor
  @Observable
  private final class ActivationAndFoldHostState {
    var markdown: String
    var isReadOnly: Bool
    var theme: NoteTheme?
    var onFootnoteActivate: ((FootnoteActivation) -> Bool)?
    var onMathActivate: ((EditorMathTarget) -> Bool)?
    let session: NotulaEditorSession

    init(
      markdown: String,
      isReadOnly: Bool = false,
      theme: NoteTheme? = nil,
      documentID: UUID,
      onFootnoteActivate: ((FootnoteActivation) -> Bool)? = nil,
      onMathActivate: ((EditorMathTarget) -> Bool)? = nil
    ) {
      self.markdown = markdown
      self.isReadOnly = isReadOnly
      self.theme = theme
      self.onFootnoteActivate = onFootnoteActivate
      self.onMathActivate = onMathActivate
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct ActivationAndFoldHostView: View {
    @Bindable var state: ActivationAndFoldHostState

    private var editorView: NotulaMarkdownEditor {
      var editor = NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Footnote Math Fold Editor"
      )
      .editorSession(state.session)
      .isReadOnly(state.isReadOnly)
      .noteTheme(state.theme)
      if let footnoteHandler = state.onFootnoteActivate {
        editor = editor.onFootnoteActivate(footnoteHandler)
      }
      if let mathHandler = state.onMathActivate {
        editor = editor.onMathActivate(mathHandler)
      }
      return editor
    }

    var body: some View {
      editorView
    }
  }

  @MainActor
  struct NotulaEditorFootnoteMathAndFoldTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x08, 0x01))
    private static let footnoteMarkdown = """
      See note[^ref-1] here

      [^ref-1]: Reference body
      """
    private static let expectedFootnote = FootnoteActivation(
      identifier: "ref-1",
      paragraphIndex: 0,
      range: 8..<16
    )

    @Test
    func footnoteActivation_ClickAndCommandReturnTrue_ConsumesWithoutMovingCaretOrNewline()
      throws
    {
      // Arrange
      var received: [FootnoteActivation] = []
      let state = ActivationAndFoldHostState(
        markdown: Self.footnoteMarkdown,
        documentID: Self.docID,
        onFootnoteActivate: { activation in
          received.append(activation)
          return true
        }
      )
      let host = mount(ActivationAndFoldHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(prepare(host))
      let model = try #require(state.session.activeHost()?.model)
      moveCaret(in: editorView, to: 1)
      let caretBeforeClick = model.caret
      let clickPoint = try #require(
        characterWindowPoint(in: editorView, window: host.window, characterOffset: 10))

      // Act
      click(in: editorView, window: host.window, at: clickPoint)
      let caretAfterClick = model.caret
      moveCaret(in: editorView, to: 10)
      pressCommandReturn(in: editorView, window: host.window)

      // Assert
      #expect(received == [Self.expectedFootnote, Self.expectedFootnote])
      #expect(caretAfterClick == caretBeforeClick)
      #expect(state.markdown == Self.footnoteMarkdown)
    }

    @Test
    func footnoteActivation_HandlerReturnsFalseOrNil_FallsBackToNormalCaretMovementOnce() throws {
      // Arrange
      var declinedCount = 0
      var declinedReceived: [FootnoteActivation] = []
      let declinedState = ActivationAndFoldHostState(
        markdown: Self.footnoteMarkdown,
        documentID: Self.docID,
        onFootnoteActivate: { activation in
          declinedCount += 1
          declinedReceived.append(activation)
          return false
        }
      )
      let declinedHost = mount(ActivationAndFoldHostView(state: declinedState))
      defer { declinedHost.window.orderOut(nil) }
      let declinedView = try #require(prepare(declinedHost))
      let declinedModel = try #require(declinedState.session.activeHost()?.model)
      moveCaret(in: declinedView, to: 0)
      let declinedPoint = try #require(
        characterWindowPoint(in: declinedView, window: declinedHost.window, characterOffset: 10))

      let nilState = ActivationAndFoldHostState(
        markdown: Self.footnoteMarkdown,
        documentID: Self.docID,
        onFootnoteActivate: nil
      )
      let nilHost = mount(ActivationAndFoldHostView(state: nilState))
      defer { nilHost.window.orderOut(nil) }
      let nilView = try #require(prepare(nilHost))
      let nilModel = try #require(nilState.session.activeHost()?.model)
      moveCaret(in: nilView, to: 0)
      let nilPoint = try #require(
        characterWindowPoint(in: nilView, window: nilHost.window, characterOffset: 10))

      // Act
      click(in: declinedView, window: declinedHost.window, at: declinedPoint)
      let declinedCaret = declinedModel.caret
      click(in: nilView, window: nilHost.window, at: nilPoint)
      let nilCaret = nilModel.caret

      // Assert
      #expect(declinedCount == 1)
      #expect(declinedReceived == [Self.expectedFootnote])
      #expect(declinedCaret.paragraph == 0)
      #expect(Self.expectedFootnote.range.contains(declinedCaret.offset))
      #expect(nilCaret == declinedCaret)
    }

    @Test
    func mathActivation_InlineAndDisplayClickAndCommandReturn_ConsumesOrFallsBack() throws {
      // Arrange
      let source = """
        Inline $x^2$ text
        $$
        \\alpha + \\beta
        $$
        """
      var received: [EditorMathTarget] = []
      var isConsuming = true
      let state = ActivationAndFoldHostState(
        markdown: source,
        documentID: Self.docID,
        onMathActivate: { target in
          received.append(target)
          return isConsuming
        }
      )
      let host = mount(ActivationAndFoldHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(prepare(host))
      let model = try #require(state.session.activeHost()?.model)
      let targets = state.session.math.visibleTargets()
      #expect(targets.count == 2)
      let inlineTarget = try #require(targets.first)
      let displayTarget = try #require(targets.last)

      moveCaret(in: editorView, to: 0)
      let caretBeforeClicks = model.caret
      let inlinePoint = windowPoint(
        forLayoutPoint: CGPoint(x: inlineTarget.rect.midX, y: inlineTarget.rect.midY),
        in: editorView)
      let displayPoint = windowPoint(
        forLayoutPoint: CGPoint(x: displayTarget.rect.midX, y: displayTarget.rect.midY),
        in: editorView)

      // Act
      click(in: editorView, window: host.window, at: inlinePoint)
      let caretAfterConsumedInlineClick = model.caret
      click(in: editorView, window: host.window, at: displayPoint)
      let caretAfterConsumedDisplayClick = model.caret

      model.setCaret(TextPosition(paragraph: 0, offset: 9))
      pressCommandReturn(in: editorView, window: host.window)
      model.setCaret(TextPosition(paragraph: 2, offset: 3))
      pressCommandReturn(in: editorView, window: host.window)

      isConsuming = false
      model.setCaret(TextPosition(paragraph: 0, offset: 0))
      click(in: editorView, window: host.window, at: inlinePoint)
      let caretAfterDeclinedInlineClick = model.caret

      // Assert
      #expect(received.count == 5)
      #expect(received[0] == inlineTarget)
      #expect(received[1] == displayTarget)
      #expect(received[2] == inlineTarget)
      #expect(received[3] == displayTarget)
      #expect(received[4] == inlineTarget)
      #expect(caretAfterConsumedInlineClick == caretBeforeClicks)
      #expect(caretAfterConsumedDisplayClick == caretBeforeClicks)
      #expect(caretAfterDeclinedInlineClick != caretBeforeClicks)
      #expect(state.markdown == source)
    }

    @Test
    func footnoteAndMathActivation_DuringIMEAndEditingSelection_DoesNotInvokeHandlers() throws {
      // Arrange
      let source = "Note[^1] and $x^2$ end"
      var footnoteHits: [FootnoteActivation] = []
      var mathHits: [EditorMathTarget] = []
      let state = ActivationAndFoldHostState(
        markdown: source,
        isReadOnly: false,
        documentID: Self.docID,
        onFootnoteActivate: {
          footnoteHits.append($0)
          return true
        },
        onMathActivate: {
          mathHits.append($0)
          return true
        }
      )
      let host = mount(ActivationAndFoldHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(prepare(host))
      let model = try #require(state.session.activeHost()?.model)
      let textClient = try #require(editorView as? NSTextInputClient)
      let mathTarget = try #require(state.session.math.visibleTargets().first)
      let footnotePoint = try #require(
        characterWindowPoint(in: editorView, window: host.window, characterOffset: 5))
      let mathPoint = windowPoint(
        forLayoutPoint: CGPoint(x: mathTarget.rect.midX, y: mathTarget.rect.midY),
        in: editorView)

      // Act
      model.setCaret(TextPosition(paragraph: 0, offset: 5))
      textClient.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 0, length: 2),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      pressCommandReturn(in: editorView, window: host.window)
      click(in: editorView, window: host.window, at: footnotePoint)
      textClient.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 0, length: 2),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      click(in: editorView, window: host.window, at: mathPoint)
      textClient.unmarkText()

      model.select(
        anchor: TextPosition(paragraph: 0, offset: 4),
        head: TextPosition(paragraph: 0, offset: 8))
      pressCommandReturn(in: editorView, window: host.window)
      click(in: editorView, window: host.window, at: footnotePoint)

      model.select(
        anchor: TextPosition(paragraph: 0, offset: 13),
        head: TextPosition(paragraph: 0, offset: 18))
      pressCommandReturn(in: editorView, window: host.window)
      click(in: editorView, window: host.window, at: mathPoint)

      model.setCaret(TextPosition(paragraph: 0, offset: 0))
      click(in: editorView, window: host.window, at: footnotePoint, modifiers: .shift)
      model.setCaret(TextPosition(paragraph: 0, offset: 0))
      click(in: editorView, window: host.window, at: mathPoint, modifiers: .shift)

      // Assert
      #expect(footnoteHits.isEmpty)
      #expect(mathHits.isEmpty)
    }

    @Test
    func headingFoldClick_NestedDuplicateTrailingHeadings_TogglesTargetWithoutHistoryChange()
      throws
    {
      // Arrange
      let source = """
        # Alpha
        Alpha body
        ## Same
        Same first body
        ### Deep
        Deep body
        ## Same
        Same second body
        # Trailing
        Trailing body
        """
      let state = ActivationAndFoldHostState(
        markdown: source,
        theme: NoteTheme.standard(dark: false).with(horizontalPadding: 24),
        documentID: Self.docID
      )
      let host = mount(ActivationAndFoldHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(prepare(host))
      let activeHost = try #require(state.session.activeHost())
      let model = try #require(activeHost.model)
      let layout = try #require(activeHost.layout)

      let firstSameID = model.document.paragraphs[2].id
      let firstSameBodyID = model.document.paragraphs[3].id
      let deepHeadingID = model.document.paragraphs[4].id
      let deepBodyID = model.document.paragraphs[5].id
      let secondSameID = model.document.paragraphs[6].id
      let secondSameBodyID = model.document.paragraphs[7].id
      let trailingID = model.document.paragraphs[8].id
      let trailingBodyID = model.document.paragraphs[9].id
      let initialRevision = model.revision

      let firstSameFoldRect = try #require(layout.headingFoldRect(forParagraph: 2))

      // Act
      click(
        in: editorView,
        window: host.window,
        at: windowPoint(
          forLayoutPoint: CGPoint(x: firstSameFoldRect.midX, y: firstSameFoldRect.midY),
          in: editorView))
      let isFirstSameFolded =
        state.session.outline.isCollapsed(headingID: firstSameID)
        && layout.isCollapsed(paragraphID: firstSameBodyID)
        && layout.isCollapsed(paragraphID: deepHeadingID)
        && layout.isCollapsed(paragraphID: deepBodyID)
      let isSecondSameVisible =
        !state.session.outline.isCollapsed(headingID: secondSameID)
        && !layout.isCollapsed(paragraphID: secondSameBodyID)

      let trailingFoldRect = try #require(layout.headingFoldRect(forParagraph: 8))
      click(
        in: editorView,
        window: host.window,
        at: windowPoint(
          forLayoutPoint: CGPoint(x: trailingFoldRect.midX, y: trailingFoldRect.midY),
          in: editorView))
      let isTrailingFolded =
        state.session.outline.isCollapsed(headingID: trailingID)
        && layout.isCollapsed(paragraphID: trailingBodyID)

      let firstSameReopenRect = try #require(layout.headingFoldRect(forParagraph: 2))
      click(
        in: editorView,
        window: host.window,
        at: windowPoint(
          forLayoutPoint: CGPoint(x: firstSameReopenRect.midX, y: firstSameReopenRect.midY),
          in: editorView))
      let isFirstSameExpanded =
        !state.session.outline.isCollapsed(headingID: firstSameID)
        && !layout.isCollapsed(paragraphID: firstSameBodyID)
      let isTrailingStillFolded =
        state.session.outline.isCollapsed(headingID: trailingID)
        && layout.isCollapsed(paragraphID: trailingBodyID)

      // Assert
      #expect(isFirstSameFolded)
      #expect(isSecondSameVisible)
      #expect(isTrailingFolded)
      #expect(isFirstSameExpanded)
      #expect(isTrailingStillFolded)
      #expect(state.markdown == source)
      #expect(model.document.exportMarkdown() == source)
      #expect(model.revision == initialRevision)
      #expect(!model.history.canUndo)
    }

    @Test
    func headingFoldClick_FollowedBySessionSearchNavigationAndReplace_AutoUnfoldsMatchedSections()
      throws
    {
      // Arrange
      let source = """
        # First
        ## Nested
        find needle alpha
        # Second
        find needle beta
        # Unrelated
        plain body
        """
      let state = ActivationAndFoldHostState(
        markdown: source,
        theme: NoteTheme.standard(dark: false).with(horizontalPadding: 24),
        documentID: Self.docID
      )
      let host = mount(ActivationAndFoldHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(prepare(host))
      let activeHost = try #require(state.session.activeHost())
      let model = try #require(activeHost.model)
      let layout = try #require(activeHost.layout)

      let firstID = model.document.paragraphs[0].id
      let nestedID = model.document.paragraphs[1].id
      let nestedBodyID = model.document.paragraphs[2].id
      let secondID = model.document.paragraphs[3].id
      let secondBodyID = model.document.paragraphs[4].id
      let unrelatedID = model.document.paragraphs[5].id
      let unrelatedBodyID = model.document.paragraphs[6].id

      for headingIndex in [1, 0, 3, 5] {
        let foldRect = try #require(layout.headingFoldRect(forParagraph: headingIndex))
        click(
          in: editorView,
          window: host.window,
          at: windowPoint(
            forLayoutPoint: CGPoint(x: foldRect.midX, y: foldRect.midY),
            in: editorView))
      }

      // Act
      let matches = state.session.search.search("needle")
      let isAllCollapsedBeforeNext =
        layout.isCollapsed(paragraphID: nestedBodyID)
        && layout.isCollapsed(paragraphID: secondBodyID)
        && layout.isCollapsed(paragraphID: unrelatedBodyID)

      let firstMatch = state.session.search.next()
      let isNestedExpandedAfterNext =
        !state.session.outline.isCollapsed(headingID: firstID)
        && !state.session.outline.isCollapsed(headingID: nestedID)
        && !layout.isCollapsed(paragraphID: nestedBodyID)
      let isSecondStillCollapsedAfterNext =
        state.session.outline.isCollapsed(headingID: secondID)
        && layout.isCollapsed(paragraphID: secondBodyID)
      let firstCaretHeight = firstMatch.map { layout.caretRect($0.start).height } ?? 0

      let secondMatch = state.session.search.previous()
      let isSecondExpandedAfterPrevious =
        !state.session.outline.isCollapsed(headingID: secondID)
        && !layout.isCollapsed(paragraphID: secondBodyID)
      let isUnrelatedStillCollapsed =
        state.session.outline.isCollapsed(headingID: unrelatedID)
        && layout.isCollapsed(paragraphID: unrelatedBodyID)

      let secondFoldRectAgain = try #require(layout.headingFoldRect(forParagraph: 3))
      click(
        in: editorView,
        window: host.window,
        at: windowPoint(
          forLayoutPoint: CGPoint(x: secondFoldRectAgain.midX, y: secondFoldRectAgain.midY),
          in: editorView))
      let isSecondCollapsedBeforeReplace = layout.isCollapsed(paragraphID: secondBodyID)
      let replaceOutcome = state.session.search.replaceCurrent(with: "FIXED")
      let isSecondExpandedAfterReplace =
        !state.session.outline.isCollapsed(headingID: secondID)
        && !layout.isCollapsed(paragraphID: secondBodyID)

      // Assert
      #expect(matches.count == 2)
      #expect(isAllCollapsedBeforeNext)
      #expect(firstMatch?.start.paragraph == 2)
      #expect(isNestedExpandedAfterNext)
      #expect(isSecondStillCollapsedAfterNext)
      #expect(firstCaretHeight > 0)
      #expect(secondMatch?.start.paragraph == 4)
      #expect(isSecondExpandedAfterPrevious)
      #expect(isUnrelatedStillCollapsed)
      #expect(isSecondCollapsedBeforeReplace)
      #expect(replaceOutcome == .applied)
      #expect(isSecondExpandedAfterReplace)
      #expect(model.document.paragraphs[4].content.string == "find FIXED beta")
    }

    @Test
    func accessibilityCustomActions_HeadingAndNonHeadingCarets_ReflectsStateAndTogglesFold() throws
    {
      // Arrange
      let source = """
        Intro text
        # Section
        Section body
        # Empty Trailing
        """
      let state = ActivationAndFoldHostState(
        markdown: source,
        documentID: Self.docID
      )
      let host = mount(ActivationAndFoldHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(prepare(host))
      let activeHost = try #require(state.session.activeHost())
      let model = try #require(activeHost.model)
      let layout = try #require(activeHost.layout)
      let bodyID = model.document.paragraphs[2].id

      // Act
      model.setCaret(TextPosition(paragraph: 0, offset: 0))
      let introActions = editorView.accessibilityCustomActions()

      model.setCaret(TextPosition(paragraph: 3, offset: 0))
      let emptyTrailingActions = editorView.accessibilityCustomActions()

      model.setCaret(TextPosition(paragraph: 1, offset: 0))
      let expandedActions = try #require(editorView.accessibilityCustomActions())
      let collapseAction = try #require(expandedActions.first)
      let isCollapseHandled = invokeCustomAction(collapseAction)
      let isBodyCollapsedAfterAction = layout.isCollapsed(paragraphID: bodyID)

      let collapsedActions = try #require(editorView.accessibilityCustomActions())
      let expandAction = try #require(collapsedActions.first)
      let isExpandHandled = invokeCustomAction(expandAction)
      let isBodyExpandedAfterAction = !layout.isCollapsed(paragraphID: bodyID)

      // Assert
      #expect(introActions == nil)
      #expect(emptyTrailingActions == nil)
      #expect(["Collapse Section", "セクションを折りたたむ"].contains(collapseAction.name))
      #expect(isCollapseHandled)
      #expect(isBodyCollapsedAfterAction)
      #expect(["Expand Section", "セクションを展開"].contains(expandAction.name))
      #expect(isExpandHandled)
      #expect(isBodyExpandedAfterAction)
      #expect(state.markdown == source)
      #expect(!model.history.canUndo)
    }

    @Test
    func footnoteProxy_InsertUpdateDeleteAndUndoRedo_UpdatesDocumentAndRespectsGuards() throws {
      // Arrange
      let initial = "本文です。"
      let state = ActivationAndFoldHostState(markdown: initial, documentID: Self.docID)
      let detachedSession = NotulaEditorSession(documentID: Self.docID)
      let host = mount(ActivationAndFoldHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try #require(prepare(host))
      let activeHost = try #require(state.session.activeHost())
      let model = try #require(activeHost.model)
      let textClient = try #require(editorView as? NSTextInputClient)
      model.setCaret(TextPosition(paragraph: 0, offset: 4))

      // Act
      let detachedInsert = detachedSession.footnotes.insert(definition: "detached")
      let insertOutcome = state.session.footnotes.insert(definition: "初期定義")
      let afterInsert = model.document.exportMarkdown()
      let updateOutcome = state.session.footnotes.updateDefinition(label: "1", text: "更新後定義")
      let afterUpdate = model.document.exportMarkdown()

      let ref = try #require(state.session.footnotes.allReferences().first)
      state.isReadOnly = true
      pump(host.hosting)
      let readOnlyDelete = state.session.footnotes.deleteReference(ref)
      state.isReadOnly = false
      pump(host.hosting)

      textClient.setMarkedText(
        "かな",
        selectedRange: NSRange(location: 0, length: 2),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
      let composingDelete = state.session.footnotes.delete(label: "1")
      textClient.setMarkedText(
        "",
        selectedRange: NSRange(location: 0, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )

      let deleteOutcome = state.session.footnotes.deleteReference(ref)
      let afterDelete = model.document.exportMarkdown()
      let undoDelete = state.session.formatting.undo()
      let afterUndoDelete = model.document.exportMarkdown()
      let undoUpdate = state.session.formatting.undo()
      let undoInsert = state.session.formatting.undo()
      let afterUndoAll = model.document.exportMarkdown()

      let secondInsert = state.session.footnotes.insert(label: "note", definition: "定義")
      let deleteByLabel = state.session.footnotes.delete(label: "note")
      let afterDeleteByLabel = model.document.exportMarkdown()

      // Assert
      #expect(detachedInsert == .rejected(.detached))
      #expect(insertOutcome == .applied)
      #expect(afterInsert == "本文です[^1]。\n\n[^1]: 初期定義")
      #expect(updateOutcome == .applied)
      #expect(afterUpdate == "本文です[^1]。\n\n[^1]: 更新後定義")
      #expect(readOnlyDelete == .rejected(.readOnly))
      #expect(composingDelete == .rejected(.composing))
      #expect(deleteOutcome == .applied)
      #expect(afterDelete == initial)
      #expect(undoDelete == .applied)
      #expect(afterUndoDelete == afterUpdate)
      #expect(undoUpdate == .applied)
      #expect(undoInsert == .applied)
      #expect(afterUndoAll == initial)
      #expect(secondInsert == .applied)
      #expect(deleteByLabel == .applied)
      #expect(afterDeleteByLabel == initial)
    }

    @Test
    func blockProxyCalloutFold_AlertAndCustomCallout_TogglesEvacuatesCaretAndKeepsHistoryUnchanged()
      throws
    {
      // Arrange
      let source = """
        > [!NOTE]
        > Alert body 1
        > Alert body 2

        > [!ABSTRACT]- Summary title
        > Custom body 1

        After paragraph
        """
      let state = ActivationAndFoldHostState(markdown: source, documentID: Self.docID)
      let detachedSession = NotulaEditorSession(documentID: Self.docID)
      let host = mount(ActivationAndFoldHostView(state: state))
      defer { host.window.orderOut(nil) }
      _ = try #require(prepare(host))
      let activeHost = try #require(state.session.activeHost())
      let model = try #require(activeHost.model)
      let layout = try #require(activeHost.layout)
      let initialRevision = model.revision
      let initialHeight = layout.totalHeight

      // Act
      let detachedIsCollapsed = detachedSession.blocks.isCalloutCollapsed(atParagraph: 0)
      let detachedCurrentIsCollapsed = detachedSession.blocks.isCurrentCalloutCollapsed()
      let detachedToggle = detachedSession.blocks.toggleCalloutFold(atParagraph: 0)
      let detachedSet = detachedSession.blocks.setCalloutCollapsed(true, atParagraph: 0)
      let detachedToggleCurrent = detachedSession.blocks.toggleCurrentCalloutFold()
      let detachedSetCurrent = detachedSession.blocks.setCurrentCalloutCollapsed(true)

      model.setCaret(TextPosition(paragraph: 1, offset: 3))
      let isCurrentBefore = state.session.blocks.isCurrentCalloutCollapsed()
      let collapseAlertDelta = state.session.blocks.toggleCurrentCalloutFold()
      let isAlertCollapsed = state.session.blocks.isCalloutCollapsed(atParagraph: 0)
      let isCurrentAfterCollapse = state.session.blocks.isCurrentCalloutCollapsed()
      let caretAfterEvacuate = model.caret
      let heightAfterCollapse = layout.totalHeight

      let expandAlertDelta = state.session.blocks.setCurrentCalloutCollapsed(false)
      let isAlertExpanded = !state.session.blocks.isCalloutCollapsed(atParagraph: 0)
      let heightAfterAlertExpand = layout.totalHeight

      model.setCaret(TextPosition(paragraph: 5, offset: 2))
      let collapseCustomDelta = state.session.blocks.toggleCurrentCalloutFold()
      let isCustomCollapsed = state.session.blocks.isCalloutCollapsed(atParagraph: 4)
      let caretAfterCustomEvacuate = model.caret
      let heightAfterCustomCollapse = layout.totalHeight
      let expandCustomDelta = state.session.blocks.setCalloutCollapsed(false, atParagraph: 4)
      let isCustomExpanded = !state.session.blocks.isCalloutCollapsed(atParagraph: 4)
      let heightAfterCustomExpand = layout.totalHeight

      model.setCaret(TextPosition(paragraph: 7, offset: 0))
      let nonCalloutDelta = state.session.blocks.toggleCurrentCalloutFold()

      // Assert
      #expect(!detachedIsCollapsed)
      #expect(!detachedCurrentIsCollapsed)
      #expect(detachedToggle == 0)
      #expect(detachedSet == 0)
      #expect(detachedToggleCurrent == 0)
      #expect(detachedSetCurrent == 0)
      #expect(!isCurrentBefore)
      #expect(collapseAlertDelta <= 0)
      #expect(isAlertCollapsed)
      #expect(isCurrentAfterCollapse)
      #expect(caretAfterEvacuate == TextPosition(paragraph: 0, offset: 0))
      #expect(heightAfterCollapse < initialHeight)
      #expect(expandAlertDelta >= 0)
      #expect(isAlertExpanded)
      #expect(abs(heightAfterAlertExpand - initialHeight) < 0.5)
      #expect(collapseCustomDelta <= 0)
      #expect(isCustomCollapsed)
      #expect(caretAfterCustomEvacuate == TextPosition(paragraph: 4, offset: 0))
      #expect(heightAfterCustomCollapse < initialHeight)
      #expect(expandCustomDelta >= 0)
      #expect(isCustomExpanded)
      #expect(abs(heightAfterCustomExpand - initialHeight) < 0.5)
      #expect(nonCalloutDelta == 0)
      #expect(model.revision == initialRevision)
      #expect(!model.history.canUndo)
    }

    private func prepare(
      _ host: (window: NSWindow, hosting: NSHostingView<ActivationAndFoldHostView>)
    ) -> NSView? {
      guard let view = findEditorView(in: host.hosting) else { return nil }
      host.window.makeFirstResponder(view)
      return view
    }

    private func moveCaret(in view: NSView, to offset: Int) {
      view.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
      for _ in 0..<offset {
        view.doCommand(by: #selector(NSResponder.moveRight(_:)))
      }
    }

    private func characterWindowPoint(
      in view: NSView,
      window: NSWindow,
      characterOffset: Int
    ) -> NSPoint? {
      guard let client = view as? NSTextInputClient else { return nil }
      let screenRect = client.firstRect(
        forCharacterRange: NSRange(location: characterOffset, length: 1),
        actualRange: nil
      )
      return window.convertPoint(fromScreen: NSPoint(x: screenRect.midX, y: screenRect.midY))
    }

    private func windowPoint(forLayoutPoint point: CGPoint, in view: NSView) -> NSPoint {
      view.convert(point, to: nil)
    }

    private func click(
      in view: NSView,
      window: NSWindow,
      at point: NSPoint,
      modifiers: NSEvent.ModifierFlags = [],
      clickCount: Int = 1
    ) {
      if let event = NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: point,
        modifierFlags: modifiers,
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 0,
        clickCount: clickCount,
        pressure: 1
      ) {
        view.mouseDown(with: event)
      }
    }

    private func pressCommandReturn(in view: NSView, window: NSWindow) {
      if let event = NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: .command,
        timestamp: 0,
        windowNumber: window.windowNumber,
        context: nil,
        characters: "\r",
        charactersIgnoringModifiers: "\r",
        isARepeat: false,
        keyCode: 36
      ) {
        view.keyDown(with: event)
      }
    }

    private func mount<V: View>(_ view: V) -> (window: NSWindow, hosting: NSHostingView<V>) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 480, height: 360)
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
  }
#endif
