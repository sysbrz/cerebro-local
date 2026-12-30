import Foundation
import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(VoiceNoteCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<ExtractedTask> { !$0.isCompleted })
    private var pendingTasks: [ExtractedTask]

    @Query
    private var allEvents: [ExtractedEvent]

    @State private var selectedTab = 0
    @AppStorage("cerebrolocal.hasCompletedOnboarding") private var hasCompletedOnboarding = false

    private var unsyncedEventsCount: Int {
        allEvents.filter { !$0.isSyncedToCalendar }.count
    }

    var body: some View {
        @Bindable var bindableCoordinator = coordinator

        TabView(selection: $selectedTab) {
            Tab("Cérebro", systemImage: "brain.head.profile", value: 0) {
                BrainFeedView()
            }

            Tab("Tarefas", systemImage: "checklist", value: 1) {
                TasksHubView()
            }
            .badge(pendingTasks.count)

            Tab("Agenda", systemImage: "calendar.badge.clock", value: 2) {
                CalendarEventsView()
            }
            .badge(unsyncedEventsCount)

            Tab("Ajustes", systemImage: "shield.lefthalf.filled", value: 3) {
                SettingsPrivacyView()
            }
        }
        .sheet(isPresented: $bindableCoordinator.isPresentingRecorder) {
            RecordingSheetView(
                source: coordinator.activeRecordingSource ?? .mic
            )
            .environment(coordinator)
            .presentationDetents([.large])
            .interactiveDismissDisabled(false)
        }
        .fullScreenCover(isPresented: Binding(
            get: { !hasCompletedOnboarding },
            set: { if !$0 { hasCompletedOnboarding = true } }
        )) {
            OnboardingView {
                hasCompletedOnboarding = true
            }
            .environment(coordinator)
        }
        .overlay(alignment: .top) {
            if let message = coordinator.bannerMessage {
                ToastBannerView(message: message) {
                    withAnimation(.snappy) {
                        coordinator.bannerMessage = nil
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(3.5))
                    withAnimation(.snappy) {
                        if coordinator.bannerMessage == message {
                            coordinator.bannerMessage = nil
                        }
                    }
                }
            }
        }
    }
}

private struct ToastBannerView: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.green)
            Text(message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}

#Preview {
    ContentView()
        .environment(VoiceNoteCoordinator())
        .modelContainer(for: [VoiceNote.self, ExtractedTask.self, ExtractedEvent.self], inMemory: true)
}
