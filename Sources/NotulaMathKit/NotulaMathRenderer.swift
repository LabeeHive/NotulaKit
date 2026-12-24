import CoreGraphics
import CoreText
import Foundation
import NotulaKit

// regula:disable-next-line no-unchecked-sendable -- the only mutable state is the parse cache, and every access to it is guarded by cacheLock; all other stored properties are immutable
public final class NotulaMathRenderer: MathRendererProtocol, @unchecked Sendable {
  private indirect enum MathBox {
    case glyph(line: CTLine, width: CGFloat, ascent: CGFloat, descent: CGFloat)
    case space(width: CGFloat)
    case horizontal(items: [MathBox], width: CGFloat, ascent: CGFloat, descent: CGFloat)
    case fraction(
      numerator: MathBox, denominator: MathBox, axisHeight: CGFloat,
      ruleThickness: CGFloat, gap: CGFloat, padding: CGFloat,
      width: CGFloat, ascent: CGFloat, descent: CGFloat)
    case squareRoot(
      inner: MathBox, radicalWidth: CGFloat, topGap: CGFloat,
      ruleThickness: CGFloat, rightPadding: CGFloat,
      width: CGFloat, ascent: CGFloat, descent: CGFloat)
    case script(
      base: MathBox, superscript: MathBox?, subscriptNode: MathBox?,
      gap: CGFloat, supShift: CGFloat, subShift: CGFloat,
      width: CGFloat, ascent: CGFloat, descent: CGFloat)
    case delimited(
      open: MathBox?, body: MathBox, close: MathBox?,
      openShift: CGFloat, closeShift: CGFloat,
      width: CGFloat, ascent: CGFloat, descent: CGFloat)

    var width: CGFloat {
      switch self {
      case .glyph(_, let width, _, _),
        .space(let width),
        .horizontal(_, let width, _, _),
        .fraction(_, _, _, _, _, _, let width, _, _),
        .squareRoot(_, _, _, _, _, let width, _, _),
        .script(_, _, _, _, _, _, let width, _, _),
        .delimited(_, _, _, _, _, let width, _, _):
        return width
      }
    }

    var ascent: CGFloat {
      switch self {
      case .glyph(_, _, let ascent, _),
        .horizontal(_, _, let ascent, _),
        .fraction(_, _, _, _, _, _, _, let ascent, _),
        .squareRoot(_, _, _, _, _, _, let ascent, _),
        .script(_, _, _, _, _, _, _, let ascent, _),
        .delimited(_, _, _, _, _, _, let ascent, _):
        return ascent
      case .space:
        return 0
      }
    }

    var descent: CGFloat {
      switch self {
      case .glyph(_, _, _, let descent),
        .horizontal(_, _, _, let descent),
        .fraction(_, _, _, _, _, _, _, _, let descent),
        .squareRoot(_, _, _, _, _, _, _, let descent),
        .script(_, _, _, _, _, _, _, _, let descent),
        .delimited(_, _, _, _, _, _, _, let descent):
        return descent
      case .space:
        return 0
      }
    }
  }
  private static let maxRenderDepth = 128
  private static let defaultFontSize: CGFloat = 14
  private static let maxFontSize: CGFloat = 512

  private static let largeOperators: Set<String> = [
    "∑", "∫", "∬", "∭", "∮", "∏", "∐",
  ]

  private static let spacedOperators: Set<String> = [
    "+", "-", "=", "<", ">", "±", "∓", "×", "·", "÷",
    "≤", "≥", "≠", "≈", "≡", "∼", "≃", "≅", "∝", "≪", "≫",
    "→", "←", "↔", "⇒", "⇐", "⇔", "↦",
    "∈", "∉", "∋", "⊂", "⊆", "⊃", "⊇", "∪", "∩", "∖",
    "∧", "∨",
  ]

  private let cacheLock = NSLock()
  private let cacheCapacity: Int
  private var parseCache: [String: MathNode] = [:]
  private var parseCacheOrder: [String] = []

  public init(cacheCapacity: Int = 256) {
    self.cacheCapacity = max(1, cacheCapacity)
  }

