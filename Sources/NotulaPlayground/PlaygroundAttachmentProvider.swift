import CoreGraphics
import CoreText
import Foundation
import NotulaKit

final class PlaygroundAttachmentProvider: AttachmentProviderProtocol {
  private struct Palette {
    var accent: CGColor
    var stageFill: CGColor
    var cardFill: CGColor
    var border: CGColor
    var divider: CGColor
    var badgeText: CGColor
    var metaFill: CGColor
  }

  private struct CardMetadata {
    var provider: EmbedProvider
    var badge: String
    var title: String
    var subtitle: String
    var detailPill: String?
  }

  private static let maxCardWidth: CGFloat = 460
  private static let wideAspectRatio: CGFloat = 16.0 / 9.0
  private static let imageAspectRatio: CGFloat = 16.0 / 10.0
  private static let compactHeight: CGFloat = 84
  private static let compactThreshold: CGFloat = 132
  private static let playHintText = "Click to play"

  func cachedDescriptor(
    for reference: AttachmentReference, maxWidth: CGFloat
  ) -> AttachmentDescriptor {
    let provider = EmbedProvider.detect(urlString: reference.source)
    let kind = mediaKind(for: reference, provider: provider)
    let targetWidth = min(max(120, maxWidth), Self.maxCardWidth)
    let intrinsicSize = preferredSize(
      for: reference, provider: provider, targetWidth: targetWidth)
    let aspectRatio = preferredAspectRatio(for: provider)
    let metadata = cardMetadata(for: reference, provider: provider)
    let accessibilityLabel = "\(metadata.badge): \(metadata.title)"
    return AttachmentDescriptor(
      kind: kind, state: .ready, intrinsicSize: intrinsicSize, aspectRatio: aspectRatio,
      accessibilityLabel: accessibilityLabel, contentVersion: 1)
  }

  func updateVisibleAttachments(
    visible: [AttachmentRequest], prefetch: [AttachmentRequest]
  ) {
    _ = visible
    _ = prefetch
  }

