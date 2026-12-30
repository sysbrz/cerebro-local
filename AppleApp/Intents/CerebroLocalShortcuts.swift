import AppIntents
import Foundation

struct SaveQuickIdeaIntent: AppIntent {
    static let title: LocalizedStringResource = "Salvar Ideia Rápida no Cérebro Local"
    static let description = IntentDescription(
        "Salva um texto ou ideia ditada diretamente na fila local do Cérebro Local para resumir e extrair tarefas."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Ideia ou Lembrete")
    var texto: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let cleaned = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return .result(dialog: "Nenhum texto informado.")
        }
        let manager = SharedInboxManager()
        _ = try manager.enqueueText(cleaned, source: AudioSource.actionButton.rawValue)
        return .result(dialog: "Ideia salva localmente no Cérebro Local. Abra o app para ver o resumo e as tarefas.")
    }
}

struct CerebroLocalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartVoiceCaptureIntent(),
            phrases: [
                "Gravar ideia no \(.applicationName)",
                "Gravar áudio no \(.applicationName)",
                "Abrir gravação no \(.applicationName)"
            ],
            shortTitle: "Gravar Ideia",
            systemImageName: "mic.fill"
        )

        AppShortcut(
            intent: SaveQuickIdeaIntent(),
            phrases: [
                "Anotar ideia no \(.applicationName)",
                "Salvar lembrete no \(.applicationName)"
            ],
            shortTitle: "Anotar Ideia",
            systemImageName: "brain.head.profile"
        )
    }
}
