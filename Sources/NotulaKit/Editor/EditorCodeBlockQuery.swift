import CoreGraphics
import Foundation

public enum EditorCodeBlockQuery {
  private struct RawBlock {
    var paragraphRange: ClosedRange<Int>
    var bodyParagraphRange: Range<Int>
    var language: String
    var isFenced: Bool
    var isClosed: Bool
    var fenceMarker: String?
    var quoteDepth: Int
  }

  public static func codeBlocks(
    in visibleRect: CGRect, model: EditorModel, layout: NoteLayout
  ) -> [EditorCodeBlockInfo] {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty, layout.count == paragraphs.count else { return [] }
    let visible = layout.visibleRange(visibleRect)
    var results: [EditorCodeBlockInfo] = []
    var cursor = visible.lowerBound
    while cursor <= visible.upperBound, cursor < paragraphs.count {
      guard paragraphs[cursor].content.block.kind.isVerbatim else {
        cursor += 1
        continue
      }
      let run = verbatimRun(containing: cursor, in: paragraphs)
      let blocks = parseVerbatimRun(run, in: paragraphs)
      for raw in blocks where raw.paragraphRange.overlaps(visible) {
        let info = buildInfo(raw, model: model, layout: layout)
        if info.rect.isEmpty || info.rect.intersects(visibleRect) {
          results.append(info)
        }
      }
      cursor = run.upperBound + 1
    }
    return results
  }

  public static func codeBlock(
    at paragraphIndex: Int, model: EditorModel, layout: NoteLayout
  ) -> EditorCodeBlockInfo? {
    guard let raw = rawBlock(at: paragraphIndex, in: model.document.paragraphs) else { return nil }
    return buildInfo(raw, model: model, layout: layout)
  }

  public static func codeBlock(at paragraphIndex: Int, model: EditorModel) -> EditorCodeBlockInfo? {
    guard let raw = rawBlock(at: paragraphIndex, in: model.document.paragraphs) else { return nil }
    return buildInfo(raw, model: model, layout: nil)
  }

  public static func codeBlock(
    withID id: Int, model: EditorModel, layout: NoteLayout
  ) -> EditorCodeBlockInfo? {
    let index = model.document.indexOf(id)
    guard index >= 0 else { return nil }
    guard let info = codeBlock(at: index, model: model, layout: layout), info.id == id else {
      return nil
    }
    return info
  }

  public static func codeBlock(
    at point: CGPoint, model: EditorModel, layout: NoteLayout
  ) -> EditorCodeBlockInfo? {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty, layout.count == paragraphs.count else { return nil }
    let index = layout.paragraphIndex(atY: point.y)
    guard let info = codeBlock(at: index, model: model, layout: layout) else { return nil }
    return info.rect.contains(point) ? info : nil
  }

  public static func summaries(
    in visibleRect: CGRect, model: EditorModel, layout: NoteLayout
  ) -> [EditorCodeBlockSummary] {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty, layout.count == paragraphs.count else { return [] }
    let visible = layout.visibleRange(visibleRect)
    var results: [EditorCodeBlockSummary] = []
    var cursor = visible.lowerBound
    while cursor <= visible.upperBound, cursor < paragraphs.count {
      guard paragraphs[cursor].content.block.kind.isVerbatim else {
        cursor += 1
        continue
      }
      let run = verbatimRun(containing: cursor, in: paragraphs)
      let blocks = parseVerbatimRun(run, in: paragraphs)
      for raw in blocks where raw.paragraphRange.overlaps(visible) {
        let summary = buildSummary(raw, model: model, layout: layout)
        if summary.rect.isEmpty || summary.rect.intersects(visibleRect) {
          results.append(summary)
        }
      }
      cursor = run.upperBound + 1
    }
    return results
  }

  public static func allSummaries(
    model: EditorModel, layout: NoteLayout
  ) -> [EditorCodeBlockSummary] {
    collectSummaries(model: model, layout: layout)
  }

  public static func allSummaries(model: EditorModel) -> [EditorCodeBlockSummary] {
    collectSummaries(model: model, layout: nil)
  }

  public static func summary(
    at paragraphIndex: Int, model: EditorModel, layout: NoteLayout
  ) -> EditorCodeBlockSummary? {
    guard let raw = rawBlock(at: paragraphIndex, in: model.document.paragraphs) else { return nil }
    return buildSummary(raw, model: model, layout: layout)
  }

  public static func summary(
    at paragraphIndex: Int, model: EditorModel
  ) -> EditorCodeBlockSummary? {
    guard let raw = rawBlock(at: paragraphIndex, in: model.document.paragraphs) else { return nil }
    return buildSummary(raw, model: model, layout: nil)
  }

