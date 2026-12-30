import CoreSpotlight
import Foundation
import Testing
@testable import AppleApp

@MainActor
struct AppleAppTests {

    @Test func extractsSummaryTasksAndCalendarEventsFromWhatsAppTranscript() {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 29
        components.hour = 10
        components.minute = 0
        let referenceDate = Calendar.current.date(from: components)!

        let transcript = """
        Oi, tudo bem? Olha só, falei com o cliente hoje. \
        Preciso revisar o orçamento até amanhã às 11h. \
        Também marcamos a reunião de alinhamento na sexta-feira às 15h no Escritório Central. \
        Urgente: não esquecer de pagar o boleto da hospedagem hoje antes das 18h.
        """

        let service = LocalIntelligenceService()
        let result = service.analyzeWithOfflineNLP(transcript: transcript, referenceDate: referenceDate)

        #expect(!result.title.isEmpty)
        #expect(result.summaryBullets.count >= 2)
        #expect(!result.tasks.isEmpty)
        #expect(result.tasks.contains(where: { $0.priority == .alta }))
        #expect(!result.events.isEmpty)
    }

    @Test func parsesRelativeBrazilianPortugueseDatesAccurately() {
        let calendar = Calendar.current
        var baseComps = DateComponents()
        baseComps.year = 2026
        baseComps.month = 12
        baseComps.day = 29
        baseComps.hour = 10
        baseComps.minute = 0
        let baseDate = calendar.date(from: baseComps)!

        let tomorrowMeeting = LocalIntelligenceService.extractPortugueseDate(
            from: "Reunião com o João amanhã às 15:30",
            referenceDate: baseDate
        )
        #expect(tomorrowMeeting != nil)
        if let tomorrowMeeting {
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: tomorrowMeeting)
            #expect(comps.day == 30)
            #expect(comps.hour == 15)
            #expect(comps.minute == 30)
        }

