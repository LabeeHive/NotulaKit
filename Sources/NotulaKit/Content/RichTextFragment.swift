import CoreGraphics
import Foundation

public struct RichTextFragment: Codable, Equatable, Sendable {
  public struct Line: Codable, Equatable, Sendable {
    public var text: [UInt16]
    public var spans: [Span]
    public var block: Block
    public var linkReferences: [LinkReference]?

    public init(
      text: [UInt16], spans: [Span] = [], block: Block = .paragraph,
      linkReferences: [LinkReference]? = nil
    ) {
      self.text = text
      self.spans = spans
      self.block = block
      self.linkReferences = linkReferences
    }
  }

  public struct Span: Codable, Equatable, Sendable {
    public var lower: Int
    public var upper: Int
    public var style: Style

    public init(lower: Int, upper: Int, style: Style) {
      self.lower = lower
      self.upper = upper
      self.style = style
    }
  }

  public enum Style: Codable, Equatable, Sendable {
    case link(url: String, title: String?)
    case bold
    case italic
    case strike
    case highlight
    case code
  }

  public struct LinkReference: Codable, Equatable, Sendable {
    public enum Kind: Codable, Equatable, Sendable {
      case full(rawLabel: String)
      case collapsed(rawLabel: String)
      case shortcut(rawLabel: String)
    }

    public var lower: Int
    public var upper: Int
    public var kind: Kind

    public init(lower: Int, upper: Int, kind: Kind) {
      self.lower = lower
      self.upper = upper
      self.kind = kind
    }
  }

  public struct Block: Codable, Equatable, Sendable {
    public enum HardBreak: String, Codable, Equatable, Sendable {
      case none
      case spaces
      case backslash
    }

    public enum TaskState: String, Codable, Equatable, Sendable {
      case open
      case done
    }

    public enum Alignment: String, Codable, Equatable, Sendable {
      case none
      case left
      case center
      case right
    }

    public struct SizeHint: Codable, Equatable, Sendable {
      public var width: Double?
      public var height: Double?

      public init(width: Double? = nil, height: Double? = nil) {
        self.width = width
        self.height = height
      }
    }

    public struct Attachment: Codable, Equatable, Sendable {
      public var source: String
      public var alt: String
      public var title: String?
      public var sizeHint: SizeHint?
      public var syntaxID: String
      public var rawOptions: String?

      public init(
        source: String, alt: String, title: String? = nil, sizeHint: SizeHint? = nil,
        syntaxID: String = "gfm", rawOptions: String? = nil
      ) {
        self.source = source
        self.alt = alt
        self.title = title
        self.sizeHint = sizeHint
        self.syntaxID = syntaxID
        self.rawOptions = rawOptions
      }
    }

    public enum Kind: Codable, Equatable, Sendable {
      case paragraph
      case heading(level: Int)
      case bullet(marker: UInt16, task: TaskState?)
      case ordered(number: Int, delimiter: UInt16, task: TaskState?)
      case fence(marker: String)
      case code
      case rule
      case tableHeader
      case tableDelimiter(alignments: [Alignment])
      case tableRow
      case alert(String)
      case attachment(Attachment)
    }

    public static let paragraph = Block(
      kind: .paragraph, depth: 0, quote: 0, hardBreak: .none, isListContinuation: false)

    public var kind: Kind
    public var depth: Int
    public var quote: Int
    public var hardBreak: HardBreak
    public var isListContinuation: Bool
    public var tableColumnWidths: [Double?]?

    public init(
      kind: Kind, depth: Int, quote: Int, hardBreak: HardBreak, isListContinuation: Bool,
      tableColumnWidths: [Double?]? = nil
    ) {
      self.kind = kind
      self.depth = depth
      self.quote = quote
      self.hardBreak = hardBreak
      self.isListContinuation = isListContinuation
      self.tableColumnWidths = tableColumnWidths
    }
  }

  public static let currentVersion = 1

  public var version: Int
  public var lines: [Line]

  public init(lines: [LineContent]) {
    version = Self.currentVersion
    self.lines = lines.map(Self.encodeLine)
  }

