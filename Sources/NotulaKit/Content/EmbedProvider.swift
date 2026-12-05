import Foundation

public enum EmbedProvider: Hashable, Sendable {
  case youtube(videoID: String, startSeconds: Int?)
  case vimeo(videoID: String)
  case videoFile
  case audioFile
  case pdf
  case image
  case generic

  public static func detect(urlString: String) -> EmbedProvider {
    let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .generic }

    if let components = URLComponents(string: trimmed),
      let scheme = components.scheme?.lowercased(),
      scheme == "http" || scheme == "https"
    {
      if let youtube = detectYouTube(components) {
        return youtube
      }
      if let vimeo = detectVimeo(components) {
        return vimeo
      }
    }

    if let media = detectMediaExtension(trimmed) {
      return media
    }

    return .generic
  }

  private static func detectYouTube(_ components: URLComponents) -> EmbedProvider? {
    guard let host = components.host?.lowercased() else { return nil }
    let segments = components.path.split(separator: "/").map(String.init)
    let startSeconds = parseStartSeconds(components.queryItems)

    if host == "youtu.be" {
      guard segments.count == 1, isValidYouTubeID(segments[0]) else { return nil }
      return .youtube(videoID: segments[0], startSeconds: startSeconds)
    }

    let youtubeHosts: Set<String> = [
      "youtube.com",
      "www.youtube.com",
      "m.youtube.com",
      "youtube-nocookie.com",
      "www.youtube-nocookie.com",
    ]
    guard youtubeHosts.contains(host) else { return nil }

    if segments == ["watch"] {
      guard let videoID = components.queryItems?.first(where: { $0.name == "v" })?.value,
        isValidYouTubeID(videoID)
      else { return nil }
      return .youtube(videoID: videoID, startSeconds: startSeconds)
    }

    if segments.count == 2,
      segments[0] == "shorts" || segments[0] == "embed" || segments[0] == "live"
    {
      guard isValidYouTubeID(segments[1]) else { return nil }
      return .youtube(videoID: segments[1], startSeconds: startSeconds)
    }

    return nil
  }

  private static func detectVimeo(_ components: URLComponents) -> EmbedProvider? {
    guard let host = components.host?.lowercased() else { return nil }
    let segments = components.path.split(separator: "/").map(String.init)

    if host == "vimeo.com" || host == "www.vimeo.com" {
      guard segments.count == 1, isAllDigits(segments[0]) else { return nil }
      return .vimeo(videoID: segments[0])
    }

    if host == "player.vimeo.com" {
      guard segments.count == 2, segments[0] == "video", isAllDigits(segments[1]) else {
        return nil
      }
      return .vimeo(videoID: segments[1])
    }

    return nil
  }

  private static func detectMediaExtension(_ trimmed: String) -> EmbedProvider? {
    let path: String
    if trimmed.contains("://") {
      if let components = URLComponents(string: trimmed) {
        path = components.path
      } else {
        let stripped = stripQueryAndFragment(trimmed)
        if let schemeEnd = stripped.range(of: "://"),
          let pathStart = stripped[schemeEnd.upperBound...].firstIndex(of: "/")
        {
          path = String(stripped[pathStart...])
        } else {
          return nil
        }
      }
    } else {
      path = stripQueryAndFragment(trimmed)
    }

    let lastComponent = path.split(separator: "/").last.map(String.init) ?? ""
    guard let dotIndex = lastComponent.lastIndex(of: "."),
      dotIndex != lastComponent.startIndex
    else { return nil }

    let ext = lastComponent[lastComponent.index(after: dotIndex)...].lowercased()
    switch ext {
    case "mp4", "mov", "m4v", "webm":
      return .videoFile
    case "mp3", "m4a", "wav", "aac":
      return .audioFile
    case "pdf":
      return .pdf
    case "png", "jpg", "jpeg", "gif", "webp", "heic", "svg":
      return .image
    default:
      return nil
    }
  }

  private static func stripQueryAndFragment(_ text: String) -> String {
    if let cutIndex = text.firstIndex(where: { $0 == "?" || $0 == "#" }) {
      return String(text[..<cutIndex])
    }
    return text
  }

  private static func parseStartSeconds(_ queryItems: [URLQueryItem]?) -> Int? {
    guard let queryItems else { return nil }
    for name in ["t", "start"] {
      if let raw = queryItems.first(where: { $0.name == name })?.value,
        let seconds = parseTimeParameter(raw)
      {
        return seconds
      }
    }
    return nil
  }

  private static func parseTimeParameter(_ raw: String) -> Int? {
    let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
    guard !text.isEmpty else { return nil }
    if let seconds = Int(text), seconds >= 0 {
      return seconds
    }

    var total = 0
    var digits = ""
    var hasUnit = false
    for character in text {
      if character.isASCII, character.isNumber {
        digits.append(character)
      } else if character == "h" || character == "m" || character == "s" {
        guard let value = Int(digits) else { return nil }
        digits = ""
        hasUnit = true
        let multiplier = character == "h" ? 3600 : (character == "m" ? 60 : 1)
        guard value <= (Int.max - total) / multiplier else { return nil }
        total += value * multiplier
      } else {
        return nil
      }
    }

    guard hasUnit, digits.isEmpty else { return nil }
    return total
  }

  private static func isValidYouTubeID(_ id: String) -> Bool {
    guard id.count == 11 else { return false }
    return id.unicodeScalars.allSatisfy { scalar in
      (scalar.value >= 0x30 && scalar.value <= 0x39)
        || (scalar.value >= 0x41 && scalar.value <= 0x5A)
        || (scalar.value >= 0x61 && scalar.value <= 0x7A)
        || scalar.value == 0x2D
        || scalar.value == 0x5F
    }
  }

  private static func isAllDigits(_ value: String) -> Bool {
    guard !value.isEmpty else { return false }
    return value.unicodeScalars.allSatisfy { scalar in
      scalar.value >= 0x30 && scalar.value <= 0x39
    }
  }
}
