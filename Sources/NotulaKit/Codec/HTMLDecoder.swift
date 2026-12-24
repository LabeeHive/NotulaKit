import Foundation

public struct HTMLDecoder: Sendable {
  private struct Element {
    var tag: String
    var attributes: [String: String]
    var children: [Node]
  }

  private enum Node {
    case element(Element)
    case text(String)
  }

  private enum InlineSegment {
    case line(units: [UInt16], spans: [InlineSpan], hasHardBreak: Bool)
    case attachment(AttachmentReference)
  }

  private struct OpenStyle {
    var style: InlineStyle
    var start: Int
  }

  private struct TableCell {
    var units: [UInt16]
    var spans: [InlineSpan]
    var alignment: TableAlignment
    var width: Double?
  }

  private enum LineOrigin: Equatable {
    case none
    case paragraphTag(quote: Int)
    case other
  }

  private struct InlineCollector {
    var segments: [InlineSegment] = []
    var units: [UInt16] = []
    var spans: [InlineSpan] = []
    var hasPendingSpace = false
    var hasSeenBreak = false
    var openStyles: [OpenStyle] = []
    var codeDepth = 0
    let isTableCell: Bool
    let allowsHardBreak: Bool

    mutating func append(_ nodes: [Node]) {
      for node in nodes {
        appendNode(node)
      }
    }

    mutating func finish() -> [InlineSegment] {
      flushLine(hasHardBreak: false)
      return segments
    }

    private mutating func appendNode(_ node: Node) {
      switch node {
      case .text(let text):
        appendText(text)
      case .element(let element):
        appendElement(element)
      }
    }

