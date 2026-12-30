import Foundation
import SwiftData
import SwiftUI

struct TasksHubView: View {
    @Environment(VoiceNoteCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var modelContext

    @Query(sort: [SortDescriptor(\ExtractedTask.createdAt, order: .reverse)])
    private var tasks: [ExtractedTask]

    @State private var filter: TaskFilter = .pending
    @State private var alertMessage: String?

    enum TaskFilter: String, CaseIterable, Identifiable {
        case pending = "Pendentes"
        case completed = "Concluídas"
        case all = "Todas"
        var id: String { rawValue }
    }

    private var filteredTasks: [ExtractedTask] {
        switch filter {
        case .pending: return tasks.filter { !$0.isCompleted }
        case .completed: return tasks.filter { $0.isCompleted }
        case .all: return tasks
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Filtro", selection: $filter) {
                    ForEach(TaskFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if filteredTasks.isEmpty {
                    ContentUnavailableView(
                        filter == .completed ? "Nenhuma tarefa concluída" : "Tudo em dia!",
                        systemImage: filter == .completed ? "checklist" : "checkmark.seal.fill",
                        description: Text("As tarefas mencionadas nos seus áudios do WhatsApp e gravações aparecem automaticamente aqui.")
                    )
                } else {
                    List {
                        ForEach(filteredTasks) { task in
                            VStack(alignment: .leading, spacing: 6) {
                                TaskRowCard(
                                    task: task,
                                    onToggle: {
                                        task.isCompleted.toggle()
                                        try? modelContext.save()
                                        coordinator.refreshWidgetSnapshot(modelContext: modelContext)
                                    },
                                    onExportToReminders: {
                                        exportToReminders(task)
                                    }
                                )

                                if let parentNote = task.note {
                                    NavigationLink(destination: VoiceNoteDetailView(note: parentNote)) {
                                        HStack(spacing: 5) {
                                            Image(systemName: parentNote.source.systemImage)
                                                .foregroundStyle(parentNote.source.badgeColor)
                                            Text("Origem: \(parentNote.title)")
                                                .lineLimit(1)
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 4)
                                    }
                                }
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        }
                        .onDelete(perform: deleteTasks)
                    }
                    .listStyle(.plain)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Tarefas")
            .alert("Lembretes", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private func exportToReminders(_ task: ExtractedTask) {
        Task {
            do {
                _ = try await coordinator.calendarService.exportTaskToReminders(task)
                try? modelContext.save()
                coordinator.bannerMessage = "Tarefa enviada para os Lembretes do iOS."
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func deleteTasks(offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(filteredTasks[index])
        }
        try? modelContext.save()
        coordinator.refreshWidgetSnapshot(modelContext: modelContext)
    }
}
