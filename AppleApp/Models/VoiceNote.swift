import Foundation
import SwiftData
import SwiftUI

enum AudioSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case whatsapp
    case mic
    case lockscreen
    case actionButton
    case importFile

    var id: String { rawValue }

    var label: String {
        switch self {
        case .whatsapp: return "WhatsApp"
        case .mic: return "Gravação"
        case .lockscreen: return "Tela de Bloqueio"
        case .actionButton: return "Botão de Ação"
        case .importFile: return "Arquivo"
        }
    }

    var systemImage: String {
        switch self {
        case .whatsapp: return "message.badge.waveform.fill"
        case .mic: return "mic.fill"
        case .lockscreen: return "lock.fill"
        case .actionButton: return "button.vertical.left.press.fill"
        case .importFile: return "doc.badge.plus"
        }
    }

    var badgeColor: Color {
        switch self {
        case .whatsapp: return Color(red: 0.14, green: 0.72, blue: 0.39)
        case .mic: return Color.accentColor
        case .lockscreen: return Color.orange
        case .actionButton: return Color.pink
        case .importFile: return Color.teal
        }
    }
}

enum NoteCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case ideia
    case trabalho
    case pessoal
    case reuniao
    case financas
    case saude
    case compras
    case outro

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ideia: return "Ideia"
        case .trabalho: return "Trabalho"
        case .pessoal: return "Pessoal"
        case .reuniao: return "Reunião"
        case .financas: return "Finanças"
        case .saude: return "Saúde"
        case .compras: return "Compras"
        case .outro: return "Geral"
        }
    }

    var systemImage: String {
        switch self {
        case .ideia: return "lightbulb.fill"
        case .trabalho: return "briefcase.fill"
        case .pessoal: return "person.fill"
        case .reuniao: return "person.2.fill"
        case .financas: return "brazilianrealsign.circle.fill"
        case .saude: return "heart.fill"
        case .compras: return "cart.fill"
        case .outro: return "tray.fill"
        }
    }

    var tint: Color {
        switch self {
        case .ideia: return .yellow
        case .trabalho: return .indigo
        case .pessoal: return .purple
        case .reuniao: return .blue
        case .financas: return .green
        case .saude: return .red
        case .compras: return .orange
        case .outro: return .gray
        }
    }
}

enum TaskPriority: String, CaseIterable, Codable, Identifiable, Sendable {
    case alta
    case media
    case baixa

    var id: String { rawValue }

    var label: String {
        switch self {
        case .alta: return "Alta"
        case .media: return "Média"
        case .baixa: return "Baixa"
        }
    }

    var tint: Color {
        switch self {
        case .alta: return .red
        case .media: return .orange
        case .baixa: return .secondary
        }
    }

    var eventKitPriority: Int {
        switch self {
        case .alta: return 1
        case .media: return 5
        case .baixa: return 9
        }
    }
}

enum ProcessingStatus: String, Codable, Sendable {
    case pending
    case transcribing
    case analyzing
    case completed
    case failed

    var label: String {
        switch self {
        case .pending: return "Na fila"
        case .transcribing: return "Transcrevendo localmente..."
        case .analyzing: return "Organizando ideias no aparelho..."
        case .completed: return "Processado no iPhone"
        case .failed: return "Erro no processamento"
        }
    }
}

