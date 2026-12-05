import QuartzCore
import UIKit

@MainActor
final class FrameProbe: NSObject {
  private let label: UILabel
  private let isActive: () -> Bool
  private var link: CADisplayLink?
  private var previous: CFTimeInterval = 0
  private var intervals: [Double] = []
  private var nominal: Double = 0

  init(label: UILabel, isActive: @escaping () -> Bool) {
    self.label = label
    self.isActive = isActive
    super.init()
  }

  func start() {
    let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
    link.add(to: .main, forMode: .common)
    self.link = link
  }

  @objc private func tick(_ link: CADisplayLink) {
    guard isActive() else {
      previous = 0
      return
    }
    nominal = (link.targetTimestamp - link.timestamp) * 1000
    if previous > 0 {
      intervals.append((link.timestamp - previous) * 1000)
    }
    previous = link.timestamp
    publish()
  }

  private func publish() {
    guard nominal > 0 else { return }
    let late = intervals.filter { $0 > nominal * 1.5 }
    let sorted = intervals.sorted()
    let worst = sorted.last ?? 0
    let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    label.accessibilityValue = String(
      format: "frames %d late %d nominal %.2f median %.2f worst %.2f", intervals.count, late.count,
      nominal, median, worst)
  }
}
