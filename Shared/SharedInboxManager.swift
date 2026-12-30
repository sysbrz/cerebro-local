import Foundation

public nonisolated struct SharedInboxItem: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let createdAt: Date
    public let audioFileName: String?
    public let originalFileName: String?
    public let sharedText: String?
    public let source: String

    public init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        audioFileName: String? = nil,
        originalFileName: String? = nil,
        sharedText: String? = nil,
        source: String = "whatsapp"
    ) {
        self.id = id
        self.createdAt = createdAt
        self.audioFileName = audioFileName
        self.originalFileName = originalFileName
        self.sharedText = sharedText
        self.source = source
    }
}

public nonisolated struct SharedInboxManager: Sendable {
    private let inboxDirectory: URL

    public init(inboxDirectory: URL = AppConstants.sharedInboxDirectory) {
        self.inboxDirectory = inboxDirectory
    }

    @discardableResult
    public func enqueueAudio(
        from sourceURL: URL,
        originalName: String? = nil,
        source: String = "whatsapp"
    ) throws -> SharedInboxItem {
        try FileManager.default.createDirectory(at: inboxDirectory, withIntermediateDirectories: true)

        let id = UUID()
        let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension.lowercased()
        let storedFileName = "\(id.uuidString).\(ext)"
        let destinationURL = inboxDirectory.appendingPathComponent(storedFileName)

        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)

        let item = SharedInboxItem(
            id: id,
            createdAt: .now,
            audioFileName: storedFileName,
            originalFileName: originalName ?? sourceURL.lastPathComponent,
            sharedText: nil,
            source: source
        )
        try writeManifest(item)
        return item
    }

    @discardableResult
    public func enqueueText(_ text: String, source: String = "whatsapp") throws -> SharedInboxItem {
        try FileManager.default.createDirectory(at: inboxDirectory, withIntermediateDirectories: true)
        let item = SharedInboxItem(
            id: UUID(),
            createdAt: .now,
            audioFileName: nil,
            originalFileName: nil,
            sharedText: text,
            source: source
        )
        try writeManifest(item)
        return item
    }

    public func pendingItems() -> [SharedInboxItem] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: inboxDirectory,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        return urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { url -> SharedInboxItem? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(SharedInboxItem.self, from: data)
            }
            .sorted { $0.createdAt < $1.createdAt }
    }

    public func inboxAudioURL(for item: SharedInboxItem) -> URL? {
        guard let name = item.audioFileName else { return nil }
        return inboxDirectory.appendingPathComponent(name)
    }

    public func markConsumed(_ item: SharedInboxItem) {
        let manifestURL = manifestURL(for: item.id)
        try? FileManager.default.removeItem(at: manifestURL)
        if let audioName = item.audioFileName {
            let audioURL = inboxDirectory.appendingPathComponent(audioName)
            try? FileManager.default.removeItem(at: audioURL)
        }
    }

    private func manifestURL(for id: UUID) -> URL {
        inboxDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    private func writeManifest(_ item: SharedInboxItem) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(item)
        try data.write(to: manifestURL(for: item.id), options: .atomic)
    }
}

public nonisolated struct WidgetSnapshot: Codable, Sendable, Equatable {
    public let updatedAt: Date
    public let totalNotes: Int
    public let pendingTasksCount: Int
    public let upcomingEventsCount: Int
    public let latestNoteTitle: String?
    public let latestNoteSummary: String?
    public let nextTaskTitle: String?

    public init(
        updatedAt: Date = .now,
        totalNotes: Int = 0,
        pendingTasksCount: Int = 0,
        upcomingEventsCount: Int = 0,
        latestNoteTitle: String? = nil,
        latestNoteSummary: String? = nil,
        nextTaskTitle: String? = nil
    ) {
        self.updatedAt = updatedAt
        self.totalNotes = totalNotes
        self.pendingTasksCount = pendingTasksCount
        self.upcomingEventsCount = upcomingEventsCount
        self.latestNoteTitle = latestNoteTitle
        self.latestNoteSummary = latestNoteSummary
        self.nextTaskTitle = nextTaskTitle
    }

    public static let placeholder = WidgetSnapshot(
        updatedAt: .now,
        totalNotes: 4,
        pendingTasksCount: 3,
        upcomingEventsCount: 2,
        latestNoteTitle: "Áudio da Ana — Projeto Q2",
        latestNoteSummary: "Enviar proposta revisada até quinta e alinhar orçamento.",
        nextTaskTitle: "Enviar proposta revisada para Ana"
    )
}

public nonisolated enum WidgetSnapshotStore {
    public static func save(_ snapshot: WidgetSnapshot, defaults: UserDefaults = AppConstants.sharedDefaults) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            defaults.set(data, forKey: AppConstants.widgetSnapshotKey)
        }
    }

    public static func load(defaults: UserDefaults = AppConstants.sharedDefaults) -> WidgetSnapshot {
        guard let data = defaults.data(forKey: AppConstants.widgetSnapshotKey) else {
            return WidgetSnapshot()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(WidgetSnapshot.self, from: data)) ?? WidgetSnapshot()
    }
}
