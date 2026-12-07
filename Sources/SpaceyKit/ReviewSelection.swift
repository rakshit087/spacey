import Foundation

/// What the user keeps selected while reviewing a scan. Everything starts selected; the
/// user unticks items or whole categories. `excludedPaths` is what `CleanerBackend.clean`
/// takes.
public struct ReviewSelection: Equatable, Sendable {
    /// A category's checkbox.
    public enum State: Equatable, Sendable { case all, some, none }

    public private(set) var categories: [CleanCategory]
    public private(set) var excludedPaths: Set<String> = []
    /// Bytes excluded per category id, kept in step with `excludedPaths`.
    private var excludedBytes: [String: UInt64] = [:]
    private var excludedCounts: [String: Int] = [:]

    public init(categories: [CleanCategory]) {
        self.categories = categories
    }

    public var totalBytes: UInt64 { categories.reduce(0) { $0 + $1.bytes } }
    public var totalItems: Int { categories.reduce(0) { $0 + $1.items.count } }
    public var selectedBytes: UInt64 { categories.reduce(0) { $0 + selectedBytes(in: $1) } }
    public var selectedItems: Int { totalItems - excludedPaths.count }
    public var isEmpty: Bool { selectedItems == 0 }

    public func selectedBytes(in category: CleanCategory) -> UInt64 {
        let excluded = excludedBytes[category.id, default: 0]
        return category.bytes > excluded ? category.bytes - excluded : 0
    }

    public func selectedItems(in category: CleanCategory) -> Int {
        category.items.count - excludedCounts[category.id, default: 0]
    }

    public func state(of category: CleanCategory) -> State {
        let excluded = excludedCounts[category.id, default: 0]
        if excluded == 0 { return category.items.isEmpty ? .none : .all }
        return excluded >= category.items.count ? .none : .some
    }

    /// Overall state, for a select all / none control.
    public var state: State {
        if excludedPaths.isEmpty { return totalItems == 0 ? .none : .all }
        return excludedPaths.count >= totalItems ? .none : .some
    }

    public func isSelected(_ item: CleanItem) -> Bool { !excludedPaths.contains(item.path) }

    public mutating func toggle(_ item: CleanItem, in category: CleanCategory) {
        set(item, in: category, selected: !isSelected(item))
    }

    public mutating func set(_ item: CleanItem, in category: CleanCategory, selected: Bool) {
        if selected {
            guard excludedPaths.remove(item.path) != nil else { return }
            excludedBytes[category.id, default: 0] -= min(item.bytes, excludedBytes[category.id, default: 0])
            excludedCounts[category.id, default: 0] -= 1
        } else {
            guard excludedPaths.insert(item.path).inserted else { return }
            excludedBytes[category.id, default: 0] += item.bytes
            excludedCounts[category.id, default: 0] += 1
        }
    }

    /// Ticks or unticks every item in `category`. A mixed category becomes fully selected.
    public mutating func toggle(_ category: CleanCategory) {
        set(category, selected: state(of: category) != .all)
    }

    public mutating func set(_ category: CleanCategory, selected: Bool) {
        for item in category.items { set(item, in: category, selected: selected) }
    }

    public mutating func selectAll(_ selected: Bool) {
        for category in categories { set(category, selected: selected) }
    }
}
