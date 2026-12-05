import CoreGraphics
import CoreText
import Foundation

public struct NoteTheme {
  private static let defaultBodySize: CGFloat = 14
  private static let minBodySize: CGFloat = 1
  private static let maxBodySize: CGFloat = 512
  private static let defaultLineHeightMultiplier: CGFloat = 1.0
  private static let minLineHeightMultiplier: CGFloat = 0.5
  private static let maxLineHeightMultiplier: CGFloat = 8.0
  private static let maxPadding: CGFloat = 1024
  private static let minTextWidth: CGFloat = 40
  private static let maxTextWidth: CGFloat = 100_000

  public var identifier: Int
  public var bodySize: CGFloat {
    didSet {
      let sanitized = Self.sanitizedBodySize(bodySize)
      if sanitized != bodySize { bodySize = sanitized }
    }
  }
  public var fontFamily: String?
  public var monospaceFontFamily: String?
  public var lineHeightMultiplier: CGFloat {
    didSet {
      let sanitized = Self.sanitizedLineHeightMultiplier(lineHeightMultiplier)
      if sanitized != lineHeightMultiplier { lineHeightMultiplier = sanitized }
    }
  }
  public private(set) var horizontalPadding: CGFloat = 4
  public private(set) var verticalPadding: CGFloat = 4
  public private(set) var maximumTextWidth: CGFloat?
  public var textColor: CGColor
  public var secondaryColor: CGColor
  public var linkColor: CGColor
  public var accentColor: CGColor
  public var codeBackground: CGColor
  public var highlightBackground: CGColor
  public var quoteBar: CGColor
  public var selection: CGColor
  public var markedUnderline: CGColor
  public var isDark: Bool

  public init(
    identifier: Int, bodySize: CGFloat, textColor: CGColor, secondaryColor: CGColor,
    linkColor: CGColor, accentColor: CGColor, codeBackground: CGColor, quoteBar: CGColor,
    selection: CGColor, markedUnderline: CGColor, isDark: Bool = false,
    highlightBackground: CGColor? = nil, fontFamily: String? = nil,
    monospaceFontFamily: String? = nil, lineHeightMultiplier: CGFloat = 1.0
  ) {
    self.identifier = identifier
    self.bodySize = Self.sanitizedBodySize(bodySize)
    self.fontFamily = fontFamily
    self.monospaceFontFamily = monospaceFontFamily
    self.lineHeightMultiplier = Self.sanitizedLineHeightMultiplier(lineHeightMultiplier)
    self.textColor = textColor
    self.secondaryColor = secondaryColor
    self.linkColor = linkColor
    self.accentColor = accentColor
    self.codeBackground = codeBackground
    self.highlightBackground =
      highlightBackground ?? Self.defaultHighlightBackground(dark: isDark)
    self.quoteBar = quoteBar
    self.selection = selection
    self.markedUnderline = markedUnderline
    self.isDark = isDark
  }

  public func with(
    bodySize: CGFloat? = nil,
    fontFamily: String?? = nil,
    monospaceFontFamily: String?? = nil,
    lineHeightMultiplier: CGFloat? = nil,
    horizontalPadding: CGFloat? = nil,
    verticalPadding: CGFloat? = nil,
    maximumTextWidth: CGFloat?? = nil,
    textColor: CGColor? = nil,
    secondaryColor: CGColor? = nil,
    linkColor: CGColor? = nil,
    accentColor: CGColor? = nil,
    codeBackground: CGColor? = nil,
    highlightBackground: CGColor? = nil,
    quoteBar: CGColor? = nil
  ) -> NoteTheme {
    let hasOverride =
      bodySize != nil || fontFamily != nil || monospaceFontFamily != nil
      || lineHeightMultiplier != nil || horizontalPadding != nil || verticalPadding != nil
      || maximumTextWidth != nil || textColor != nil || secondaryColor != nil
      || linkColor != nil || accentColor != nil || codeBackground != nil
      || highlightBackground != nil || quoteBar != nil
    guard hasOverride else { return self }

    var copy = self
    if let bodySize { copy.bodySize = Self.sanitizedBodySize(bodySize) }
    if let fontFamily { copy.fontFamily = fontFamily }
    if let monospaceFontFamily { copy.monospaceFontFamily = monospaceFontFamily }
    if let lineHeightMultiplier {
      copy.lineHeightMultiplier = Self.sanitizedLineHeightMultiplier(lineHeightMultiplier)
    }
    if let horizontalPadding { copy.horizontalPadding = Self.sanitizedPadding(horizontalPadding) }
    if let verticalPadding { copy.verticalPadding = Self.sanitizedPadding(verticalPadding) }
    if let maximumTextWidth {
      copy.maximumTextWidth = maximumTextWidth.map { Self.sanitizedMaximumTextWidth($0) }
    }
    if let textColor { copy.textColor = textColor }
    if let secondaryColor { copy.secondaryColor = secondaryColor }
    if let linkColor { copy.linkColor = linkColor }
    if let accentColor { copy.accentColor = accentColor }
    if let codeBackground { copy.codeBackground = codeBackground }
    if let highlightBackground { copy.highlightBackground = highlightBackground }
    if let quoteBar { copy.quoteBar = quoteBar }
    copy.identifier = copy.computedIdentifier()
    return copy
  }

