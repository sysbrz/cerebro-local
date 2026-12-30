import Foundation
import Observation
import SwiftData
import WidgetKit

@Observable
final class VoiceNoteCoordinator {
    var activeRecordingSource: AudioSource?
    var isPresentingRecorder = false
    var selectedNoteIDToOpen: UUID?
    var bannerMessage: String?
    var isImportingInbox = false

    let calendarService = CalendarSyncService()
    let spotlightService = SpotlightIndexService()
    private let transcriptionService = SpeechTranscriptionService()
    private let intelligenceService = LocalIntelligenceService()
    private let inboxManager = SharedInboxManager()

    var autoSyncCalendar: Bool {
        get { AppConstants.sharedDefaults.bool(forKey: AppConstants.autoSyncCalendarKey) }
        set { AppConstants.sharedDefaults.set(newValue, forKey: AppConstants.autoSyncCalendarKey) }
    }

    func presentRecorder(source: AudioSource = .mic) {
        activeRecordingSource = source
        isPresentingRecorder = true
    }

    func handleDeepLink(_ url: URL, modelContext: ModelContext) {
        guard let route = AppDeepLink.parse(url) else { return }
        switch route {
        case .record(let sourceRaw):
            let source = AudioSource(rawValue: sourceRaw) ?? .lockscreen
            presentRecorder(source: source)
        case .importInbox:
            Task {
                await ingestSharedInbox(modelContext: modelContext)
            }
        case .note(let id):
            selectedNoteIDToOpen = id
        }
    }

    func checkPendingIntentActions(modelContext: ModelContext) {
        if let pendingSource = AppConstants.sharedDefaults.string(forKey: AppConstants.pendingRecordActionKey) {
            AppConstants.sharedDefaults.removeObject(forKey: AppConstants.pendingRecordActionKey)
            let source = AudioSource(rawValue: pendingSource) ?? .actionButton
            presentRecorder(source: source)
        }
        Task {
            await ingestSharedInbox(modelContext: modelContext)
        }
    }

    func handleRecordedAudio(
        result: RecordingResult,
        source: AudioSource,
        modelContext: ModelContext
    ) -> VoiceNote {
        let note = VoiceNote(
            title: "Processando gravação...",
            createdAt: .now,
            duration: result.duration,
            source: source,
            category: .ideia,
            audioFileName: result.audioFileName,
            transcript: result.liveTranscript,
            segments: result.segments,
            processingStatus: result.liveTranscript.isEmpty ? .transcribing : .analyzing
        )
        modelContext.insert(note)
        try? modelContext.save()

        Task {
            await processNote(note, modelContext: modelContext)
        }
        return note
    }

    func importAudioFile(
        from externalURL: URL,
        source: AudioSource = .importFile,
        modelContext: ModelContext
    ) async {
        let accessed = externalURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { externalURL.stopAccessingSecurityScopedResource() }
        }

        let ext = externalURL.pathExtension.isEmpty ? "m4a" : externalURL.pathExtension.lowercased()
        let storedName = "\(UUID().uuidString).\(ext)"
        let destinationURL = AppConstants.audioFileURL(for: storedName)