  public init?(data: Data) {
    // regula:disable-next-line no-silent-try -- Foreign or corrupted clipboard data falls back to Markdown or plain text.
    guard let decoded = try? JSONDecoder().decode(RichTextFragment.self, from: data),
      decoded.version == Self.currentVersion
    else { return nil }
    self = decoded
  }

  public func encodedData() -> Data? {
    // regula:disable-next-line no-silent-try -- Encoding failure omits the fragment pasteboard type while keeping Markdown and plain text.
    try? JSONEncoder().encode(self)
  }

  public func toLineContents() -> [LineContent] {
    lines.map(Self.decodeLine)
  }

  private static func encodeLine(_ content: LineContent) -> Line {
    let refs = content.linkReferences.map(encodeLinkReference)
    return Line(
      text: content.text,
      spans: content.spans.map(encodeSpan),
      block: encodeBlock(content.block),
      linkReferences: refs.isEmpty ? nil : refs)
  }

  private static func decodeLine(_ line: Line) -> LineContent {
    let rawText = line.text
    let sanitizedText =
      rawText.contains(0x0A) || rawText.contains(0x0D)
      ? rawText.map { ($0 == 0x0A || $0 == 0x0D) ? UInt16(0x20) : $0 } : rawText
    let limit = sanitizedText.count
    let spans: [InlineSpan] = line.spans.compactMap { span in
      guard span.lower >= 0, span.lower <= span.upper, span.upper <= limit else { return nil }
      return InlineSpan(span.lower..<span.upper, decodeStyle(span.style))
    }
    let refs: [LinkReferenceAnnotation] = (line.linkReferences ?? []).compactMap { ref in
      guard ref.lower >= 0, ref.lower <= ref.upper, ref.upper <= limit else { return nil }
      return LinkReferenceAnnotation(ref.lower..<ref.upper, decodeLinkReferenceKind(ref.kind))
    }
    return LineContent(
      text: sanitizedText,
      spans: spans,
      block: decodeBlock(line.block),
      linkReferences: refs)
  }

  private static func encodeSpan(_ span: InlineSpan) -> Span {
    let style: Style =
      switch span.style {
      case .link(let url, let title): .link(url: url, title: title)
      case .bold: .bold
      case .italic: .italic
      case .strike: .strike
      case .highlight: .highlight
      case .code: .code
      }
    return Span(lower: span.range.lowerBound, upper: span.range.upperBound, style: style)
  }

  private static func decodeStyle(_ style: Style) -> InlineStyle {
    switch style {
    case .link(let url, let title): .link(url, title: title)
    case .bold: .bold
    case .italic: .italic
    case .strike: .strike
    case .highlight: .highlight
    case .code: .code
    }
  }

  private static func encodeLinkReference(_ ref: LinkReferenceAnnotation) -> LinkReference {
    let kind: LinkReference.Kind =
      switch ref.kind {
      case .full(let rawLabel): .full(rawLabel: rawLabel)
      case .collapsed(let rawLabel): .collapsed(rawLabel: rawLabel)
      case .shortcut(let rawLabel): .shortcut(rawLabel: rawLabel)
      }
    return LinkReference(lower: ref.range.lowerBound, upper: ref.range.upperBound, kind: kind)
  }

  private static func decodeLinkReferenceKind(_ kind: LinkReference.Kind) -> LinkReferenceKind {
    switch kind {
    case .full(let rawLabel): .full(rawLabel: rawLabel)
    case .collapsed(let rawLabel): .collapsed(rawLabel: rawLabel)
    case .shortcut(let rawLabel): .shortcut(rawLabel: rawLabel)
    }
  }

