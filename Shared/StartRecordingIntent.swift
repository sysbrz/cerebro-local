import AppIntents
import Foundation

public struct StartVoiceCaptureIntent: AppIntent {
    public static let title: LocalizedStringResource = "Gravar Ideia no Cérebro Local"
    public static let description = IntentDescription(
        "Abre o Cérebro Local imediatamente em modo de gravação para capturar ideias ou lembretes de voz com transcrição local."
    )
    public static let openAppWhenRun: Bool = true

    @Parameter(title: "Origem", default: "actionButton")
    public var source: String

    public init() {
        self.source = "actionButton"
    }

    public init(source: String) {
        self.source = source
    }

    public func perform() async throws -> some IntentResult {
        AppConstants.setPendingRecordSource(source)
        return .result()
    }
}
