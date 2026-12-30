import CoreSpotlight
import Foundation
import SwiftData
import SwiftUI

@main
struct AppleAppApp: App {
    @State private var coordinator = VoiceNoteCoordinator()
    @Environment(\.scenePhase) private var scenePhase

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            VoiceNote.self,
            ExtractedTask.self,
            ExtractedEvent.self
        ])

        let storeURL = AppConstants.sharedContainerURL
            .appendingPathComponent("CerebroLocal.store")
        let configuration = ModelConfiguration(
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )

        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Fallback to default local container if App Group store cannot be opened
            let fallbackConfig = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
            do {
                return try ModelContainer(for: schema, configurations: [fallbackConfig])
            } catch {
                fatalError("Não foi possível inicializar o banco local SwiftData: \(error)")
            }
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(coordinator)
                .onOpenURL { url in
                    coordinator.handleDeepLink(url, modelContext: sharedModelContainer.mainContext)
                }
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    if let noteID = SpotlightIndexService.noteID(from: activity) {
                        coordinator.selectedNoteIDToOpen = noteID
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        coordinator.checkPendingIntentActions(
                            modelContext: sharedModelContainer.mainContext
                        )
                    }
                }
                .task {
                    coordinator.checkPendingIntentActions(
                        modelContext: sharedModelContainer.mainContext
                    )
                    coordinator.refreshWidgetSnapshot(
                        modelContext: sharedModelContainer.mainContext
                    )
                }
        }
        .modelContainer(sharedModelContainer)
    }
}
