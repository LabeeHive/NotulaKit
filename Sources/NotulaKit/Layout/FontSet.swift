import CoreGraphics
import CoreText
import Foundation
import os

final class FontSet {
  struct LineHeightMetrics: Sendable {
    let latin: CGFloat
    let wide: CGFloat
  }

  private struct FontKey: Hashable, Sendable {
    let family: String?
    let size: CGFloat
    let isBold: Bool
    let isItalic: Bool
    let isMono: Bool
  }

  private struct LineMetricsKey: Hashable, Sendable {
    let family: String?
    let size: CGFloat
    let isBold: Bool
    let isMono: Bool
    let lineGap: CGFloat
  }

  private struct SharedCache {
    var fonts: [FontKey: CTFont] = [:]
    var missingCustomKeys: Set<FontKey> = []
    var metrics: [LineMetricsKey: LineHeightMetrics] = [:]
  }

  private static let sharedCacheLock = OSAllocatedUnfairLock(uncheckedState: SharedCache())

  private var cache: [FontKey: CTFont] = [:]
  private var missingCache: Set<FontKey> = []
  private var metricsCache: [LineMetricsKey: LineHeightMetrics] = [:]
  private var numberAdvances: [UInt16: (digit: CGFloat, separator: CGFloat)] = [:]
  let size: CGFloat

  init(size: CGFloat) { self.size = size }