  public func alertColor(_ kind: AlertKind) -> CGColor {
    let hex: UInt32
    switch kind {
    case .note: hex = isDark ? 0x4493F8 : 0x0969DA
    case .tip: hex = isDark ? 0x3FB950 : 0x1A7F37
    case .important: hex = isDark ? 0xAB7DF8 : 0x8250DF
    case .warning: hex = isDark ? 0xD29922 : 0x9A6700
    case .caution: hex = isDark ? 0xF85149 : 0xCF222E
    }
    return CGColor(
      red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
  }

  public static func standard(dark: Bool, bodySize: CGFloat = 13) -> NoteTheme {
    func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
      CGColor(gray: white, alpha: alpha)
    }
    return NoteTheme(
      identifier: dark ? 2 : 1, bodySize: bodySize,
      textColor: dark ? gray(0.92) : gray(0.1),
      secondaryColor: dark ? gray(0.6) : gray(0.45),
      linkColor: CGColor(red: 0.2, green: 0.5, blue: 1, alpha: 1),
      accentColor: CGColor(red: 0.1, green: 0.45, blue: 0.95, alpha: 1),
      codeBackground: dark ? gray(1, 0.08) : gray(0, 0.05),
      quoteBar: dark ? gray(1, 0.25) : gray(0, 0.18),
      selection: CGColor(red: 0.2, green: 0.5, blue: 1, alpha: dark ? 0.4 : 0.25),
      markedUnderline: dark ? gray(0.85) : gray(0.2), isDark: dark)
  }

  public static func editorial(dark: Bool, bodySize: CGFloat = 15) -> NoteTheme {
    NoteTheme(
      identifier: dark ? 4 : 3, bodySize: bodySize,
      textColor: dark
        ? CGColor(red: 0.93, green: 0.90, blue: 0.85, alpha: 1)
        : CGColor(red: 0.16, green: 0.14, blue: 0.12, alpha: 1),
      secondaryColor: dark
        ? CGColor(red: 0.65, green: 0.61, blue: 0.56, alpha: 1)
        : CGColor(red: 0.45, green: 0.41, blue: 0.37, alpha: 1),
      linkColor: dark
        ? CGColor(red: 0.88, green: 0.58, blue: 0.36, alpha: 1)
        : CGColor(red: 0.64, green: 0.32, blue: 0.16, alpha: 1),
      accentColor: dark
        ? CGColor(red: 0.85, green: 0.52, blue: 0.30, alpha: 1)
        : CGColor(red: 0.68, green: 0.34, blue: 0.16, alpha: 1),
      codeBackground: dark
        ? CGColor(red: 0.96, green: 0.92, blue: 0.86, alpha: 0.09)
        : CGColor(red: 0.42, green: 0.36, blue: 0.28, alpha: 0.08),
      quoteBar: dark
        ? CGColor(red: 0.86, green: 0.78, blue: 0.68, alpha: 0.32)
        : CGColor(red: 0.54, green: 0.45, blue: 0.36, alpha: 0.32),
      selection: dark
        ? CGColor(red: 0.85, green: 0.58, blue: 0.34, alpha: 0.34)
        : CGColor(red: 0.82, green: 0.56, blue: 0.32, alpha: 0.24),
      markedUnderline: dark
        ? CGColor(red: 0.88, green: 0.83, blue: 0.76, alpha: 1)
        : CGColor(red: 0.28, green: 0.24, blue: 0.20, alpha: 1),
      isDark: dark,
      highlightBackground: dark
        ? CGColor(red: 0.92, green: 0.72, blue: 0.32, alpha: 0.28)
        : CGColor(red: 0.98, green: 0.86, blue: 0.44, alpha: 0.46),
      fontFamily: "Georgia",
      monospaceFontFamily: "Menlo",
      lineHeightMultiplier: 1.2)
  }