  public func measure(_ request: MathRenderRequest) -> MathMetrics? {
    let baseSize = Self.sanitizedFontSize(request.fontSize)
    let effectiveSize = request.isDisplay ? baseSize * 1.25 : baseSize
    let ast = cachedParse(request.latex)
    let box = layout(
      ast, fontSize: effectiveSize, isDisplay: request.isDisplay,
      color: CGColor(gray: 0, alpha: 1))
    let scale = Self.fitScale(boxWidth: box.width, maxWidth: request.maxWidth)
    let scaledWidth = scale < 1 ? min(box.width * scale, request.maxWidth) : box.width
    return MathMetrics(
      width: scaledWidth, ascent: box.ascent * scale, descent: box.descent * scale)
  }

  public func draw(
    _ request: MathRenderRequest, in context: CGContext, rect: CGRect,
    baseline: CGFloat, theme: NoteTheme
  ) {
    context.saveGState()
    defer { context.restoreGState() }
    context.clip(to: rect)

    let baseSize = Self.sanitizedFontSize(request.fontSize, fallback: theme.bodySize)
    let effectiveSize = request.isDisplay ? baseSize * 1.25 : baseSize
    let ast = cachedParse(request.latex)
    let box = layout(
      ast, fontSize: effectiveSize, isDisplay: request.isDisplay, color: theme.textColor)

    let availableWidth: CGFloat
    if request.maxWidth.isFinite, request.maxWidth > 0, rect.width.isFinite, rect.width > 0 {
      availableWidth = min(request.maxWidth, rect.width)
    } else if rect.width.isFinite, rect.width > 0 {
      availableWidth = rect.width
    } else {
      availableWidth = request.maxWidth
    }
    let scale = Self.fitScale(boxWidth: box.width, maxWidth: availableWidth)
    let scaledWidth = box.width * scale

    let startX: CGFloat
    if request.isDisplay && rect.width > scaledWidth {
      startX = rect.minX + (rect.width - scaledWidth) / 2
    } else {
      startX = rect.minX
    }

    context.translateBy(x: startX, y: baseline)
    if scale < 1 {
      context.scaleBy(x: scale, y: scale)
    }
    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    drawBox(box, at: .zero, in: context, color: theme.textColor)
  }

  private static func fitScale(boxWidth: CGFloat, maxWidth: CGFloat) -> CGFloat {
    guard maxWidth.isFinite, maxWidth > 0, boxWidth.isFinite, boxWidth > maxWidth else {
      return 1
    }
    return maxWidth / boxWidth
  }

  private static func sanitizedFontSize(
    _ size: CGFloat, fallback: CGFloat = defaultFontSize
  ) -> CGFloat {
    let candidate = size.isFinite && size > 0 ? size : fallback
    let resolved = candidate.isFinite && candidate > 0 ? candidate : defaultFontSize
    return min(resolved, maxFontSize)
  }

  private func cachedParse(_ latex: String) -> MathNode {
    cacheLock.lock()
    if let cached = parseCache[latex] {
      cacheLock.unlock()
      return cached
    }
    cacheLock.unlock()

    let parsed = MathTeXParser.parse(latex)

    cacheLock.lock()
    if parseCache[latex] == nil {
      if parseCacheOrder.count >= cacheCapacity {
        let evicted = parseCacheOrder.removeFirst()
        parseCache.removeValue(forKey: evicted)
      }
      parseCache[latex] = parsed
      parseCacheOrder.append(latex)
    }
    cacheLock.unlock()

    return parsed
  }

