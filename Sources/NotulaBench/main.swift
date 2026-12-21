import CoreGraphics
import Foundation
import NotulaKit
import NotulaMarkdownKit

let live = FileHandle.standardOutput

func emit(_ line: String) {
  live.write(Data((line + "\n").utf8))
}

func makeHistory(groupDelay: Double) -> History {
  History(groupDelay: groupDelay, maxEntries: 200, now: { Date.timeIntervalSinceReferenceDate })
}

func measure(_ label: String, iterations: Int, _ body: () -> Void) {
  let clock = ContinuousClock()
  var samples: [Double] = []
  for _ in 0..<iterations {
    let start = clock.now
    body()
    let parts = (clock.now - start).components
    samples.append(Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15)
  }
  samples.sort()
  let median = samples[samples.count / 2]
  let worst = samples.last ?? 0
  emit(String(format: "%-58@ median %9.4f ms   max %9.4f ms", label as NSString, median, worst))
}

func stress(lines: Int) -> String {
  (0..<lines).map { index -> String in
    switch index % 10 {
    case 0: return "## セクション \(index / 10)"
    case 1, 2: return "- [ ] タスク \(index) **重要** と `code` と [リンク](https://example.com/\(index))"
    case 3: return "  - 入れ子 \(index) *斜体* ~~取り消し~~"
    case 4: return "> 引用 \(index) 日本語の文章がここに続きます。"
    default: return "本文 \(index): 吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。"
    }
  }.joined(separator: "\n")
}

let requestedSizes = ProcessInfo.processInfo.environment["BENCH_SIZES"]?
  .split(separator: ",").compactMap { Int($0) }
let timingSizes =
  CommandLine.arguments.contains("--memory") || CommandLine.arguments.contains("--adversarial")
    || CommandLine.arguments.contains("--soak")
  ? [] : (requestedSizes ?? [30, 300, 3000])