  func drawAttachment(
    _ reference: AttachmentReference, descriptor: AttachmentDescriptor,
    in context: CGContext, rect: CGRect, theme: NoteTheme
  ) -> Bool {
    _ = descriptor
    let cardRect = rect.insetBy(dx: 0, dy: 4)
    guard cardRect.width > 16, cardRect.height > 16 else { return false }

    let provider = EmbedProvider.detect(urlString: reference.source)
    let metadata = cardMetadata(for: reference, provider: provider)
    let palette = palette(for: provider, theme: theme)

    context.saveGState()
    defer { context.restoreGState() }

    let cornerRadius: CGFloat = 10
    let cardPath = CGPath(
      roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    context.setFillColor(palette.cardFill)
    context.addPath(cardPath)
    context.fillPath()

    context.saveGState()
    context.addPath(cardPath)
    context.clip()

    if cardRect.height >= Self.compactThreshold {
      drawFeaturedCard(
        in: context, cardRect: cardRect, metadata: metadata, palette: palette, theme: theme)
    } else {
      drawCompactCard(
        in: context, cardRect: cardRect, metadata: metadata, palette: palette, theme: theme)
    }

    context.restoreGState()

    context.setStrokeColor(palette.border)
    context.setLineWidth(1)
    context.addPath(cardPath)
    context.strokePath()
    return true
  }

  private func drawFeaturedCard(
    in context: CGContext, cardRect: CGRect, metadata: CardMetadata, palette: Palette,
    theme: NoteTheme
  ) {
    let footerHeight: CGFloat = 54
    let stageHeight = max(48, cardRect.height - footerHeight)
    let stageRect = CGRect(
      x: cardRect.minX, y: cardRect.minY, width: cardRect.width, height: stageHeight)
    let footerRect = CGRect(
      x: cardRect.minX, y: stageRect.maxY, width: cardRect.width,
      height: cardRect.height - stageHeight)

    context.setFillColor(palette.stageFill)
    context.fill(stageRect)

    context.setFillColor(palette.accent)
    context.fill(CGRect(x: cardRect.minX, y: cardRect.minY, width: 4, height: cardRect.height))

    drawPill(
      metadata.badge, at: CGPoint(x: stageRect.minX + 14, y: stageRect.minY + 10),
      fill: palette.accent, textColor: palette.badgeText, in: context)

    if let detailPill = metadata.detailPill {
      let pillWidth = measurePillWidth(detailPill)
      let x = max(stageRect.minX + 110, stageRect.maxX - pillWidth - 12)
      drawPill(
        detailPill, at: CGPoint(x: x, y: stageRect.minY + 10),
        fill: palette.metaFill, textColor: theme.textColor, in: context)
    }

    let iconSize = min(46, max(28, stageHeight * 0.42))
    let iconCenter = CGPoint(x: stageRect.midX, y: stageRect.midY + 6)
    drawProviderIcon(
      metadata.provider, center: iconCenter, size: iconSize, accent: palette.accent,
      in: context)

    context.setFillColor(palette.divider)
    context.fill(CGRect(x: cardRect.minX, y: stageRect.maxY, width: cardRect.width, height: 1))

    let textX = footerRect.minX + 14
    let textWidth = max(24, footerRect.width - 28)
    drawText(
      metadata.title, at: CGPoint(x: textX, y: footerRect.minY + 9), maxWidth: textWidth,
      size: 13, isBold: true, color: theme.textColor, in: context)

    var subtitleMaxWidth = textWidth
    if isPlayableVideo(metadata.provider), footerRect.width >= 200 {
      let hintWidth = measureTextWidth(Self.playHintText, size: 10, isBold: false)
      let hintX = footerRect.maxX - 14 - hintWidth
      drawText(
        Self.playHintText, at: CGPoint(x: hintX, y: footerRect.minY + 31), maxWidth: hintWidth,
        size: 10, isBold: false, color: theme.secondaryColor, in: context)
      subtitleMaxWidth = max(24, textWidth - hintWidth - 10)
    }

    drawText(
      metadata.subtitle, at: CGPoint(x: textX, y: footerRect.minY + 30), maxWidth: subtitleMaxWidth,
      size: 11, isBold: false, color: theme.secondaryColor, in: context)
  }

  private func drawCompactCard(
    in context: CGContext, cardRect: CGRect, metadata: CardMetadata, palette: Palette,
    theme: NoteTheme
  ) {
    context.setFillColor(palette.accent)
    context.fill(CGRect(x: cardRect.minX, y: cardRect.minY, width: 4, height: cardRect.height))

    let boxSize: CGFloat = min(48, cardRect.height - 20)
    let iconBox = CGRect(
      x: cardRect.minX + 14, y: cardRect.midY - boxSize / 2, width: boxSize, height: boxSize)
    let iconPath = CGPath(roundedRect: iconBox, cornerWidth: 8, cornerHeight: 8, transform: nil)
    context.setFillColor(palette.stageFill)
    context.addPath(iconPath)
    context.fillPath()

    drawProviderIcon(
      metadata.provider, center: CGPoint(x: iconBox.midX, y: iconBox.midY),
      size: boxSize * 0.62, accent: palette.accent, in: context)

    let textX = iconBox.maxX + 12
    let textWidth = max(24, cardRect.maxX - textX - 12)
    drawPill(
      metadata.badge, at: CGPoint(x: textX, y: cardRect.minY + 10),
      fill: palette.accent, textColor: palette.badgeText, in: context)

    if let detailPill = metadata.detailPill {
      let badgeWidth = measurePillWidth(metadata.badge)
      drawPill(
        detailPill, at: CGPoint(x: textX + badgeWidth + 6, y: cardRect.minY + 10),
        fill: palette.metaFill, textColor: theme.textColor, in: context)
    }

    drawText(
      metadata.title, at: CGPoint(x: textX, y: cardRect.minY + 33), maxWidth: textWidth,
      size: 13, isBold: true, color: theme.textColor, in: context)

    var subtitleMaxWidth = textWidth
    if isPlayableVideo(metadata.provider), textWidth >= 140 {
      let hintWidth = measureTextWidth(Self.playHintText, size: 10, isBold: false)
      let hintX = cardRect.maxX - 12 - hintWidth
      drawText(
        Self.playHintText, at: CGPoint(x: hintX, y: cardRect.minY + 54), maxWidth: hintWidth,
        size: 10, isBold: false, color: theme.secondaryColor, in: context)
      subtitleMaxWidth = max(24, textWidth - hintWidth - 10)
    }

    drawText(
      metadata.subtitle, at: CGPoint(x: textX, y: cardRect.minY + 53), maxWidth: subtitleMaxWidth,
      size: 11, isBold: false, color: theme.secondaryColor, in: context)
  }

  private func drawProviderIcon(
    _ provider: EmbedProvider, center: CGPoint, size: CGFloat, accent: CGColor,
    in context: CGContext
  ) {
    switch provider {
    case .youtube, .vimeo, .videoFile:
      let badgeRect = CGRect(
        x: center.x - size * 0.62, y: center.y - size * 0.44,
        width: size * 1.24, height: size * 0.88)
      let isVimeo: Bool
      if case .vimeo = provider {
        isVimeo = true
      } else {
        isVimeo = false
      }
      let corner = isVimeo ? size * 0.44 : size * 0.24
      let path = CGPath(
        roundedRect: badgeRect, cornerWidth: corner, cornerHeight: corner, transform: nil)
      context.setFillColor(accent)
      context.addPath(path)
      context.fillPath()

      let triangle = CGMutablePath()
      let halfH = size * 0.22
      let leftX = center.x - size * 0.14
      let rightX = center.x + size * 0.24
      triangle.move(to: CGPoint(x: leftX, y: center.y - halfH))
      triangle.addLine(to: CGPoint(x: rightX, y: center.y))
      triangle.addLine(to: CGPoint(x: leftX, y: center.y + halfH))
      triangle.closeSubpath()
      context.setFillColor(CGColor(gray: 1, alpha: 0.96))
      context.addPath(triangle)
      context.fillPath()

    case .image:
      let frame = CGRect(
        x: center.x - size * 0.56, y: center.y - size * 0.44,
        width: size * 1.12, height: size * 0.88)
      let framePath = CGPath(roundedRect: frame, cornerWidth: 6, cornerHeight: 6, transform: nil)
      context.setStrokeColor(accent)
      context.setLineWidth(2)
      context.addPath(framePath)
      context.strokePath()

      let sunRadius = size * 0.11
      let sunRect = CGRect(
        x: frame.minX + size * 0.2, y: frame.minY + size * 0.16,
        width: sunRadius * 2, height: sunRadius * 2)
      context.setFillColor(accent)
      context.fillEllipse(in: sunRect)

      let mountain = CGMutablePath()
      mountain.move(to: CGPoint(x: frame.minX + 5, y: frame.maxY - 5))
      mountain.addLine(to: CGPoint(x: frame.minX + frame.width * 0.38, y: frame.midY + 2))
      mountain.addLine(to: CGPoint(x: frame.minX + frame.width * 0.56, y: frame.maxY - 11))
      mountain.addLine(to: CGPoint(x: frame.minX + frame.width * 0.74, y: frame.midY - 3))
      mountain.addLine(to: CGPoint(x: frame.maxX - 5, y: frame.maxY - 5))
      mountain.closeSubpath()
      context.setFillColor(accent)
      context.addPath(mountain)
      context.fillPath()

    case .audioFile:
      let barWidths: [CGFloat] = [0.35, 0.75, 1.0, 0.6, 0.85, 0.45]
      let spacing = size * 0.16
      let totalWidth = CGFloat(barWidths.count - 1) * spacing
      let startX = center.x - totalWidth / 2
      context.setStrokeColor(accent)
      context.setLineWidth(max(2, size * 0.08))
      context.setLineCap(.round)
      for (index, factor) in barWidths.enumerated() {
        let x = startX + CGFloat(index) * spacing
        let half = size * 0.36 * factor
        context.move(to: CGPoint(x: x, y: center.y - half))
        context.addLine(to: CGPoint(x: x, y: center.y + half))
        context.strokePath()
      }

    case .pdf, .generic:
      let docWidth = size * 0.76
      let docHeight = size * 0.94
      let fold = size * 0.22
      let left = center.x - docWidth / 2
      let right = center.x + docWidth / 2
      let top = center.y - docHeight / 2
      let bottom = center.y + docHeight / 2

      let docPath = CGMutablePath()
      docPath.move(to: CGPoint(x: left, y: top))
      docPath.addLine(to: CGPoint(x: right - fold, y: top))
      docPath.addLine(to: CGPoint(x: right, y: top + fold))
      docPath.addLine(to: CGPoint(x: right, y: bottom))
      docPath.addLine(to: CGPoint(x: left, y: bottom))
      docPath.closeSubpath()
      context.setStrokeColor(accent)
      context.setLineWidth(2)
      context.addPath(docPath)
      context.strokePath()

      context.move(to: CGPoint(x: right - fold, y: top))
      context.addLine(to: CGPoint(x: right - fold, y: top + fold))
      context.addLine(to: CGPoint(x: right, y: top + fold))
      context.strokePath()

      let lineLeft = left + docWidth * 0.2
      let lineRight = right - docWidth * 0.2
      for step in 0..<3 {
        let y = top + docHeight * (0.45 + CGFloat(step) * 0.16)
        context.move(to: CGPoint(x: lineLeft, y: y))
        context.addLine(to: CGPoint(x: step == 2 ? center.x + docWidth * 0.1 : lineRight, y: y))
        context.strokePath()
      }
    }
  }

  private func drawPill(
    _ text: String, at origin: CGPoint, fill: CGColor, textColor: CGColor, in context: CGContext
  ) {
    let font = makeFont(size: 10, isBold: true)
    let attributes: [NSAttributedString.Key: Any] = [
      kCTFontAttributeName as NSAttributedString.Key: font,
      kCTForegroundColorAttributeName as NSAttributedString.Key: textColor,
    ]
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: attributes))
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    let textWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
    let pillRect = CGRect(
      x: origin.x, y: origin.y, width: ceil(textWidth) + 14, height: 18)
    let path = CGPath(roundedRect: pillRect, cornerWidth: 9, cornerHeight: 9, transform: nil)
    context.setFillColor(fill)
    context.addPath(path)
    context.fillPath()

