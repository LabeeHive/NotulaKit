import Foundation

public struct EmojiShortcodeTable: Equatable, Sendable {
  public static let standard = EmojiShortcodeTable(normalizedEntries: [
    "smile": "😄",
    "grin": "😁",
    "grinning": "😀",
    "joy": "😂",
    "rofl": "🤣",
    "wink": "😉",
    "blush": "😊",
    "heart_eyes": "😍",
    "thinking": "🤔",
    "sweat_smile": "😅",
    "laughing": "😆",
    "sunglasses": "😎",
    "slightly_smiling_face": "🙂",
    "partying_face": "🥳",
    "exploding_head": "🤯",
    "cry": "😢",
    "sob": "😭",
    "angry": "😠",
    "scream": "😱",
    "tada": "🎉",
    "rocket": "🚀",
    "fire": "🔥",
    "sparkles": "✨",
    "star": "⭐",
    "star2": "🌟",
    "check": "✔️",
    "white_check_mark": "✅",
    "x": "❌",
    "warning": "⚠️",
    "bulb": "💡",
    "memo": "📝",
    "book": "📖",
    "books": "📚",
    "link": "🔗",
    "paperclip": "📎",
    "pushpin": "📌",
    "bookmark": "🔖",
    "calendar": "📆",
    "clock1": "🕐",
    "hourglass": "⌛",
    "bell": "🔔",
    "mag": "🔍",
    "lock": "🔒",
    "unlock": "🔓",
    "key": "🔑",
    "hammer": "🔨",
    "wrench": "🔧",
    "gear": "⚙️",
    "bug": "🐛",
    "zap": "⚡",
    "boom": "💥",
    "eyes": "👀",
    "wave": "👋",
    "clap": "👏",
    "raised_hands": "🙌",
    "pray": "🙏",
    "+1": "👍",
    "thumbsup": "👍",
    "-1": "👎",
    "thumbsdown": "👎",
    "ok_hand": "👌",
    "muscle": "💪",
    "point_right": "👉",
    "point_left": "👈",
    "point_up": "☝️",
    "point_down": "👇",
    "handshake": "🤝",
    "100": "💯",
    "heart": "❤️",
    "broken_heart": "💔",
    "blue_heart": "💙",
    "green_heart": "💚",
    "yellow_heart": "💛",
    "purple_heart": "💜",
    "orange_heart": "🧡",
    "coffee": "☕",
    "tea": "🍵",
    "pizza": "🍕",
    "beer": "🍺",
    "cake": "🍰",
    "apple": "🍎",
    "tangerine": "🍊",
    "lemon": "🍋",
    "cherry_blossom": "🌸",
    "sun_with_face": "🌞",
    "sunny": "☀️",
    "cloud": "☁️",
    "umbrella": "☔",
    "snowflake": "❄️",
    "rainbow": "🌈",
    "earth_asia": "🌏",
    "globe_with_meridians": "🌐",
    "house": "🏠",
    "office": "🏢",
    "computer": "💻",
    "iphone": "📱",
    "email": "📧",
    "inbox_tray": "📥",
    "outbox_tray": "📤",
    "package": "📦",
    "file_folder": "📁",
    "open_file_folder": "📂",
    "page_facing_up": "📄",
    "bar_chart": "📊",
    "chart_with_upwards_trend": "📈",
    "clipboard": "📋",
    "pencil": "📝",
    "pencil2": "✏️",
    "scissors": "✂️",
    "wastebasket": "🗑️",
    "checkered_flag": "🏁",
    "triangular_flag_on_post": "🚩",
    "crown": "👑",
    "gem": "💎",
    "gift": "🎁",
    "balloon": "🎈",
    "trophy": "🏆",
    "medal": "🏅",
    "music": "🎵",
    "notes": "🎶",
    "headphones": "🎧",
    "microphone": "🎤",
    "movie_camera": "🎥",
    "camera": "📷",
    "tv": "📺",
    "video_camera": "📹",
    "loudspeaker": "📢",
    "mega": "📣",
    "speech_balloon": "💬",
    "thought_balloon": "💭",
    "question": "❓",
    "exclamation": "❗",
    "no_entry": "⛔",
    "no_entry_sign": "🚫",
    "recycle": "♻️",
    "arrows_counterclockwise": "🔄",
    "arrow_right": "➡️",
    "arrow_left": "⬅️",
    "arrow_up": "⬆️",
    "arrow_down": "⬇️",
    "info": "ℹ️",
    "information_source": "ℹ️",
    "new": "🆕",
    "sos": "🆘",
    "cool": "🆒",
    "ok": "🆗",
    "free": "🆓",
    "up": "🆙",
    "top": "🔝",
    "soon": "🔜",
    "end": "🔚",
    "back": "🔙",
    "on": "🔛",
    "cat": "🐱",
    "dog": "🐶",
    "bear": "🐻",
    "panda_face": "🐼",
    "penguin": "🐧",
    "bird": "🐦",
    "butterfly": "🦋",
    "seedling": "🌱",
    "evergreen_tree": "🌲",
    "herb": "🌿",
    "four_leaf_clover": "🍀",
    "cactus": "🌵",
    "palm_tree": "🌴",
    "maple_leaf": "🍁",
    "fallen_leaf": "🍂",
    "leaves": "🍃",
  ])

  public let entries: [String: String]

  public init(entries: [String: String]) {
    var normalized: [String: String] = [:]
    normalized.reserveCapacity(entries.count)
    for (key, value) in entries {
      normalized[Self.normalizedKey(key)] = value
    }
    self.entries = normalized
  }

  private init(normalizedEntries: [String: String]) {
    self.entries = normalizedEntries
  }

  public func emoji(for shortcode: String) -> String? {
    entries[Self.normalizedKey(shortcode)]
  }

  public func merging(_ overrides: [String: String]) -> EmojiShortcodeTable {
    var combined = entries
    combined.reserveCapacity(entries.count + overrides.count)
    for (key, value) in overrides {
      combined[Self.normalizedKey(key)] = value
    }
    return EmojiShortcodeTable(normalizedEntries: combined)
  }

  private static func normalizedKey(_ shortcode: String) -> String {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(shortcode.utf8.count)
    for byte in shortcode.utf8 {
      if byte >= 0x41 && byte <= 0x5A {
        bytes.append(byte + 0x20)
      } else {
        bytes.append(byte)
      }
    }
    return String(decoding: bytes, as: UTF8.self)
  }
}