  private static func encodeBlock(_ block: BlockStyle) -> Block {
    let kind: Block.Kind =
      switch block.kind {
      case .paragraph: .paragraph
      case .heading(let level): .heading(level: level)
      case .bullet(let marker, let task):
        .bullet(marker: marker, task: task.map(encodeTask))
      case .ordered(let number, let delimiter, let task):
        .ordered(number: number, delimiter: delimiter, task: task.map(encodeTask))
      case .fence(let marker): .fence(marker: marker)
      case .code: .code
      case .rule: .rule
      case .tableHeader: .tableHeader
      case .tableDelimiter(let alignments):
        .tableDelimiter(alignments: alignments.map(encodeAlignment))
      case .tableRow: .tableRow
      case .alert(let alert): .alert(alert.rawValue)
      case .attachment(let reference):
        .attachment(
          Block.Attachment(
            source: reference.source,
            alt: reference.alt,
            title: reference.title,
            sizeHint: reference.sizeHint.flatMap { hint in
              let width = hint.width.flatMap { $0.isFinite ? Double($0) : nil }
              let height = hint.height.flatMap { $0.isFinite ? Double($0) : nil }
              guard width != nil || height != nil else { return nil }
              return Block.SizeHint(width: width, height: height)
            },
            syntaxID: reference.syntaxID,
            rawOptions: reference.rawOptions))
      }
    let hardBreak: Block.HardBreak =
      switch block.hardBreak {
      case .none: .none
      case .spaces: .spaces
      case .backslash: .backslash
      }
    return Block(
      kind: kind,
      depth: block.depth,
      quote: block.quote,
      hardBreak: hardBreak,
      isListContinuation: block.isListContinuation,
      tableColumnWidths: BlockStyle.normalizedTableColumnWidths(
        block.tableColumnWidths, for: block.kind))
  }

  private static func decodeBlock(_ block: Block) -> BlockStyle {
    let kind = decodeKind(block.kind)
    let hardBreak: HardBreakKind =
      switch block.hardBreak {
      case .none: .none
      case .spaces: .spaces
      case .backslash: .backslash
      }
    return BlockStyle(
      kind: kind,
      depth: block.depth,
      quote: block.quote,
      hardBreak: hardBreak,
      isListContinuation: block.isListContinuation,
      tableColumnWidths: block.tableColumnWidths)
  }

  private static func decodeKind(_ kind: Block.Kind) -> BlockKind {
    switch kind {
    case .paragraph:
      return .paragraph
    case .heading(let level):
      return .heading(level: level)
    case .bullet(let marker, let task):
      return .bullet(marker: marker, task: task.map(decodeTask))
    case .ordered(let number, let delimiter, let task):
      return .ordered(number: number, delimiter: delimiter, task: task.map(decodeTask))
    case .fence(let marker):
      return .fence(marker: marker)
    case .code:
      return .code
    case .rule:
      return .rule
    case .tableHeader:
      return .tableHeader
    case .tableDelimiter(let alignments):
      return .tableDelimiter(alignments: alignments.map(decodeAlignment))
    case .tableRow:
      return .tableRow
    case .alert(let raw):
      if let alert = AlertKind(rawValue: raw) {
        return .alert(alert)
      }
      return .paragraph
    case .attachment(let attachment):
      return .attachment(
        AttachmentReference(
          source: attachment.source,
          alt: attachment.alt,
          title: attachment.title,
          sizeHint: attachment.sizeHint.map {
            AttachmentSizeHint(
              width: $0.width.map { CGFloat($0) },
              height: $0.height.map { CGFloat($0) })
          },
          syntaxID: attachment.syntaxID,
          rawOptions: attachment.rawOptions))
    }
  }

  private static func encodeTask(_ task: TaskMark) -> Block.TaskState {
    switch task {
    case .open: .open
    case .done: .done
    }
  }

  private static func decodeTask(_ task: Block.TaskState) -> TaskMark {
    switch task {
    case .open: .open
    case .done: .done
    }
  }

  private static func encodeAlignment(_ alignment: TableAlignment) -> Block.Alignment {
    switch alignment {
    case .none: .none
    case .left: .left
    case .center: .center
    case .right: .right
    }
  }

  private static func decodeAlignment(_ alignment: Block.Alignment) -> TableAlignment {
    switch alignment {
    case .none: .none
    case .left: .left
    case .center: .center
    case .right: .right
    }
  }
}