    private mutating func appendElement(_ element: Element) {
      switch element.tag {
      case "br":
        hasSeenBreak = true
        if allowsHardBreak {
          flushLine(hasHardBreak: true)
        } else if !units.isEmpty {
          hasPendingSpace = true
        }
      case "img":
        let src = (element.attributes["src"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let alt = element.attributes["alt"] ?? ""
        let rawTitle = element.attributes["title"]
        let title = (rawTitle?.isEmpty == false) ? rawTitle : nil
        if !isTableCell, !src.isEmpty, HTMLURLValidator.isSafeImageURL(src) {
          flushLine(hasHardBreak: false)
          segments.append(
            .attachment(AttachmentReference(source: src, alt: alt, title: title)))
        } else if !alt.isEmpty {
          appendText(alt)
        }
      case "strong", "b":
        let styles = inlineStyles(for: element)
        append(element.children, withStyles: styles)
      case "em", "i":
        let styles = inlineStyles(for: element)
        append(element.children, withStyles: styles)
      case "del", "s", "strike":
        append(element.children, withStyles: [.strike])
      case "mark":
        append(element.children, withStyles: [.highlight])
      case "code", "kbd", "samp", "tt":
        codeDepth += 1
        append(element.children, withStyles: [.code])
        codeDepth -= 1
      case "a":
        let href = (element.attributes["href"] ?? "").trimmingCharacters(
          in: .whitespacesAndNewlines)
        let rawTitle = element.attributes["title"]
        let title = (rawTitle?.isEmpty == false) ? rawTitle : nil
        if !href.isEmpty, HTMLURLValidator.isSafeLinkURL(href) {
          append(element.children, withStyles: [.link(href, title: title)])
        } else {
          append(element.children)
        }
      case "span":
        let styles = cssInlineStyles(from: element.attributes["style"])
        append(element.children, withStyles: styles)
      case "input":
        break
      default:
        append(element.children)
      }
    }

    private mutating func append(_ children: [Node], withStyles styles: [InlineStyle]) {
      guard !styles.isEmpty else {
        append(children)
        return
      }
      let start = (hasPendingSpace && !units.isEmpty) ? units.count + 1 : units.count
      for style in styles {
        openStyles.append(OpenStyle(style: style, start: start))
      }
      append(children)
      for _ in styles {
        let entry = openStyles.removeLast()
        if entry.start < units.count {
          spans.append(InlineSpan(entry.start..<units.count, entry.style))
        }
      }
    }

    private mutating func appendText(_ text: String) {
      if codeDepth > 0 {
        var normalized = ""
        normalized.reserveCapacity(text.utf8.count)
        var wasPreviousCR = false
        for scalar in text.unicodeScalars {
          if scalar == "\r" {
            normalized.append(" ")
            wasPreviousCR = true
            continue
          }
          if scalar == "\n" {
            if !wasPreviousCR {
              normalized.append(" ")
            }
            wasPreviousCR = false
            continue
          }
          wasPreviousCR = false
          if scalar == "\t" {
            normalized.append(" ")
          } else {
            normalized.unicodeScalars.append(scalar)
          }
        }
        guard !normalized.isEmpty else { return }
        if hasPendingSpace, !units.isEmpty {
          units.append(0x20)
        }
        hasPendingSpace = false
        units.append(contentsOf: normalized.utf16)
        return
      }

      for scalar in text.unicodeScalars {
        if HTMLDecoder.isHTMLWhitespace(scalar) {
          if !units.isEmpty {
            hasPendingSpace = true
          }
          continue
        }
        if hasPendingSpace, !units.isEmpty {
          units.append(0x20)
        }
        hasPendingSpace = false
        if isTableCell, scalar.value == 0x09 {
          units.append(0x20)
        } else {
          for unit in scalar.utf16 {
            units.append(unit)
          }
        }
      }
    }

    private mutating func flushLine(hasHardBreak: Bool) {
      if units.isEmpty && !hasHardBreak {
        hasPendingSpace = false
        return
      }
      for entry in openStyles where entry.start < units.count {
        spans.append(InlineSpan(entry.start..<units.count, entry.style))
      }
      if !units.isEmpty {
        segments.append(.line(units: units, spans: spans, hasHardBreak: hasHardBreak))
      }
      units.removeAll(keepingCapacity: true)
      spans.removeAll(keepingCapacity: true)
      hasPendingSpace = false
      for index in openStyles.indices {
        openStyles[index].start = 0
      }
    }

    private func inlineStyles(for element: Element) -> [InlineStyle] {
      let css = parseCSSProperties(element.attributes["style"])
      var styles: [InlineStyle] = []
      switch element.tag {
      case "strong", "b":
        if let weight = css["font-weight"], HTMLDecoder.isNormalFontWeight(weight) {
          break
        }
        styles.append(.bold)
      case "em", "i":
        if let fontStyle = css["font-style"], fontStyle == "normal" {
          break
        }
        styles.append(.italic)
      default:
        break
      }
      var seen = Set(styles)
      for style in cssInlineStyles(fromProperties: css) where seen.insert(style).inserted {
        styles.append(style)
      }
      return styles
    }

    private func cssInlineStyles(from styleAttribute: String?) -> [InlineStyle] {
      cssInlineStyles(fromProperties: parseCSSProperties(styleAttribute))
    }

    private func cssInlineStyles(fromProperties properties: [String: String]) -> [InlineStyle] {
      guard !properties.isEmpty else { return [] }
      var styles: [InlineStyle] = []
      if let weight = properties["font-weight"], HTMLDecoder.isBoldFontWeight(weight) {
        styles.append(.bold)
      }
      if let fontStyle = properties["font-style"],
        fontStyle == "italic" || fontStyle == "oblique"
      {
        styles.append(.italic)
      }
      let decoration =
        properties["text-decoration"] ?? properties["text-decoration-line"] ?? ""
      if decoration.contains("line-through") {
        styles.append(.strike)
      }
      return styles
    }

    private func parseCSSProperties(_ styleAttribute: String?) -> [String: String] {
      HTMLDecoder.parseCSSProperties(styleAttribute)
    }
  }

  private struct Converter {
    var lines: [LineContent] = []
    var lastOrigin: LineOrigin = .none

    mutating func convert(_ nodes: [Node], quoteDepth: Int, listDepth: Int?) {
      var pendingInline: [Node] = []

      func flushPendingInline() {
        guard !pendingInline.isEmpty else { return }
        emitParagraphNodes(pendingInline, quoteDepth: quoteDepth, isParagraphTag: false)
        pendingInline.removeAll(keepingCapacity: true)
      }

      for node in nodes {
        switch node {
        case .text(let text):
          if pendingInline.isEmpty && HTMLDecoder.isAllHTMLWhitespace(text) {
            continue
          }
          pendingInline.append(node)
        case .element(let element):
          if HTMLDecoder.isBlockElement(element.tag) {
            flushPendingInline()
            convertBlock(element, quoteDepth: quoteDepth, listDepth: listDepth)
          } else {
            pendingInline.append(node)
          }
        }
      }
      flushPendingInline()
    }

    private mutating func convertBlock(_ element: Element, quoteDepth: Int, listDepth: Int?) {
      switch element.tag {
      case "h1", "h2", "h3", "h4", "h5", "h6":
        let level = Int(element.tag.dropFirst()) ?? 1
        emitHeading(element.children, level: level, quoteDepth: quoteDepth)
      case "p":
        emitParagraphNodes(element.children, quoteDepth: quoteDepth, isParagraphTag: true)
      case "hr":
        emitLine(LineContent(block: BlockStyle(kind: .rule, quote: quoteDepth)), origin: .other)
      case "blockquote":
        convert(element.children, quoteDepth: quoteDepth + 1, listDepth: nil)
      case "pre":
        emitCodeBlock(element, quoteDepth: quoteDepth)
      case "ul":
        emitList(element, isOrdered: false, quoteDepth: quoteDepth, listDepth: listDepth)
      case "ol":
        emitList(element, isOrdered: true, quoteDepth: quoteDepth, listDepth: listDepth)
      case "table":
        emitTable(element, quoteDepth: quoteDepth)
      case "div":
        if let alertKind = HTMLDecoder.alertKind(from: element.attributes["class"]) {
          emitAlert(element, kind: alertKind, quoteDepth: quoteDepth)
        } else {
          emitContainerDiv(element.children, quoteDepth: quoteDepth, listDepth: listDepth)
        }
      case "li":
        emitListItem(
          element,
          isOrdered: false,
          number: 1,
          quoteDepth: quoteDepth,
          depth: max(0, listDepth ?? 0))
      default:
        convert(element.children, quoteDepth: quoteDepth, listDepth: listDepth)
      }
    }

    private mutating func emitAlert(_ element: Element, kind: AlertKind, quoteDepth: Int) {
      let alertQuote = quoteDepth + 1
      emitLine(
        LineContent(block: BlockStyle(kind: .alert(kind), quote: alertQuote)),
        origin: .other)
      let filtered = element.children.filter { node in
        guard case .element(let child) = node else { return true }
        return !HTMLDecoder.hasCSSClass("markdown-alert-title", in: child.attributes["class"])
      }
      convert(filtered, quoteDepth: alertQuote, listDepth: nil)
    }

    private mutating func emitContainerDiv(_ children: [Node], quoteDepth: Int, listDepth: Int?) {
      if HTMLDecoder.isSingleLineBreakContainer(children) {
        emitLine(LineContent(block: BlockStyle(quote: quoteDepth)), origin: .other)
        return
      }
      convert(children, quoteDepth: quoteDepth, listDepth: listDepth)
    }

    private mutating func emitHeading(_ children: [Node], level: Int, quoteDepth: Int) {
      var collector = InlineCollector(isTableCell: false, allowsHardBreak: false)
      collector.append(children)
      let segments = collector.finish()
      let block = BlockStyle(kind: .heading(level: min(max(level, 1), 6)), quote: quoteDepth)
      for segment in segments {
        switch segment {
        case .line(let units, let spans, _):
          emitLine(LineContent(text: units, spans: spans, block: block), origin: .other)
        case .attachment(let reference):
          emitLine(
            LineContent(block: BlockStyle(kind: .attachment(reference), quote: quoteDepth)),
            origin: .other)
        }
      }
    }

    private mutating func emitParagraphNodes(
      _ nodes: [Node],
      quoteDepth: Int,
      isParagraphTag: Bool,
      listContinuationDepth: Int? = nil
    ) {
      if isParagraphTag && HTMLDecoder.isSingleLineBreakContainer(nodes) {
        emitLine(LineContent(block: BlockStyle(quote: quoteDepth)), origin: .other)
        return
      }
      var collector = InlineCollector(isTableCell: false, allowsHardBreak: true)
      collector.append(nodes)
      let segments = collector.finish()
      guard !segments.isEmpty else { return }

      if isParagraphTag, listContinuationDepth == nil,
        lastOrigin == .paragraphTag(quote: quoteDepth)
      {
        emitLine(LineContent(block: BlockStyle(quote: quoteDepth)), origin: .other)
      }

      var hasEmittedParagraphLine = false
      for (index, segment) in segments.enumerated() {
        switch segment {
        case .line(let units, let spans, let hasHardBreak):
          let hasNextLine: Bool
          if index + 1 < segments.count, case .line = segments[index + 1] {
            hasNextLine = true
          } else {
            hasNextLine = false
          }
          let hardBreak: HardBreakKind = (hasHardBreak && hasNextLine) ? .spaces : .none
          let block: BlockStyle
          if let continuationDepth = listContinuationDepth {
            block = BlockStyle(
              kind: .paragraph, depth: continuationDepth, quote: quoteDepth,
              hardBreak: hardBreak, isListContinuation: true)
          } else {
            block = BlockStyle(kind: .paragraph, quote: quoteDepth, hardBreak: hardBreak)
          }
          emitLine(
            LineContent(text: units, spans: spans, block: block),
            origin: (isParagraphTag && listContinuationDepth == nil)
              ? .paragraphTag(quote: quoteDepth) : .other)
          hasEmittedParagraphLine = true
        case .attachment(let reference):
          emitLine(
            LineContent(block: BlockStyle(kind: .attachment(reference), quote: quoteDepth)),
            origin: .other)
        }
      }
      if !hasEmittedParagraphLine {
        lastOrigin = .other
      }
    }

    private mutating func emitCodeBlock(_ element: Element, quoteDepth: Int) {
      let codeChild = HTMLDecoder.singleCodeChild(of: element)
      let language =
        HTMLDecoder.extractCodeLanguage(from: codeChild?.attributes)
        ?? HTMLDecoder.extractCodeLanguage(from: element.attributes)
        ?? ""
      let rawText = HTMLDecoder.collectVerbatimText(codeChild?.children ?? element.children)
      var normalized = HTMLDecoder.normalizeNewlines(rawText)
      if codeChild == nil, normalized.hasPrefix("\n") {
        normalized.removeFirst()
      }
      if normalized.hasSuffix("\n") {
        normalized.removeLast()
      }
      let codeLines: [String] =
        normalized.isEmpty
        ? []
        : normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
      let marker = HTMLDecoder.safeFenceMarker(for: codeLines)
      emitLine(
        LineContent(language, block: BlockStyle(kind: .fence(marker: marker), quote: quoteDepth)),
        origin: .other)
      for codeLine in codeLines {
        emitLine(
          LineContent(codeLine, block: BlockStyle(kind: .code, quote: quoteDepth)),
          origin: .other)
      }
      emitLine(
        LineContent(block: BlockStyle(kind: .fence(marker: marker), quote: quoteDepth)),
        origin: .other)
    }

    private mutating func emitList(
      _ element: Element,
      isOrdered: Bool,
      quoteDepth: Int,
      listDepth: Int?
    ) {
      let depth = (listDepth ?? -1) + 1
      var currentNumber = 1
      if isOrdered, let rawStart = element.attributes["start"],
        let parsed = Int(rawStart.trimmingCharacters(in: .whitespacesAndNewlines)),
        parsed >= 0
      {
        currentNumber = parsed
      }
      for child in element.children {
        guard case .element(let childElement) = child else { continue }
        switch childElement.tag {
        case "li":
          if isOrdered, let rawValue = childElement.attributes["value"],
            let parsed = Int(rawValue.trimmingCharacters(in: .whitespacesAndNewlines)),
            parsed >= 0
          {
            currentNumber = parsed
          }
          emitListItem(
            childElement,
            isOrdered: isOrdered,
            number: currentNumber,
            quoteDepth: quoteDepth,
            depth: depth)
          if isOrdered && currentNumber < Int.max {
            currentNumber += 1
          }
        case "ul":
          emitList(childElement, isOrdered: false, quoteDepth: quoteDepth, listDepth: depth)
        case "ol":
          emitList(childElement, isOrdered: true, quoteDepth: quoteDepth, listDepth: depth)
        default:
          convertBlock(childElement, quoteDepth: quoteDepth, listDepth: depth)
        }
      }
    }

    private mutating func emitListItem(
      _ element: Element,
      isOrdered: Bool,
      number: Int,
      quoteDepth: Int,
      depth: Int
    ) {
      let extracted = HTMLDecoder.extractLeadingTask(from: element.children)
      let task = extracted?.task
      let children = extracted?.remaining ?? element.children
      let kind: BlockKind =
        isOrdered
        ? .ordered(number: number, delimiter: 0x2E, task: task)
        : .bullet(marker: 0x2D, task: task)
      let itemBlock = BlockStyle(kind: kind, depth: depth, quote: quoteDepth)
      var hasEmittedItemLine = false
      var pendingInline: [Node] = []

      func flushListInline() {
        guard !pendingInline.isEmpty else { return }
        var collector = InlineCollector(isTableCell: false, allowsHardBreak: true)
        collector.append(pendingInline)
        let segments = collector.finish()
        pendingInline.removeAll(keepingCapacity: true)
        for segment in segments {
          switch segment {
          case .line(let units, let spans, _):
            if !hasEmittedItemLine {
              emitLine(
                LineContent(text: units, spans: spans, block: itemBlock),
                origin: .other)
              hasEmittedItemLine = true
            } else {
              let continuation = BlockStyle(
                kind: .paragraph, depth: depth, quote: quoteDepth, isListContinuation: true)
              emitLine(
                LineContent(text: units, spans: spans, block: continuation),
                origin: .other)
            }
          case .attachment(let reference):
            if !hasEmittedItemLine {
              emitLine(LineContent(block: itemBlock), origin: .other)
              hasEmittedItemLine = true
            }
            emitLine(
              LineContent(block: BlockStyle(kind: .attachment(reference), quote: quoteDepth)),
              origin: .other)
          }
        }
      }

      for child in children {
        switch child {
        case .text(let text):
          if pendingInline.isEmpty && HTMLDecoder.isAllHTMLWhitespace(text) {
            continue
          }
          pendingInline.append(child)
        case .element(let childElement):
          if childElement.tag == "p" || childElement.tag == "div" {
            flushListInline()
            if !hasEmittedItemLine, !HTMLDecoder.containsBlockChild(childElement.children) {
              pendingInline.append(contentsOf: childElement.children)
              flushListInline()
            } else if !HTMLDecoder.containsBlockChild(childElement.children) {
              emitParagraphNodes(
                childElement.children,
                quoteDepth: quoteDepth,
                isParagraphTag: false,
                listContinuationDepth: depth)
            } else {
              if !hasEmittedItemLine {
                emitLine(LineContent(block: itemBlock), origin: .other)
                hasEmittedItemLine = true
              }
              convertBlock(childElement, quoteDepth: quoteDepth, listDepth: depth)
            }
          } else if HTMLDecoder.isBlockElement(childElement.tag) {
            flushListInline()
            if !hasEmittedItemLine {
              emitLine(LineContent(block: itemBlock), origin: .other)
              hasEmittedItemLine = true
            }
            convertBlock(childElement, quoteDepth: quoteDepth, listDepth: depth)
          } else {
            pendingInline.append(child)
          }
        }
      }

      flushListInline()
      if !hasEmittedItemLine {
        emitLine(LineContent(block: itemBlock), origin: .other)
      }
    }

    private mutating func emitTable(_ element: Element, quoteDepth: Int) {
      let rowElements = HTMLDecoder.collectTableRows(from: element)
      var rows: [[TableCell]] = []
      for rowElement in rowElements {
        var cells: [TableCell] = []
        for child in rowElement.children {
          guard case .element(let cellElement) = child,
            cellElement.tag == "th" || cellElement.tag == "td"
          else { continue }
          cells.append(HTMLDecoder.parseTableCell(cellElement))
        }
        if !cells.isEmpty {
          rows.append(cells)
        }
      }
      let columnCount = rows.map(\.count).max() ?? 0
      guard !rows.isEmpty, columnCount > 0 else { return }

      var alignments = [TableAlignment](repeating: .none, count: columnCount)
      for col in 0..<columnCount {
        for row in rows where col < row.count {
          if row[col].alignment != .none {
            alignments[col] = row[col].alignment
            break
          }
        }
      }

      let colgroupWidths = HTMLDecoder.collectTableColumnWidths(
        from: element, columnCount: columnCount)
      var resolvedWidths = [Double?](repeating: nil, count: columnCount)
      for col in 0..<columnCount {
        if col < colgroupWidths.count, let width = colgroupWidths[col] {
          resolvedWidths[col] = width
        } else if col < rows[0].count, let width = rows[0][col].width {
          resolvedWidths[col] = width
        }
      }
      let parsedWidths = resolvedWidths.contains(where: { $0 != nil }) ? resolvedWidths : nil

      emitLine(
        HTMLDecoder.makeTableLine(
          cells: rows[0],
          columnCount: columnCount,
          block: BlockStyle(kind: .tableHeader, quote: quoteDepth)),
        origin: .other)
      emitLine(
        LineContent(
          block: BlockStyle(
            kind: .tableDelimiter(alignments: alignments), quote: quoteDepth,
            tableColumnWidths: parsedWidths)),
        origin: .other)
      for row in rows.dropFirst() {
        emitLine(
          HTMLDecoder.makeTableLine(
            cells: row,
            columnCount: columnCount,
            block: BlockStyle(kind: .tableRow, quote: quoteDepth)),
          origin: .other)
      }
    }

    private mutating func emitLine(_ line: LineContent, origin: LineOrigin) {
      lines.append(line)
      lastOrigin = origin
    }
  }

  private static let maxNestingDepth = 128

  private static let ignoredElements: Set<String> = [
    "script", "style", "head", "title", "meta", "link",
    "noscript", "template", "iframe", "object", "applet", "svg",
  ]

  private static let blockElements: Set<String> = [
    "html", "body", "main", "article", "section", "aside", "header", "footer", "nav",
    "div", "p", "h1", "h2", "h3", "h4", "h5", "h6",
    "blockquote", "pre", "ul", "ol", "li", "hr",
    "table", "thead", "tbody", "tfoot", "tr",
    "figure", "figcaption", "details", "summary", "dl", "dt", "dd", "address", "fieldset",
    "dialog",
  ]

  private static let paragraphClosingTags: Set<String> = [
    "address", "article", "aside", "blockquote", "details", "dialog", "div", "dl",
    "fieldset", "figcaption", "figure", "footer", "h1", "h2", "h3", "h4", "h5", "h6",
    "header", "hr", "main", "nav", "ol", "p", "pre", "section", "table", "ul",
  ]

  public init() {}

  public static func hasRichFormatting(_ lines: [LineContent]) -> Bool {
    lines.contains { line in
      !line.spans.isEmpty || line.block != .paragraph
    }
  }

  public func decode(_ html: String) -> [LineContent] {
    let tokens = HTMLTokenizer.tokenize(html)
    let nodes = Self.buildNodes(from: tokens)
    var converter = Converter()
    converter.convert(nodes, quoteDepth: 0, listDepth: nil)
    return converter.lines
  }

  public func decodeDocument(_ html: String) -> DecodedDocument<DefaultDocumentMetadata> {
    let lines = decode(html)
    return DecodedDocument(
      lines: lines.isEmpty ? [LineContent()] : lines,
      metadata: DefaultDocumentMetadata(lineEnding: .lf))
  }

  private static func buildNodes(from tokens: [HTMLToken]) -> [Node] {
    var stack = [Element(tag: "#root", attributes: [:], children: [])]
    var ignoredStack: [String] = []

    func popTop() {
      guard stack.count > 1 else { return }
      let completed = stack.removeLast()
      stack[stack.count - 1].children.append(.element(completed))
    }

    func autoCloseBeforeStartTag(_ name: String) {
      if name == "li", stack.last?.tag == "li" {
        popTop()
        return
      }
      if paragraphClosingTags.contains(name), stack.last?.tag == "p" {
        popTop()
        return
      }
      if name == "tr" {
        if stack.last?.tag == "td" || stack.last?.tag == "th" {
          popTop()
        }
        if stack.last?.tag == "tr" {
          popTop()
        }
        return
      }
      if name == "td" || name == "th",
        stack.last?.tag == "td" || stack.last?.tag == "th"
      {
        popTop()
      }
    }

    for token in tokens {
      switch token {
      case .text(let text):
        guard ignoredStack.isEmpty else { continue }
        stack[stack.count - 1].children.append(.text(text))
      case .startTag(let name, let attributes, let isSelfClosing):
        if !ignoredStack.isEmpty {
          if !isSelfClosing, ignoredElements.contains(name) {
            ignoredStack.append(name)
          }
          continue
        }
        if ignoredElements.contains(name) {
          if !isSelfClosing {
            ignoredStack.append(name)
          }
          continue
        }
        autoCloseBeforeStartTag(name)
        let element = Element(tag: name, attributes: attributes, children: [])
        if isSelfClosing {
          stack[stack.count - 1].children.append(.element(element))
        } else if stack.count < maxNestingDepth {
          stack.append(element)
        }
      case .endTag(let name):
        if !ignoredStack.isEmpty {
          if let matchIndex = ignoredStack.lastIndex(of: name) {
            ignoredStack.removeSubrange(matchIndex..<ignoredStack.count)
          }
          continue
        }
        guard let matchIndex = stack.lastIndex(where: { $0.tag == name }), matchIndex > 0 else {
          continue
        }
        while stack.count > matchIndex {
          popTop()
        }
      }
    }

    while stack.count > 1 {
      popTop()
    }
    return stack[0].children
  }

  private static func isBlockElement(_ tag: String) -> Bool {
    blockElements.contains(tag)
  }

  private static func isHTMLWhitespace(_ scalar: Unicode.Scalar) -> Bool {
    scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{0C}"
  }

  private static func isAllHTMLWhitespace(_ text: String) -> Bool {
    text.unicodeScalars.allSatisfy(isHTMLWhitespace)
  }

  private static func isSingleLineBreakContainer(_ nodes: [Node]) -> Bool {
    var breakCount = 0
    for node in nodes {
      switch node {
      case .text(let text):
        if !isAllHTMLWhitespace(text) { return false }
      case .element(let element):
        guard element.tag == "br" else { return false }
        breakCount += 1
      }
    }
    return breakCount == 1
  }

  private static func containsBlockChild(_ nodes: [Node]) -> Bool {
    for node in nodes {
      guard case .element(let element) = node else { continue }
      if isBlockElement(element.tag) { return true }
      if containsBlockChild(element.children) { return true }
    }
    return false
  }

  private static func singleCodeChild(of element: Element) -> Element? {
    var found: Element?
    for child in element.children {
      switch child {
      case .text(let text):
        if !isAllHTMLWhitespace(text) { return nil }
      case .element(let childElement):
        guard childElement.tag == "code", found == nil else { return nil }
        found = childElement
      }
    }
    return found
  }

  private static func extractCodeLanguage(from attributes: [String: String]?) -> String? {
    guard let attributes else { return nil }
    if let classAttribute = attributes["class"] {
      for token in classAttribute.split(whereSeparator: { $0.isWhitespace }) {
        if token.hasPrefix("language-") {
          let lang = String(token.dropFirst("language-".count))
          if !lang.isEmpty { return lang }
        }
        if token.hasPrefix("lang-") {
          let lang = String(token.dropFirst("lang-".count))
          if !lang.isEmpty { return lang }
        }
      }
    }
    if let dataLang = attributes["data-language"] ?? attributes["data-lang"] {
      let trimmed = dataLang.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty { return trimmed }
    }
    return nil
  }

  private static func collectVerbatimText(_ nodes: [Node]) -> String {
    var output = ""
    for node in nodes {
      switch node {
      case .text(let text):
        output.append(text)
      case .element(let element):
        if element.tag == "br" {
          output.append("\n")
        } else {
          output.append(collectVerbatimText(element.children))
        }
      }
    }
    return output
  }

  private static func normalizeNewlines(_ text: String) -> String {
    var output = ""
    output.reserveCapacity(text.utf8.count)
    var wasPreviousCR = false
    for scalar in text.unicodeScalars {
      if scalar == "\r" {
        output.append("\n")
        wasPreviousCR = true
      } else if scalar == "\n" {
        if !wasPreviousCR {
          output.append("\n")
        }
        wasPreviousCR = false
      } else {
        wasPreviousCR = false
        output.unicodeScalars.append(scalar)
      }
    }
    return output
  }

  private static func safeFenceMarker(for codeLines: [String]) -> String {
    var marker = "```"
    while codeLines.contains(where: { $0.contains(marker) }) {
      marker.append("`")
    }
    return marker
  }

  private static func extractLeadingTask(
    from nodes: [Node]
  ) -> (task: TaskMark, remaining: [Node])? {
    var index = 0
    while index < nodes.count {
      if case .text(let text) = nodes[index], isAllHTMLWhitespace(text) {
        index += 1
        continue
      }
      break
    }
    guard index < nodes.count, case .element(var element) = nodes[index] else { return nil }
    if element.tag == "input",
      element.attributes["type"]?.lowercased() == "checkbox"
    {
      let task: TaskMark = element.attributes["checked"] != nil ? .done : .open
      var remaining = Array(nodes[(index + 1)...])
      if case .text(let firstText) = remaining.first, firstText.hasPrefix(" ") {
        let stripped = String(firstText.dropFirst())
        if stripped.isEmpty {
          remaining.removeFirst()
        } else {
          remaining[0] = .text(stripped)
        }
      }
      return (task, remaining)
    }
    if element.tag == "p" || element.tag == "div" || element.tag == "label",
      let nested = extractLeadingTask(from: element.children)
    {
      element.children = nested.remaining
      var updated = Array(nodes[index...])
      updated[0] = .element(element)
      return (nested.task, updated)
    }
    return nil
  }

  private static func collectTableColumnWidths(
    from table: Element, columnCount: Int
  ) -> [Double?] {
    var widths: [Double?] = []
    for child in table.children {
      guard case .element(let childElement) = child else { continue }
      if childElement.tag == "colgroup" {
        for colNode in childElement.children {
          guard case .element(let colElement) = colNode, colElement.tag == "col" else { continue }
          let span = max(1, min(columnCount, Int(colElement.attributes["span"] ?? "") ?? 1))
          let width = parseTableColumnWidth(from: colElement.attributes)
          for _ in 0..<span where widths.count < columnCount {
            widths.append(width)
          }
        }
      } else if childElement.tag == "col" {
        let span = max(1, min(columnCount, Int(childElement.attributes["span"] ?? "") ?? 1))
        let width = parseTableColumnWidth(from: childElement.attributes)
        for _ in 0..<span where widths.count < columnCount {
          widths.append(width)
        }
      }
    }
    return widths
  }

  private static func parseTableColumnWidth(from attributes: [String: String]) -> Double? {
    let css = parseCSSProperties(attributes["style"])
    if let cssWidth = css["width"], let parsed = parseCSSPixelWidth(cssWidth) {
      return parsed
    }
    if let htmlWidth = attributes["width"], let parsed = parseHTMLWidthAttribute(htmlWidth) {
      return parsed
    }
    return nil
  }

  private static func parseCSSPixelWidth(_ raw: String) -> Double? {
    var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if trimmed.hasSuffix("!important") {
      trimmed = String(trimmed.dropLast("!important".count))
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard trimmed.hasSuffix("px") else { return nil }
    let numberText = String(trimmed.dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let value = Double(numberText), value.isFinite, value > 0 else { return nil }
    return value
  }

  private static func parseHTMLWidthAttribute(_ raw: String) -> Double? {
    var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !trimmed.isEmpty, !trimmed.hasSuffix("%") else { return nil }
    if trimmed.hasSuffix("px") {
      trimmed = String(trimmed.dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard let value = Double(trimmed), value.isFinite, value > 0 else { return nil }
    return value
  }

  private static func collectTableRows(from table: Element) -> [Element] {
    var headRows: [Element] = []
    var bodyRows: [Element] = []
    var footRows: [Element] = []
    for child in table.children {
      guard case .element(let section) = child else { continue }
      switch section.tag {
      case "thead":
        headRows.append(contentsOf: directRows(in: section.children))
      case "tbody":
        bodyRows.append(contentsOf: directRows(in: section.children))
      case "tfoot":
        footRows.append(contentsOf: directRows(in: section.children))
      case "tr":
        bodyRows.append(section)
      default:
        break
      }
    }
    return headRows + bodyRows + footRows
  }

  private static func directRows(in nodes: [Node]) -> [Element] {
    nodes.compactMap { node in
      guard case .element(let element) = node, element.tag == "tr" else { return nil }
      return element
    }
  }

  private static func parseTableCell(_ cellElement: Element) -> TableCell {
    var collector = InlineCollector(isTableCell: true, allowsHardBreak: false)
    appendTableCellNodes(cellElement.children, into: &collector)
    let segments = collector.finish()
    var units: [UInt16] = []
    var spans: [InlineSpan] = []
    for segment in segments {
      guard case .line(let lineUnits, let lineSpans, _) = segment else { continue }
      if !units.isEmpty, !lineUnits.isEmpty {
        units.append(0x20)
      }
      let base = units.count
      units.append(contentsOf: lineUnits)
      for span in lineSpans {
        spans.append(InlineSpan(span.range.shifted(by: base), span.style))
      }
    }
    return TableCell(
      units: units,
      spans: spans,
      alignment: tableAlignment(from: cellElement.attributes),
      width: parseTableColumnWidth(from: cellElement.attributes))
  }

  private static func appendTableCellNodes(_ nodes: [Node], into collector: inout InlineCollector) {
    for node in nodes {
      switch node {
      case .text:
        collector.append([node])
      case .element(let element):
        if isBlockElement(element.tag) {
          if !collector.units.isEmpty {
            collector.hasPendingSpace = true
          }
          appendTableCellNodes(element.children, into: &collector)
          if !collector.units.isEmpty {
            collector.hasPendingSpace = true
          }
        } else {
          collector.append([node])
        }
      }
    }
  }

  private static func tableAlignment(from attributes: [String: String]) -> TableAlignment {
    if let align = attributes["align"]?.trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased(),
      let parsed = parseAlignmentKeyword(align)
    {
      return parsed
    }
    let css = parseCSSProperties(attributes["style"])
    if let textAlign = css["text-align"], let parsed = parseAlignmentKeyword(textAlign) {
      return parsed
    }
    return .none
  }

  private static func parseAlignmentKeyword(_ value: String) -> TableAlignment? {
    switch value {
    case "left", "start": .left
    case "center": .center
    case "right", "end": .right
    default: nil
    }
  }

  private static func makeTableLine(
    cells: [TableCell],
    columnCount: Int,
    block: BlockStyle
  ) -> LineContent {
    var units: [UInt16] = []
    var spans: [InlineSpan] = []
    for col in 0..<columnCount {
      if col > 0 {
        units.append(TableCellLayout.separator)
      }
      if col < cells.count {
        let base = units.count
        units.append(contentsOf: cells[col].units)
        for span in cells[col].spans {
          spans.append(InlineSpan(span.range.shifted(by: base), span.style))
        }
      }
    }
    return LineContent(text: units, spans: spans, block: block)
  }

  private static func alertKind(from classAttribute: String?) -> AlertKind? {
    guard let classAttribute else { return nil }
    let tokens = classAttribute.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    guard tokens.contains("markdown-alert") else { return nil }
    for token in tokens where token.hasPrefix("markdown-alert-") {
      let suffix = String(token.dropFirst("markdown-alert-".count)).uppercased()
      if let kind = AlertKind(rawValue: suffix) {
        return kind
      }
    }
    return nil
  }

  private static func hasCSSClass(_ target: String, in classAttribute: String?) -> Bool {
    guard let classAttribute else { return false }
    return classAttribute.split(whereSeparator: { $0.isWhitespace }).contains { $0 == target }
  }

  private static func parseCSSProperties(_ styleAttribute: String?) -> [String: String] {
    guard let styleAttribute, !styleAttribute.isEmpty else { return [:] }
    var result: [String: String] = [:]
    for declaration in styleAttribute.split(separator: ";") {
      guard let colon = declaration.firstIndex(of: ":") else { continue }
      let key = declaration[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      let value = declaration[declaration.index(after: colon)...]
        .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if !key.isEmpty && !value.isEmpty {
        result[key] = value
      }
    }
    return result
  }

  private static func isBoldFontWeight(_ value: String) -> Bool {
    if value == "bold" || value == "bolder" { return true }
    if let numeric = Int(value) { return numeric >= 600 }
    return false
  }

  private static func isNormalFontWeight(_ value: String) -> Bool {
    if value == "normal" || value == "lighter" { return true }
    if let numeric = Int(value) { return numeric <= 500 }
    return false
  }
}