  private func layout(
    _ node: MathNode, fontSize: CGFloat, isDisplay: Bool, color: CGColor, depth: Int = 0
  ) -> MathBox {
    guard depth < Self.maxRenderDepth else {
      return .space(width: 0)
    }
    switch node {
    case .symbol(let text):
      let isItalic = shouldItalicizeSymbol(text)
      let font = makeFont(size: fontSize, isItalic: isItalic)
      return makeGlyphBox(text: text, font: font, color: color)

    case .number(let text):
      let font = makeFont(size: fontSize, isItalic: false)
      return makeGlyphBox(text: text, font: font, color: color)

    case .text(let text):
      let font = makeFont(size: fontSize, isItalic: false)
      return makeGlyphBox(text: text, font: font, color: color)

    case .space(let emWidth):
      return .space(width: max(0, CGFloat(emWidth) * fontSize))

    case .operatorSymbol(let text):
      let isLarge = Self.largeOperators.contains(text)
      let operatorSize = isLarge && isDisplay ? fontSize * 1.35 : fontSize
      let font = makeFont(size: operatorSize, isItalic: false)
      let glyph = makeGlyphBox(text: text, font: font, color: color)
      if Self.spacedOperators.contains(text) {
        let pad = fontSize * 0.16
        return makeHorizontalBox([.space(width: pad), glyph, .space(width: pad)])
      }
      if isLarge {
        let pad = fontSize * 0.12
        return makeHorizontalBox([glyph, .space(width: pad)])
      }
      return glyph

    case .sequence(let nodes):
      if nodes.isEmpty {
        return .space(width: 0)
      }
      let boxes = nodes.map {
        layout($0, fontSize: fontSize, isDisplay: isDisplay, color: color, depth: depth + 1)
      }
      return makeHorizontalBox(boxes)

    case .fraction(let numerator, let denominator):
      let childScale: CGFloat = isDisplay ? 0.88 : 0.72
      let childSize = max(fontSize * childScale, 7)
      let numBox = layout(
        numerator, fontSize: childSize, isDisplay: false, color: color, depth: depth + 1)
      let denBox = layout(
        denominator, fontSize: childSize, isDisplay: false, color: color, depth: depth + 1)
      let axisHeight = fontSize * 0.28
      let ruleThickness = max(1.0, fontSize * 0.06)
      let gap = max(2.0, fontSize * 0.14)
      let horizontalPadding = max(3.0, fontSize * 0.2)
      let contentWidth = max(numBox.width, denBox.width)
      let totalWidth = contentWidth + horizontalPadding * 2
      let totalAscent = axisHeight + ruleThickness / 2 + gap + numBox.descent + numBox.ascent
      let totalDescent = max(
        0, -axisHeight + ruleThickness / 2 + gap + denBox.ascent + denBox.descent)
      return .fraction(
        numerator: numBox, denominator: denBox, axisHeight: axisHeight,
        ruleThickness: ruleThickness, gap: gap, padding: horizontalPadding,
        width: totalWidth, ascent: totalAscent, descent: totalDescent)

    case .squareRoot(let radicand):
      let innerBox = layout(
        radicand, fontSize: fontSize, isDisplay: isDisplay, color: color, depth: depth + 1)
      let radicalWidth = max(8.0, fontSize * 0.58)
      let ruleThickness = max(1.0, fontSize * 0.06)
      let topGap = max(2.0, fontSize * 0.14)
      let rightPadding = max(2.0, fontSize * 0.12)
      let totalWidth = radicalWidth + innerBox.width + rightPadding
      let totalAscent = innerBox.ascent + topGap + ruleThickness
      let totalDescent = innerBox.descent
      return .squareRoot(
        inner: innerBox, radicalWidth: radicalWidth, topGap: topGap,
        ruleThickness: ruleThickness, rightPadding: rightPadding,
        width: totalWidth, ascent: totalAscent, descent: totalDescent)

    case .script(let base, let superscript, let subscriptNode):
      let baseBox = layout(
        base, fontSize: fontSize, isDisplay: isDisplay, color: color, depth: depth + 1)
      let scriptSize = max(fontSize * 0.72, 7)
      let supBox = superscript.map {
        layout($0, fontSize: scriptSize, isDisplay: false, color: color, depth: depth + 1)
      }
      let subBox = subscriptNode.map {
        layout($0, fontSize: scriptSize, isDisplay: false, color: color, depth: depth + 1)
      }
      let gap = fontSize * 0.05
      var supShift = max(baseBox.ascent * 0.55, fontSize * 0.38)
      var subShift = max(baseBox.descent + fontSize * 0.18, fontSize * 0.24)
      if let sup = supBox, let sub = subBox {
        let minSeparation = fontSize * 0.12
        let currentSeparation = (supShift - sup.descent) + (subShift - sub.ascent)
        if currentSeparation < minSeparation {
          let adjustment = (minSeparation - currentSeparation) / 2
          supShift += adjustment
          subShift += adjustment
        }
      }
      let scriptWidth = max(supBox?.width ?? 0, subBox?.width ?? 0)
      let totalWidth = baseBox.width + (scriptWidth > 0 ? gap + scriptWidth : 0)
      let supAscent = supBox.map { supShift + $0.ascent } ?? 0
      let subDescent = subBox.map { subShift + $0.descent } ?? 0
      let totalAscent = max(baseBox.ascent, supAscent)
      let totalDescent = max(baseBox.descent, subDescent)
      return .script(
        base: baseBox, superscript: supBox, subscriptNode: subBox,
        gap: gap, supShift: supShift, subShift: subShift,
        width: totalWidth, ascent: totalAscent, descent: totalDescent)

    case .delimited(let open, let close, let body):
      let bodyBox = layout(
        body, fontSize: fontSize, isDisplay: isDisplay, color: color, depth: depth + 1)
      let bodyHeight = bodyBox.ascent + bodyBox.descent
      let delimiterSize = min(max(fontSize, bodyHeight * 0.85), fontSize * 2.5)
      let delimiterFont = makeFont(size: delimiterSize, isItalic: false)
      let openBox =
        open.isEmpty ? nil : makeGlyphBox(text: open, font: delimiterFont, color: color)
      let closeBox =
        close.isEmpty ? nil : makeGlyphBox(text: close, font: delimiterFont, color: color)
      let bodyCenter = (bodyBox.ascent - bodyBox.descent) / 2
      let openShift = openBox.map { bodyCenter - ($0.ascent - $0.descent) / 2 } ?? 0
      let closeShift = closeBox.map { bodyCenter - ($0.ascent - $0.descent) / 2 } ?? 0
      let totalWidth = (openBox?.width ?? 0) + bodyBox.width + (closeBox?.width ?? 0)
      let openAscent = openBox.map { $0.ascent + openShift } ?? 0
      let closeAscent = closeBox.map { $0.ascent + closeShift } ?? 0
      let openDescent = openBox.map { $0.descent - openShift } ?? 0
      let closeDescent = closeBox.map { $0.descent - closeShift } ?? 0
      let totalAscent = max(bodyBox.ascent, max(openAscent, closeAscent))
      let totalDescent = max(bodyBox.descent, max(openDescent, closeDescent))
      return .delimited(
        open: openBox, body: bodyBox, close: closeBox,
        openShift: openShift, closeShift: closeShift,
        width: totalWidth, ascent: totalAscent, descent: totalDescent)
    }
  }

