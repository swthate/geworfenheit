import AppKit
import Carbon
import SwiftUI

private extension Area {
    var symbol: String {
        switch self {
        case .work: "briefcase"
        case .house: "house"
        case .me: "leaf"
        case .soren: "sun.max"
        }
    }
}

@MainActor
struct DashboardView: View {
    var onDismiss: () -> Void
    @ObservedObject var journal: Journal = .shared
    @StateObject private var mac = MacSearch()
    @Environment(\.accessibilityReduceTransparency) private var solid
    @State private var query = ""
    @State private var showingAll = false
    @State private var selection: String?
    @State private var pendingOpen: String?
    @State private var editing: Editor?
    @State private var draft = ""
    @State private var area = Area.me
    @State private var error = ""
    @State private var confirmRemoval = false
    private enum Stop: Hashable {
        case query, capture, longing, overview, results, empty
        case back, draft, area, remove, cancel, save
    }
    @FocusState private var focus: Stop?

    private enum Editor: Equatable { case longing, entry(UUID?) }
    private enum Choice: Identifiable {
        case entry(Entry), mac(MacSearchResult)
        var id: String {
            switch self {
            case .entry(let entry): entry.id.uuidString
            case .mac(let result): result.url.path
            }
        }
    }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var choices: [Choice] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = journal.items.filter {
            !searching || $0.text.localizedCaseInsensitiveContains(term) || $0.area.label.localizedCaseInsensitiveContains(term)
        }
        if !searching && !showingAll {
            return Area.allCases.compactMap { area in entries.first { $0.area == area }.map(Choice.entry) }
        }
        return entries.map(Choice.entry) + (searching ? mac.results.map(Choice.mac) : [])
    }

    var body: some View {
        VStack(spacing: 0) {
            if let editing {
                editor(editing)
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass").font(.system(size: 21, weight: .light))
                        .foregroundStyle(.secondary)
                    QueryField(value: Binding(get: { query }, set: { text in changeQuery(text) }),
                               move: move, submit: activateSelected, close: onDismiss)
                        .focused($focus, equals: .query)
                    Button { begin(.entry(nil), text: query) } label: {
                        Image(systemName: "square.and.pencil").font(.system(size: 17))
                    }
                    .buttonStyle(.plain).help("Capture a thought (⌘N)").accessibilityLabel("Capture a thought")
                    .keyboardShortcut("n", modifiers: .command)
                    .focusable(true, interactions: .edit).focused($focus, equals: .capture)
                }
                .padding(.horizontal, 24).frame(height: 63)
                Divider()
                if !searching {
                    Button { begin(.longing, text: journal.longing) } label: {
                      VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 7) {
                            Image(systemName: "horizon").foregroundStyle(.tint)
                            Text("Sehnsucht").font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Image(systemName: "pencil").foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        Text(journal.longing.isEmpty ? "What are you reaching toward?" : journal.longing)
                                .font(.system(size: 28, weight: .regular, design: .serif))
                                .lineLimit(3).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                      }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Edit Sehnsucht")
                    .focusable(true, interactions: .edit).focused($focus, equals: .longing)
                    .padding(.horizontal, 25).padding(.vertical, 21)
                }
                HStack {
                    Text(searching ? "Search results" : (showingAll ? "All thoughts" : "In view")).font(.subheadline.weight(.semibold))
                    Spacer()
                    if !searching && !journal.items.isEmpty {
                        Button(showingAll ? "Overview" : "All thoughts (\(journal.items.count))") {
                            showingAll.toggle()
                            selection = nil
                        }.buttonStyle(.link).font(.caption)
                            .focusable(true, interactions: .edit).focused($focus, equals: .overview)
                    }
                }.foregroundStyle(.secondary).padding(.horizontal, 25).padding(.top, 10)
                let rows = choices
                if rows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if searching { Text(mac.isSearching ? "Searching…" : "No matches").foregroundStyle(.secondary) }
                        Button(searching ? "Keep “\(query)”…" : "Add your first thought…") {
                            begin(.entry(nil), text: query)
                        }.buttonStyle(.link).lineLimit(1)
                            .focusable(true, interactions: .edit).focused($focus, equals: .empty)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 25).padding(.vertical, 14)
                    Spacer()
                } else {
                    ScrollViewReader { scroll in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(rows) { choice in
                                    row(choice, selected: (selection ?? (searching ? rows.first?.id : nil)) == choice.id)
                                        .id(choice.id)
                                }
                            }.padding(.horizontal, 12).padding(.vertical, 7)
                        }.focusable(true, interactions: .edit).focused($focus, equals: .results)
                        .onChange(of: selection) { _, id in
                            if let id { scroll.scrollTo(id) }
                        }
                    }
                }
                Divider()
                HStack {
                    Label("Capture", systemImage: "square.and.pencil")
                    Text("⌘N")
                    Spacer()
                    Text("↑↓  Select     ↩  Open     esc  Close")
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 23).frame(height: 32)
            }
            if let message = journal.loadWarning ?? (error.isEmpty ? nil : error) {
                Text(message).font(.callout).foregroundStyle(.primary).padding(10)
                    .frame(maxWidth: .infinity).background(Color.orange.opacity(0.16))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if solid { Color(nsColor: .windowBackgroundColor) } }
        .onChange(of: mac.results) { _, _ in
            if pendingOpen == query && editing == nil, let first = choices.first {
                pendingOpen = nil
                activate(first)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("GeworfenheitWillOpen"))) { _ in
            if editing != nil { focus = .draft }
        }
        .onReceive(NotificationCenter.default.publisher(for: PanelKey.notification)) { note in
            if let key = note.object as? PanelKey { handle(key) }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("GeworfenheitDidHide"))) { _ in
            changeQuery("")
            showingAll = false; confirmRemoval = false
        }
    }

    private func row(_ choice: Choice, selected: Bool) -> some View {
        let values: (String, String, String)
        switch choice {
        case .entry(let entry): values = (entry.area.symbol, entry.text, entry.area.label)
        case .mac(let result): values = (result.isApp ? "app" : "doc", result.title, result.detail)
        }
        return Button { activate(choice) } label: {
            HStack(spacing: 12) {
                Image(systemName: values.0).frame(width: 21).foregroundStyle(.secondary)
                Text(values.1).lineLimit(1)
                Spacer(minLength: 12)
                Text(values.2).font(.caption).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary).frame(maxWidth: 145, alignment: .trailing)
            }
            .padding(.horizontal, 13).frame(height: 37)
            .background(selected ? Color.accentColor.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func move(_ direction: Int) {
        pendingOpen = nil
        let rows = choices
        guard !rows.isEmpty else { return }
        let index = rows.firstIndex { $0.id == selection } ?? (searching ? 0 : -1)
        selection = rows[min(max(0, index + direction), rows.count - 1)].id
    }

    private func activateSelected() {
        let rows = choices
        if let selected = rows.first(where: { $0.id == selection }) ?? (searching ? rows.first : nil) { activate(selected) }
        else if searching && mac.isSearching { pendingOpen = query }
    }

    private func changeQuery(_ text: String) {
        pendingOpen = nil
        selection = nil
        query = text
        mac.update(text)
    }

    private func activate(_ choice: Choice) {
        switch choice {
        case .entry(let entry): begin(.entry(entry.id), text: entry.text, selectedArea: entry.area)
        case .mac(let result):
            onDismiss()
            if !NSWorkspace.shared.open(result.url) {
                let alert = NSAlert()
                alert.messageText = "Couldn’t open \(result.title)"
                alert.informativeText = "The item may have moved since Spotlight indexed it."
                alert.runModal()
            }
        }
    }

    private func begin(_ mode: Editor, text: String, selectedArea: Area = .me) {
        pendingOpen = nil
        editing = mode; draft = text; area = selectedArea; error = ""; confirmRemoval = false
    }

    private var canSave: Bool {
        editing == .longing || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var stops: [Stop] {
        if let editing {
            var order: [Stop] = [.back, .draft]
            if case .entry(let id) = editing {
                order.append(.area)
                if id != nil { order.append(.remove) }
            }
            order.append(.cancel)
            if canSave { order.append(.save) }
            return order
        }
        var order: [Stop] = [.query, .capture]
        if !searching {
            order.append(.longing)
            if !journal.items.isEmpty { order.append(.overview) }
        }
        order.append(choices.isEmpty ? .empty : .results)
        return order
    }

    private func setFocus(_ next: Stop) {
        focus = next
        if next == .query, let window = NSApp.keyWindow, let field = window.contentView?.viewWithTag(9231) {
            window.makeFirstResponder(field)
        }
        if next == .results && selection == nil { selection = choices.first?.id }
    }

    private func handle(_ key: PanelKey) {
        let current = focus ?? (editing == nil ? .query : .draft)
        switch Int(key.code) {
        case kVK_Tab:
            let order = stops
            let index = order.firstIndex(of: current) ?? 0
            setFocus(order[(index + (key.backwards ? order.count - 1 : 1)) % order.count])
        case kVK_LeftArrow, kVK_RightArrow:
            let step = Int(key.code) == kVK_LeftArrow ? -1 : 1
            if current == .area, let index = Area.allCases.firstIndex(of: area) {
                area = Area.allCases[min(max(0, index + step), Area.allCases.count - 1)]
            } else if current == .capture && step < 0 {
                setFocus(.query)
            } else {
                let actions = stops.filter { [.remove, .cancel, .save].contains($0) }
                guard let index = actions.firstIndex(of: current) else { return }
                setFocus(actions[min(max(0, index + step), actions.count - 1)])
            }
        case kVK_UpArrow, kVK_DownArrow:
            guard current == .results else { return }
            move(Int(key.code) == kVK_UpArrow ? -1 : 1)
        case kVK_Return, kVK_Space:
            switch current {
            case .capture, .empty: begin(.entry(nil), text: query)
            case .longing: begin(.longing, text: journal.longing)
            case .overview: showingAll.toggle(); selection = nil
            case .results: activateSelected()
            case .back, .cancel: editing = nil
            case .save: if let editing, canSave { save(editing) }
            case .remove: if case .entry(let id?) = editing { remove(id) }
            default: return
            }
        default: return
        }
        key.handled = true
    }

    private func save(_ mode: Editor) {
        commit {
            switch mode {
            case .longing: try journal.setLonging(draft)
            case .entry(let id): try journal.save(draft, area: area, id: id)
            }
        }
    }

    private func remove(_ id: UUID) {
        if confirmRemoval { commit { try journal.remove(id) } }
        else { confirmRemoval = true }
    }

    private func editor(_ mode: Editor) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Button { editing = nil } label: { Image(systemName: "chevron.backward") }
                    .help("Back").accessibilityLabel("Back")
                    .focusable(true, interactions: .edit).focused($focus, equals: .back)
                Text(mode == .longing ? "Sehnsucht" : (mode == .entry(nil) ? "Capture a thought" : "Edit thought"))
                    .font(.headline)
                Spacer()
            }
            TextField(mode == .longing ? "What are you reaching toward?" : "What do you want to keep in view?",
                      text: $draft, axis: .vertical)
                .font(.system(size: 24, design: .serif)).textFieldStyle(.plain)
                .lineLimit(2...6).focused($focus, equals: .draft)
            if case .entry = mode {
                Picker("Area", selection: $area) {
                    ForEach(Area.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented)
                    .focusable(true, interactions: .edit).focused($focus, equals: .area)
                    .help("Use the left and right arrows to choose an area")
            }
            Spacer()
            HStack {
                if case .entry(let id?) = mode {
                    Button(confirmRemoval ? "Confirm removal" : "Remove…") {
                        remove(id)
                    }.focusable(true, interactions: .edit).focused($focus, equals: .remove)
                }
                Spacer()
                Button("Cancel") { editing = nil }
                    .focusable(true, interactions: .edit).focused($focus, equals: .cancel)
                Button("Save") { save(mode) }
                    .buttonStyle(.borderedProminent).keyboardShortcut("s")
                    .focusable(true, interactions: .edit).focused($focus, equals: .save).disabled(!canSave)
            }
        }.padding(25).onAppear { focus = .draft }
    }

    private func commit(_ action: () throws -> Void) {
        do { try action(); editing = nil; changeQuery(""); error = "" }
        catch { self.error = error.localizedDescription }
    }
}

// Keep native text editing, including input methods and standard Mac editing keys.
private struct QueryField: NSViewRepresentable {
    @Binding var value: String
    var move: (Int) -> Void
    var submit: () -> Void
    var close: () -> Void

    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.initialFirstResponder = self
            if window?.isKeyWindow == true { window?.makeFirstResponder(self) }
        }
    }
    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.tag = 9231
        field.identifier = .init("GeworfenheitQuery")
        field.placeholderString = "Search your Mac and thoughts"
        field.setAccessibilityLabel("Search your Mac and thoughts")
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = .systemFont(ofSize: 21, weight: .regular)
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != value { field.stringValue = value }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: QueryField
        init(_ parent: QueryField) { self.parent = parent }
        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { parent.value = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.moveDown(_:)): parent.move(1)
            case #selector(NSResponder.moveUp(_:)): parent.move(-1)
            case #selector(NSResponder.insertNewline(_:)): parent.submit()
            case #selector(NSResponder.cancelOperation(_:)): parent.close()
            default: return false
            }
            return true
        }
    }
}