for lines in timingSizes {
  let source = stress(lines: lines)
  emit("--- \(lines) lines, \(source.utf16.count) UTF-16 units")
  measure("import Markdown -> internal structure", iterations: 30) {
    _ = NoteDocument(markdown: source)
  }
  let document = NoteDocument(markdown: source)
  measure("export untouched (original lines reused)", iterations: 30) {
    _ = document.exportMarkdown()
  }
  let normalized = document.contents.map {
    LineContent(text: $0.text, spans: $0.spans, block: $0.block)
  }
  measure("export fully normalized (every line printed)", iterations: 30) {
    _ = MarkdownCodec.exportMarkdown(normalized)
  }
  let layoutModel = EditorModel(markdown: source, history: makeHistory(groupDelay: 0.5))
  measure("layout all paragraphs (CoreText, cold)", iterations: 10) {
    let layout = NoteLayout(width: 480, theme: .standard(dark: false))
    layout.update(layoutModel)
  }
  let model = EditorModel(markdown: source, history: makeHistory(groupDelay: 0.5))
  let layout = NoteLayout(width: 480, theme: .standard(dark: false))
  layout.update(model)
  model.setCaret(TextPosition(paragraph: lines / 2, offset: 3))
  measure("keystroke: insert + relayout + export", iterations: 200) {
    model.insert("あ")
    layout.update(model)
    _ = model.document.exportMarkdown()
  }
  let incrementalModel = EditorModel(markdown: source, history: makeHistory(groupDelay: 0.5))
  let incrementalLayout = NoteLayout(width: 480, theme: .standard(dark: false))
  let incrementalExporter = IncrementalMarkdownExporter()
  incrementalLayout.update(incrementalModel)
  _ = incrementalExporter.export(document: incrementalModel.document)
  incrementalModel.setCaret(TextPosition(paragraph: lines / 2, offset: 3))
  measure("keystroke: insert + relayout + incremental export", iterations: 200) {
    incrementalModel.insert("あ")
    incrementalLayout.update(incrementalModel)
    _ = incrementalExporter.export(document: incrementalModel.document)
  }
  measure("keystroke: insert only (model + input rules)", iterations: 200) {
    model.insert("い")
  }
  let undoModel = EditorModel(markdown: source, history: makeHistory(groupDelay: 0))
  undoModel.setCaret(TextPosition(paragraph: lines / 2, offset: 3))
  for _ in 0..<60 { undoModel.insert("う") }
  measure("undo one step (each keystroke its own entry)", iterations: 50) {
    undoModel.undo()
  }
  let probe = EditorModel(markdown: source, history: makeHistory(groupDelay: 0.5))
  let middle = probe.linearLength / 2
  measure("structure fixups scan (document already valid)", iterations: 200) {
    _ = StructureRules.fixups(probe.document)
  }
  measure("linear: linearStart(of: middle paragraph)", iterations: 200) {
    _ = probe.linearStart(of: lines / 2)
  }
  measure("linear: position(linear: middle)", iterations: 200) {
    _ = probe.position(linear: middle)
  }
  measure("find: matches(of:) over the document", iterations: 30) {
    _ = probe.matches(of: "猫")
  }
  let typing = EditorModel(markdown: source, history: makeHistory(groupDelay: 0.5))
  let typingLayout = NoteLayout(width: 480, theme: .standard(dark: false))
  typingLayout.update(typing)
  typing.setCaret(TextPosition(paragraph: lines / 2 + 5, offset: 3))
  measure("keystroke: insert + layout.update (no export)", iterations: 200) {
    typing.insert("え")
    typingLayout.update(typing)
  }
  let screen = CGRect(x: 0, y: 0, width: 480, height: 800)
  measure("prepare first screen (CoreText layout, cold)", iterations: 30) {
    let cold = NoteLayout(width: 480, theme: .standard(dark: false))
    cold.update(probe)
    cold.prepare(visible: screen)
  }
  let drawLayout = NoteLayout(width: 480, theme: .standard(dark: false))
  drawLayout.update(probe)
  drawLayout.prepare(visible: screen)
  let canvas = CGContext(
    data: nil, width: 960, height: 1600, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
      | CGBitmapInfo.byteOrder32Little.rawValue)
  measure("draw first screen into a 2x bitmap (layouts warm)", iterations: 100) {
    if let canvas {
      canvas.clear(CGRect(x: 0, y: 0, width: 960, height: 1600))
      drawLayout.draw(in: canvas, rect: screen)
    }
  }
  let splitting = EditorModel(markdown: source, history: makeHistory(groupDelay: 0.5))
  let splittingLayout = NoteLayout(width: 480, theme: .standard(dark: false))
  splittingLayout.update(splitting)
  splitting.setCaret(TextPosition(paragraph: lines / 2 + 5, offset: 3))
  measure("structural edit: newline + backspace (model only)", iterations: 100) {
    splitting.newline()
    splitting.deleteBackward()
  }
  measure("structural edit: newline + backspace + layout.update", iterations: 100) {
    splitting.newline()
    splittingLayout.update(splitting)
    splitting.deleteBackward()
    splittingLayout.update(splitting)
  }
  let grouped = EditorModel(markdown: source, history: makeHistory(groupDelay: 1e9))
  grouped.setCaret(TextPosition(paragraph: lines / 2 + 5, offset: 3))
  for _ in 0..<2000 { grouped.insert("お") }
  measure("keystroke: insert only, after 2000 grouped keystrokes", iterations: 200) {
    grouped.insert("か")
  }
}

func adversarialLines(units: Int) -> [(String, [UInt16])] {
  var backticks: [UInt16] = []
  var length = 1
  while backticks.count < units {
    backticks += [UInt16](repeating: 0x60, count: length) + [0x61]
    length += 1
  }
  let parens = Array("https://example.com/a".utf16) + [UInt16](repeating: 0x29, count: units)
  let half = units / 6
  let emphasis =
    Array(String(repeating: "_a ", count: half).utf16)
    + Array(String(repeating: "a* ", count: half).utf16)
  return [
    ("backtick runs of growing length, none closed", backticks),
    ("URL followed by a run of ')'", parens),
    ("'_' openers then '*' closers, none matching", emphasis),
  ]
}

if CommandLine.arguments.contains("--adversarial") {
  let sizes =
    ProcessInfo.processInfo.environment["ADVERSARIAL_SIZES"]?
    .split(separator: ",").compactMap { Int($0) } ?? [2_000, 8_000, 32_000]
  for units in sizes {
    emit("--- adversarial \(units) UTF-16 units")
    for (label, line) in adversarialLines(units: units) {
      measure("inline parse: \(label)", iterations: 5) {
        _ = InlineParser.parse(line)
      }
    }
  }
  exit(0)
}