  func numberWidth(digits: Int, delimiter: UInt16, font: CTFont) -> CGFloat {
    if let cached = numberAdvances[delimiter] {
      return ceil(cached.digit * CGFloat(digits) + cached.separator)
    }
    let characters = Array("0123456789".utf16) + [delimiter]
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    var advances = [CGSize](repeating: .zero, count: characters.count)
    CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count)
    CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)
    let separator = advances.removeLast().width
    let digit = advances.map(\.width).max() ?? size
    numberAdvances[delimiter] = (digit, separator)
    return ceil(digit * CGFloat(digits) + separator)
  }

  func font(size: CGFloat, bold: Bool, italic: Bool, mono: Bool) -> CTFont {
    let key = FontKey(family: nil, size: size, isBold: bold, isItalic: italic, isMono: mono)
    if let cached = cache[key] { return cached }
    let font = Self.sharedFont(for: key)
    cache[key] = font
    return font
  }

  func customFont(family: String, size: CGFloat, bold: Bool, italic: Bool) -> CTFont? {
    let trimmed = family.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let key = FontKey(family: trimmed, size: size, isBold: bold, isItalic: italic, isMono: false)
    if let cached = cache[key] { return cached }
    if missingCache.contains(key) { return nil }
    if let font = Self.sharedCustomFont(for: key) {
      cache[key] = font
      return font
    }
    missingCache.insert(key)
    return nil
  }

  func lineMetrics(
    family: String? = nil, size: CGFloat, bold: Bool, mono: Bool, gap: CGFloat
  ) -> LineHeightMetrics {
    let trimmedFamily = family?.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedFamily = trimmedFamily?.isEmpty == false ? trimmedFamily : nil
    let lineGap = round(size * gap)
    let key = LineMetricsKey(
      family: normalizedFamily, size: size, isBold: bold, isMono: mono, lineGap: lineGap)
    if let cached = metricsCache[key] { return cached }
    let shared = Self.sharedCacheLock.withLockUnchecked { sharedCache in
      if let existing = sharedCache.metrics[key] { return existing }
      let font = Self.unlockedResolvedFont(
        family: normalizedFamily, size: size, bold: bold, italic: false, mono: mono,
        cache: &sharedCache)
      let ascent = CTFontGetAscent(font)
      let descent = CTFontGetDescent(font)
      let sample = CTLineCreateWithAttributedString(
        NSAttributedString(
          string: "あ漢", attributes: [kCTFontAttributeName as NSAttributedString.Key: font]))
      var wideAscent: CGFloat = 0
      var wideDescent: CGFloat = 0
      CTLineGetTypographicBounds(sample, &wideAscent, &wideDescent, nil)
      let created = LineHeightMetrics(
        latin: ceil(ascent + descent + lineGap),
        wide: ceil(max(ascent, wideAscent) + max(descent, wideDescent) + lineGap))
      sharedCache.metrics[key] = created
      return created
    }
    metricsCache[key] = shared
    return shared
  }

  private static func unlockedResolvedFont(
    family: String?, size: CGFloat, bold: Bool, italic: Bool, mono: Bool,
    cache: inout SharedCache
  ) -> CTFont {
    if let family {
      let customKey = FontKey(
        family: family, size: mono ? size * 0.92 : size, isBold: bold, isItalic: italic,
        isMono: false)
      if let existing = cache.fonts[customKey] {
        return existing
      }
      if !cache.missingCustomKeys.contains(customKey) {
        if let created = makeCustomFont(for: customKey) {
          cache.fonts[customKey] = created
          return created
        }
        cache.missingCustomKeys.insert(customKey)
      }
    }
    let systemKey = FontKey(
      family: nil, size: size, isBold: bold, isItalic: italic, isMono: mono)
    if let existing = cache.fonts[systemKey] {
      return existing
    }
    let created = makeSystemFont(for: systemKey)
    cache.fonts[systemKey] = created
    return created
  }

  private static func sharedFont(for key: FontKey) -> CTFont {
    sharedCacheLock.withLockUnchecked { sharedCache in
      if let cached = sharedCache.fonts[key] { return cached }
      let created = makeSystemFont(for: key)
      sharedCache.fonts[key] = created
      return created
    }
  }

  private static func sharedCustomFont(for key: FontKey) -> CTFont? {
    sharedCacheLock.withLockUnchecked { sharedCache in
      if let cached = sharedCache.fonts[key] { return cached }
      if sharedCache.missingCustomKeys.contains(key) { return nil }
      if let created = makeCustomFont(for: key) {
        sharedCache.fonts[key] = created
        return created
      }
      sharedCache.missingCustomKeys.insert(key)
      return nil
    }
  }

  private static func makeSystemFont(for key: FontKey) -> CTFont {
    let base: CTFont
    if key.isMono {
      base =
        CTFontCreateUIFontForLanguage(.userFixedPitch, key.size * 0.92, nil)
        ?? CTFontCreateWithName("Menlo" as CFString, key.size * 0.92, nil)
    } else {
      base =
        CTFontCreateUIFontForLanguage(.system, key.size, nil)
        ?? CTFontCreateWithName("Helvetica" as CFString, key.size, nil)
    }
    return applyTraits(to: base, isBold: key.isBold, isItalic: key.isItalic)
  }

  private static func makeCustomFont(for key: FontKey) -> CTFont? {
    guard let trimmed = key.family else { return nil }
    let familyDescriptor = CTFontDescriptorCreateWithAttributes(
      [kCTFontFamilyNameAttribute: trimmed] as CFDictionary)
    let nameDescriptor = CTFontDescriptorCreateWithAttributes(
      [kCTFontNameAttribute: trimmed] as CFDictionary)
    let matched =
      CTFontDescriptorCreateMatchingFontDescriptor(familyDescriptor, nil)
      ?? CTFontDescriptorCreateMatchingFontDescriptor(nameDescriptor, nil)
    guard let matched else { return nil }
    let base = CTFontCreateWithFontDescriptor(matched, key.size, nil)
    return applyTraits(to: base, isBold: key.isBold, isItalic: key.isItalic)
  }

  private static func applyTraits(to base: CTFont, isBold: Bool, isItalic: Bool) -> CTFont {
    var font = base
    if isBold {
      font = CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .traitBold, .traitBold) ?? font
    }
    if isItalic {
      if let slanted = CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .traitItalic, .traitItalic)
      {
        font = slanted
      } else {
        var skew = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
        font = CTFontCreateCopyWithAttributes(font, 0, &skew, nil)
      }
    }
    return font
  }
}
