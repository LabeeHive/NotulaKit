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
    let weight: NoteThemeFontWeight?
  }

  private struct LineMetricsKey: Hashable, Sendable {
    let family: String?
    let size: CGFloat
    let isBold: Bool
    let isMono: Bool
    let lineGap: CGFloat
    let weight: NoteThemeFontWeight?
  }

  private struct NumberAdvanceKey: Hashable, Sendable {
    let delimiter: UInt16
    let size: CGFloat
  }

  private struct SharedCache {
    static let maxEntries = 512

    var fonts: [FontKey: CTFont] = [:]
    var missingCustomKeys: Set<FontKey> = []
    var metrics: [LineMetricsKey: LineHeightMetrics] = [:]

    mutating func storeFont(_ font: CTFont, for key: FontKey) {
      if fonts.count >= Self.maxEntries {
        fonts.removeAll(keepingCapacity: true)
      }
      fonts[key] = font
    }

    mutating func storeMissingCustomKey(_ key: FontKey) {
      if missingCustomKeys.count >= Self.maxEntries {
        missingCustomKeys.removeAll(keepingCapacity: true)
      }
      missingCustomKeys.insert(key)
    }

    mutating func storeMetrics(_ value: LineHeightMetrics, for key: LineMetricsKey) {
      if metrics.count >= Self.maxEntries {
        metrics.removeAll(keepingCapacity: true)
      }
      metrics[key] = value
    }
  }

  private static let sharedCacheLock = OSAllocatedUnfairLock(uncheckedState: SharedCache())

  private var cache: [FontKey: CTFont] = [:]
  private var missingCache: Set<FontKey> = []
  private var metricsCache: [LineMetricsKey: LineHeightMetrics] = [:]
  private var numberAdvances: [NumberAdvanceKey: (digit: CGFloat, separator: CGFloat)] = [:]
  let size: CGFloat

  init(size: CGFloat) { self.size = size }

  func numberWidth(digits: Int, delimiter: UInt16, font: CTFont) -> CGFloat {
    let fontSize = CTFontGetSize(font)
    let key = NumberAdvanceKey(delimiter: delimiter, size: fontSize)
    if let cached = numberAdvances[key] {
      return ceil(cached.digit * CGFloat(digits) + cached.separator)
    }
    let characters = Array("0123456789".utf16) + [delimiter]
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    var advances = [CGSize](repeating: .zero, count: characters.count)
    CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count)
    CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)
    let separator = advances.removeLast().width
    let digit = advances.map(\.width).max() ?? fontSize
    numberAdvances[key] = (digit, separator)
    return ceil(digit * CGFloat(digits) + separator)
  }

  func font(
    size: CGFloat, bold: Bool, italic: Bool, mono: Bool,
    weight: NoteThemeFontWeight? = nil
  ) -> CTFont {
    let key = FontKey(
      family: nil, size: size, isBold: bold, isItalic: italic, isMono: mono, weight: weight)
    if let cached = cache[key] { return cached }
    let font = Self.sharedFont(for: key)
    cache[key] = font
    return font
  }

  func customFont(
    family: String, size: CGFloat, bold: Bool, italic: Bool,
    weight: NoteThemeFontWeight? = nil
  ) -> CTFont? {
    let trimmed = family.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let key = FontKey(
      family: trimmed, size: size, isBold: bold, isItalic: italic, isMono: false, weight: weight)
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
    family: String? = nil, size: CGFloat, bold: Bool, mono: Bool, gap: CGFloat,
    weight: NoteThemeFontWeight? = nil
  ) -> LineHeightMetrics {
    let trimmedFamily = family?.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedFamily = trimmedFamily?.isEmpty == false ? trimmedFamily : nil
    let lineGap = round(size * gap)
    let key = LineMetricsKey(
      family: normalizedFamily, size: size, isBold: bold, isMono: mono, lineGap: lineGap,
      weight: weight)
    if let cached = metricsCache[key] { return cached }
    let shared = Self.sharedCacheLock.withLockUnchecked { sharedCache in
      if let existing = sharedCache.metrics[key] { return existing }
      let font = Self.unlockedResolvedFont(
        family: normalizedFamily, size: size, bold: bold, italic: false, mono: mono,
        weight: weight, cache: &sharedCache)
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
      sharedCache.storeMetrics(created, for: key)
      return created
    }
    metricsCache[key] = shared
    return shared
  }

  private static func unlockedResolvedFont(
    family: String?, size: CGFloat, bold: Bool, italic: Bool, mono: Bool,
    weight: NoteThemeFontWeight?, cache: inout SharedCache
  ) -> CTFont {
    if let family {
      let customKey = FontKey(
        family: family, size: mono ? size * 0.92 : size, isBold: bold, isItalic: italic,
        isMono: false, weight: weight)
      if let existing = cache.fonts[customKey] {
        return existing
      }
      if !cache.missingCustomKeys.contains(customKey) {
        if let created = makeCustomFont(for: customKey) {
          cache.storeFont(created, for: customKey)
          return created
        }
        cache.storeMissingCustomKey(customKey)
      }
    }
    let systemKey = FontKey(
      family: nil, size: size, isBold: bold, isItalic: italic, isMono: mono, weight: weight)
    if let existing = cache.fonts[systemKey] {
      return existing
    }
    let created = makeSystemFont(for: systemKey)
    cache.storeFont(created, for: systemKey)
    return created
  }

  private static func sharedFont(for key: FontKey) -> CTFont {
    sharedCacheLock.withLockUnchecked { sharedCache in
      if let cached = sharedCache.fonts[key] { return cached }
      let created = makeSystemFont(for: key)
      sharedCache.storeFont(created, for: key)
      return created
    }
  }

  private static func sharedCustomFont(for key: FontKey) -> CTFont? {
    sharedCacheLock.withLockUnchecked { sharedCache in
      if let cached = sharedCache.fonts[key] { return cached }
      if sharedCache.missingCustomKeys.contains(key) { return nil }
      if let created = makeCustomFont(for: key) {
        sharedCache.storeFont(created, for: key)
        return created
      }
      sharedCache.storeMissingCustomKey(key)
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
    return applyTraits(to: base, isBold: key.isBold, isItalic: key.isItalic, weight: key.weight)
  }

  private static func makeCustomFont(for key: FontKey) -> CTFont? {
    guard let trimmed = key.family else { return nil }
    let familyDescriptor = CTFontDescriptorCreateWithAttributes(
      [kCTFontFamilyNameAttribute: trimmed] as CFDictionary)
    let nameDescriptor = CTFontDescriptorCreateWithAttributes(
      [kCTFontNameAttribute: trimmed] as CFDictionary)
    let matchedBase =
      CTFontDescriptorCreateMatchingFontDescriptor(familyDescriptor, nil)
      ?? CTFontDescriptorCreateMatchingFontDescriptor(nameDescriptor, nil)
    guard let matchedBase else { return nil }

    if let weight = key.weight {
      let resolvedFamily =
        (CTFontDescriptorCopyAttribute(matchedBase, kCTFontFamilyNameAttribute) as? String)
        ?? trimmed
      let weightedDescriptor = CTFontDescriptorCreateWithAttributes(
        [
          kCTFontFamilyNameAttribute: resolvedFamily,
          kCTFontTraitsAttribute: [kCTFontWeightTrait: weight.ctFontWeight],
        ] as CFDictionary)
      if let matchedWeighted = CTFontDescriptorCreateMatchingFontDescriptor(
        weightedDescriptor, nil)
      {
        var font = CTFontCreateWithFontDescriptor(matchedWeighted, key.size, nil)
        if weight.isBold, !CTFontGetSymbolicTraits(font).contains(.traitBold),
          let boldFallback = CTFontCreateCopyWithSymbolicTraits(
            font, 0, nil, .traitBold, .traitBold)
        {
          font = boldFallback
        }
        return applyItalicTrait(to: font, isItalic: key.isItalic)
      }
    }

    let base = CTFontCreateWithFontDescriptor(matchedBase, key.size, nil)
    return applyTraits(to: base, isBold: key.isBold, isItalic: key.isItalic, weight: key.weight)
  }

  private static func applyTraits(
    to base: CTFont, isBold: Bool, isItalic: Bool, weight: NoteThemeFontWeight?
  ) -> CTFont {
    var font = base
    if let weight {
      let baseDescriptor = CTFontCopyFontDescriptor(font)
      let traits: [CFString: Any] = [kCTFontWeightTrait: weight.ctFontWeight]
      let weightedDescriptor = CTFontDescriptorCreateCopyWithAttributes(
        baseDescriptor, [kCTFontTraitsAttribute: traits] as CFDictionary)
      let candidate = CTFontCreateCopyWithAttributes(font, 0, nil, weightedDescriptor)
      if weight.isBold,
        !CTFontGetSymbolicTraits(candidate).contains(.traitBold),
        let boldFallback = CTFontCreateCopyWithSymbolicTraits(
          font, 0, nil, .traitBold, .traitBold)
      {
        font = boldFallback
      } else {
        font = candidate
      }
    } else if isBold {
      font = CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .traitBold, .traitBold) ?? font
    }
    return applyItalicTrait(to: font, isItalic: isItalic)
  }

  private static func applyItalicTrait(to base: CTFont, isItalic: Bool) -> CTFont {
    guard isItalic else { return base }
    if let slanted = CTFontCreateCopyWithSymbolicTraits(base, 0, nil, .traitItalic, .traitItalic) {
      return slanted
    }
    var skew = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
    return CTFontCreateCopyWithAttributes(base, 0, &skew, nil)
  }
}
