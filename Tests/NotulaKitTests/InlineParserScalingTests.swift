import Darwin
import Foundation
import Testing

@testable import NotulaKit
@testable import NotulaMarkdownKit

struct InlineParserScalingTests {
  static let goldenDigest: UInt64 = 3_278_784_344_629_313_172

  @Test func parse_SeededRandomLines_MatchesRecordedDigest() throws {
    // Arrange
    var generator = SeededGenerator(seed: 2026_12_05)
    let alphabet = Array("**__~~``(())[]a b h t p s : / . 日 \\ ! < > w x".utf16)

    // Act
    var digest: UInt64 = 0xcbf2_9ce4_8422_2325
    for _ in 0..<20_000 {
      let length = Int.random(in: 0...40, using: &generator)
      var line: [UInt16] = []
      if Bool.random(using: &generator) { line += Array("https://a.b/".utf16) }
      for _ in 0..<length { line.append(try #require(alphabet.randomElement(using: &generator))) }
      let result = InlineParser.parse(line)
      let rendered = "\(result.text)|\(result.spans)".replacingOccurrences(
        of: "NotulaKit.", with: "")
      for byte in rendered.utf8 {
        digest = (digest ^ UInt64(byte)) &* 0x100_0000_01b3
      }
    }

    // Assert
    #expect(digest == Self.goldenDigest, "digest \(digest)")
  }

  @Test(arguments: [
    "URL followed by a run of ')'", "'_' openers then '*' closers, none matching",
  ])
  func parse_AdversarialLine_ScalesLinearly(shape: String) {
    // Arrange
    let small = Self.line(shape, units: 16_000)
    let large = Self.line(shape, units: 64_000)
    _ = InlineParser.parse(small)
    _ = InlineParser.parse(large)

    // Act
    let (smallTime, largeTime) = Self.medianPairedCPUTimes(
      first: { _ = InlineParser.parse(small) },
      second: { _ = InlineParser.parse(large) },
      samples: 9
    )

    // Assert
    #expect(
      largeTime < smallTime * 8,
      "4x input took \(largeTime / smallTime)x time (\(smallTime) s -> \(largeTime) s)")
  }

  @Test func parse_UnclosedHTMLDeclarations_ScalesLinearly() {
    // Arrange
    let small = Array(String(repeating: "<!A", count: 5_000).utf16)
    let large = Array(String(repeating: "<!A", count: 20_000).utf16)
    _ = InlineParser.parse(small)
    let result = InlineParser.parse(large)

    // Act
    let (smallTime, largeTime) = Self.medianPairedCPUTimes(
      first: { _ = InlineParser.parse(small) },
      second: { _ = InlineParser.parse(large) },
      samples: 5
    )

    // Assert
    #expect(result.text == large)
    #expect(result.spans.isEmpty)
    #expect(
      largeTime < smallTime * 8,
      "4x input took \(largeTime / smallTime)x time (\(smallTime) s -> \(largeTime) s)")
  }

  @Test(arguments: [
    "InlineParser",
    "ObsidianWikiLinkSyntax",
    "FootnoteSyntax",
    "TableSyntax",
  ])
  func scan_UnclosedDistinctBacktickRuns_ScalesLinearly(scanner: String) {
    // Arrange
    let smallText = Self.distinctBacktickRuns(count: 100)
    let largeText = Self.distinctBacktickRuns(count: 400)
    let runSmall = Self.backtickScanner(scanner, text: smallText)
    let runLarge = Self.backtickScanner(scanner, text: largeText)
    let isSmallValid = runSmall()
    let isLargeValid = runLarge()

    // Act
    let (smallTime, largeTime) = Self.medianPairedCPUTimes(
      first: { _ = runSmall() },
      second: { _ = runLarge() },
      samples: 5
    )

    // Assert
    #expect(isSmallValid)
    #expect(isLargeValid)
    #expect(
      largeTime < smallTime * 32,
      "\(scanner) 16x input took \(largeTime / smallTime)x time (\(smallTime) s -> \(largeTime) s)"
    )
  }

  static func line(_ shape: String, units: Int) -> [UInt16] {
    if shape.hasPrefix("URL") {
      return Array("https://example.com/a".utf16) + [UInt16](repeating: 0x29, count: units)
    }
    let half = units / 6
    return Array(String(repeating: "_a ", count: half).utf16)
      + Array(String(repeating: "a* ", count: half).utf16)
  }

  static func medianPairedCPUTimes(
    first: () -> Void, second: () -> Void, samples: Int
  ) -> (Double, Double) {
    var firstTimes: [Double] = []
    var secondTimes: [Double] = []
    firstTimes.reserveCapacity(samples)
    secondTimes.reserveCapacity(samples)
    for round in 0..<samples {
      if round.isMultiple(of: 2) {
        firstTimes.append(Self.measureCPUTime(first))
        secondTimes.append(Self.measureCPUTime(second))
      } else {
        secondTimes.append(Self.measureCPUTime(second))
        firstTimes.append(Self.measureCPUTime(first))
      }
    }
    return (Self.median(firstTimes), Self.median(secondTimes))
  }

  static func measureCPUTime(_ body: () -> Void) -> Double {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    body()
    let elapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
    return Double(elapsed) / 1e9
  }

  static func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    let middle = sorted.count / 2
    if sorted.count.isMultiple(of: 2) {
      return (sorted[middle - 1] + sorted[middle]) / 2
    }
    return sorted[middle]
  }

  static func distinctBacktickRuns(count: Int) -> String {
    (1...count).map { String(repeating: "`", count: $0) + "a" }.joined()
  }

  static func backtickScanner(_ scanner: String, text: String) -> () -> Bool {
    switch scanner {
    case "InlineParser":
      let units = Array(text.utf16)
      return {
        let result = InlineParser.parse(units)
        return result.text == units && result.spans.isEmpty
      }
    case "ObsidianWikiLinkSyntax":
      let input = text + " [[note]]"
      return {
        let links = ObsidianWikiLinkSyntax.scan(in: input)
        return links.count == 1 && links[0].link.target == "note"
      }
    case "FootnoteSyntax":
      let input = text + " [^1]"
      return {
        let refs = FootnoteSyntax.scanReferences(in: input)
        return refs.count == 1 && refs[0].reference.identifier == "1"
      }
    default:
      let cellUnits = Array(text.utf16)
      let input = Array((text + " | b").utf16)
      let secondCell = Array("b".utf16)
      return {
        guard let cells = TableSyntax.cells(input) else { return false }
        return cells.count == 2 && cells[0] == cellUnits && cells[1] == secondCell
      }
    }
  }
}
