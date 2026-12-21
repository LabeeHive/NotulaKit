#if os(macOS)
  import AppKit
  import Foundation
  import NotulaKit
  import NotulaKitEditor
  import Observation
  import SwiftUI
  import Testing

  @MainActor
  @Observable
  private final class ActiveStylesHostState {
    var markdown: String
    let session: NotulaEditorSession

    init(markdown: String, documentID: UUID) {
      self.markdown = markdown
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct ActiveStylesHostView: View {
    @Bindable var state: ActiveStylesHostState

    var body: some View {
      NotulaMarkdownEditor(markdown: $state.markdown, accessibilityLabel: "ActiveStyles Editor")
        .editorSession(state.session)
    }
  }

  private struct StyleTransitionSnapshot: Equatable {
    let beforeApply: Set<InlineStyle>?
    let afterApply: Set<InlineStyle>?
    let afterUndo: Set<InlineStyle>?
    let afterRedo: Set<InlineStyle>?
  }

  @MainActor
  struct NotulaMarkdownEditorActiveStylesTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x07, 0x01))
    private static let testedStyles: [InlineStyle] = [.bold, .italic, .strike, .highlight, .code]

    @Test func editor_MultiParagraphFullSelection_MatchesActiveStylesRegardlessOfDirection() {
      // Arrange
      var forwardSnapshots: [StyleTransitionSnapshot] = []
      var backwardSnapshots: [StyleTransitionSnapshot] = []

      // Act
      for style in Self.testedStyles {
        let forward = recordTransitions(style: style) { editorView in
          editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
          editorView.doCommand(
            by: #selector(NSResponder.moveToEndOfDocumentAndModifySelection(_:)))
        }
        let backward = recordTransitions(style: style) { editorView in
          editorView.doCommand(by: #selector(NSResponder.moveToEndOfDocument(_:)))
          editorView.doCommand(
            by: #selector(NSResponder.moveToBeginningOfDocumentAndModifySelection(_:)))
        }
        forwardSnapshots.append(forward)
        backwardSnapshots.append(backward)
      }

      // Assert
      #expect(forwardSnapshots == backwardSnapshots)
      for (index, style) in Self.testedStyles.enumerated() {
        #expect(forwardSnapshots[index].beforeApply == [])
        #expect(forwardSnapshots[index].afterApply == [style])
        #expect(forwardSnapshots[index].afterUndo == [])
        #expect(forwardSnapshots[index].afterRedo == [style])
      }
    }

    @Test
    func
      editor_MultiParagraphPartialAndNextParagraphStartSelection_MatchesActiveStylesRegardlessOfDirection()
    {
      // Arrange
      var partialForward: [StyleTransitionSnapshot] = []
      var partialBackward: [StyleTransitionSnapshot] = []
      var nextParagraphStartForward: [StyleTransitionSnapshot] = []
      var nextParagraphStartBackward: [StyleTransitionSnapshot] = []

      // Act
      for style in Self.testedStyles {
        partialForward.append(
          recordTransitions(style: style) { editorView in
            editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
            for _ in 0..<2 {
              editorView.doCommand(by: #selector(NSResponder.moveRight(_:)))
            }
            for _ in 0..<5 {
              editorView.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
            }
          })
        partialBackward.append(
          recordTransitions(style: style) { editorView in
            editorView.doCommand(by: #selector(NSResponder.moveToEndOfDocument(_:)))
            for _ in 0..<2 {
              editorView.doCommand(by: #selector(NSResponder.moveLeft(_:)))
            }
            for _ in 0..<5 {
              editorView.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
            }
          })
        nextParagraphStartForward.append(
          recordTransitions(style: style) { editorView in
            editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
            editorView.doCommand(
              by: #selector(NSResponder.moveToEndOfParagraphAndModifySelection(_:)))
            editorView.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
          })
        nextParagraphStartBackward.append(
          recordTransitions(style: style) { editorView in
            editorView.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
            editorView.doCommand(by: #selector(NSResponder.moveDown(_:)))
            editorView.doCommand(
              by: #selector(NSResponder.moveToBeginningOfDocumentAndModifySelection(_:)))
          })
      }

      // Assert
      #expect(partialForward == partialBackward)
      #expect(nextParagraphStartForward == nextParagraphStartBackward)
      for (index, style) in Self.testedStyles.enumerated() {
        #expect(partialForward[index].beforeApply == [])
        #expect(partialForward[index].afterApply == [style])
        #expect(partialForward[index].afterUndo == [])
        #expect(partialForward[index].afterRedo == [style])
        #expect(nextParagraphStartForward[index].beforeApply == [])
        #expect(nextParagraphStartForward[index].afterApply == [style])
        #expect(nextParagraphStartForward[index].afterUndo == [])
        #expect(nextParagraphStartForward[index].afterRedo == [style])
      }
    }

    private func recordTransitions(
      style: InlineStyle,
      select: (NSView) -> Void
    ) -> StyleTransitionSnapshot {
      let state = ActiveStylesHostState(markdown: "第一段落\n第二段落", documentID: Self.docID)
      let host = mount(ActiveStylesHostView(state: state))
      defer { host.window.orderOut(nil) }
      guard let editorView = findEditorView(in: host.hosting) else {
        return StyleTransitionSnapshot(
          beforeApply: nil, afterApply: nil, afterUndo: nil, afterRedo: nil)
      }
      host.window.makeFirstResponder(editorView)
      select(editorView)
      let beforeApply = state.session.selection?.activeStyles
      _ = state.session.formatting.toggle(style)
      let afterApply = state.session.selection?.activeStyles
      _ = state.session.formatting.undo()
      let afterUndo = state.session.selection?.activeStyles
      _ = state.session.formatting.redo()
      select(editorView)
      let afterRedo = state.session.selection?.activeStyles
      return StyleTransitionSnapshot(
        beforeApply: beforeApply,
        afterApply: afterApply,
        afterUndo: afterUndo,
        afterRedo: afterRedo
      )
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
