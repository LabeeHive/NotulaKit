struct LengthIndex {
  private(set) var lengths: [Int] = []
  private var tree: [Int] = [0]

  var count: Int { lengths.count }

  mutating func rebuild(_ values: [Int]) {
    lengths = values
    tree = [Int](repeating: 0, count: values.count + 1)
    for index in 0..<values.count {
      let node = index + 1
      tree[node] += values[index]
      let parent = node + (node & -node)
      if parent < tree.count { tree[parent] += tree[node] }
    }
  }

  mutating func set(_ index: Int, _ value: Int) {
    let delta = value - lengths[index]
    guard delta != 0 else { return }
    lengths[index] = value
    var node = index + 1
    while node < tree.count {
      tree[node] += delta
      node += node & -node
    }
  }

  func prefix(_ count: Int) -> Int {
    var sum = 0
    var node = min(count, lengths.count)
    while node > 0 {
      sum += tree[node]
      node -= node & -node
    }
    return sum
  }

  func index(atOffset offset: Int) -> Int {
    guard !lengths.isEmpty else { return 0 }
    var position = 0
    var remaining = offset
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
    return min(position, lengths.count - 1)
  }
}
