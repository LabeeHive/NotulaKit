import Foundation
import Testing

struct NotulaEditorLocalizationCatalogTests {
  private struct StringCatalog: Decodable {
    let sourceLanguage: String
    let strings: [String: StringEntry]
    let version: String
  }

  private struct StringEntry: Decodable {
    let localizations: [String: Localization]
  }

  private struct Localization: Decodable {
    let stringUnit: StringUnit
  }

  private struct StringUnit: Decodable {
    let state: String
    let value: String
  }

  private static let requiredLanguages: Set<String> = [
    "de",
    "en",
    "es",
    "fr",
    "hi",
    "id",
    "it",
    "ja",
    "ko",
    "pt-BR",
    "ru",
    "vi",
    "zh-Hans",
    "zh-Hant",
  ]

  private static let appKitCatalogPath = "Sources/NotulaKitAppKit/Resources/Localizable.xcstrings"
  private static let uiKitCatalogPath = "Sources/NotulaKitUIKit/Resources/Localizable.xcstrings"

  @Test func appKitCatalog_AllKeys_ContainsAllTranslatedLanguages() throws {
    // Arrange
    let catalog = try Self.loadCatalog(relativePath: Self.appKitCatalogPath)

    // Act
    let issues = Self.localizationIssues(in: catalog)

    // Assert
    #expect(catalog.strings.count == 33)
    #expect(issues.isEmpty)
  }

  @Test func uiKitCatalog_AllKeys_ContainsAllTranslatedLanguages() throws {
    // Arrange
    let catalog = try Self.loadCatalog(relativePath: Self.uiKitCatalogPath)

    // Act
    let issues = Self.localizationIssues(in: catalog)

    // Assert
    #expect(catalog.strings.count == 42)
    #expect(issues.isEmpty)
  }

  @Test func openLink_AppKitCatalog_IncludesSingleStringSpecifierInEveryLanguage() throws {
    // Arrange
    let catalog = try Self.loadCatalog(relativePath: Self.appKitCatalogPath)
    let entry = try #require(catalog.strings["editor.menu.openLink"])

    // Act
    let invalidLanguages = Self.languagesWithInvalidSpecifierCount(in: entry, expectedCount: 1)

    // Assert
    #expect(invalidLanguages.isEmpty)
  }

  @Test func openLink_UIKitCatalog_ExcludesStringSpecifierInEveryLanguage() throws {
    // Arrange
    let catalog = try Self.loadCatalog(relativePath: Self.uiKitCatalogPath)
    let entry = try #require(catalog.strings["editor.menu.openLink"])

    // Act
    let invalidLanguages = Self.languagesWithInvalidSpecifierCount(in: entry, expectedCount: 0)

    // Assert
    #expect(invalidLanguages.isEmpty)
  }

  @Test func accessibilityFormats_UIKitCatalog_MatchExpectedSpecifierCountInEveryLanguage() throws {
    // Arrange
    let catalog = try Self.loadCatalog(relativePath: Self.uiKitCatalogPath)
    let expectedCounts: [(key: String, count: Int)] = [
      ("editor.accessibility.headingLevelFormat", 1),
      ("editor.accessibility.listItemFormat", 2),
      ("editor.accessibility.tableHeaderCellFormat", 3),
      ("editor.accessibility.tableCellFormat", 4),
      ("editor.accessibility.imageFormat", 1),
    ]

    // Act
    var failures: [String] = []
    for item in expectedCounts {
      let entry = try #require(catalog.strings[item.key])
      let invalid = Self.languagesWithInvalidSpecifierCount(in: entry, expectedCount: item.count)
      for language in invalid {
        failures.append("\(item.key)[\(language)]")
      }
    }

    // Assert
    #expect(failures.isEmpty)
  }

  @Test func sharedKeys_AcrossCatalogs_MatchExceptOpenLink() throws {
    // Arrange
    let appKit = try Self.loadCatalog(relativePath: Self.appKitCatalogPath)
    let uiKit = try Self.loadCatalog(relativePath: Self.uiKitCatalogPath)

    // Act
    let mismatchedKeys = Self.mismatchedSharedKeys(
      appKit: appKit, uiKit: uiKit, excluding: ["editor.menu.openLink"])

    // Assert
    #expect(mismatchedKeys.isEmpty)
  }

  private static func loadCatalog(relativePath: String) throws -> StringCatalog {
    let repositoryRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    let catalogURL = repositoryRoot.appendingPathComponent(relativePath)
    let data = try Data(contentsOf: catalogURL)
    return try JSONDecoder().decode(StringCatalog.self, from: data)
  }

  private static func localizationIssues(in catalog: StringCatalog) -> [String] {
    var issues: [String] = []
    for (key, entry) in catalog.strings.sorted(by: { $0.key < $1.key }) {
      let presentLanguages = Set(entry.localizations.keys)
      let missingLanguages = requiredLanguages.subtracting(presentLanguages).sorted()
      for language in missingLanguages {
        issues.append("\(key): missing \(language)")
      }
      for language in requiredLanguages.sorted() {
        guard let localization = entry.localizations[language] else {
          continue
        }
        let unit = localization.stringUnit
        if unit.state != "translated" {
          issues.append("\(key)[\(language)]: state is \(unit.state)")
        }
        if unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          issues.append("\(key)[\(language)]: empty value")
        }
      }
    }
    return issues
  }

  private static func languagesWithInvalidSpecifierCount(
    in entry: StringEntry,
    expectedCount: Int
  ) -> [String] {
    requiredLanguages.sorted().filter { language in
      guard let value = entry.localizations[language]?.stringUnit.value else {
        return true
      }
      let count = value.components(separatedBy: "%@").count - 1
      return count != expectedCount
    }
  }

  private static func mismatchedSharedKeys(
    appKit: StringCatalog,
    uiKit: StringCatalog,
    excluding excludedKeys: Set<String>
  ) -> [String] {
    let sharedKeys = Set(appKit.strings.keys)
      .intersection(uiKit.strings.keys)
      .subtracting(excludedKeys)
    return sharedKeys.sorted().filter { key in
      guard let appKitEntry = appKit.strings[key], let uiKitEntry = uiKit.strings[key] else {
        return true
      }
      return requiredLanguages.contains { language in
        appKitEntry.localizations[language]?.stringUnit.value
          != uiKitEntry.localizations[language]?.stringUnit.value
      }
    }
  }
}
