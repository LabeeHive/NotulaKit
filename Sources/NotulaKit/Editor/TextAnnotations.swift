public struct TextAnnotations: Sendable {
  private struct Run: Equatable, Sendable {
    var range: Range<Int>
    var values: [String: String]
  }

  private struct Entry: Sendable {
    var units: [UInt16]
    var runs: [Run]
    var lastIndex: Int
  }

  private var entries: [Int: Entry] = [:]
  private var lastCheckedRevision: Int?
  private var lastCheckedDocumentCount = 0

  package var storedEntryCount: Int { entries.count }

  public init() {}

  public mutating func set(_ values: [String: String], in range: Range<Int>, model: EditorModel) {
    apply(range, model: model) { _ in values }
  }

  public mutating func add(_ values: [String: String], in range: Range<Int>, model: EditorModel) {
    apply(range, model: model) { current in current.merging(values) { _, new in new } }
  }

  public mutating func remove(_ key: String, in range: Range<Int>, model: EditorModel) {
    pruneIfNeeded(for: model)
    guard !entries.isEmpty else { return }
    apply(range, model: model) { current in
      var next = current
      next.removeValue(forKey: key)
      return next
    }
  }

  public mutating func runs(paragraph index: Int, model: EditorModel) -> [AnnotationRun] {
    pruneIfNeeded(for: model)
    guard index >= 0, index < model.document.count else { return [] }
    let paragraph = model.document.paragraphs[index]
    guard let stored = entries[paragraph.id] else { return [] }
    guard let entry = Self.aligned(stored, to: paragraph.content.text, lastIndex: index) else {
      entries.removeValue(forKey: paragraph.id)
      return []
    }
    entries[paragraph.id] = entry
    return entry.runs.map { AnnotationRun(paragraph: index, range: $0.range, values: $0.values) }
  }

  public mutating func runs(linear range: Range<Int>, model: EditorModel) -> [AnnotationRun] {
    pruneIfNeeded(for: model)
    guard !entries.isEmpty else { return [] }
    let lower = model.position(linear: range.lowerBound)
    let upper = model.position(linear: range.upperBound)
    var result: [AnnotationRun] = []
    for index in lower.paragraph...upper.paragraph {
      if model.isElidedByMarked(index) || model.marked?.paragraph == index { continue }
      for run in runs(paragraph: index, model: model) {
        let from =
          index == lower.paragraph ? max(run.range.lowerBound, lower.offset) : run.range.lowerBound
        let to =
          index == upper.paragraph ? min(run.range.upperBound, upper.offset) : run.range.upperBound
        if from < to {
          result.append(AnnotationRun(paragraph: index, range: from..<to, values: run.values))
        }
      }
    }
    return result
  }

  public mutating func removeAll() {
    entries.removeAll()
    lastCheckedRevision = nil
    lastCheckedDocumentCount = 0
  }

  private mutating func pruneIfNeeded(for model: EditorModel) {
    guard !entries.isEmpty else {
      lastCheckedRevision = model.revision
      lastCheckedDocumentCount = model.document.count
      return
    }
    let paragraphs = model.document.paragraphs
    let count = paragraphs.count
    if lastCheckedRevision == model.revision,
      lastCheckedDocumentCount == count,
      entries.count <= count
    {
      return
    }
    lastCheckedRevision = model.revision
    lastCheckedDocumentCount = count
    let needsPrune =
      entries.count > count
      || entries.contains { id, entry in
        entry.lastIndex >= count || paragraphs[entry.lastIndex].id != id
      }
    guard needsPrune else { return }
    var live: [Int: Entry] = [:]
    live.reserveCapacity(min(entries.count, count))
    for (index, paragraph) in paragraphs.enumerated() {
      if var entry = entries[paragraph.id] {
        entry.lastIndex = index
        live[paragraph.id] = entry
        if live.count == entries.count { break }
      }
    }
    entries = live
  }

  private static func aligned(_ entry: Entry, to text: [UInt16], lastIndex: Int) -> Entry? {
    if entry.units == text {
      guard !entry.runs.isEmpty else { return nil }
      if entry.lastIndex == lastIndex { return entry }
      return Entry(units: entry.units, runs: entry.runs, lastIndex: lastIndex)
    }
    let old = entry.units
    let limit = min(old.count, text.count)
    var prefix = 0
    while prefix < limit, old[prefix] == text[prefix] { prefix += 1 }
    var suffix = 0
    while suffix < limit - prefix, old[old.count - 1 - suffix] == text[text.count - 1 - suffix] {
      suffix += 1
    }
    let oldSuffixStart = old.count - suffix
    let delta = text.count - old.count
    var updated: [Run] = []
    updated.reserveCapacity(entry.runs.count)
    for run in entry.runs {
      let lower = max(0, min(run.range.lowerBound, old.count))
      let upper = max(lower, min(run.range.upperBound, old.count))
      guard lower < upper else { continue }
      let prefixEnd = min(upper, prefix)
      if lower < prefixEnd {
        appendNormalized(Run(range: lower..<prefixEnd, values: run.values), to: &updated)
      }
      let suffixStart = max(lower, oldSuffixStart)
      if suffixStart < upper {
        appendNormalized(
          Run(range: (suffixStart + delta)..<(upper + delta), values: run.values),
          to: &updated
        )
      }
    }
    guard !updated.isEmpty else { return nil }
    return Entry(units: text, runs: updated, lastIndex: lastIndex)
  }

  private static func transformed(
    _ runs: [Run], in target: Range<Int>, transform: ([String: String]) -> [String: String]
  ) -> [Run] {
    var updated: [Run] = []
    updated.reserveCapacity(runs.count + 2)
    var cursor = target.lowerBound
    for run in runs {
      if run.range.upperBound <= target.lowerBound {
        appendNormalized(run, to: &updated)
      } else if run.range.lowerBound >= target.upperBound {
        if cursor < target.upperBound {
          appendNormalized(
            Run(range: cursor..<target.upperBound, values: transform([:])), to: &updated)
          cursor = target.upperBound
        }
        appendNormalized(run, to: &updated)
      } else {
        if run.range.lowerBound < target.lowerBound {
          appendNormalized(
            Run(range: run.range.lowerBound..<target.lowerBound, values: run.values), to: &updated)
        }
        let overlapStart = max(run.range.lowerBound, target.lowerBound)
        if cursor < overlapStart {
          appendNormalized(Run(range: cursor..<overlapStart, values: transform([:])), to: &updated)
        }
        let overlapEnd = min(run.range.upperBound, target.upperBound)
        appendNormalized(
          Run(range: overlapStart..<overlapEnd, values: transform(run.values)), to: &updated)
        cursor = overlapEnd
        if run.range.upperBound > target.upperBound {
          appendNormalized(
            Run(range: target.upperBound..<run.range.upperBound, values: run.values), to: &updated)
        }
      }
    }
    if cursor < target.upperBound {
      appendNormalized(Run(range: cursor..<target.upperBound, values: transform([:])), to: &updated)
    }
    return updated
  }

  private static func appendNormalized(_ run: Run, to runs: inout [Run]) {
    guard !run.range.isEmpty, !run.values.isEmpty else { return }
    if let last = runs.last, last.range.upperBound == run.range.lowerBound,
      last.values == run.values
    {
      runs[runs.count - 1].range = last.range.lowerBound..<run.range.upperBound
    } else {
      runs.append(run)
    }
  }

  private mutating func apply(
    _ range: Range<Int>, model: EditorModel, transform: ([String: String]) -> [String: String]
  ) {
    pruneIfNeeded(for: model)
    guard !range.isEmpty else { return }
    let lower = model.position(linear: range.lowerBound)
    let upper = model.position(linear: range.upperBound)
    for index in lower.paragraph...upper.paragraph {
      let paragraph = model.document.paragraphs[index]
      let text = paragraph.content.text
      let from = index == lower.paragraph ? min(lower.offset, text.count) : 0
      let to = index == upper.paragraph ? min(upper.offset, text.count) : text.count
      let alignedRuns: [Run]
      if let stored = entries[paragraph.id] {
        alignedRuns = Self.aligned(stored, to: text, lastIndex: index)?.runs ?? []
      } else {
        alignedRuns = []
      }
      let updatedRuns: [Run]
      if from < to {
        updatedRuns = Self.transformed(alignedRuns, in: from..<to, transform: transform)
      } else {
        updatedRuns = alignedRuns
      }
      if updatedRuns.isEmpty {
        entries.removeValue(forKey: paragraph.id)
      } else {
        entries[paragraph.id] = Entry(units: text, runs: updatedRuns, lastIndex: index)
      }
    }
  }
}
