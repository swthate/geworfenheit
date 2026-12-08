import Combine
import Foundation

struct MacSearchResult: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let title: String
    let detail: String
    let isApp: Bool
}

private actor InstalledApps {
    static let shared = InstalledApps()
    private var cache: [MacSearchResult] = []
    private var scannedAt = Date.distantPast

    func matches(_ query: String) -> [MacSearchResult] {
        if Date().timeIntervalSince(scannedAt) > 90 {
            let files = FileManager.default
            let roots = files.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask, .systemDomainMask])
            var visited = Set<URL>()
            var apps: [MacSearchResult] = []
            for root in roots {
                for folder in [root, root.appendingPathComponent("Utilities")] {
                    let urls = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                               options: .skipsHiddenFiles)) ?? []
                    for url in urls where url.pathExtension.lowercased() == "app" && visited.insert(url).inserted {
                        apps.append(MacSearchResult(url: url, title: url.deletingPathExtension().lastPathComponent,
                                                    detail: "Application", isApp: true))
                    }
                }
            }
            cache = apps
            scannedAt = Date()
        }
        let matches = cache.filter { $0.title.localizedStandardContains(query) }.sorted {
            let leftPrefix = $0.title.lowercased().hasPrefix(query.lowercased())
            let rightPrefix = $1.title.lowercased().hasPrefix(query.lowercased())
            if leftPrefix != rightPrefix { return leftPrefix }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        return Array(matches.prefix(8))
    }
}

@MainActor
final class MacSearch: NSObject, ObservableObject {
    @Published private(set) var results: [MacSearchResult] = []
    @Published private(set) var isSearching = false
    private var searchTask: Task<Void, Never>?
    private var metadata: NSMetadataQuery?
    private var apps: [MacSearchResult] = []
    private var files: [MacSearchResult] = []
    private var text = ""

    func update(_ query: String) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term != text else { return }
        text = term
        searchTask?.cancel()
        if let metadata {
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: metadata)
            metadata.stop()
            self.metadata = nil
        }
        apps = []
        files = []
        results = []
        isSearching = !term.isEmpty
        guard !term.isEmpty else { return }

        searchTask = Task { [weak self] in
            let found = await InstalledApps.shared.matches(term)
            guard !Task.isCancelled, let self, self.text == term else { return }
            self.apps = found
            self.results = found
            guard term.count >= 2 else { self.isSearching = false; return }
            do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
            self.findFiles(term)
            guard let current = self.metadata else { return }
            // Use partial results if Spotlight takes a long time to finish gathering.
            do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
            if self.metadata === current { self.collect(current) }
        }
    }

    private func findFiles(_ term: String) {
        let query = NSMetadataQuery()
        let literal = term.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "*", with: "\\*").replacingOccurrences(of: "?", with: "\\?")
        query.predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*" + literal + "*")
        query.searchScopes = [NSMetadataQueryUserHomeScope, "/Applications", "/System/Applications"]
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        query.operationQueue = .main
        NotificationCenter.default.addObserver(self, selector: #selector(finished(_:)),
                                               name: .NSMetadataQueryDidFinishGathering, object: query)
        metadata = query
        if !query.start() {
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: query)
            metadata = nil
            isSearching = false
        }
    }

    @objc private func finished(_ notification: Notification) {
        guard let query = notification.object as? NSMetadataQuery, query === metadata else { return }
        collect(query)
    }

    private func collect(_ query: NSMetadataQuery) {
        NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: query)
        query.stop()
        metadata = nil
        var seen = Set(apps.map(\.url))
        for index in 0..<min(96, query.resultCount) {
            guard let item = query.result(at: index) as? NSMetadataItem else { continue }
            let itemURL = item.value(forAttribute: NSMetadataItemURLKey) as? URL
            let path = item.value(forAttribute: NSMetadataItemPathKey) as? String
            guard let url = itemURL ?? path.map({ URL(fileURLWithPath: $0) }),
                  url.isFileURL, !url.pathComponents.contains(where: { $0.hasPrefix(".") || $0 == "Library" }),
                  !url.pathComponents.dropLast().contains(where: { $0.hasSuffix(".app") }),
                  seen.insert(url).inserted else { continue }
            let isApp = url.pathExtension.lowercased() == "app"
            let title = isApp ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
            let directory = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
            files.append(MacSearchResult(url: url, title: title, detail: isApp ? "Application" : directory,
                                         isApp: isApp))
            if files.count == 12 { break }
        }
        results = apps + files
        isSearching = false
    }
}