        let afterTomorrow = LocalIntelligenceService.extractPortugueseDate(
            from: "Consulta médica depois de amanhã às 9h",
            referenceDate: baseDate
        )
        #expect(afterTomorrow != nil)
        if let afterTomorrow {
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: afterTomorrow)
            #expect(comps.day == 31)
            #expect(comps.hour == 9)
            #expect(comps.minute == 0)
        }
    }

    @Test func classifiesBrazilianCategoriesCorrectly() {
        #expect(LocalIntelligenceService.inferCategory(from: "Preciso pagar o boleto e fazer um pix hoje") == .financas)
        #expect(LocalIntelligenceService.inferCategory(from: "Consulta no dentista e pegar remédio na farmácia") == .saude)
        #expect(LocalIntelligenceService.inferCategory(from: "Passar no supermercado para comprar café e frutas") == .compras)
        #expect(LocalIntelligenceService.inferCategory(from: "Alinhamento com a equipe na reunião de sprint") == .reuniao)
    }

    @Test func parsesDeepLinksProperly() {
        let recordURL = AppConstants.deepLinkURL(for: .record(source: "lockscreen"))
        #expect(AppDeepLink.parse(recordURL) == .record(source: "lockscreen"))

        let importURL = AppConstants.deepLinkURL(for: .importInbox)
        #expect(AppDeepLink.parse(importURL) == .importInbox)

        let id = UUID()
        let noteURL = AppConstants.deepLinkURL(for: .note(id: id))
        #expect(AppDeepLink.parse(noteURL) == .note(id: id))
    }

    @Test func sharedInboxEnqueuesAndConsumesAudioAndText() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CerebroLocalTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = SharedInboxManager(inboxDirectory: tempDir)

        let sampleFile = tempDir.appendingPathComponent("source.m4a")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try Data("fake-audio-bytes".utf8).write(to: sampleFile)

        let audioItem = try manager.enqueueAudio(from: sampleFile, originalName: "PTT-20261229-WA0001.opus", source: "whatsapp")
        let textItem = try manager.enqueueText("Lembrar de ligar para Ana amanhã", source: "whatsapp")

        let pending = manager.pendingItems()
        #expect(pending.count == 2)
        #expect(pending.contains(where: {
            $0.id == audioItem.id &&
            $0.originalFileName == "PTT-20261229-WA0001.opus" &&
            $0.audioFileName == audioItem.audioFileName &&
            $0.source == "whatsapp"
        }))
        #expect(pending.contains(where: {
            $0.id == textItem.id &&
            $0.sharedText == "Lembrar de ligar para Ana amanhã" &&
            $0.source == "whatsapp"
        }))

        manager.markConsumed(audioItem)
        #expect(manager.pendingItems().count == 1)

        manager.markConsumed(textItem)
        #expect(manager.pendingItems().isEmpty)
    }

    @Test func widgetSnapshotPersistsRoundTrip() {
        let suiteName = "CerebroLocalTest-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let snapshot = WidgetSnapshot(
            totalNotes: 7,
            pendingTasksCount: 4,
            upcomingEventsCount: 2,
            latestNoteTitle: "Áudio da Reunião",
            latestNoteSummary: "Fechar contrato até quinta",
            nextTaskTitle: "Enviar contrato"
        )

        WidgetSnapshotStore.save(snapshot, defaults: defaults)
        let loaded = WidgetSnapshotStore.load(defaults: defaults)

        #expect(loaded.totalNotes == 7)
        #expect(loaded.pendingTasksCount == 4)
        #expect(loaded.upcomingEventsCount == 2)
        #expect(loaded.latestNoteTitle == "Áudio da Reunião")
        #expect(loaded.nextTaskTitle == "Enviar contrato")
    }

    @Test func matchesSummaryBulletsToTranscriptSegmentTimestamps() {
        let note = VoiceNote(
            title: "Áudio Longo WhatsApp",
            duration: 148,
            source: .whatsapp,
            summaryBullets: [
                "Revisar orçamento até amanhã",
                "Pagar boleto da hospedagem hoje"
            ],
            segments: [
                TranscriptSegment(text: "Oi, falei com o cliente sobre o projeto.", startTime: 0, endTime: 30),
                TranscriptSegment(text: "Preciso revisar o orçamento até amanhã cedo.", startTime: 42, endTime: 75),
                TranscriptSegment(text: "Não esquecer de pagar o boleto da hospedagem hoje.", startTime: 118, endTime: 148)
            ]
        )

        #expect(note.matchingTimestamp(for: "Revisar orçamento até amanhã") == 42)
        #expect(note.matchingTimestamp(for: "Pagar boleto da hospedagem hoje") == 118)
    }

    @Test func generatesCompleteMarkdownRepresentation() {
        let note = VoiceNote(
            title: "Reunião Cliente Q2",
            duration: 90,
            source: .whatsapp,
            category: .reuniao,
            transcript: "Alinhamento final com o cliente.",
            summaryBullets: ["Aprovar cronograma", "Enviar proposta final"]
        )
        note.tasks.append(ExtractedTask(title: "Enviar proposta final", isCompleted: false, note: note))
        note.tasks.append(ExtractedTask(title: "Confirmar presença", isCompleted: true, note: note))

        let md = note.markdownRepresentation
        #expect(md.contains("# Reunião Cliente Q2"))
        #expect(md.contains("## Resumo em Tópicos"))
        #expect(md.contains("- Aprovar cronograma"))
        #expect(md.contains("- [ ] Enviar proposta final"))
        #expect(md.contains("- [x] Confirmar presença"))
        #expect(md.contains("## Transcrição Completa"))
    }

    @Test func buildsSpotlightSearchableItemAndExtractsNoteID() {
        let id = UUID()
        let item = SpotlightIndexService.makeSearchableItem(
            id: id,
            title: "Boleto Hospedagem",
            categoryLabel: "Finanças",
            sourceLabel: "WhatsApp",
            summaryBullets: ["Pagar boleto antes das 18h"],
            transcript: "Urgente pagar o boleto da hospedagem hoje.",
            taskTitles: ["Pagar boleto da hospedagem"],
            createdAt: .now
        )

        #expect(item.uniqueIdentifier == id.uuidString)
        #expect(item.domainIdentifier == SpotlightIndexService.domainIdentifier)
        #expect(item.attributeSet.title == "Boleto Hospedagem")

        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: id.uuidString]
        #expect(SpotlightIndexService.noteID(from: activity) == id)
    }

    @Test func recordingActivityStateRoundTripsCodable() throws {
        let state = RecordingActivityAttributes.ContentState(
            isPaused: true,
            recordingStartDate: Date(timeIntervalSince1970: 1_798_560_000),
            accumulatedSeconds: 65,
            transcriptPreview: "Ideia rápida andando na rua",
            audioLevel: 0.65
        )
        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(RecordingActivityAttributes.ContentState.self, from: encoded)
        #expect(decoded == state)
    }
}
