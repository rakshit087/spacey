import SwiftUI
import SpaceyKit

/// Review after a scan: every category with its size, expandable to its items, each with a
/// checkbox. The total and the Clean button follow the selection live.
struct ReviewView: View {
    let orb: Namespace.ID
    @Environment(AppModel.self) private var model
    @Environment(\.reduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            // Nothing found: no "0 bytes selected of 0 bytes" header over the empty state.
            if !model.selection.categories.isEmpty {
                header
                    .padding(.horizontal, Brand.Metrics.screenPadding)
                    .padding(.top, Brand.Metrics.sectionSpacing)
                    .padding(.bottom, Brand.Metrics.stackSpacing)
            }
            if model.selection.categories.isEmpty {
                ContentUnavailableView("Nothing to clean", systemImage: "checkmark.circle",
                                       description: Text("Your Mac is already tidy."))
            } else {
                list
            }
            if let notice = model.errorMessage {
                QuietMessage(text: notice, symbol: "arrow.clockwise")
                    .padding(.bottom, Brand.Metrics.stackSpacing)
            }
            bar
        }
    }

    // MARK: Header

    private var header: some View {
        let selection = model.selection
        return HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: Brand.Metrics.tightSpacing) {
                ByteFigure(bytes: selection.selectedBytes, numberFont: Brand.Typography.total,
                           unitFont: .title3.weight(.medium))
                Text(selection.state == .all
                     ? "selected, all \(Fmt.items(selection.totalItems))"
                     : "selected of \(Fmt.bytes(selection.totalBytes)) · \(Fmt.items(selection.totalItems))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.identity)
            }
            Spacer()
            let all = selection.state == .all
            Button {
                withAnimation(Brand.Motion.spring(reduceMotion)) {
                    model.selection.selectAll(model.selection.state != .all)
                }
            } label: {
                // Filled when everything is ticked (press to untick all), outlined otherwise.
                Image(systemName: all ? "checklist.checked" : "checklist.unchecked")
                    .font(.title3)
                    .contentTransition(.identity)
                    .frame(width: Brand.Metrics.iconButton, height: Brand.Metrics.iconButton)
            }
            .buttonStyle(HoverTextButtonStyle())
            .help(all ? "Select None" : "Select All")
            .accessibilityLabel(all ? "Select None" : "Select All")
            // The hover capsule's inset hangs outside, so the text lines up with the size column.
            .padding(.trailing, -Brand.Metrics.rowPaddingH)
            .disabled(selection.categories.isEmpty)
        }
        .frame(maxWidth: Brand.Metrics.contentMaxWidth)
    }

    // MARK: List

    private var list: some View {
        let largest = model.selection.categories.map(\.bytes).max() ?? 1
        return ScrollView {
            LazyVStack(spacing: Brand.Metrics.rowSpacing) {
                ForEach(model.selection.categories) { category in
                    CategoryRow(category: category, largest: largest,
                                isExpanded: model.expanded.contains(category.id)) {
                        withAnimation(Brand.Motion.spring(reduceMotion)) {
                            if model.expanded.contains(category.id) { model.expanded.remove(category.id) } else { model.expanded.insert(category.id) }
                        }
                    }
                    if model.expanded.contains(category.id) {
                        ForEach(category.items, id: \.path) { item in
                            ItemRow(item: item, category: category)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
            }
            // Rows carry their own inset, so the list is that much wider than the header and their
            // checkboxes and sizes line up with its edges at any window width.
            .frame(maxWidth: Brand.Metrics.contentMaxWidth + 2 * Brand.Metrics.rowPaddingH)
            .padding(.horizontal, Brand.Metrics.screenPadding - Brand.Metrics.rowPaddingH)
            .padding(.bottom, Brand.Metrics.stackSpacing)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: Bottom bar

    private var bar: some View {
        let selection = model.selection
        return HStack(spacing: Brand.Metrics.barSpacing) {
            if let warnings = model.report?.warnings, !warnings.isEmpty {
                WarningsButton(warnings: warnings)
                    // Its hover inset hangs outside, so the icon lines up with the checkboxes.
                    .padding(.leading, -Brand.Metrics.rowPaddingH)
            }
            Spacer()
            let nothingFound = selection.categories.isEmpty
            Button(nothingFound ? "Done" : "Cancel") { model.cancel() }
                .secondaryAction()
                .keyboardShortcut(.cancelAction)
                .help(nothingFound ? "Back to the start (Esc)" : "Leave without cleaning (Esc)")
            Button {
                model.clean()
            } label: {
                // One width for every label it can show, so the button never grows or shrinks
                // while the size counts or the selection changes.
                ZStack {
                    Text(verbatim: "Clean 000.00 GB").hidden()
                    Text(verbatim: "Clean 000 bytes").hidden()
                    CountingBytes(bytes: selection.selectedBytes) { parts in
                        Text(selection.isEmpty || parts.number == "0" ? "Clean" : "Clean \(parts.number) \(parts.unit)")
                    }
                }
                .monospacedDigit()
            }
            .primaryAction()
            // ⌘↩ only (Clean ▸ Clean Selected), never a bare Return: every item starts ticked, so
            // one stray Return would delete the lot before it was reviewed.
            .disabled(selection.isEmpty)
            .orbGeometry(orb)
            .help("Delete the selected items (⌘↩)")
            .accessibilityHint("Deletes \(Fmt.items(selection.selectedItems)).")
        }
        .padding(.horizontal, Brand.Metrics.barPaddingH)
        .padding(.vertical, Brand.Metrics.barPaddingV)
        .background(alignment: .top) { Divider() }
    }
}

/// Quiet "n skipped" note; the details open in a popover.
private struct WarningsButton: View {
    let warnings: [String]
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            Label("\(warnings.count) skipped", systemImage: "exclamationmark.triangle")
                .foregroundStyle(Brand.warning)
        }
        .buttonStyle(HoverTextButtonStyle())
        .help("Things Spacey skipped while scanning")
        .popover(isPresented: $showing, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: Brand.Metrics.stackSpacing) {
                Text("Skipped while scanning").font(.headline)
                ForEach(warnings, id: \.self) { warning in
                    Text(warning)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .padding(Brand.Metrics.popoverPadding)
            .frame(width: Brand.Metrics.popoverWidth, alignment: .leading)
        }
    }
}

/// A category: checkbox, disclosure, icon, name and count, size bar, size.
private struct CategoryRow: View {
    let category: CleanCategory
    let largest: UInt64
    let isExpanded: Bool
    let toggleExpanded: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let state = model.selection.state(of: category)
        let selected = model.selection.selectedBytes(in: category)
        HStack(spacing: Brand.Metrics.stackSpacing) {
            Button {
                Haptics.tick()
                withAnimation(Brand.Motion.spring(reduceMotion)) { model.selection.toggle(category) }
            } label: {
                CheckBox(mark: state.mark).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select \(category.name)")
            .accessibilityValue(state.mark.accessibilityValue)
            .accessibilityAddTraits(.isToggle)

            Button(action: toggleExpanded) {
                HStack(spacing: Brand.Metrics.stackSpacing) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: Brand.Metrics.chevron, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Image(systemName: CategorySymbol.named(category.name))
                        .foregroundStyle(state == .none ? AnyShapeStyle(.tertiary) : AnyShapeStyle(theme.ink))
                        .frame(width: Brand.Metrics.iconBox)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(category.name)
                            .foregroundStyle(state == .none ? .secondary : .primary)
                        Text(countText(state))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .contentTransition(.identity)
                    }
                    Spacer(minLength: Brand.Metrics.stackSpacing)
                    SizeBar(total: category.bytes, selected: selected, largest: largest)
                    Text(Fmt.bytes(selected))
                        .font(Brand.Typography.size)
                        .foregroundStyle(state == .none ? .tertiary : .primary)
                        .contentTransition(.identity)
                        .frame(width: Brand.Metrics.sizeColumn, alignment: .trailing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDimButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(category.name), \(Fmt.bytes(selected)) of \(Fmt.bytes(category.bytes)), \(Fmt.items(category.items.count))")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Hides its items" : "Shows its items")
        }
        .padding(.horizontal, Brand.Metrics.rowPaddingH)
        .frame(height: Brand.Metrics.rowHeight)
        .background { RowFill(isHovering: hovering) }
        .onHover { hovering = $0 }
        .animation(Brand.Motion.quick(reduceMotion), value: hovering)
    }

    private func countText(_ state: ReviewSelection.State) -> String {
        let total = category.items.count
        if state == .all { return Fmt.items(total) }
        return "\(model.selection.selectedItems(in: category)) of \(Fmt.items(total))"
    }
}

/// One item: checkbox, name over its folder, Show in Finder on hover, size.
private struct ItemRow: View {
    let item: CleanItem
    let category: CleanCategory
    @Environment(AppModel.self) private var model
    @Environment(\.reduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let selected = model.selection.isSelected(item)
        HStack(spacing: Brand.Metrics.stackSpacing) {
            Button {
                Haptics.tick()
                withAnimation(Brand.Motion.spring(reduceMotion)) { model.selection.toggle(item, in: category) }
            } label: {
                HStack(spacing: Brand.Metrics.stackSpacing) {
                    CheckBox(mark: selected ? .on : .off)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Fmt.name(ofPath: item.path))
                            .font(Brand.Typography.path)
                            .foregroundStyle(selected ? .primary : .secondary)
                        Text(Fmt.path((item.path as NSString).deletingLastPathComponent))
                            .font(Brand.Typography.pathDetail)
                            .foregroundStyle(.tertiary)
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    Spacer(minLength: Brand.Metrics.stackSpacing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(Fmt.path(item.path)), \(Fmt.bytes(item.bytes))")
            .accessibilityValue(selected ? "Selected" : "Not selected")
            .accessibilityAddTraits(.isToggle)

            Button {
                Finder.reveal(item.path)
            } label: {
                Image(systemName: "arrow.up.forward.square")
            }
            .buttonStyle(PressDimButtonStyle())
            .foregroundStyle(.secondary)
            .opacity(hovering ? 1 : 0)
            .help("Show in Finder")
            .accessibilityLabel("Show \(Fmt.name(ofPath: item.path)) in Finder")

            Text(Fmt.bytes(item.bytes))
                .font(Brand.Typography.sizeSmall)
                .foregroundStyle(selected ? .secondary : .tertiary)
                .frame(width: Brand.Metrics.sizeColumn, alignment: .trailing)
        }
        .padding(.leading, Brand.Metrics.itemIndent)
        .padding(.trailing, Brand.Metrics.rowPaddingH)
        .frame(height: Brand.Metrics.itemRowHeight)
        .background { RowFill(isHovering: hovering) }
        .onHover { hovering = $0 }
        .animation(Brand.Motion.quick(reduceMotion), value: hovering)
        .contextMenu {
            Button("Show in Finder") { Finder.reveal(item.path) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.path, forType: .string)
            }
        }
    }
}

/// Category size against the largest category; the selected part is drawn in the accent.
private struct SizeBar: View {
    let total: UInt64
    let selected: UInt64
    let largest: UInt64
    @Environment(\.theme) private var theme

    var body: some View {
        let width = Brand.Metrics.barWidth
        let whole = largest > 0 ? width * CGFloat(Double(total) / Double(largest)) : 0
        let part = largest > 0 ? width * CGFloat(Double(selected) / Double(largest)) : 0
        ZStack(alignment: .leading) {
            Capsule().fill(Brand.track).frame(width: width)
            Capsule().fill(Color.primary.opacity(Brand.Opacity.ringTrack)).frame(width: max(whole, Brand.Metrics.barHeight))
            Capsule().fill(theme.ink.opacity(Brand.Opacity.barFill)).frame(width: part > 0 ? max(part, Brand.Metrics.barHeight) : 0)
        }
        .frame(width: width, height: Brand.Metrics.barHeight)
        .accessibilityHidden(true)
    }
}

extension ReviewSelection.State {
    var mark: CheckBox.Mark {
        switch self {
        case .all: .on
        case .some: .mixed
        case .none: .off
        }
    }
}
