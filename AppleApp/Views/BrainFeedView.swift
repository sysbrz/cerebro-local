import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct BrainFeedView: View {
    @Environment(VoiceNoteCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var modelContext

    @Query(sort: [
        SortDescriptor(\VoiceNote.createdAt, order: .reverse)
    ])
    private var notes: [VoiceNote]

    @State private var searchText = ""
    @State private var selectedSourceFilter: AudioSource?
    @State private var selectedCategoryFilter: NoteCategory?
    @State private var isShowingFileImporter = false
    @State private var isShowingQuickTextSheet = false
    @State private var quickTextInput = ""
    @State private var navigationPath: [VoiceNote] = []

    private var filteredNotes: [VoiceNote] {
        let matching = notes.filter { note in
            if let source = selectedSourceFilter, note.source != source {
                return false
            }
            if let category = selectedCategoryFilter, note.category != category {
                return false
            }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !query.isEmpty else { return true }
            if note.title.lowercased().contains(query) { return true }
            if note.transcript.lowercased().contains(query) { return true }
            if note.summaryBullets.contains(where: { $0.lowercased().contains(query) }) { return true }
            if note.tasks.contains(where: { $0.title.lowercased().contains(query) }) { return true }
            return false
        }
        return matching.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private var totalPendingTasks: Int {
        notes.reduce(0) { $0 + $1.pendingTasksCount }
    }

    private var totalUpcomingEvents: Int {
        let now = Date()
        return notes.reduce(0) { partial, note in
            partial + note.events.filter { $0.startDate >= now }.count
        }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(spacing: 16) {
                        privacyStatusCard
                        filterBar

                        if filteredNotes.isEmpty {
                            emptyStateView
                                .padding(.top, 24)
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredNotes) { note in
                                    NavigationLink(value: note) {
                                        VoiceNoteCardView(note: note)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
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
                                            Task {
                                                await coordinator.processNote(note, modelContext: modelContext)
                                            }
                                        } label: {
                                            Label("Reanalisar localmente", systemImage: "sparkles")
                                        }
                                        Divider()
                                        Button(role: .destructive) {
                                            deleteNote(note)
                                        } label: {
                                            Label("Apagar áudio", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 104)
                }
                .background(Color(.systemGroupedBackground))

                floatingRecordBar
                    .padding(.bottom, 14)
            }
            .navigationTitle("Cérebro Local")
            .searchable(text: $searchText, prompt: "Buscar em áudios, resumos e tarefas")
            .navigationDestination(for: VoiceNote.self) { note in
                VoiceNoteDetailView(note: note)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            isShowingFileImporter = true
                        } label: {
                            Label("Importar Áudio do WhatsApp / Arquivos", systemImage: "square.and.arrow.down")
                        }

                        Button {
                            quickTextInput = ""
                            isShowingQuickTextSheet = true
                        } label: {
                            Label("Colar Transcrição ou Ideia", systemImage: "text.bubble")
                        }

                        Divider()

                        Button {
                            Task {
                                await coordinator.insertDemoSamples(modelContext: modelContext)
                            }
                        } label: {
                            Label("Testar com Áudios de Exemplo", systemImage: "wand.and.stars")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("Importar ou criar nota")
                }
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .aiff],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    Task {
                        for url in urls {
                            await coordinator.importAudioFile(
                                from: url,
                                source: .whatsapp,
                                modelContext: modelContext
                            )
                        }
                    }
                }
            }
            .sheet(isPresented: $isShowingQuickTextSheet) {
                QuickTextNoteSheet(text: $quickTextInput) { submittedText in
                    Task {
                        let created = await coordinator.createQuickTextNote(
                            transcript: submittedText,
                            source: .whatsapp,
                            modelContext: modelContext
                        )
                        navigationPath.append(created)
                    }
                }
                .presentationDetents([.medium, .large])
            }
            .onChange(of: coordinator.selectedNoteIDToOpen) { _, newID in
                guard let id = newID else { return }
                if let match = notes.first(where: { $0.id == id }) {
                    navigationPath = [match]
                }
                coordinator.selectedNoteIDToOpen = nil
            }
        }
    }

    private var privacyStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.headline)
                    .foregroundStyle(.green)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Processamento 100% no iPhone")
                        .font(.subheadline.weight(.semibold))
                    Text(LocalIntelligenceService.activeEngineDisplayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Label("Offline", systemImage: "iphone.gen3")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.green.opacity(0.14), in: Capsule())
                    .foregroundStyle(.green)
            }

            HStack(spacing: 10) {
                MetricMiniPill(value: "\(notes.count)", label: "Áudios", icon: "waveform", tint: .accentColor)
                MetricMiniPill(value: "\(totalPendingTasks)", label: "Tarefas", icon: "checklist", tint: .orange)
                MetricMiniPill(value: "\(totalUpcomingEvents)", label: "Eventos", icon: "calendar", tint: .blue)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(
                    title: "Todos",
                    systemImage: "sparkles",
                    isSelected: selectedSourceFilter == nil && selectedCategoryFilter == nil
                ) {
                    withAnimation(.snappy) {
                        selectedSourceFilter = nil
                        selectedCategoryFilter = nil
                    }
                }

                FilterChip(
                    title: "WhatsApp",
                    systemImage: AudioSource.whatsapp.systemImage,
                    tint: AudioSource.whatsapp.badgeColor,
                    isSelected: selectedSourceFilter == .whatsapp
                ) {
                    withAnimation(.snappy) {
                        selectedSourceFilter = selectedSourceFilter == .whatsapp ? nil : .whatsapp
                    }
                }

                FilterChip(
                    title: "Gravações",
                    systemImage: AudioSource.mic.systemImage,
                    tint: .accentColor,
                    isSelected: selectedSourceFilter == .mic
                ) {
                    withAnimation(.snappy) {
                        selectedSourceFilter = selectedSourceFilter == .mic ? nil : .mic
                    }
                }

                ForEach([NoteCategory.ideia, .reuniao, .trabalho, .financas, .saude]) { category in
                    FilterChip(
                        title: category.label,
                        systemImage: category.systemImage,
                        tint: category.tint,
                        isSelected: selectedCategoryFilter == category
                    ) {
                        withAnimation(.snappy) {
                            selectedCategoryFilter = selectedCategoryFilter == category ? nil : category
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.badge.magnifyingglass")
                .font(.system(size: 46))
                .foregroundStyle(Color.accentColor)
                .padding(.top, 8)

            VStack(spacing: 6) {
                Text(notes.isEmpty ? "Seu Cérebro Local está pronto" : "Nenhum áudio encontrado")
                    .font(.title3.weight(.bold))

                Text(
                    notes.isEmpty
                        ? "Compartilhe um áudio longo do WhatsApp pelo menu Compartilhar ou grave uma ideia na rua. Tudo é transcrito e resumido no seu iPhone."
                        : "Tente limpar os filtros ou buscar por outra palavra."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
            }

            if notes.isEmpty {
                VStack(spacing: 10) {
                    Button {
                        coordinator.presentRecorder(source: .mic)
                    } label: {
                        Label("Gravar primeira ideia", systemImage: "mic.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)

                    HStack(spacing: 10) {
                        Button {
                            isShowingFileImporter = true
                        } label: {
                            Label("Importar Áudio", systemImage: "square.and.arrow.down")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            Task {
                                await coordinator.insertDemoSamples(modelContext: modelContext)
                            }
                        } label: {
                            Label("Carregar Exemplos", systemImage: "wand.and.stars")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(24)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var floatingRecordBar: some View {
        HStack(spacing: 12) {
            Button {
                isShowingFileImporter = true
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .font(.title3.weight(.semibold))
                    .frame(width: 50, height: 50)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(.primary.opacity(0.08), lineWidth: 1))
            }
            .accessibilityLabel("Importar áudio do WhatsApp")

            Button {
                coordinator.presentRecorder(source: .mic)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "mic.fill")
                        .font(.title3.weight(.semibold))
                    Text("Gravar Ideia")
                        .font(.headline)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .frame(height: 54)
                .background(
                    LinearGradient(
                        colors: [Color.accentColor, Color.indigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Capsule()
                )
                .shadow(color: Color.accentColor.opacity(0.35), radius: 12, y: 6)
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: coordinator.isPresentingRecorder)
        }
    }

    private func deleteNote(_ note: VoiceNote) {
        coordinator.deleteNote(note, modelContext: modelContext)
    }
}

private struct MetricMiniPill: View {
    let value: String
    let label: String
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct FilterChip: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                isSelected ? tint.opacity(0.18) : Color(.secondarySystemGroupedBackground),
                in: Capsule()
            )
            .foregroundStyle(isSelected ? tint : .primary)
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? tint.opacity(0.5) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct VoiceNoteCardView: View {
    let note: VoiceNote

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: note.source.systemImage)
                        .font(.caption2.weight(.bold))
                    Text(note.source.label)
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(note.source.badgeColor.opacity(0.14), in: Capsule())
                .foregroundStyle(note.source.badgeColor)

                HStack(spacing: 4) {
                    Image(systemName: note.category.systemImage)
                        .font(.caption2)
                    Text(note.category.label)
                        .font(.caption2.weight(.medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(note.category.tint.opacity(0.12), in: Capsule())
                .foregroundStyle(note.category.tint)

                Spacer()

                if note.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if note.duration > 0 {
                    Text(note.formattedDuration)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Text(note.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)

            if note.processingStatus == .transcribing || note.processingStatus == .analyzing {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(note.processingStatus.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if note.processingStatus == .failed {
                Label(note.errorMessage ?? "Erro ao processar", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if !note.summaryBullets.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(note.summaryBullets.prefix(3).enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .top, spacing: 6) {
                            Circle()
                                .fill(Color.accentColor.opacity(0.8))
                                .frame(width: 5, height: 5)
                                .padding(.top, 6)
                            Text(bullet)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                Text(note.createdAt, format: .dateTime.day().month(.abbreviated).hour().minute())
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                Spacer()

                if !note.tasks.isEmpty {
                    Label("\(note.pendingTasksCount)/\(note.tasks.count) tarefas", systemImage: "checkmark.circle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }

                if !note.events.isEmpty {
                    Label("\(note.events.count) agenda", systemImage: "calendar")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.blue)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct QuickTextNoteSheet: View {
    @Binding var text: String
    let onSubmit: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Cole uma mensagem ou digite uma ideia rápida. O Cérebro Local vai gerar o resumo em tópicos, tarefas e datas sem sair do seu iPhone.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                TextEditor(text: $text)
                    .padding(10)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(minHeight: 160)
            }
            .padding()
            .navigationTitle("Nova Nota Rápida")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Organizar") {
                        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleaned.isEmpty else { return }
                        dismiss()
                        onSubmit(cleaned)
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
