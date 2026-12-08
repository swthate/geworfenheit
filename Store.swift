import Combine
import Foundation

enum Area: String, Codable, CaseIterable, Identifiable {
    case work, house, me, soren

    var id: Self { self }

    var label: String {
        switch self {
        case .work: "Work"
        case .house: "House"
        case .me: "Me"
        case .soren: "Søren"
        }
    }
}

struct Entry: Codable, Identifiable, Equatable {
    let id: UUID
    var text: String
    var area: Area
}

@MainActor
final class Journal: ObservableObject {
    static let shared = Journal(fileURL: URL.applicationSupportDirectory
        .appending(path: "Geworfenheit/Journal.json"))

    @Published private(set) var longing = ""
    @Published private(set) var items: [Entry] = []
    private(set) var loadWarning: String?
    let fileURL: URL

    private struct Contents: Codable {
        var longing: String
        var items: [Entry]
    }

    private enum StoreError: LocalizedError {
        case emptyEntry, missingEntry, repeatedIdentifier, unavailable(String)

        var errorDescription: String? {
            switch self {
            case .emptyEntry: "Write something to keep."
            case .missingEntry: "This entry no longer exists."
            case .repeatedIdentifier: "Two entries share an identifier."
            case .unavailable(let reason): reason
            }
        }
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
        do {
            let contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: fileURL))
            guard Set(contents.items.map(\.id)).count == contents.items.count else {
                throw StoreError.repeatedIdentifier
            }
            longing = contents.longing
            items = contents.items
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // First launch. Create the file when the first edit is saved.
        } catch {
            loadWarning = "Couldn’t read the journal. Your file is preserved at \(fileURL.path). Restore it and reopen Geworfenheit to resume editing."
        }
    }

    func setLonging(_ value: String) throws {
        try commit(Contents(longing: value.trimmingCharacters(in: .whitespacesAndNewlines), items: items))
    }

    func save(_ text: String, area: Area, id: UUID? = nil) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw StoreError.emptyEntry }
        var updated = items
        if let id {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { throw StoreError.missingEntry }
            updated[index] = Entry(id: id, text: trimmed, area: area)
        } else {
            updated.insert(Entry(id: UUID(), text: trimmed, area: area), at: 0)
        }
        try commit(Contents(longing: longing, items: updated))
    }

    func remove(_ id: UUID) throws {
        var updated = items
        guard let index = updated.firstIndex(where: { $0.id == id }) else { throw StoreError.missingEntry }
        updated.remove(at: index)
        try commit(Contents(longing: longing, items: updated))
    }

    private func commit(_ contents: Contents) throws {
        if let loadWarning { throw StoreError.unavailable(loadWarning) }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(contents)
        try data.write(to: fileURL, options: .atomic)
        if longing != contents.longing { longing = contents.longing }
        if items != contents.items { items = contents.items }
    }
}