nonisolated struct TranscriptSegment: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var text: String
    var startTime: TimeInterval
    var endTime: TimeInterval

    init(
        id: UUID = UUID(),
        text: String,
        startTime: TimeInterval,
        endTime: TimeInterval
    ) {
        self.id = id
        self.text = text
        self.startTime = startTime
        self.endTime = endTime
    }

    var formattedStartTime: String {
        let total = max(0, Int(startTime.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

@Model
final class VoiceNote {
    var id: UUID
    var title: String
    var createdAt: Date
    var duration: TimeInterval
    var sourceRaw: String
    var categoryRaw: String
    var audioFileName: String?
    var transcript: String
    var summaryBullets: [String]
    var segments: [TranscriptSegment] = []
    var processingStatusRaw: String
    var errorMessage: String?
    var aiEngineUsed: String
    var isPinned: Bool

    @Relationship(deleteRule: .cascade, inverse: \ExtractedTask.note)
    var tasks: [ExtractedTask] = []

    @Relationship(deleteRule: .cascade, inverse: \ExtractedEvent.note)
    var events: [ExtractedEvent] = []

    init(
        id: UUID = UUID(),
        title: String = "Novo Áudio",
        createdAt: Date = .now,
        duration: TimeInterval = 0,
        source: AudioSource = .mic,
        category: NoteCategory = .ideia,
        audioFileName: String? = nil,
        transcript: String = "",
        summaryBullets: [String] = [],
        segments: [TranscriptSegment] = [],
        processingStatus: ProcessingStatus = .pending,
        errorMessage: String? = nil,
        aiEngineUsed: String = "IA Local",
        isPinned: Bool = false
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.duration = duration
        self.sourceRaw = source.rawValue
        self.categoryRaw = category.rawValue
        self.audioFileName = audioFileName
        self.transcript = transcript
        self.summaryBullets = summaryBullets
        self.segments = segments
        self.processingStatusRaw = processingStatus.rawValue
        self.errorMessage = errorMessage
        self.aiEngineUsed = aiEngineUsed
        self.isPinned = isPinned
    }

    var source: AudioSource {
        get { AudioSource(rawValue: sourceRaw) ?? .mic }
        set { sourceRaw = newValue.rawValue }
    }

    var category: NoteCategory {
        get { NoteCategory(rawValue: categoryRaw) ?? .outro }
        set { categoryRaw = newValue.rawValue }
    }

    var processingStatus: ProcessingStatus {
        get { ProcessingStatus(rawValue: processingStatusRaw) ?? .pending }
        set { processingStatusRaw = newValue.rawValue }
    }

    var audioURL: URL? {
        guard let audioFileName else { return nil }
        let url = AppConstants.audioFileURL(for: audioFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var pendingTasksCount: Int {
        tasks.filter { !$0.isCompleted }.count
    }

    var markdownRepresentation: String {
        var lines: [String] = []
        lines.append("# \(title)")
        lines.append("")
        lines.append("- **Origem:** \(source.label)")
        lines.append("- **Categoria:** \(category.label)")
        lines.append("- **Data:** \(createdAt.formatted(date: .abbreviated, time: .shortened))")
        if duration > 0 {
            lines.append("- **Duração:** \(formattedDuration)")
        }

        if !summaryBullets.isEmpty {
            lines.append("")
            lines.append("## Resumo em Tópicos")
            for bullet in summaryBullets {
                lines.append("- \(bullet)")
            }
        }

        if !tasks.isEmpty {
            lines.append("")
            lines.append("## Tarefas")
            for task in tasks {
                let box = task.isCompleted ? "x" : " "
                var suffix = ""
                if let due = task.dueDate {
                    suffix = " *(até \(due.formatted(date: .abbreviated, time: .shortened)))*"
                }
                lines.append("- [\(box)] \(task.title)\(suffix)")
            }
        }

        if !events.isEmpty {
            lines.append("")
            lines.append("## Datas e Eventos")
            for event in events {
                let when = event.startDate.formatted(date: .abbreviated, time: .shortened)
                let loc = event.location.map { " — \($0)" } ?? ""
                lines.append("- **\(event.title)** (\(when))\(loc)")
            }
        }

        if !transcript.isEmpty {
            lines.append("")
            lines.append("## Transcrição Completa")
            lines.append(transcript)
        }

        lines.append("")
        lines.append("_Processado 100% localmente pelo Cérebro Local._")
        return lines.joined(separator: "\n")
    }

    var formattedDuration: String {
        let totalSeconds = max(0, Int(duration.rounded()))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Finds the best matching audio timestamp for a summary bullet based on token overlap with transcript segments.
    func matchingTimestamp(for bullet: String) -> TimeInterval? {
        guard !segments.isEmpty else { return nil }
        let bulletTokens = Self.normalizedKeywords(from: bullet)
        guard !bulletTokens.isEmpty else { return nil }

        var bestMatch: (segment: TranscriptSegment, score: Int)?
        for segment in segments {
            let segmentTokens = Self.normalizedKeywords(from: segment.text)
            let overlap = bulletTokens.intersection(segmentTokens).count
            if overlap > 0, overlap > (bestMatch?.score ?? 0) {
                bestMatch = (segment, overlap)
            }
        }
        return bestMatch?.segment.startTime
    }

    private static func normalizedKeywords(from text: String) -> Set<String> {
        let stopWords: Set<String> = [
            "para", "com", "que", "uma", "por", "mais", "como", "mas", "dos", "das",
            "nos", "nas", "pelo", "pela", "isso", "esse", "essa", "esta", "este", "aqui"
        ]
        let cleaned = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        let tokens = cleaned
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 && !stopWords.contains($0) }
        return Set(tokens)
    }
}

@Model
final class ExtractedTask {
    var id: UUID
    var title: String
    var isCompleted: Bool
    var priorityRaw: String
    var dueDate: Date?
    var exportedToRemindersID: String?
    var createdAt: Date
    var note: VoiceNote?

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        priority: TaskPriority = .media,
        dueDate: Date? = nil,
        exportedToRemindersID: String? = nil,
        createdAt: Date = .now,
        note: VoiceNote? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.priorityRaw = priority.rawValue
        self.dueDate = dueDate
        self.exportedToRemindersID = exportedToRemindersID
        self.createdAt = createdAt
        self.note = note
    }

    var priority: TaskPriority {
        get { TaskPriority(rawValue: priorityRaw) ?? .media }
        set { priorityRaw = newValue.rawValue }
    }
}

@Model
final class ExtractedEvent {
    var id: UUID
    var title: String
    var startDate: Date
    var endDate: Date
    var notes: String
    var location: String?
    var exportedToCalendarID: String?
    var note: VoiceNote?

    init(
        id: UUID = UUID(),
        title: String,
        startDate: Date,
        endDate: Date,
        notes: String = "",
        location: String? = nil,
        exportedToCalendarID: String? = nil,
        note: VoiceNote? = nil
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.notes = notes
        self.location = location
        self.exportedToCalendarID = exportedToCalendarID
        self.note = note
    }

    var isSyncedToCalendar: Bool {
        exportedToCalendarID != nil
    }
}
