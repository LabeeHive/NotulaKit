import CoreGraphics

struct HeightIndex {
  private static let maxHeight: CGFloat = 1_000_000_000

  private(set) var heights: [CGFloat] = []
  private var tree: [CGFloat] = [0]

  var count: Int { heights.count }
  var total: CGFloat { prefix(heights.count) }

  mutating func rebuild(_ values: [CGFloat]) {
    let sanitized = values.map(Self.sanitizedHeight)
    heights = sanitized
    tree = [CGFloat](repeating: 0, count: sanitized.count + 1)
    for index in 0..<sanitized.count {
      let node = index + 1
      tree[node] += sanitized[index]
      let parent = node + (node & -node)
      if parent < tree.count { tree[parent] += tree[node] }
    }
  }

  @discardableResult
  mutating func set(_ index: Int, _ value: CGFloat) -> Bool {
    let sanitized = Self.sanitizedHeight(value)
    let delta = sanitized - heights[index]
    guard delta != 0 else { return false }
    heights[index] = sanitized
    var node = index + 1
    while node < tree.count {
      tree[node] += delta
      node += node & -node
    }
    return true
  }

  func prefix(_ count: Int) -> CGFloat {
    var sum: CGFloat = 0
    var node = min(count, heights.count)
    while node > 0 {
      sum += tree[node]
      node -= node & -node
    }
    return sum
  }

  func index(atOffset offset: CGFloat) -> Int {
    guard !heights.isEmpty else { return 0 }
    if offset.isInfinite, offset > 0 { return heights.count - 1 }
    let sanitizedOffset = offset.isFinite ? max(0, offset) : 0
    var position = 0
    var remaining = sanitizedOffset
    var step = 1
    while step * 2 < tree.count { step *= 2 }
    while step > 0 {
      let next = position + step
      if next < tree.count, tree[next] <= remaining {
        position = next
        remaining -= tree[next]
      }
      step /= 2
    }
    return min(position, heights.count - 1)
  }

  private static func sanitizedHeight(_ value: CGFloat) -> CGFloat {
    guard value.isFinite, value > 0 else { return 0 }
    return min(value, maxHeight)
  }
}