  public static func summary(
    withID id: Int, model: EditorModel, layout: NoteLayout
  ) -> EditorCodeBlockSummary? {
    let index = model.document.indexOf(id)
    guard index >= 0 else { return nil }
    guard let result = summary(at: index, model: model, layout: layout), result.id == id else {
      return nil
    }
    return result
  }

  public static func summary(
    at point: CGPoint, model: EditorModel, layout: NoteLayout
  ) -> EditorCodeBlockSummary? {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty, layout.count == paragraphs.count else { return nil }
    let index = layout.paragraphIndex(atY: point.y)
    guard let result = summary(at: index, model: model, layout: layout) else { return nil }
    return result.rect.contains(point) ? result : nil
  }

  public static func body(forCodeBlockID id: Int, in model: EditorModel) -> String? {
    let paragraphs = model.document.paragraphs
    let index = model.document.indexOf(id)
    guard index >= 0, index < paragraphs.count else { return nil }
    guard let raw = rawBlock(at: index, in: paragraphs),
      paragraphs[raw.paragraphRange.lowerBound].id == id
    else {
      return nil
    }
    let bodyLines = raw.bodyParagraphRange.map { paragraphs[$0].content.string }
    return bodyLines.joined(separator: "\n")
  }

  @discardableResult
  public static func setLanguage(
    _ language: String,
    for blockID: Int,
    in model: EditorModel,
    isReadOnly: Bool = false
  ) -> EditorCommandOutcome {
    if isReadOnly { return .rejected(.readOnly) }
    if model.marked != nil { return .rejected(.composing) }
    let paragraphs = model.document.paragraphs
    let index = model.document.indexOf(blockID)
    guard index >= 0, index < paragraphs.count else {
      return .rejected(.invalidRange)
    }
    guard let raw = rawBlock(at: index, in: paragraphs),
      raw.isFenced,
      raw.paragraphRange.lowerBound == index
    else {
      return .rejected(.unsupportedContext)
    }
    let paragraph = paragraphs[index]
    let sanitized = sanitizeLanguage(language)
    let newUnits = Array(sanitized.utf16)
    if paragraph.content.text == newUnits {
      return .rejected(.noChange)
    }
    let applied = model.run(
      [
        .replaceText(
          id: paragraph.id, from: 0, to: paragraph.length, insert: newUnits, styles: nil)
      ],
      origin: .command,
      caretAfter: nil)
    return applied != nil ? .applied : .rejected(.noChange)
  }

  // MARK: - Private methods

  private static func rawBlock(at paragraphIndex: Int, in paragraphs: [Paragraph]) -> RawBlock? {
    guard paragraphIndex >= 0, paragraphIndex < paragraphs.count,
      paragraphs[paragraphIndex].content.block.kind.isVerbatim
    else { return nil }
    let run = verbatimRun(containing: paragraphIndex, in: paragraphs)
    let blocks = parseVerbatimRun(run, in: paragraphs)
    return blocks.first { $0.paragraphRange.contains(paragraphIndex) }
  }

  private static func verbatimRun(
    containing index: Int, in paragraphs: [Paragraph]
  ) -> ClosedRange<Int> {
    var start = index
    while start > 0, paragraphs[start - 1].content.block.kind.isVerbatim {
      start -= 1
    }
    var end = index
    while end + 1 < paragraphs.count, paragraphs[end + 1].content.block.kind.isVerbatim {
      end += 1
    }
    return start...end
  }

  private static func parseVerbatimRun(
    _ run: ClosedRange<Int>, in paragraphs: [Paragraph]
  ) -> [RawBlock] {
    var blocks: [RawBlock] = []
    var index = run.lowerBound
    while index <= run.upperBound {
      let content = paragraphs[index].content
      switch content.block.kind {
      case .fence(let marker):
        let language = extractLanguage(from: content.string)
        let quoteDepth = content.block.quote
        var cursor = index + 1
        var isClosed = false
        var endIndex = index
        while cursor <= run.upperBound {
          let candidate = paragraphs[cursor].content
          if StructureRules.leavesContainer(candidate, openedBy: content) {
            break
          }
          if case .fence = candidate.block.kind {
            isClosed = true
            endIndex = cursor
            break
          }
          endIndex = cursor
          cursor += 1
        }
        let bodyRange = isClosed ? (index + 1)..<endIndex : (index + 1)..<(endIndex + 1)
        blocks.append(
          RawBlock(
            paragraphRange: index...endIndex,
            bodyParagraphRange: bodyRange,
            language: language,
            isFenced: true,
            isClosed: isClosed,
            fenceMarker: marker,
            quoteDepth: quoteDepth))
        index = endIndex + 1
      case .code:
        let quoteDepth = content.block.quote
        var endIndex = index
        while endIndex + 1 <= run.upperBound {
          let next = paragraphs[endIndex + 1].content.block
          guard next.kind == .code, next.quote == quoteDepth else { break }
          endIndex += 1
        }
        blocks.append(
          RawBlock(
            paragraphRange: index...endIndex,
            bodyParagraphRange: index..<(endIndex + 1),
            language: "",
            isFenced: false,
            isClosed: true,
            fenceMarker: nil,
            quoteDepth: quoteDepth))
        index = endIndex + 1
      default:
        index += 1
      }
    }
    return blocks
  }