  private func makeHorizontalBox(_ items: [MathBox]) -> MathBox {
    var totalWidth: CGFloat = 0
    var maxAscent: CGFloat = 0
    var maxDescent: CGFloat = 0
    for item in items {
      totalWidth += item.width
      maxAscent = max(maxAscent, item.ascent)
      maxDescent = max(maxDescent, item.descent)
    }
    return .horizontal(items: items, width: totalWidth, ascent: maxAscent, descent: maxDescent)
  }

  private func makeGlyphBox(text: String, font: CTFont, color: CGColor) -> MathBox {
    let attributes: [CFString: Any] = [
      kCTFontAttributeName: font,
      kCTForegroundColorAttributeName: color,
    ]
    guard
      let attributed = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
    else {
      return .space(width: 0)
    }
    let line = CTLineCreateWithAttributedString(attributed)
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0
    let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
    return .glyph(line: line, width: width, ascent: ascent, descent: descent)
  }

  private func makeFont(size: CGFloat, isItalic: Bool) -> CTFont {
    let name = isItalic ? "Georgia-Italic" : "Georgia"
    return CTFontCreateWithName(name as CFString, size, nil)
  }

  private func shouldItalicizeSymbol(_ text: String) -> Bool {
    guard text.count == 1, let scalar = text.unicodeScalars.first else { return false }
    let value = scalar.value
    let isAsciiLetter = (value >= 0x41 && value <= 0x5A) || (value >= 0x61 && value <= 0x7A)
    let isGreekLower = value >= 0x03B1 && value <= 0x03C9
    return isAsciiLetter || isGreekLower
  }

