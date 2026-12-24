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
  private final class MetricsExportHostState {
    var markdown: String
    var exportStrategy: EditorExportStrategy
    var onMetrics: ((EditMetrics) -> Void)?
    let session: NotulaEditorSession

    init(
      markdown: String,
      documentID: UUID,
      exportStrategy: EditorExportStrategy = .immediate,
      onMetrics: ((EditMetrics) -> Void)? = nil
    ) {
      self.markdown = markdown
      self.exportStrategy = exportStrategy
      self.onMetrics = onMetrics
      session = NotulaEditorSession(documentID: documentID)
    }
  }

  private struct MetricsExportHostView: View {
    @Bindable var state: MetricsExportHostState

    var body: some View {
      NotulaMarkdownEditor(
        markdown: $state.markdown, accessibilityLabel: "Metrics Editor"
      )
      .editorSession(state.session)
      .exportStrategy(state.exportStrategy)
      .onMetrics(state.onMetrics)
    }
  }

  @MainActor
  struct NotulaMarkdownEditorMetricsAndExportStrategyTests {
    private static let docID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x02))

    @Test func onMetrics_ImmediateStrategy_EmitsOncePerEditToModifierAndSession() throws {
      // Arrange
      var modifierSamples: [EditMetrics] = []
      var sessionSamples: [EditMetrics] = []
      let state = MetricsExportHostState(
        markdown: "Hello world\nSecond line",
        documentID: Self.docID,
        exportStrategy: .immediate,
        onMetrics: { modifierSamples.append($0) }
      )
      state.session.onMetrics = { sessionSamples.append($0) }
      let host = mount(MetricsExportHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      editorView.model.setCaret(TextPosition(paragraph: 0, offset: 5))

      // Act
      editorView.edit { editorView.model.insert("!") }

      // Assert
      #expect(modifierSamples.count == 1)
      #expect(sessionSamples.count == 1)
      let metric = try #require(modifierSamples.first)
      #expect(metric == sessionSamples.first)
      #expect(metric.modelMilliseconds >= 0)
      #expect(metric.layoutMilliseconds >= 0)
      #expect(metric.exportMilliseconds > 0)
      #expect(
        abs(
          metric.totalMilliseconds
            - (metric.modelMilliseconds + metric.layoutMilliseconds + metric.exportMilliseconds))
          < 0.0001
      )
      #expect(metric.rebuiltParagraphs >= 1)
      #expect(!state.session.hasPendingExport)
      #expect(state.markdown == "Hello! world\nSecond line")
    }

    @Test func exportStrategy_Debounced_DefersExportUntilFlushAndReportsMetrics() throws {
      // Arrange
      var modifierSamples: [EditMetrics] = []
      let state = MetricsExportHostState(
        markdown: "Initial text",
        documentID: Self.docID,
        exportStrategy: .debounced(.milliseconds(250)),
        onMetrics: { modifierSamples.append($0) }
      )
      let host = mount(MetricsExportHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      editorView.model.setCaret(TextPosition(paragraph: 0, offset: 12))

      // Act
      editorView.edit { editorView.model.insert(" updated") }
      let hadPendingBeforeFlush = state.session.hasPendingExport
      let markdownBeforeFlush = state.markdown
      let countAfterEdit = modifierSamples.count
      let exportAfterEdit = modifierSamples.last?.exportMilliseconds
      state.session.flushExport()

      // Assert
      #expect(hadPendingBeforeFlush)
      #expect(markdownBeforeFlush == "Initial text")
      #expect(countAfterEdit == 1)
      #expect(exportAfterEdit == 0)
      #expect(!state.session.hasPendingExport)
      #expect(state.markdown == "Initial text updated")
      #expect(modifierSamples.count == 2)
      let flushedMetric = try #require(modifierSamples.last)
      #expect(flushedMetric.exportMilliseconds > 0)
    }

    @Test func exportStrategy_Debounced_ExportsAutomaticallyAfterDelay() async throws {
      // Arrange
      let state = MetricsExportHostState(
        markdown: "Alpha",
        documentID: Self.docID,
        exportStrategy: .debounced(.milliseconds(40))
      )
      let host = mount(MetricsExportHostView(state: state))
      defer { host.window.orderOut(nil) }
      let editorView = try prepare(host)
      editorView.model.setCaret(TextPosition(paragraph: 0, offset: 5))

      // Act
      var isPendingRightAfterEdit = false
      await withCheckedContinuation { continuation in
        var hasResumed = false
        state.session.onMetrics = { metrics in
          guard !hasResumed, metrics.exportMilliseconds > 0 else { return }
          hasResumed = true
          continuation.resume()
        }
        editorView.edit { editorView.model.insert(" Beta") }
        isPendingRightAfterEdit = state.session.hasPendingExport
      }

      // Assert
      #expect(isPendingRightAfterEdit)
      #expect(!state.session.hasPendingExport)
      #expect(state.markdown == "Alpha Beta")
    }

    private func prepare(_ host: (window: NSWindow, hosting: NSHostingView<MetricsExportHostView>))
      throws -> NoteTextView
    {
      let editorView = try #require(findEditorView(in: host.hosting) as? NoteTextView)
      editorView.widthDidChange(600)
      host.window.makeFirstResponder(editorView)
      pump(host.hosting)
      return editorView
    }

    private func mount(_ view: MetricsExportHostView) -> (
      window: NSWindow, hosting: NSHostingView<MetricsExportHostView>
    ) {
      let hosting = NSHostingView(rootView: view)
      hosting.frame = NSRect(x: 0, y: 0, width: 640, height: 360)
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