  public static func monospaced(dark: Bool, bodySize: CGFloat = 13) -> NoteTheme {
    func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
      CGColor(gray: white, alpha: alpha)
    }
    return NoteTheme(
      identifier: dark ? 6 : 5, bodySize: bodySize,
      textColor: dark ? gray(0.90) : gray(0.12),
      secondaryColor: dark ? gray(0.58) : gray(0.46),
      linkColor: dark
        ? CGColor(red: 0.36, green: 0.76, blue: 0.96, alpha: 1)
        : CGColor(red: 0.08, green: 0.46, blue: 0.74, alpha: 1),
      accentColor: dark
        ? CGColor(red: 0.30, green: 0.72, blue: 0.94, alpha: 1)
        : CGColor(red: 0.06, green: 0.42, blue: 0.72, alpha: 1),
      codeBackground: dark ? gray(1, 0.10) : gray(0, 0.06),
      quoteBar: dark ? gray(1, 0.28) : gray(0, 0.22),
      selection: CGColor(red: 0.22, green: 0.62, blue: 0.90, alpha: dark ? 0.36 : 0.24),
      markedUnderline: dark ? gray(0.84) : gray(0.22),
      isDark: dark,
      fontFamily: "Menlo",
      monospaceFontFamily: "Menlo",
      lineHeightMultiplier: 1.1)
  }

  private static func sanitizedBodySize(_ value: CGFloat) -> CGFloat {
    guard value.isFinite, value > 0 else { return defaultBodySize }
    return min(max(value, minBodySize), maxBodySize)
  }

  private static func sanitizedLineHeightMultiplier(_ value: CGFloat) -> CGFloat {
    guard value.isFinite, value > 0 else { return defaultLineHeightMultiplier }
    return min(max(value, minLineHeightMultiplier), maxLineHeightMultiplier)
  }

  private static func sanitizedPadding(_ value: CGFloat) -> CGFloat {
    guard value.isFinite else { return 0 }
    return min(max(0, value), maxPadding)
  }

  private static func sanitizedMaximumTextWidth(_ value: CGFloat) -> CGFloat {
    guard value.isFinite else { return minTextWidth }
    return min(max(minTextWidth, value), maxTextWidth)
  }

  private static func defaultHighlightBackground(dark: Bool) -> CGColor {
    if dark {
      CGColor(red: 0.95, green: 0.78, blue: 0.2, alpha: 0.32)
    } else {
      CGColor(red: 1, green: 0.9, blue: 0.28, alpha: 0.5)
    }
  }

  private func computedIdentifier() -> Int {
    var hash: UInt64 = 14_695_981_039_346_656_037
    Self.combine(Double(bodySize).bitPattern, into: &hash)
    Self.combineOptionalString(fontFamily, into: &hash)
    Self.combineOptionalString(monospaceFontFamily, into: &hash)
    Self.combine(Double(lineHeightMultiplier).bitPattern, into: &hash)
    Self.combine(Double(horizontalPadding).bitPattern, into: &hash)
    Self.combine(Double(verticalPadding).bitPattern, into: &hash)
    Self.combine(Double(maximumTextWidth ?? 0).bitPattern, into: &hash)
    Self.combineColor(textColor, into: &hash)
    Self.combineColor(secondaryColor, into: &hash)
    Self.combineColor(linkColor, into: &hash)
    Self.combineColor(accentColor, into: &hash)
    Self.combineColor(codeBackground, into: &hash)
    Self.combineColor(highlightBackground, into: &hash)
    Self.combineColor(quoteBar, into: &hash)
    Self.combineColor(selection, into: &hash)
    Self.combineColor(markedUnderline, into: &hash)
    Self.combine(isDark ? 1 : 0, into: &hash)
    let raw = Int(truncatingIfNeeded: hash)
    return raw == 0 ? 1 : raw
  }

  private static func combine(_ value: UInt64, into hash: inout UInt64) {
    var remaining = value
    for _ in 0..<8 {
      hash ^= remaining & 0xFF
      hash &*= 1_099_511_628_211
      remaining >>= 8
    }
  }

  private static func combineOptionalString(_ value: String?, into hash: inout UInt64) {
    guard let value else {
      combine(0, into: &hash)
      return
    }
    combine(1, into: &hash)
    for byte in value.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    combine(UInt64(value.utf8.count), into: &hash)
  }

  private static func combineColor(_ color: CGColor, into hash: inout UInt64) {
    combineOptionalString(color.colorSpace?.name as String?, into: &hash)
    combine(UInt64(bitPattern: Int64(color.numberOfComponents)), into: &hash)
    if let components = color.components {
      for component in components {
        combine(Double(component).bitPattern, into: &hash)
      }
    }
    combine(Double(color.alpha).bitPattern, into: &hash)
  }
}
