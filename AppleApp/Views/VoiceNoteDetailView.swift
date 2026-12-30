import Foundation
import SwiftData
import SwiftUI
import UIKit

struct VoiceNoteDetailView: View {
    @Bindable var note: VoiceNote

    @Environment(VoiceNoteCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var player = AudioPlayerService()
    @State private var isEditingTranscript = false
    @State private var isAddingTask = false
    @State private var newTaskTitle = ""
    @State private var editingEvent: ExtractedEvent?
    @State private var isCreatingNewEvent = false
    @State private var isConfirmingAudioCleanup = false
    @State private var alertMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerCard

                if note.audioURL != nil {
                    audioPlayerCard
                }

                if note.processingStatus == .transcribing || note.processingStatus == .analyzing {
                    processingCard
                } else if note.processingStatus == .failed {
                    errorCard
                }

                summarySection
                tasksSection
                eventsSection
                transcriptSection
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Detalhes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: note.markdownRepresentation) {
                    Image(systemName: "square.and.arrow.up")
                }

                Menu {
                    Button {
                        note.isPinned.toggle()
                        try? modelContext.save()
                    } label: {
                        Label(
                            note.isPinned ? "Desafixar" : "Fixar no topo",
                            systemImage: note.isPinned ? "pin.slash" : "pin"
                        )
                    }

                    Button {
                        UIPasteboard.general.string = note.markdownRepresentation
                        coordinator.bannerMessage = "Nota copiada em formato Markdown."
                    } label: {
                        Label("Copiar em Markdown", systemImage: "doc.plaintext")
                    }

                    Button {
                        Task {
                            await coordinator.processNote(note, modelContext: modelContext)
                        }
                    } label: {
                        Label("Reanalisar com IA Local", systemImage: "sparkles")
                    }

                    if note.audioURL != nil {
                        Button {
                            isConfirmingAudioCleanup = true
                        } label: {
                            Label("Liberar arquivo de áudio (manter resumo)", systemImage: "internaldrive")
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        deleteNote()
                    } label: {
                        Label("Apagar áudio", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $editingEvent) { event in
            EventEditorSheet(event: event) {
                try? modelContext.save()
                coordinator.refreshWidgetSnapshot(modelContext: modelContext)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $isCreatingNewEvent) {
            NewEventEditorSheet { title, start, end, location, notes in
                let event = ExtractedEvent(
                    title: title,
                    startDate: start,
                    endDate: end,
                    notes: notes,
                    location: location,
                    note: note
                )
                note.events.append(event)
                try? modelContext.save()
                coordinator.refreshWidgetSnapshot(modelContext: modelContext)
            }
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog(
            "Liberar espaço mantendo o resumo?",
            isPresented: $isConfirmingAudioCleanup,
            titleVisibility: .visible
        ) {
            Button("Apagar só o arquivo de áudio", role: .destructive) {
                removeRawAudioFileOnly()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O resumo em tópicos, as tarefas, as datas e a transcrição completa serão mantidos no seu iPhone.")
        }
        .alert("Cérebro Local", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .onAppear {
            if let url = note.audioURL {
                player.load(url: url)
            }
        }
        .onDisappear {
            player.stop()
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(note.source.label, systemImage: note.source.systemImage)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(note.source.badgeColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(note.source.badgeColor)

                Menu {
                    ForEach(NoteCategory.allCases) { category in
                        Button {
                            note.category = category
                            try? modelContext.save()
                        } label: {
                            Label(category.label, systemImage: category.systemImage)
                        }
                    }
                } label: {
                    Label(note.category.label, systemImage: note.category.systemImage)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(note.category.tint.opacity(0.15), in: Capsule())
                        .foregroundStyle(note.category.tint)
                }

                Spacer()

                Label(note.aiEngineUsed, systemImage: "cpu")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            TextField("Título do áudio", text: $note.title, axis: .vertical)
                .font(.title2.weight(.bold))
                .onChange(of: note.title) { _, _ in
                    try? modelContext.save()
                }

            HStack(spacing: 12) {
                Label(
                    note.createdAt.formatted(date: .abbreviated, time: .shortened),
                    systemImage: "clock"
                )
                if note.duration > 0 {
                    Label(note.formattedDuration, systemImage: "waveform")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var audioPlayerCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.accentColor, in: Circle())
                }
                .accessibilityLabel(player.isPlaying ? "Pausar áudio" : "Reproduzir áudio")

                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { player.currentTime },
                            set: { player.seek(to: $0) }
                        ),
                        in: 0...max(player.duration, 0.1)
                    )
                    .tint(Color.accentColor)

                    HStack {
                        Text(formatTime(player.currentTime))
                        Spacer()
                        Text(formatTime(player.duration))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }

                Button {
                    player.cycleRate()
                } label: {
                    Text(player.playbackRate == 1.0 ? "1x" : String(format: "%.1fx", player.playbackRate))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                .accessibilityLabel("Velocidade de reprodução")
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var processingCard: some View {
        HStack(spacing: 12) {
            ProgressView()
            VStack(alignment: .leading, spacing: 2) {
                Text(note.processingStatus.label)
                    .font(.subheadline.weight(.semibold))
                Text("Seus dados permanecem exclusivamente neste iPhone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var errorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(note.errorMessage ?? "Erro ao processar áudio", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.red)

            Button("Tentar novamente") {
                Task {
                    await coordinator.processNote(note, modelContext: modelContext)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var summarySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Resumo em Tópicos", systemImage: "list.bullet.rectangle.portrait.fill")
                    .font(.headline)
                Spacer()
                Button {
                    UIPasteboard.general.string = note.markdownRepresentation
                    coordinator.bannerMessage = "Resumo em Markdown copiado."
                } label: {
                    Label("Markdown", systemImage: "doc.on.doc")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if note.summaryBullets.isEmpty {
                Text("Nenhum tópico gerado ainda.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(note.summaryBullets.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "sparkle")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                                .padding(.top, 3)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(bullet)
                                    .font(.body)
                                    .fixedSize(horizontal: false, vertical: true)

                                if let timestamp = note.matchingTimestamp(for: bullet) {
                                    Button {
                                        jumpAudio(to: timestamp)
                                    } label: {
                                        Label(formatTime(timestamp), systemImage: "play.circle.fill")
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var tasksSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Tarefas Extraídas (\(note.tasks.count))", systemImage: "checklist")
                    .font(.headline)
                Spacer()
                Button {
                    withAnimation(.snappy) {
                        isAddingTask.toggle()
                    }
                } label: {
                    Label("Adicionar", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if isAddingTask {
                HStack(spacing: 8) {
                    TextField("Nova tarefa...", text: $newTaskTitle)
                        .textFieldStyle(.roundedBorder)
                    Button("Salvar") {
                        let cleaned = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleaned.isEmpty else { return }
                        let task = ExtractedTask(title: cleaned, note: note)
                        note.tasks.append(task)
                        try? modelContext.save()
                        coordinator.refreshWidgetSnapshot(modelContext: modelContext)
                        newTaskTitle = ""
                        isAddingTask = false
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            if note.tasks.isEmpty {
                Text("Nenhuma tarefa detectada neste áudio.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(note.tasks) { task in
                        TaskRowCard(
                            task: task,
                            onToggle: {
                                task.isCompleted.toggle()
                                try? modelContext.save()
                                coordinator.refreshWidgetSnapshot(modelContext: modelContext)
                            },
                            onExportToReminders: {
                                Task {
                                    do {
                                        _ = try await coordinator.calendarService.exportTaskToReminders(task)
                                        try? modelContext.save()
                                        coordinator.bannerMessage = "Tarefa enviada para o app Lembretes."
                                    } catch {
                                        alertMessage = error.localizedDescription
                                    }
                                }
                            }
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Datas e Eventos (\(note.events.count))", systemImage: "calendar.badge.plus")
                    .font(.headline)
                Spacer()
                Button {
                    isCreatingNewEvent = true
                } label: {
                    Label("Novo", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if note.events.isEmpty {
                Text("Nenhuma data ou compromisso detectado neste áudio.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(note.events) { event in
                        EventRowCard(
                            event: event,
                            onEdit: {
                                editingEvent = event
                            },
                            onExportToCalendar: {
                                Task {
                                    do {
                                        _ = try await coordinator.calendarService.exportEventToCalendar(event)
                                        try? modelContext.save()
                                        coordinator.bannerMessage = "Evento adicionado ao Calendário do iPhone!"
                                    } catch {
                                        alertMessage = error.localizedDescription
                                    }
                                }
                            }
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var transcriptSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Transcrição Completa", systemImage: "text.alignleft")
                    .font(.headline)
                Spacer()
                Button(isEditingTranscript ? "Concluir" : "Editar") {
                    withAnimation(.snappy) {
                        isEditingTranscript.toggle()
                    }
                    if !isEditingTranscript {
                        try? modelContext.save()
                    }
                }
                .font(.caption.weight(.semibold))
            }

            if isEditingTranscript {
                TextEditor(text: $note.transcript)
                    .frame(minHeight: 140)
                    .padding(8)
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    isEditingTranscript = false
                    try? modelContext.save()
                    Task {
                        await coordinator.processNote(note, modelContext: modelContext)
                    }
                } label: {
                    Label("Salvar e Reanalisar Localmente", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else if !note.segments.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(note.segments) { segment in
                        HStack(alignment: .top, spacing: 10) {
                            Button {
                                jumpAudio(to: segment.startTime)
                            } label: {
                                Text(segment.formattedStartTime)
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)

                            Text(segment.text)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                    }
                }
            } else {
                Text(note.transcript.isEmpty ? "Sem transcrição disponível." : note.transcript)
                    .font(.subheadline)
                    .foregroundStyle(note.transcript.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func jumpAudio(to seconds: TimeInterval) {
        if note.audioURL != nil {
            player.seek(to: seconds)
            if !player.isPlaying {
                player.togglePlayPause()
            }
        } else {
            coordinator.bannerMessage = "Trecho em \(formatTime(seconds)) (áudio de exemplo sem arquivo bruto)."
        }
    }

    private func removeRawAudioFileOnly() {
        player.stop()
        if let fileName = note.audioFileName {
            try? FileManager.default.removeItem(at: AppConstants.audioFileURL(for: fileName))
            note.audioFileName = nil
            try? modelContext.save()
            coordinator.bannerMessage = "Arquivo de áudio removido. Resumo, tarefas e transcrição mantidos."
        }
    }

    private func deleteNote() {
        player.stop()
        coordinator.deleteNote(note, modelContext: modelContext)
        dismiss()
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct EventEditorSheet: View {
    @Bindable var event: ExtractedEvent
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var locationDraft: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Compromisso") {
                    TextField("Título do evento", text: $event.title)
                    TextField("Local (opcional)", text: $locationDraft)
                }

                Section("Data e Horário") {
                    DatePicker(
                        "Início",
                        selection: $event.startDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .onChange(of: event.startDate) { _, newStart in
                        if event.endDate <= newStart {
                            event.endDate = newStart.addingTimeInterval(3600)
                        }
                    }

                    DatePicker(
                        "Término",
                        selection: $event.endDate,
                        in: event.startDate...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }

                Section("Observações") {
                    TextEditor(text: $event.notes)
                        .frame(minHeight: 80)
                }
            }
            .navigationTitle("Editar Evento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        let cleanedLocation = locationDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        event.location = cleanedLocation.isEmpty ? nil : cleanedLocation
                        onSave()
                        dismiss()
                    }
                    .disabled(event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                locationDraft = event.location ?? ""
            }
        }
    }
}

struct NewEventEditorSheet: View {
    let onCreate: (String, Date, Date, String?, String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var startDate = Date().addingTimeInterval(3600)
    @State private var endDate = Date().addingTimeInterval(7200)
    @State private var location = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Compromisso") {
                    TextField("Título do evento", text: $title)
                    TextField("Local (opcional)", text: $location)
                }

                Section("Data e Horário") {
                    DatePicker("Início", selection: $startDate, displayedComponents: [.date, .hourAndMinute])
                        .onChange(of: startDate) { _, newStart in
                            if endDate <= newStart {
                                endDate = newStart.addingTimeInterval(3600)
                            }
                        }
                    DatePicker("Término", selection: $endDate, in: startDate..., displayedComponents: [.date, .hourAndMinute])
                }

                Section("Observações") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 80)
                }
            }
            .navigationTitle("Novo Evento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Adicionar") {
                        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanedTitle.isEmpty else { return }
                        let cleanedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
                        onCreate(
                            cleanedTitle,
                            startDate,
                            endDate,
                            cleanedLocation.isEmpty ? nil : cleanedLocation,
                            notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct TaskRowCard: View {
    let task: ExtractedTask
    let onToggle: () -> Void
    let onExportToReminders: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.isCompleted ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: task.isCompleted)

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(.subheadline.weight(.medium))
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)

                HStack(spacing: 8) {
                    Text(task.priority.label)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(task.priority.tint.opacity(0.14), in: Capsule())
                        .foregroundStyle(task.priority.tint)

                    if let due = task.dueDate {
                        Label(
                            due.formatted(date: .abbreviated, time: .shortened),
                            systemImage: "clock"
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 4)

            if task.exportedToRemindersID != nil {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Sincronizado com Lembretes")
            } else {
                Button(action: onExportToReminders) {
                    Image(systemName: "bell.badge")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .accessibilityLabel("Enviar para Lembretes")
            }
        }
        .padding(10)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct EventRowCard: View {
    let event: ExtractedEvent
    var onEdit: (() -> Void)? = nil
    let onExportToCalendar: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                onEdit?()
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(spacing: 2) {
                        Text(event.startDate, format: .dateTime.month(.abbreviated))
                            .font(.caption2.weight(.bold))
                            .textCase(.uppercase)
                            .foregroundStyle(.blue)
                        Text(event.startDate, format: .dateTime.day())
                            .font(.title3.weight(.bold).monospacedDigit())
                    }
                    .frame(width: 46, height: 48)
                    .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)

                        Text(
                            "\(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened))"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        if let location = event.location, !location.isEmpty {
                            Label(location, systemImage: "mappin.and.ellipse")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if event.isSyncedToCalendar {
                Label("Salvo", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Button(action: onExportToCalendar) {
                    Label("Calendário", systemImage: "calendar.badge.plus")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
