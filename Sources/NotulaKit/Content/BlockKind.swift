public enum BlockKind: Hashable, Sendable {
  case paragraph
  case heading(level: Int)
  case bullet(marker: UInt16, task: TaskMark?)
  case ordered(number: Int, delimiter: UInt16, task: TaskMark?)
  case fence(marker: String)
  case code
  case rule
  case tableHeader
  case tableDelimiter(alignments: [TableAlignment])
  case tableRow
  case alert(AlertKind)
  case attachment(AttachmentReference)

  public var isAlert: Bool {
    if case .alert = self { return true }
    return false
  }

  public var isAttachment: Bool {
    if case .attachment = self { return true }
    return false
  }

  public var isTable: Bool {
    switch self {
    case .tableHeader, .tableDelimiter, .tableRow: true
    default: false
    }
  }

  public var isTableCells: Bool { self == .tableHeader || self == .tableRow }

  public var isList: Bool {
    switch self {
    case .bullet, .ordered: true
    default: false
    }
  }

  public var task: TaskMark? {
    switch self {
    case .bullet(_, let task), .ordered(_, _, let task): task
    default: nil
    }
  }

  public var isVerbatim: Bool {
    switch self {
    case .fence, .code: true
    default: false
    }
  }

  public var isFence: Bool {
    if case .fence = self { return true }
    return false
  }

  public var continuation: BlockKind {
    switch self {
    case .bullet(let marker, let task): .bullet(marker: marker, task: task == nil ? nil : .open)
    case .ordered(let number, let delimiter, let task):
      .ordered(
        number: number == .max ? .max : number + 1, delimiter: delimiter,
        task: task == nil ? nil : .open)
    case .fence, .code: .code
    case .tableHeader, .tableDelimiter, .tableRow: .tableRow
    case .paragraph, .heading, .rule, .alert, .attachment: .paragraph
    }
  }

  public func withTask(_ task: TaskMark?) -> BlockKind {
    switch self {
    case .bullet(let marker, _): .bullet(marker: marker, task: task)
    case .ordered(let number, let delimiter, _):
      .ordered(number: number, delimiter: delimiter, task: task)
    default: self
    }
  }
}
