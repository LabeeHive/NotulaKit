import Darwin
import NotulaKit
import NotulaKitUIKit
import NotulaMarkdownKit
import QuartzCore
import UIKit

@MainActor
final class BenchRunner {
  private struct Phase {
    var work: [Double] = []
    var commit: [Double] = []
    var cpu = 0.0
  }

  private struct SoakRNG {
    private var state: UInt64

    init(seed: UInt64) {
      state = seed
    }

    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var value = state
      value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
      value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
      return value ^ (value >> 31)
    }

    mutating func nextInt(upperBound: Int) -> Int {
      guard upperBound > 0 else { return 0 }
      return Int(next() % UInt64(upperBound))
    }
  }

  private struct SoakStats {
    let mean: Double
    let median: Double
    let p95: Double
    let max: Double

    init(samples: [Double]) {
      guard !samples.isEmpty else {
        mean = 0
        median = 0
        p95 = 0
        max = 0
        return
      }
      let sorted = samples.sorted()
      let total = sorted.reduce(0, +)
      mean = total / Double(sorted.count)
      median = sorted[sorted.count / 2]
      p95 = sorted[min(sorted.count - 1, sorted.count * 95 / 100)]
      max = sorted[sorted.count - 1]
    }
  }

  private static let soakSnippets = [
    "あ", "い", "う", "え", "お", "a", "b", "c", " ", "。", "、",
    "テスト", "編集", "note", "**太字**", "`code`",
  ]
  private static let soakPlainPastes = [
    "貼り付け行1\n貼り付け行2\n貼り付け行3",
    "first pasted line\nsecond pasted line",
    "段落Aのテキスト\n段落Bのテキスト",
  ]
  private static let soakMarkdownPastes = [
    "## 貼り付け見出し\n- 項目1\n- 項目2",
    "> 引用ブロックの貼り付け\n通常の本文行です。",
    "- [ ] タスクA\n- [x] タスクB",
  ]

  private let host: UIViewController
  private let lines: Int
  private let clock = ContinuousClock()

  init(host: UIViewController, lines: Int = 300) {
    self.host = host
    self.lines = lines
  }

  // MARK: Run

  func run() -> Int32 {
    let source = Samples.stress(lines: lines)
    let baseline = Self.footprint()
    var opens: [Double] = []
    var editor = makeEditor(source)
    for _ in 0..<3 {
      let start = clock.now
      editor = makeEditor(source)
      CATransaction.flush()
      opens.append(Self.milliseconds(clock.now - start))
    }
    let afterOpen = Self.footprint()
    let exported = editor.exportedMarkdown == source
    let keys = typeKeys(into: editor)
    let afterTyping = Self.footprint()
    let frames = scroll(editor)
    let afterScroll = Self.footprint()
    emit("open ms", opens)
    emit("keystroke work ms", keys.work)
    emit("keystroke commit ms", keys.commit)
    emit(String(format: "40 keys CPU ms: %.2f", keys.cpu))
    emit("scroll frame work ms", frames.work)
    emit("scroll frame commit ms", frames.commit)
    emit(String(format: "scroll %d frames CPU ms: %.2f", frames.work.count, frames.cpu))
    emit(
      String(
        format: "footprint MB: baseline %.1f, open %.1f, typing %.1f, scroll %.1f, peak %.1f",
        Self.megabytes(baseline.current), Self.megabytes(afterOpen.current),
        Self.megabytes(afterTyping.current), Self.megabytes(afterScroll.current),
        Self.megabytes(afterScroll.peak)))
    emit("live layouts after scroll: \(editor.layout.liveLayoutCount)")
    emit("load byte-identical: \(exported)")
    let landed = editor.exportedMarkdown.count == source.count + 40
    emit("40 keys landed: \(landed)")
    write("BENCH done")
    return exported && landed ? 0 : 1
  }

  func runSoak(steps: Int = 20_000) -> Int32 {
    let seed = UInt64(0x9D83_8C23_0000_0001)
    let maxHistoryEntries = 200
    let checkInterval = 2_000
    let initialLines = max(1, lines)
    let maxTargetLines = max(initialLines * 2, 600)
    var virtualTime = 0.0
    let history = History(
      groupDelay: 0.5, maxEntries: maxHistoryEntries, now: { virtualTime })
    let model = EditorModel(markdown: Samples.stress(lines: initialLines), history: history)
    let width = max(host.view.bounds.width, 390)
    let height = max(host.view.bounds.height, 844)
    let layout = NoteLayout(width: width, theme: .standard(dark: false, bodySize: 17))
    let screen = CGRect(x: 0, y: 0, width: width, height: height)
    layout.update(model)
    layout.prepare(visible: screen)
    model.setCaret(TextPosition(paragraph: initialLines / 2, offset: 0))

    let startFootprint = Self.megabytes(Self.footprint().current)
    let windowSize = min(1_000, max(1, steps / 5))
    let lateWindowStart = max(0, steps - windowSize)
    var earlySamples: [Double] = []
    earlySamples.reserveCapacity(windowSize)
    var lateSamples: [Double] = []
    lateSamples.reserveCapacity(windowSize)

    var rng = SoakRNG(seed: seed)
    var maxHistoryDepth = model.history.depth
    var roundTripChecks = 0
    var roundTripFailures = 0
    var firstFailureStep: Int?
    var modelErrorCount = 0
    var layoutMismatchCount = 0

    for step in 0..<steps {
      virtualTime += 0.2
      let started = clock.now
      applySoakStep(to: model, rng: &rng, maxTargetLines: maxTargetLines)
      layout.update(model)
      let elapsed = Self.milliseconds(clock.now - started)

      if step < windowSize { earlySamples.append(elapsed) }
      if step >= lateWindowStart { lateSamples.append(elapsed) }

      if (step + 1) % 50 == 0 {
        _ = layout.prepare(visible: screen)
      }

      if model.history.depth > maxHistoryDepth {
        maxHistoryDepth = model.history.depth
      }
      if model.lastError != nil {
        modelErrorCount += 1
      }
      if layout.count != model.document.count {
        layoutMismatchCount += 1
      }

      let isCheckStep = (step + 1) % checkInterval == 0 || step + 1 == steps
      if isCheckStep {
        roundTripChecks += 1
        let exported = model.document.exportMarkdown()
        if !Self.isRoundTripIdentical(exported) {
          roundTripFailures += 1
          if firstFailureStep == nil { firstFailureStep = step + 1 }
        }
      }
    }

    let endMemory = Self.footprint()
    let endFootprint = Self.megabytes(endMemory.current)
    let peakFootprint = Self.megabytes(endMemory.peak)
    let memoryDelta = endFootprint - startFootprint
    let earlyStats = SoakStats(samples: earlySamples)
    let lateStats = SoakStats(samples: lateSamples)

    write(String(format: "--- soak (%d steps, seed 0x%016llx)", steps, seed))
    write(
      String(
        format:
          "early phase (%d steps): mean %8.4f ms   median %8.4f ms   p95 %8.4f ms   max %8.4f ms",
        earlySamples.count, earlyStats.mean, earlyStats.median, earlyStats.p95, earlyStats.max))
    write(
      String(
        format:
          "late phase  (%d steps): mean %8.4f ms   median %8.4f ms   p95 %8.4f ms   max %8.4f ms",
        lateSamples.count, lateStats.mean, lateStats.median, lateStats.p95, lateStats.max))
    write(
      String(
        format: "memory: start %6.2f MB   end %6.2f MB   peak %6.2f MB   delta %+.2f MB",
        startFootprint, endFootprint, peakFootprint, memoryDelta))
    write(
      "history: final \(model.history.depth)   max \(maxHistoryDepth)   limit \(maxHistoryEntries)")
    write(
      "round-trip idempotence: \(roundTripChecks - roundTripFailures)/\(roundTripChecks) passed")
    write("document: paragraphs \(model.document.count)   layout live \(layout.liveLayoutCount)")

    var failures: [String] = []
    if maxHistoryDepth > maxHistoryEntries {
      failures.append("history depth \(maxHistoryDepth) exceeded limit \(maxHistoryEntries)")
    }
    if roundTripFailures > 0 {
      let stepDescription = firstFailureStep.map { "first at step \($0)" } ?? "unknown step"
      failures.append(
        "round-trip idempotence failed \(roundTripFailures)/\(roundTripChecks) (\(stepDescription))"
      )
    }
    if modelErrorCount > 0 {
      failures.append("model recorded \(modelErrorCount) error(s)")
    }
    if layoutMismatchCount > 0 {
      failures.append("layout paragraph count mismatched \(layoutMismatchCount) time(s)")
    }
    if memoryDelta > 256 {
      failures.append(String(format: "memory growth %.2f MB exceeded 256 MB", memoryDelta))
    }
    let maxAllowedMedian = max(earlyStats.median * 10, 5.0)
    if lateStats.median > maxAllowedMedian {
      failures.append(
        String(
          format: "late median %.4f ms exceeded threshold %.4f ms",
          lateStats.median, maxAllowedMedian))
    }
    let maxAllowedMean = max(earlyStats.mean * 10, 5.0)
    if lateStats.mean > maxAllowedMean {
      failures.append(
        String(
          format: "late mean %.4f ms exceeded threshold %.4f ms",
          lateStats.mean, maxAllowedMean))
    }
    let maxAllowedP95 = max(earlyStats.p95 * 10, 15.0)
    if lateStats.p95 > maxAllowedP95 {
      failures.append(
        String(
          format: "late p95 %.4f ms exceeded threshold %.4f ms",
          lateStats.p95, maxAllowedP95))
    }

    if !failures.isEmpty {
      for failure in failures {
        write("FAIL: \(failure)")
      }
      return 1
    }
    write("soak: PASS")
    return 0
  }

  // MARK: Phases

  private func makeEditor(_ markdown: String) -> NoteEditorView {
    for previous in host.view.subviews.compactMap({ $0 as? NoteEditorView }) {
      previous.removeFromSuperview()
    }
    let editor = NoteEditorView(markdown: markdown, width: host.view.bounds.width)
    editor.frame = host.view.bounds
    host.view.addSubview(editor)
    editor.layoutIfNeeded()
    return editor
  }

  private func typeKeys(into editor: NoteEditorView) -> Phase {
    let paragraph = lines / 2
    let end = editor.model.linear(
      TextPosition(
        paragraph: paragraph, offset: editor.model.document.paragraphs[paragraph].length))
    editor.selectedTextRange = NoteTextRange(end..<end)
    CATransaction.flush()
    return measure(steps: 40) { _ in
      editor.insertText("a")
      return true
    }
  }

  private func scroll(_ editor: NoteEditorView) -> Phase {
    editor.contentOffset = .zero
    editor.layoutIfNeeded()
    CATransaction.flush()
    let limit = max(0, editor.contentSize.height - editor.bounds.height)
    return measure(steps: 240) { step in
      let offset = min(CGFloat(step + 1) * 40, limit)
      editor.contentOffset = CGPoint(x: 0, y: offset)
      editor.layoutIfNeeded()
      return offset < limit
    }
  }

  private func measure(steps: Int, _ step: (Int) -> Bool) -> Phase {
    var phase = Phase()
    let cpuStart = Self.threadCPU()
    for index in 0..<steps {
      let start = clock.now
      let isContinuing = step(index)
      let worked = clock.now
      CATransaction.flush()
      phase.work.append(Self.milliseconds(worked - start))
      phase.commit.append(Self.milliseconds(clock.now - worked))
      if !isContinuing { break }
    }
    phase.cpu = Self.threadCPU() - cpuStart
    return phase
  }

  private func applySoakStep(to model: EditorModel, rng: inout SoakRNG, maxTargetLines: Int) {
    let roll = rng.nextInt(upperBound: 100)
    if model.document.count > maxTargetLines && roll >= 50 && roll < 68 {
      let startParagraph = rng.nextInt(upperBound: max(1, model.document.count - 12))
      let endParagraph = min(model.document.count - 1, startParagraph + 8)
      let endOffset = model.document.paragraphs[endParagraph].length
      model.select(
        anchor: TextPosition(paragraph: startParagraph, offset: 0),
        head: TextPosition(paragraph: endParagraph, offset: endOffset))
      _ = model.deleteSelection()
    } else if roll < 38 {
      model.insert(Self.soakSnippets[rng.nextInt(upperBound: Self.soakSnippets.count)])
    } else if roll < 50 {
      model.newline()
    } else if roll < 68 {
      if rng.nextInt(upperBound: 4) == 0 {
        model.deleteForward()
      } else {
        model.deleteBackward()
      }
    } else if roll < 78 {
      model.undo()
    } else if roll < 84 {
      model.redo()
    } else if roll < 90 {
      if rng.nextInt(upperBound: 2) == 0 {
        model.insert(Self.soakPlainPastes[rng.nextInt(upperBound: Self.soakPlainPastes.count)])
      } else {
        model.insertMarkdown(
          Self.soakMarkdownPastes[rng.nextInt(upperBound: Self.soakMarkdownPastes.count)])
      }
    } else if roll < 96 {
      toggleSoakBlock(in: model, choice: rng.nextInt(upperBound: 4))
    } else {
      let paragraphIndex = rng.nextInt(upperBound: model.document.count)
      let length = model.document.paragraphs[paragraphIndex].length
      let offset = rng.nextInt(upperBound: length + 1)
      model.setCaret(TextPosition(paragraph: paragraphIndex, offset: offset))
    }
  }

  private func toggleSoakBlock(in model: EditorModel, choice: Int) {
    model.setBlock { current in
      switch choice {
      case 0:
        if case .heading = current.kind { return .paragraph }
        return BlockStyle(kind: .heading(level: 2), quote: current.quote)
      case 1:
        if case .bullet(_, nil) = current.kind { return .paragraph }
        return BlockStyle(
          kind: .bullet(marker: 0x2D, task: nil), depth: current.depth, quote: current.quote)
      case 2:
        if case .bullet(_, .some) = current.kind { return .paragraph }
        return BlockStyle(
          kind: .bullet(marker: 0x2D, task: .open), depth: current.depth, quote: current.quote)
      default:
        return .paragraph
      }
    }
  }

  // MARK: Reporting

  private func emit(_ label: String, _ values: [Double]) {
    let sorted = values.sorted()
    guard !sorted.isEmpty else {
      write("[\(lines) lines] \(label): none")
      return
    }
    write(
      String(
        format: "[%d lines] %@: median %.3f, p90 %.3f, max %.3f (n=%d)", lines, label,
        sorted[sorted.count / 2], sorted[min(sorted.count - 1, sorted.count * 9 / 10)],
        sorted[sorted.count - 1], sorted.count))
  }

  private func emit(_ line: String) {
    write("[\(lines) lines] \(line)")
  }

  private func write(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
  }

  // MARK: Measurement

  private static func milliseconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000
      + Double(duration.components.attoseconds) / 1_000_000_000_000_000
  }

  private static func threadCPU() -> Double {
    Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000
  }

  private static func megabytes(_ bytes: UInt64) -> Double {
    Double(bytes) / 1_048_576
  }

  private static func footprint() -> (current: UInt64, peak: UInt64) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    guard result == KERN_SUCCESS else { return (0, 0) }
    return (info.phys_footprint, UInt64(info.ledger_phys_footprint_peak))
  }

  private static func isRoundTripIdentical(_ markdown: String) -> Bool {
    let reexported = NoteDocument(markdown: markdown).exportMarkdown()
    return markdown.utf8.elementsEqual(reexported.utf8)
  }
}