func peakFootprint() -> Double {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(
    MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
  let result = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  return result == KERN_SUCCESS ? Double(info.ledger_phys_footprint_peak) / 1_048_576 : -1
}

func footprint() -> Double {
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

let memorySizes = CommandLine.arguments.contains("--memory") ? [30, 3000] : []
if !memorySizes.isEmpty { emit("--- memory (phys_footprint of this process)") }
let baseline = footprint()
var keep: [(EditorModel, NoteLayout)] = []
for lines in memorySizes {
  let before = footprint()
  let model = EditorModel(markdown: stress(lines: lines), history: makeHistory(groupDelay: 0.5))
  let layout = NoteLayout(width: 480, theme: .standard(dark: false))
  layout.update(model)
  keep.append((model, layout))
  emit(
    String(
      format: "%5d lines: +%.2f MB (model + all paragraph layouts)", lines, footprint() - before))
}
if !memorySizes.isEmpty {
  emit(
    String(
      format: "process total %.2f MB (baseline before documents %.2f MB)", footprint(), baseline))
}

if let index = CommandLine.arguments.firstIndex(of: "--breakdown") {
  let lines = Int(CommandLine.arguments[index + 1]) ?? 10000
  let source = stress(lines: lines)
  var held: [Any] = []
  var last = footprint()
  func stage(_ label: String) {
    let now = footprint()
    emit(
      String(
        format: "%-44@ +%7.2f MB  (total %.1f, peak %.1f)", label as NSString, now - last, now,
        peakFootprint()))
    last = now
  }
  stage("baseline (source string built)")
  let imported = MarkdownCodec.importMarkdown(source)
  held.append(imported)
  stage("importMarkdown (LineContent array)")
  let document = NoteDocument(contents: imported.lines)
  held.append(document)
  stage("NoteDocument from lines")
  let model = EditorModel(markdown: source, history: makeHistory(groupDelay: 0.5))
  held.append(model)
  stage("EditorModel(markdown:) (second copy)")
  let layout = NoteLayout(width: 480, theme: .standard(dark: false))
  layout.update(model)
  held.append(layout)
  stage("NoteLayout.update (estimates only)")
  layout.prepare(visible: CGRect(x: 0, y: 0, width: 480, height: 420))
  stage("NoteLayout.prepare (first screen)")
  model.setCaret(TextPosition(paragraph: lines / 2, offset: 0))
  for _ in 0..<40 {
    model.insert("a")
    layout.update(model)
  }
  stage("40 inserts + layout.update each")
  for _ in 0..<40 {
    _ = model.document.exportMarkdown()
  }
  stage("40 exports")
  emit("held \(held.count)")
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

private func soakStats(_ samples: [Double]) -> (median: Double, max: Double) {
  guard !samples.isEmpty else { return (0, 0) }
  let sorted = samples.sorted()
  return (sorted[sorted.count / 2], sorted.last ?? 0)
}

private func soakIsRoundTripIdentical(_ markdown: String) -> Bool {
  let reexported = NoteDocument(markdown: markdown).exportMarkdown()
  return markdown.utf8.elementsEqual(reexported.utf8)
}

private func soakRun(steps: Int) -> Int32 {
  let seed: UInt64 = 0x9D83_8C23_0000_0001
  let maxHistoryEntries = 200
  let checkInterval = 2_000
  let initialLines = 300
  let maxTargetLines = 600
  var virtualTime = 0.0
  let history = History(
    groupDelay: 0.5, maxEntries: maxHistoryEntries, now: { virtualTime })
  let model = EditorModel(markdown: stress(lines: initialLines), history: history)
  let layout = NoteLayout(width: 480, theme: .standard(dark: false))
  let screen = CGRect(x: 0, y: 0, width: 480, height: 800)
  layout.update(model)
  layout.prepare(visible: screen)
  model.setCaret(TextPosition(paragraph: initialLines / 2, offset: 0))

  let startFootprint = footprint()
  let windowSize = min(1_000, max(1, steps / 5))
  let endWindowStart = max(0, steps - windowSize)
  var startSamples: [Double] = []
  startSamples.reserveCapacity(windowSize)
  var endSamples: [Double] = []
  endSamples.reserveCapacity(windowSize)

  let snippets = [
    "あ", "い", "う", "え", "お", "a", "b", "c", " ", "。", "、",
    "テスト", "編集", "note", "**太字**", "`code`",
  ]
  let plainPastes = [
    "貼り付け行1\n貼り付け行2\n貼り付け行3",
    "first pasted line\nsecond pasted line",
    "段落Aのテキスト\n段落Bのテキスト",
  ]
  let markdownPastes = [
    "## 貼り付け見出し\n- 項目1\n- 項目2",
    "> 引用ブロックの貼り付け\n通常の本文行です。",
    "- [ ] タスクA\n- [x] タスクB",
  ]

  var rng = SoakRNG(seed: seed)
  let clock = ContinuousClock()
  var maxHistoryDepth = model.history.depth
  var roundTripChecks = 0
  var roundTripFailures = 0
  var firstFailureStep: Int?
  var modelErrorCount = 0
  var layoutMismatchCount = 0

  for step in 0..<steps {
    virtualTime += 0.2
    let roll = rng.nextInt(upperBound: 100)
    let started = clock.now

    if model.document.count > maxTargetLines && roll >= 54 && roll < 74 {
      let startParagraph = rng.nextInt(upperBound: max(1, model.document.count - 12))
      let endParagraph = min(model.document.count - 1, startParagraph + 8)
      let endOffset = model.document.paragraphs[endParagraph].length
      model.select(
        anchor: TextPosition(paragraph: startParagraph, offset: 0),
        head: TextPosition(paragraph: endParagraph, offset: endOffset))
      model.deleteSelection()
    } else if roll < 42 {
      let text = snippets[rng.nextInt(upperBound: snippets.count)]
      model.insert(text)
    } else if roll < 54 {
      model.newline()
    } else if roll < 74 {
      if rng.nextInt(upperBound: 4) == 0 {
        model.deleteForward()
      } else {
        model.deleteBackward()
      }
    } else if roll < 84 {
      model.undo()
    } else if roll < 90 {
      model.redo()
    } else if roll < 96 {
      if rng.nextInt(upperBound: 2) == 0 {
        let paste = plainPastes[rng.nextInt(upperBound: plainPastes.count)]
        model.insert(paste)
      } else {
        let paste = markdownPastes[rng.nextInt(upperBound: markdownPastes.count)]
        model.insertMarkdown(paste)
      }
    } else {
      let paragraphIndex = rng.nextInt(upperBound: model.document.count)
      let length = model.document.paragraphs[paragraphIndex].length
      let offset = rng.nextInt(upperBound: length + 1)
      model.setCaret(TextPosition(paragraph: paragraphIndex, offset: offset))
    }

    layout.update(model)
    let elapsed = (clock.now - started).components
    let milliseconds = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15

    if step < windowSize { startSamples.append(milliseconds) }
    if step >= endWindowStart { endSamples.append(milliseconds) }

    if (step + 1) % 50 == 0 {
      layout.prepare(visible: screen)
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
      if !soakIsRoundTripIdentical(exported) {
        roundTripFailures += 1
        if firstFailureStep == nil { firstFailureStep = step + 1 }
      }
    }
  }

  let endFootprint = footprint()
  let peak = peakFootprint()
  let startTiming = soakStats(startSamples)
  let endTiming = soakStats(endSamples)
  let memoryDelta = endFootprint - startFootprint

  emit(String(format: "--- soak (%d steps, seed 0x%016llx)", steps, seed))
  emit(
    String(
      format: "start phase (%d steps): median %8.4f ms   max %8.4f ms",
      startSamples.count, startTiming.median, startTiming.max))
  emit(
    String(
      format: "end phase   (%d steps): median %8.4f ms   max %8.4f ms",
      endSamples.count, endTiming.median, endTiming.max))
  emit(
    String(
      format: "memory: start %6.2f MB   end %6.2f MB   peak %6.2f MB   delta %+.2f MB",
      startFootprint, endFootprint, peak, memoryDelta))
  emit(
    "history: final \(model.history.depth)   max \(maxHistoryDepth)   limit \(maxHistoryEntries)")
  emit(
    "round-trip idempotence: \(roundTripChecks - roundTripFailures)/\(roundTripChecks) passed")
  emit(
    "document: paragraphs \(model.document.count)   layout live \(layout.liveLayoutCount)")

  var failures: [String] = []
  if maxHistoryDepth > maxHistoryEntries {
    failures.append("history depth \(maxHistoryDepth) exceeded limit \(maxHistoryEntries)")
  }
  if roundTripFailures > 0 {
    let stepDescription = firstFailureStep.map { "first at step \($0)" } ?? "unknown step"
    failures.append(
      "round-trip idempotence failed \(roundTripFailures)/\(roundTripChecks) (\(stepDescription))")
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
  let maxAllowedMedian = max(startTiming.median * 10, 5.0)
  if endTiming.median > maxAllowedMedian {
    failures.append(
      String(
        format: "end median %.4f ms exceeded threshold %.4f ms",
        endTiming.median, maxAllowedMedian))
  }

  if !failures.isEmpty {
    for failure in failures {
      emit("FAIL: \(failure)")
    }
    return 1
  }
  emit("soak: PASS")
  return 0
}

if CommandLine.arguments.contains("--soak") {
  let steps =
    ProcessInfo.processInfo.environment["SOAK_STEPS"].flatMap { Int($0) }.map { max(1, $0) }
    ?? 40_000
  exit(soakRun(steps: steps))
}
