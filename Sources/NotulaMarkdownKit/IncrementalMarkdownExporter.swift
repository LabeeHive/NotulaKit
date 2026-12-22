import Foundation
import NotulaKit

package final class IncrementalMarkdownExporter {
  private final class Cache {
    weak var document: NoteDocument?
    var structureVersion: Int
    var blockVersion: Int
    var contentVersion: Int
    var lineEnding: LineEnding
    var hasLeadingBOM: Bool
    var hasLinkReferences: Bool
    var hasAttachments: Bool
    var adapterSyntaxIDs: [String]
    var hasFrontmatterCandidateAtStart: Bool
    var hasProtectedBlockRisk: Bool
    var versions: [Int]
    var lines: [MarkdownCodec.ExportLineInfo]
    var output: String
    var suffixDeltaStart: Int
    var suffixDelta: Int

    init(
      document: NoteDocument,
      result: MarkdownCodec.ExportMapResult,
      adapterSyntaxIDs: [String]
    ) {
      self.document = document
      structureVersion = document.structureVersion
      blockVersion = document.blockVersion
      contentVersion = document.contentVersion
      lineEnding = document.lineEnding
      hasLeadingBOM = result.hasLeadingBOM
      hasLinkReferences = result.hasLinkReferences
      hasAttachments = result.hasAttachments
      self.adapterSyntaxIDs = adapterSyntaxIDs
      hasFrontmatterCandidateAtStart = result.hasFrontmatterCandidateAtStart
      hasProtectedBlockRisk = result.hasProtectedBlockRisk
      versions = document.paragraphs.map(\.version)
      lines = result.lines
      output = result.output
      suffixDeltaStart = result.lines.count
      suffixDelta = 0
    }

    func materializeSuffixDelta() {
      guard suffixDelta != 0 else { return }
      for index in suffixDeltaStart..<lines.count {
        let range = lines[index].byteRange
        lines[index].byteRange = (range.lowerBound + suffixDelta)..<(range.upperBound + suffixDelta)
      }
      suffixDelta = 0
      suffixDeltaStart = lines.count
    }
  }

  private var cache: Cache?

  package init() {}

  package func export(
    document: NoteDocument,
    contents: [LineContent]? = nil,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol] = []
  ) -> String {
    if let contents {
      return MarkdownCodec.exportMarkdown(
        contents, lineEnding: document.lineEnding, attachmentAdapters: attachmentAdapters)
    }
    if let cached = cache,
      cached.document === document,
      cached.structureVersion == document.structureVersion,
      cached.blockVersion == document.blockVersion,
      cached.lineEnding == document.lineEnding,
      !cached.hasAttachments || (attachmentAdapters.isEmpty && cached.adapterSyntaxIDs.isEmpty)
    {
      if cached.contentVersion == document.contentVersion {
        return cached.output
      }
      if let spliced = tryIncrementalSplice(
        cache: cached, document: document, attachmentAdapters: attachmentAdapters)
      {
        return spliced
      }
    }
    return fullExportAndCache(document: document, attachmentAdapters: attachmentAdapters)
  }

  package func reset() {
    cache = nil
  }

  private func fullExportAndCache(
    document: NoteDocument,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> String {
    let result = MarkdownCodec.exportMarkdownWithLineMap(
      document.contents, lineEnding: document.lineEnding, attachmentAdapters: attachmentAdapters)
    cache = Cache(
      document: document, result: result, adapterSyntaxIDs: attachmentAdapters.map(\.syntaxID))
    return result.output
  }

  private func tryIncrementalSplice(
    cache: Cache,
    document: NoteDocument,
    attachmentAdapters: [any AttachmentSyntaxAdapterProtocol]
  ) -> String? {
    guard !cache.hasLinkReferences,
      !cache.hasFrontmatterCandidateAtStart,
      !cache.hasProtectedBlockRisk
    else {
      return nil
    }
    let paragraphs = document.paragraphs
    guard paragraphs.count == cache.versions.count,
      paragraphs.count == cache.lines.count
    else {
      return nil
    }
    var changedIndex = -1
    for index in paragraphs.indices where paragraphs[index].version != cache.versions[index] {
      if changedIndex >= 0 {
        return nil
      }
      changedIndex = index
    }
    guard changedIndex >= 0 else {
      cache.contentVersion = document.contentVersion
      return cache.output
    }
    let info = cache.lines[changedIndex]
    guard info.isIncrementalEligible else {
      return nil
    }
    let line = paragraphs[changedIndex].content
    guard
      Self.isSafeEditedLine(
        line, index: changedIndex, info: info,
        documentLineEnding: document.lineEnding, hasLeadingBOM: cache.hasLeadingBOM)
    else {
      return nil
    }
    let printedUnits = MarkdownLine.print(
      line, indent: info.indent, verbatimIndent: 0, attachmentAdapters: attachmentAdapters)
    guard Self.isSafePrintedOutput(printedUnits, for: line, indent: info.indent) else {
      return nil
    }
    if cache.suffixDelta != 0, changedIndex + 1 != cache.suffixDeltaStart {
      cache.materializeSuffixDelta()
    }
    let oldRange = cache.lines[changedIndex].byteRange
    let newLine = String(decoding: printedUnits, as: UTF16.self)
    let newOutput = Self.splice(cache.output, replacingUTF8Range: oldRange, with: newLine)
    let newByteCount = newLine.utf8.count
    let delta = newByteCount - oldRange.count
    cache.lines[changedIndex].byteRange = oldRange.lowerBound..<(oldRange.lowerBound + newByteCount)
    if delta != 0 {
      cache.suffixDeltaStart = changedIndex + 1
      cache.suffixDelta += delta
    }
    cache.versions[changedIndex] = paragraphs[changedIndex].version
    cache.contentVersion = document.contentVersion
    cache.output = newOutput
    return newOutput
  }

  private static func isSafeEditedLine(
    _ line: LineContent,
    index: Int,
    info: MarkdownCodec.ExportLineInfo,
    documentLineEnding: LineEnding,
    hasLeadingBOM: Bool
  ) -> Bool {
    guard line.original == nil,
      line.literalContext == .none,
      line.linkReferences.isEmpty,
      !line.block.isListContinuation,
      line.block.hardBreak == .none,
      (line.originalLineEnding ?? documentLineEnding) == info.effectiveLineEnding
    else {
      return false
    }
    if index == 0, line.hasLeadingBOM != hasLeadingBOM {
      return false
    }
    for span in line.spans {
      if span.style == .code { return false }
      if case .link = span.style { return false }
    }
    guard !hasUnsafeCharacters(line.text[...]) else {
      return false
    }
    switch line.block.kind {
    case .paragraph:
      guard let first = line.text.first, first != 0x20, first != 0x09 else {
        return false
      }
      if index == 0, line.block.quote == 0, first == 0x2D {
        return false
      }
      return line.text.contains { $0 != 0x20 && $0 != 0x09 }
    case .heading:
      return true
    case .bullet, .ordered:
      guard line.originalContentColumn == 0, line.originalLeadingSpaces == 0 else {
        return false
      }
      return line.block.kind.task != nil || line.text.contains { $0 != 0x20 && $0 != 0x09 }
    default:
      return false
    }
  }

  private static func isSafePrintedOutput(
    _ units: [UInt16], for line: LineContent, indent: Int
  ) -> Bool {
    if units.last == 0x5C {
      return false
    }
    switch line.block.kind {
    case .paragraph:
      guard !hasUnsafeCharacters(units[...]) else {
        return false
      }
      let bodyStart = line.block.quote * 2
      guard bodyStart < units.count else {
        return false
      }
      let first = units[bodyStart]
      if first == 0x20 || first == 0x09 || first == 0x2D || first == 0x3D {
        return false
      }
      return true
    case .heading:
      return !hasUnsafeCharacters(units[...])
    case .bullet, .ordered:
      let prefixLength = BlockSyntax.prefix(
        for: line.block, indent: indent, isEmpty: line.text.isEmpty
      ).count
      guard prefixLength <= units.count else {
        return false
      }
      return !hasUnsafeCharacters(units[prefixLength...])
    default:
      return false
    }
  }

  private static func hasUnsafeCharacters(_ units: ArraySlice<UInt16>) -> Bool {
    for unit in units {
      switch unit {
      case 0x0A, 0x0D, 0x24, 0x25, 0x3C, 0x5B, 0x60, 0x7C:
        return true
      default:
        break
      }
    }
    return false
  }

  private static func splice(
    _ source: String,
    replacingUTF8Range range: Range<Int>,
    with replacement: String
  ) -> String {
    let prefixCount = range.lowerBound
    let suffixStart = range.upperBound
    let suffixCount = source.utf8.count - suffixStart
    let replacementCount = replacement.utf8.count
    let totalCount = prefixCount + replacementCount + suffixCount
    return String(unsafeUninitializedCapacity: totalCount) { destination in
      guard let dstBase = destination.baseAddress else { return 0 }
      let didCopyFromSource =
        source.utf8.withContiguousStorageIfAvailable { src -> Bool in
          guard let srcBase = src.baseAddress else { return true }
          if prefixCount > 0 {
            dstBase.initialize(from: srcBase, count: prefixCount)
          }
          if suffixCount > 0 {
            (dstBase + prefixCount + replacementCount).initialize(
              from: srcBase + suffixStart, count: suffixCount)
          }
          return true
        } ?? false
      if !didCopyFromSource {
        var cursor = dstBase
        var offset = 0
        for byte in source.utf8 {
          if offset < prefixCount {
            cursor.initialize(to: byte)
            cursor += 1
          } else if offset >= suffixStart {
            (dstBase + prefixCount + replacementCount + (offset - suffixStart)).initialize(
              to: byte)
          }
          offset += 1
        }
      }
      if replacementCount > 0 {
        let didCopyReplacement =
          replacement.utf8.withContiguousStorageIfAvailable { rep -> Bool in
            guard let repBase = rep.baseAddress else { return true }
            (dstBase + prefixCount).initialize(from: repBase, count: replacementCount)
            return true
          } ?? false
        if !didCopyReplacement {
          var cursor = dstBase + prefixCount
          for byte in replacement.utf8 {
            cursor.initialize(to: byte)
            cursor += 1
          }
        }
      }
      return totalCount
    }
  }
}
