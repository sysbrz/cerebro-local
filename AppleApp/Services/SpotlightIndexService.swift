import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

struct SpotlightIndexService: Sendable {
    static let domainIdentifier = "WFP.AppleApp.voicenotes"

    static func makeSearchableItem(
        id: UUID,
        title: String,
        categoryLabel: String,
        sourceLabel: String,
        summaryBullets: [String],
        transcript: String,
        taskTitles: [String],
        createdAt: Date
    ) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = title

        let summaryText = summaryBullets.joined(separator: " • ")
        let transcriptExcerpt = String(transcript.prefix(400))
        attributes.contentDescription = summaryText.isEmpty
            ? transcriptExcerpt
            : "\(summaryText)\n\(transcriptExcerpt)"

        var keywords: [String] = [
            "Cérebro Local",
            categoryLabel,
            sourceLabel
        ]
        keywords.append(contentsOf: taskTitles.prefix(6))
        attributes.keywords = keywords
        attributes.contentCreationDate = createdAt
        attributes.contentModificationDate = .now

        return CSSearchableItem(
            uniqueIdentifier: id.uuidString,
            domainIdentifier: domainIdentifier,
            attributeSet: attributes
        )
    }

    func index(note: VoiceNote) {
        let item = Self.makeSearchableItem(
            id: note.id,
            title: note.title,
            categoryLabel: note.category.label,
            sourceLabel: note.source.label,
            summaryBullets: note.summaryBullets,
            transcript: note.transcript,
            taskTitles: note.tasks.map(\.title),
            createdAt: note.createdAt
        )
        CSSearchableIndex.default().indexSearchableItems([item]) { _ in }
    }

    func remove(noteID: UUID) {
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [noteID.uuidString]) { _ in }
    }

    static func noteID(from userActivity: NSUserActivity) -> UUID? {
        guard userActivity.activityType == CSSearchableItemActionType,
              let identifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String else {
            return nil
        }
        return UUID(uuidString: identifier)
    }
}
