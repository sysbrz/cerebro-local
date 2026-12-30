import Foundation

public nonisolated enum AppConstants {
    public static let appGroupIdentifier = "group.WFP.AppleApp"
    public static let urlScheme = "cerebrolocal"
    public static let pendingRecordActionKey = "cerebrolocal.pendingRecordSource"
    public static let widgetSnapshotKey = "cerebrolocal.widgetSnapshot"
    public static let autoSyncCalendarKey = "cerebrolocal.autoSyncCalendar"
    public static let preferredLocaleIdentifier = "pt-BR"

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    public static func setPendingRecordSource(_ source: String) {
        sharedDefaults.set(source, forKey: pendingRecordActionKey)
    }

    public static var sharedContainerURL: URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) {
            return groupURL
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    public static var audioStorageDirectory: URL {
        let dir = sharedContainerURL.appendingPathComponent("AudioNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var sharedInboxDirectory: URL {
        let dir = sharedContainerURL.appendingPathComponent("SharedInbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func audioFileURL(for fileName: String) -> URL {
        audioStorageDirectory.appendingPathComponent(fileName)
    }

    public static func deepLinkURL(for route: AppDeepLink) -> URL {
        switch route {
        case .record(let source):
            return URL(string: "\(urlScheme)://record?source=\(source)")!
        case .importInbox:
            return URL(string: "\(urlScheme)://import")!
        case .note(let id):
            return URL(string: "\(urlScheme)://note/\(id.uuidString)")!
        }
    }
}

public nonisolated enum AppDeepLink: Sendable, Equatable {
    case record(source: String)
    case importInbox
    case note(id: UUID)

    public static func parse(_ url: URL) -> AppDeepLink? {
        guard url.scheme?.lowercased() == AppConstants.urlScheme else { return nil }
        let host = url.host()?.lowercased() ?? ""
        switch host {
        case "record":
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let source = components?.queryItems?.first(where: { $0.name == "source" })?.value ?? "lockscreen"
            return .record(source: source)
        case "import":
            return .importInbox
        case "note":
            let idString = url.pathComponents.dropFirst().first ?? ""
            if let uuid = UUID(uuidString: idString) {
                return .note(id: uuid)
            }
            return nil
        default:
            return nil
        }
    }
}