  private func drawBox(
    _ box: MathBox, at origin: CGPoint, in context: CGContext, color: CGColor, depth: Int = 0
  ) {
    guard depth < Self.maxRenderDepth else {
      return
    }
    switch box {
    case .glyph(let line, _, _, _):
      context.textPosition = origin
      CTLineDraw(line, context)

    case .space:
      break

    case .horizontal(let items, _, _, _):
      var cursorX = origin.x
      for item in items {
        drawBox(
          item, at: CGPoint(x: cursorX, y: origin.y), in: context, color: color, depth: depth + 1)
        cursorX += item.width
      }

    case .fraction(
      let numerator, let denominator, let axisHeight, let ruleThickness, let gap, let padding,
      let width, _, _):
      let barY = origin.y - axisHeight
      let numX = origin.x + (width - numerator.width) / 2
      let numY = barY - ruleThickness / 2 - gap - numerator.descent
      drawBox(
        numerator, at: CGPoint(x: numX, y: numY), in: context, color: color, depth: depth + 1)

      let denX = origin.x + (width - denominator.width) / 2
      let denY = barY + ruleThickness / 2 + gap + denominator.ascent
      drawBox(
        denominator, at: CGPoint(x: denX, y: denY), in: context, color: color, depth: depth + 1)

      context.setFillColor(color)
      let barRect = CGRect(
        x: origin.x + padding * 0.5,
        y: barY - ruleThickness / 2,
        width: max(0, width - padding),
        height: ruleThickness)
      context.fill(barRect)

    case .squareRoot(
      let inner, let radicalWidth, _, let ruleThickness, let rightPadding, _, let ascent,
      let descent):
      drawBox(
        inner, at: CGPoint(x: origin.x + radicalWidth, y: origin.y), in: context, color: color,
        depth: depth + 1)

      let topY = origin.y - ascent + ruleThickness / 2
      let bottomY = origin.y + descent
      let midY = origin.y - inner.ascent * 0.35

      context.setStrokeColor(color)
      context.setLineWidth(ruleThickness)
      context.setLineJoin(.round)
      context.setLineCap(.round)
      context.beginPath()
      context.move(to: CGPoint(x: origin.x, y: midY))
      context.addLine(to: CGPoint(x: origin.x + radicalWidth * 0.25, y: midY))
      context.addLine(to: CGPoint(x: origin.x + radicalWidth * 0.5, y: bottomY))
      context.addLine(to: CGPoint(x: origin.x + radicalWidth, y: topY))
      context.addLine(
        to: CGPoint(x: origin.x + radicalWidth + inner.width + rightPadding, y: topY))
      context.strokePath()

    case .script(
      let base, let superscript, let subscriptNode, let gap, let supShift, let subShift, _, _, _):
      drawBox(base, at: origin, in: context, color: color, depth: depth + 1)
      let scriptX = origin.x + base.width + gap
      if let sup = superscript {
        drawBox(
          sup, at: CGPoint(x: scriptX, y: origin.y - supShift), in: context, color: color,
          depth: depth + 1)
      }
      if let sub = subscriptNode {
        drawBox(
          sub, at: CGPoint(x: scriptX, y: origin.y + subShift), in: context, color: color,
          depth: depth + 1)
      }

    case .delimited(let open, let body, let close, let openShift, let closeShift, _, _, _):
      var cursorX = origin.x
      if let openBox = open {
        drawBox(
          openBox, at: CGPoint(x: cursorX, y: origin.y - openShift), in: context, color: color,
          depth: depth + 1)
        cursorX += openBox.width
      }
      drawBox(
        body, at: CGPoint(x: cursorX, y: origin.y), in: context, color: color, depth: depth + 1)
      cursorX += body.width
      if let closeBox = close {
        drawBox(
          closeBox, at: CGPoint(x: cursorX, y: origin.y - closeShift), in: context, color: color,
          depth: depth + 1)
      }
    }
  }
}