  private static func extractLanguage(from infoString: String) -> String {
    let token = infoString.split(whereSeparator: { $0 == " " || $0 == "\t" }).first
    return token.map(String.init) ?? ""
  }

  private static func sanitizeLanguage(_ language: String) -> String {
    language
      .components(separatedBy: .newlines)
      .joined(separator: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func buildInfo(
    _ raw: RawBlock, model: EditorModel, layout: NoteLayout?
  ) -> EditorCodeBlockInfo {
    let paragraphs = model.document.paragraphs
    let bodyLines = raw.bodyParagraphRange.map { paragraphs[$0].content.string }
    let body = bodyLines.joined(separator: "\n")
    let rect: CGRect
    if let layout, layout.count == paragraphs.count {
      rect = blockRect(for: raw.paragraphRange, paragraphs: paragraphs, layout: layout)
    } else {
      rect = .zero
    }
    return EditorCodeBlockInfo(
      id: paragraphs[raw.paragraphRange.lowerBound].id,
      revision: model.revision,
      language: raw.language,
      body: body,
      paragraphRange: raw.paragraphRange,
      bodyParagraphRange: raw.bodyParagraphRange,
      rect: rect,
      isFenced: raw.isFenced,
      isClosed: raw.isClosed,
      fenceMarker: raw.fenceMarker,
      quoteDepth: raw.quoteDepth)
  }

  private static func collectSummaries(
    model: EditorModel, layout: NoteLayout?
  ) -> [EditorCodeBlockSummary] {
    let paragraphs = model.document.paragraphs
    guard !paragraphs.isEmpty else { return [] }
    var results: [EditorCodeBlockSummary] = []
    var cursor = 0
    while cursor < paragraphs.count {
      guard paragraphs[cursor].content.block.kind.isVerbatim else {
        cursor += 1
        continue
      }
      let run = verbatimRun(containing: cursor, in: paragraphs)
      let blocks = parseVerbatimRun(run, in: paragraphs)
      for raw in blocks {
        results.append(buildSummary(raw, model: model, layout: layout))
      }
      cursor = run.upperBound + 1
    }
    return results
  }

  private static func buildSummary(
    _ raw: RawBlock, model: EditorModel, layout: NoteLayout?
  ) -> EditorCodeBlockSummary {
    let paragraphs = model.document.paragraphs
    let rect: CGRect
    if let layout, layout.count == paragraphs.count {
      rect = summaryBlockRect(for: raw.paragraphRange, paragraphs: paragraphs, layout: layout)
    } else {
      rect = .zero
    }
    return EditorCodeBlockSummary(
      id: paragraphs[raw.paragraphRange.lowerBound].id,
      revision: model.revision,
      language: raw.language,
      paragraphRange: raw.paragraphRange,
      bodyParagraphRange: raw.bodyParagraphRange,
      rect: rect,
      isFenced: raw.isFenced,
      isClosed: raw.isClosed,
      fenceMarker: raw.fenceMarker,
      quoteDepth: raw.quoteDepth)
  }

  private static func summaryBlockRect(
    for range: ClosedRange<Int>, paragraphs: [Paragraph], layout: NoteLayout
  ) -> CGRect {
    guard
      let firstVisible = range.first(where: { !layout.isCollapsed(paragraphID: paragraphs[$0].id) })
    else {
      return .zero
    }
    let top = layout.top(of: firstVisible)
    let bottom = layout.top(of: range.upperBound + 1)
    let width = max(0, layout.width - layout.padding * 2)
    return CGRect(x: layout.padding, y: top, width: width, height: max(0, bottom - top))
  }

  private static func blockRect(
    for range: ClosedRange<Int>, paragraphs: [Paragraph], layout: NoteLayout
  ) -> CGRect {
    var minY: CGFloat?
    var maxY: CGFloat?
    for index in range {
      guard !layout.isCollapsed(paragraphID: paragraphs[index].id) else { continue }
      let top = layout.top(of: index)
      let bottom = top + layout.layout(index).height
      minY = minY.map { min($0, top) } ?? top
      maxY = maxY.map { max($0, bottom) } ?? bottom
    }
    guard let top = minY, let bottom = maxY else { return .zero }
    let width = max(0, layout.width - layout.padding * 2)
    return CGRect(x: layout.padding, y: top, width: width, height: max(0, bottom - top))
  }
}