        do {
            try FileManager.default.copyItem(at: externalURL, to: destinationURL)
            let duration = await SpeechTranscriptionService.audioDuration(for: destinationURL)
            let initialTitle = externalURL.deletingPathExtension().lastPathComponent
            let note = VoiceNote(
                title: initialTitle.isEmpty ? "Áudio Importado" : initialTitle,
                createdAt: .now,
                duration: duration,
                source: source,
                category: .outro,
                audioFileName: storedName,
                processingStatus: .transcribing
            )
            modelContext.insert(note)
            try? modelContext.save()
            await processNote(note, modelContext: modelContext)
        } catch {
            bannerMessage = "Não foi possível importar o arquivo: \(error.localizedDescription)"
        }
    }

    func ingestSharedInbox(modelContext: ModelContext) async {
        guard !isImportingInbox else { return }
        let items = inboxManager.pendingItems()
        guard !items.isEmpty else { return }

        isImportingInbox = true
        defer { isImportingInbox = false }

        var importedCount = 0
        for item in items {
            let source = AudioSource(rawValue: item.source) ?? .whatsapp

            if let inboxAudioURL = inboxManager.inboxAudioURL(for: item),
               FileManager.default.fileExists(atPath: inboxAudioURL.path) {
                let ext = inboxAudioURL.pathExtension.isEmpty ? "m4a" : inboxAudioURL.pathExtension
                let storedName = "\(item.id.uuidString).\(ext)"
                let destination = AppConstants.audioFileURL(for: storedName)
                try? FileManager.default.copyItem(at: inboxAudioURL, to: destination)
                let duration = await SpeechTranscriptionService.audioDuration(for: destination)

                let note = VoiceNote(
                    title: item.originalFileName ?? "Áudio do WhatsApp",
                    createdAt: item.createdAt,
                    duration: duration,
                    source: source,
                    category: .outro,
                    audioFileName: storedName,
                    processingStatus: .transcribing
                )
                modelContext.insert(note)
                try? modelContext.save()
                inboxManager.markConsumed(item)
                importedCount += 1
                await processNote(note, modelContext: modelContext)
            } else if let text = item.sharedText, !text.isEmpty {
                let note = VoiceNote(
                    title: "Mensagem do WhatsApp",
                    createdAt: item.createdAt,
                    duration: 0,
                    source: source,
                    category: .outro,
                    transcript: text,
                    processingStatus: .analyzing
                )
                modelContext.insert(note)
                try? modelContext.save()
                inboxManager.markConsumed(item)
                importedCount += 1
                await processNote(note, modelContext: modelContext)
            } else {
                inboxManager.markConsumed(item)
            }
        }

        if importedCount > 0 {
            bannerMessage = importedCount == 1
                ? "1 áudio recebido do WhatsApp e processado localmente."
                : "\(importedCount) áudios recebidos do WhatsApp e processados localmente."
        }
    }

    func processNote(_ note: VoiceNote, modelContext: ModelContext) async {
        note.errorMessage = nil

        // Step 1: Transcribe audio file locally if transcript is empty
        if note.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let audioURL = note.audioURL {
            note.processingStatus = .transcribing
            do {
                let result = try await transcriptionService.transcribeAudioFile(at: audioURL)
                note.transcript = result.transcript
                note.segments = result.segments
            } catch {
                note.processingStatus = .failed
                note.errorMessage = error.localizedDescription
                try? modelContext.save()
                refreshWidgetSnapshot(modelContext: modelContext)
                return
            }
        }

        // Step 2: Analyze transcript locally (Apple Intelligence or offline PT-BR NLP)
        note.processingStatus = .analyzing
        let analysis = await intelligenceService.analyze(transcript: note.transcript, referenceDate: note.createdAt)

        note.title = analysis.title
        note.category = analysis.category
        note.summaryBullets = analysis.summaryBullets
        note.aiEngineUsed = analysis.engineUsed

        // Replace existing unexported tasks/events on re-analysis
        for existingTask in note.tasks {
            modelContext.delete(existingTask)
        }
        note.tasks.removeAll()

        for existingEvent in note.events {
            modelContext.delete(existingEvent)
        }
        note.events.removeAll()

        for draft in analysis.tasks {
            let task = ExtractedTask(
                title: draft.title,
                priority: draft.priority,
                dueDate: draft.dueDate,
                note: note
            )
            note.tasks.append(task)
        }

        for draft in analysis.events {
            let event = ExtractedEvent(
                title: draft.title,
                startDate: draft.startDate,
                endDate: draft.endDate,
                notes: draft.notes,
                location: draft.location,
                note: note
            )
            note.events.append(event)
        }

        note.processingStatus = .completed
        try? modelContext.save()
        spotlightService.index(note: note)

        // Step 3: Optional automatic calendar export
        if autoSyncCalendar {
            for event in note.events where !event.isSyncedToCalendar {
                _ = try? await calendarService.exportEventToCalendar(event)
            }
            try? modelContext.save()
        }

        refreshWidgetSnapshot(modelContext: modelContext)
    }

    func createQuickTextNote(
        transcript: String,
        source: AudioSource,
        duration: TimeInterval = 0,
        segments: [TranscriptSegment] = [],
        modelContext: ModelContext
    ) async -> VoiceNote {
        let note = VoiceNote(
            title: "Analisando...",
            createdAt: .now,
            duration: duration,
            source: source,
            category: .ideia,
            transcript: transcript,
            segments: segments,
            processingStatus: .analyzing
        )
        modelContext.insert(note)
        try? modelContext.save()
        await processNote(note, modelContext: modelContext)
        return note
    }

    func insertDemoSamples(modelContext: ModelContext) async {
        let samples: [(AudioSource, TimeInterval, String, [TranscriptSegment])] = [
            (
                .whatsapp,
                148,
                "Oi, tudo bem? Olha só, falei com o pessoal do cliente hoje e eles gostaram muito da proposta, mas pediram um ajuste no cronograma. Preciso revisar o orçamento até amanhã às 11h e enviar a versão final por e-mail. Também marcamos a reunião de alinhamento na sexta-feira às 15h no Escritório Central. Ah, urgente: não esquecer de pagar o boleto da hospedagem hoje antes das 18h.",
                [
                    TranscriptSegment(text: "Oi, tudo bem? Falei com o pessoal do cliente hoje e eles gostaram muito da proposta, mas pediram um ajuste no cronograma.", startTime: 0, endTime: 38),
                    TranscriptSegment(text: "Preciso revisar o orçamento até amanhã às 11h e enviar a versão final por e-mail.", startTime: 40, endTime: 78),
                    TranscriptSegment(text: "Também marcamos a reunião de alinhamento na sexta-feira às 15h no Escritório Central.", startTime: 82, endTime: 118),
                    TranscriptSegment(text: "Ah, urgente: não esquecer de pagar o boleto da hospedagem hoje antes das 18h.", startTime: 120, endTime: 148)
                ]
            ),
            (
                .actionButton,
                42,
                "Ideia rápida andando na rua: criar uma série de vídeos curtos mostrando como organizar finanças pessoais usando só planilhas simples no celular. Preciso escrever o roteiro do primeiro episódio amanhã e comprar um microfone de lapela sem fio para melhorar o áudio.",
                [
                    TranscriptSegment(text: "Ideia rápida andando na rua: criar uma série de vídeos curtos mostrando como organizar finanças pessoais usando só planilhas simples no celular.", startTime: 0, endTime: 22),
                    TranscriptSegment(text: "Preciso escrever o roteiro do primeiro episódio amanhã e comprar um microfone de lapela sem fio para melhorar o áudio.", startTime: 23, endTime: 42)
                ]
            ),
            (
                .whatsapp,
                95,
                "Fala! Lembra que a consulta no dentista ficou confirmada para quinta-feira às 10:30 na Clínica Paulista. Outra coisa, depois do almoço tem que passar no supermercado para comprar café, azeite e frutas, e ligar para minha mãe para confirmar o jantar de domingo às 19h.",
                [
                    TranscriptSegment(text: "Fala! Lembra que a consulta no dentista ficou confirmada para quinta-feira às 10:30 na Clínica Paulista.", startTime: 0, endTime: 34),
                    TranscriptSegment(text: "Outra coisa, depois do almoço tem que passar no supermercado para comprar café, azeite e frutas.", startTime: 36, endTime: 66),
                    TranscriptSegment(text: "E ligar para minha mãe para confirmar o jantar de domingo às 19h.", startTime: 68, endTime: 95)
                ]
            )
        ]

        for (source, duration, text, segments) in samples {
            _ = await createQuickTextNote(
                transcript: text,
                source: source,
                duration: duration,
                segments: segments,
                modelContext: modelContext
            )
        }
        bannerMessage = "3 áudios de exemplo analisados localmente no seu iPhone."
    }

    func deleteNote(_ note: VoiceNote, modelContext: ModelContext) {
        let id = note.id
        if let fileName = note.audioFileName {
            try? FileManager.default.removeItem(at: AppConstants.audioFileURL(for: fileName))
        }
        modelContext.delete(note)
        try? modelContext.save()
        spotlightService.remove(noteID: id)
        refreshWidgetSnapshot(modelContext: modelContext)
    }

    func purgeTranscribedAudioFiles(notes: [VoiceNote], modelContext: ModelContext) -> Int {
        var freedFiles = 0
        for note in notes where note.processingStatus == .completed {
            if let fileName = note.audioFileName {
                let url = AppConstants.audioFileURL(for: fileName)
                if FileManager.default.fileExists(atPath: url.path) {
                    try? FileManager.default.removeItem(at: url)
                    freedFiles += 1
                }
                note.audioFileName = nil
            }
        }
        if freedFiles > 0 {
            try? modelContext.save()
            bannerMessage = "\(freedFiles) arquivo(s) de áudio removidos. Todos os resumos e transcrições foram preservados."
        }
        return freedFiles
    }

    func localAudioStorageBytes() -> Int64 {
        let dir = AppConstants.audioStorageDirectory
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        return urls.reduce(Int64(0)) { partial, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return partial + Int64(size)
        }
    }

    func refreshWidgetSnapshot(modelContext: ModelContext) {
        let notesDescriptor = FetchDescriptor<VoiceNote>(
            sortBy: [SortDescriptor(\VoiceNote.createdAt, order: .reverse)]
        )
        let tasksDescriptor = FetchDescriptor<ExtractedTask>(
            predicate: #Predicate<ExtractedTask> { !$0.isCompleted },
            sortBy: [SortDescriptor(\ExtractedTask.createdAt, order: .reverse)]
        )
        let now = Date()
        let eventsDescriptor = FetchDescriptor<ExtractedEvent>(
            predicate: #Predicate<ExtractedEvent> { $0.startDate >= now }
        )

        let notes = (try? modelContext.fetch(notesDescriptor)) ?? []
        let pendingTasks = (try? modelContext.fetch(tasksDescriptor)) ?? []
        let upcomingEvents = (try? modelContext.fetch(eventsDescriptor)) ?? []

        let latest = notes.first
        let snapshot = WidgetSnapshot(
            updatedAt: .now,
            totalNotes: notes.count,
            pendingTasksCount: pendingTasks.count,
            upcomingEventsCount: upcomingEvents.count,
            latestNoteTitle: latest?.title,
            latestNoteSummary: latest?.summaryBullets.first,
            nextTaskTitle: pendingTasks.first?.title
        )
        WidgetSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
