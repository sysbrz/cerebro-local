import Foundation
import SwiftData
import SwiftUI

struct CalendarEventsView: View {
    @Environment(VoiceNoteCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var modelContext

    @Query(sort: [SortDescriptor(\ExtractedEvent.startDate, order: .forward)])
    private var events: [ExtractedEvent]

    @State private var isSyncingAll = false
    @State private var editingEvent: ExtractedEvent?
    @State private var alertMessage: String?

    private var unsyncedEvents: [ExtractedEvent] {
        events.filter { !$0.isSyncedToCalendar }
    }

    var body: some View {
        NavigationStack {
            Group {
                if events.isEmpty {
                    ContentUnavailableView(
                        "Nenhuma data extraída ainda",
                        systemImage: "calendar.badge.clock",
                        description: Text("Quando alguém mencionar uma reunião, consulta ou prazo em um áudio, o Cérebro Local extrai a data e prepara o evento para o seu Calendário.")
                    )
                } else {
                    List {
                        if !unsyncedEvents.isEmpty {
                            Section {
                                Button {
                                    syncAllEvents()
                                } label: {
                                    HStack {
                                        if isSyncingAll {
                                            ProgressView()
                                                .controlSize(.small)
                                        } else {
                                            Image(systemName: "calendar.badge.plus")
                                        }
                                        Text("Adicionar \(unsyncedEvents.count) evento(s) ao Calendário")
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                    }
                                }
                                .disabled(isSyncingAll)
                            }
                        }

                        Section("Compromissos detectados") {
                            ForEach(events) { event in
                                VStack(alignment: .leading, spacing: 6) {
                                    EventRowCard(
                                        event: event,
                                        onEdit: {
                                            editingEvent = event
                                        },
                                        onExportToCalendar: {
                                            syncSingleEvent(event)
                                        }
                                    )

                                    if let parentNote = event.note {
                                        NavigationLink(destination: VoiceNoteDetailView(note: parentNote)) {
                                            HStack(spacing: 5) {
                                                Image(systemName: parentNote.source.systemImage)
                                                    .foregroundStyle(parentNote.source.badgeColor)
                                                Text("Áudio: \(parentNote.title)")
                                                    .lineLimit(1)
                                            }
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .padding(.leading, 4)
                                        }
                                    }
                                }
                                .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
                            }
                            .onDelete(perform: deleteEvents)
                        }
                    }
                }
            }
            .navigationTitle("Agenda")
            .sheet(item: $editingEvent) { event in
                EventEditorSheet(event: event) {
                    try? modelContext.save()
                    coordinator.refreshWidgetSnapshot(modelContext: modelContext)
                }
                .presentationDetents([.medium, .large])
            }
            .alert("Calendário", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private func syncSingleEvent(_ event: ExtractedEvent) {
        Task {
            do {
                _ = try await coordinator.calendarService.exportEventToCalendar(event)
                try? modelContext.save()
                coordinator.bannerMessage = "Evento salvo no Calendário do iPhone!"
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func syncAllEvents() {
        isSyncingAll = true
        Task {
            defer { isSyncingAll = false }
            var saved = 0
            for event in unsyncedEvents {
                do {
                    _ = try await coordinator.calendarService.exportEventToCalendar(event)
                    saved += 1
                } catch {
                    alertMessage = error.localizedDescription
                    break
                }
            }
            try? modelContext.save()
            if saved > 0 {
                coordinator.bannerMessage = "\(saved) evento(s) adicionados ao Calendário!"
            }
        }
    }

    private func deleteEvents(offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(events[index])
        }
        try? modelContext.save()
        coordinator.refreshWidgetSnapshot(modelContext: modelContext)
    }
}