    let baseline = pillRect.midY + (ascent - descent) / 2
    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    context.textPosition = CGPoint(x: pillRect.minX + 7, y: baseline)
    CTLineDraw(line, context)
  }

  private func measurePillWidth(_ text: String) -> CGFloat {
    ceil(measureTextWidth(text, size: 10, isBold: true)) + 14
  }

  private func measureTextWidth(_ text: String, size: CGFloat, isBold: Bool) -> CGFloat {
    let font = makeFont(size: size, isBold: isBold)
    let attributes: [NSAttributedString.Key: Any] = [
      kCTFontAttributeName as NSAttributedString.Key: font
    ]
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: attributes))
    return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
  }

  private func isPlayableVideo(_ provider: EmbedProvider) -> Bool {
    switch provider {
    case .youtube, .vimeo: true
    case .videoFile, .audioFile, .pdf, .image, .generic: false
    }
  }

  private func drawText(
    _ text: String, at origin: CGPoint, maxWidth: CGFloat, size: CGFloat, isBold: Bool,
    color: CGColor, in context: CGContext
  ) {
    let font = makeFont(size: size, isBold: isBold)
    let attributes: [NSAttributedString.Key: Any] = [
      kCTFontAttributeName as NSAttributedString.Key: font,
      kCTForegroundColorAttributeName as NSAttributedString.Key: color,
    ]
    let fullLine = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: attributes))
    let line: CTLine
    if CGFloat(CTLineGetTypographicBounds(fullLine, nil, nil, nil)) > maxWidth {
      let token = CTLineCreateWithAttributedString(
        NSAttributedString(string: "…", attributes: attributes))
      line = CTLineCreateTruncatedLine(fullLine, Double(maxWidth), .end, token) ?? fullLine
    } else {
      line = fullLine
    }

    var ascent: CGFloat = 0
    CTLineGetTypographicBounds(line, &ascent, nil, nil)
    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    context.textPosition = CGPoint(x: origin.x, y: origin.y + ascent)
    CTLineDraw(line, context)
  }

  private func makeFont(size: CGFloat, isBold: Bool) -> CTFont {
    let uiType: CTFontUIFontType = isBold ? .emphasizedSystem : .system
    return CTFontCreateUIFontForLanguage(uiType, size, nil)
      ?? CTFontCreateWithName("HelveticaNeue" as CFString, size, nil)
  }

  private func mediaKind(
    for reference: AttachmentReference, provider: EmbedProvider
  ) -> AttachmentMediaKind {
    switch provider {
    case .image:
      return .image
    case .pdf:
      return .pdf(pageCount: nil)
    case .youtube, .vimeo, .videoFile:
      return .video(duration: nil)
    case .audioFile:
      return .audio(duration: nil)
    case .generic:
      return .file(fileName: fileName(from: reference.source), byteCount: nil, uti: nil)
    }
  }

  private func preferredSize(
    for reference: AttachmentReference, provider: EmbedProvider, targetWidth: CGFloat
  ) -> CGSize {
    if let hint = reference.sizeHint {
      let hintWidth = hint.width
        .flatMap(AttachmentSizeHint.dimension)
        .map { min(max(120, CGFloat($0)), Self.maxCardWidth) }
      let hintHeight = hint.height
        .flatMap(AttachmentSizeHint.dimension)
        .map { min(max(64, CGFloat($0)), 320) }
      if let width = hintWidth, let height = hintHeight {
        return CGSize(width: width, height: height)
      }
      if let width = hintWidth {
        let ratio = preferredAspectRatio(for: provider) ?? Self.imageAspectRatio
        return CGSize(width: width, height: ceil(width / ratio))
      }
      if let height = hintHeight {
        return CGSize(width: targetWidth, height: height)
      }
    }

    switch provider {
    case .youtube, .vimeo, .videoFile:
      return CGSize(width: targetWidth, height: ceil(targetWidth / Self.wideAspectRatio))
    case .image:
      return CGSize(width: targetWidth, height: ceil(targetWidth / Self.imageAspectRatio))
    case .pdf:
      return CGSize(width: targetWidth, height: 112)
    case .audioFile, .generic:
      return CGSize(width: targetWidth, height: Self.compactHeight)
    }
  }

  private func preferredAspectRatio(for provider: EmbedProvider) -> CGFloat? {
    switch provider {
    case .youtube, .vimeo, .videoFile:
      return Self.wideAspectRatio
    case .image:
      return Self.imageAspectRatio
    case .pdf, .audioFile, .generic:
      return nil
    }
  }

  private func cardMetadata(
    for reference: AttachmentReference, provider: EmbedProvider
  ) -> CardMetadata {
    let badge: String
    let fallbackTitle: String
    var detailPill: String?

    switch provider {
    case .youtube(let videoID, let startSeconds):
      badge = "YouTube"
      fallbackTitle = "YouTube Video (\(videoID))"
      if let startSeconds, startSeconds > 0 {
        detailPill = formatTimestamp(startSeconds)
      }
    case .vimeo(let videoID):
      badge = "Vimeo"
      fallbackTitle = "Vimeo Video (\(videoID))"
    case .videoFile:
      badge = "VIDEO"
      fallbackTitle = fileName(from: reference.source)
    case .audioFile:
      badge = "AUDIO"
      fallbackTitle = fileName(from: reference.source)
    case .pdf:
      badge = "PDF"
      fallbackTitle = fileName(from: reference.source)
      detailPill = fragmentLabel(from: reference.source)
    case .image:
      badge = "IMAGE"
      fallbackTitle = fileName(from: reference.source)
    case .generic:
      badge = "FILE"
      fallbackTitle = fileName(from: reference.source)
    }

    if detailPill == nil, let sizeHint = reference.sizeHint {
      let width = sizeHint.width.flatMap(AttachmentSizeHint.dimension)
      let height = sizeHint.height.flatMap(AttachmentSizeHint.dimension)
      if let width, let height {
        detailPill = "\(width)×\(height)"
      } else if let width, sizeHint.height == nil {
        detailPill = "\(width)w"
      }
    }

    let trimmedTitle = reference.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let trimmedAlt = reference.alt.trimmingCharacters(in: .whitespacesAndNewlines)
    let title: String
    if !trimmedTitle.isEmpty {
      title = trimmedTitle
    } else if !trimmedAlt.isEmpty {
      title = trimmedAlt
    } else {
      title = fallbackTitle
    }

    let subtitle: String
    if !trimmedAlt.isEmpty, !trimmedTitle.isEmpty, trimmedAlt != trimmedTitle {
      subtitle = "\(trimmedAlt) · \(reference.source)"
    } else {
      subtitle = reference.source
    }

    return CardMetadata(
      provider: provider, badge: badge, title: title, subtitle: subtitle, detailPill: detailPill)
  }

  private func palette(for provider: EmbedProvider, theme: NoteTheme) -> Palette {
    let accentHex: UInt32
    switch provider {
    case .youtube:
      accentHex = theme.isDark ? 0xFF4E45 : 0xE62117
    case .vimeo:
      accentHex = theme.isDark ? 0x38BDF8 : 0x1AB7EA
    case .image:
      accentHex = theme.isDark ? 0x34D399 : 0x059669
    case .pdf:
      accentHex = theme.isDark ? 0xFB7185 : 0xE11D48
    case .videoFile:
      accentHex = theme.isDark ? 0x818CF8 : 0x4F46E5
    case .audioFile:
      accentHex = theme.isDark ? 0xFBBF24 : 0xD97706
    case .generic:
      accentHex = theme.isDark ? 0x94A3B8 : 0x475569
    }

    let accent = color(hex: accentHex, alpha: 1)
    let stageFill = color(hex: accentHex, alpha: theme.isDark ? 0.16 : 0.10)
    let cardFill = theme.isDark ? CGColor(gray: 1, alpha: 0.06) : CGColor(gray: 0, alpha: 0.03)
    let border = theme.isDark ? CGColor(gray: 1, alpha: 0.16) : CGColor(gray: 0, alpha: 0.12)
    let divider = theme.isDark ? CGColor(gray: 1, alpha: 0.10) : CGColor(gray: 0, alpha: 0.08)
    let metaFill = theme.isDark ? CGColor(gray: 1, alpha: 0.12) : CGColor(gray: 0, alpha: 0.07)
    return Palette(
      accent: accent, stageFill: stageFill, cardFill: cardFill, border: border, divider: divider,
      badgeText: CGColor(gray: 1, alpha: 1), metaFill: metaFill)
  }

  private func color(hex: UInt32, alpha: CGFloat) -> CGColor {
    CGColor(
      red: CGFloat((hex >> 16) & 0xFF) / 255,
      green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255,
      alpha: alpha)
  }

  private func fileName(from source: String) -> String {
    let base =
      source.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init)
      ?? source
    let last = base.split(separator: "/").last.map(String.init) ?? base
    return last.isEmpty ? source : last
  }

  private func fragmentLabel(from source: String) -> String? {
    guard let hashIndex = source.firstIndex(of: "#") else { return nil }
    let fragment = String(source[source.index(after: hashIndex)...])
    return fragment.isEmpty ? nil : fragment
  }

  private func formatTimestamp(_ seconds: Int) -> String {
    let hours = seconds / 3600
    let minutes = (seconds % 3600) / 60
    let remaining = seconds % 60
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, minutes, remaining)
    }
    return String(format: "%d:%02d", minutes, remaining)
  }
}
