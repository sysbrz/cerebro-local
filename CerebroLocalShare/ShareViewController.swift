import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private var hostingController: UIHostingController<ShareSheetContentView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let state = ShareImportState()
        let contentView = ShareSheetContentView(
            state: state,
            onOpenApp: { [weak self] in
                self?.openHostAppAndComplete()
            },
            onCancel: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            }
        )

        let host = UIHostingController(rootView: contentView)
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host

        Task {
            await processSharedItems(state: state)
        }
    }

    private func processSharedItems(state: ShareImportState) async {
        guard let extensionItems = extensionContext?.inputItems as? [NSExtensionItem] else {
            state.status = .error("Nenhum arquivo de áudio encontrado.")
            return
        }

        let providers = extensionItems.flatMap { $0.attachments ?? [] }
        guard !providers.isEmpty else {
            state.status = .error("Nenhum conteúdo compatível foi compartilhado.")
            return
        }

        let inbox = SharedInboxManager()
        var savedCount = 0
        var lastFileName: String?

        let audioTypes = [
            UTType.audio.identifier,
            UTType.mpeg4Audio.identifier,
            UTType.mp3.identifier,
            UTType.wav.identifier,
            "org.xiph.opus",
            "org.xiph.ogg",
            UTType.fileURL.identifier
        ]

        for provider in providers {
            if let matchingType = audioTypes.first(where: { provider.hasItemConformingToTypeIdentifier($0) }) {
                if let url = await loadFileURL(from: provider, typeIdentifier: matchingType) {
                    do {
                        let item = try inbox.enqueueAudio(
                            from: url,
                            originalName: url.lastPathComponent,
                            source: "whatsapp"
                        )
                        savedCount += 1
                        lastFileName = item.originalFileName
                    } catch {
                        // Continue checking other attachments
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                if let text = await loadText(from: provider), !text.isEmpty {
                    do {
                        _ = try inbox.enqueueText(text, source: "whatsapp")
                        savedCount += 1
                        lastFileName = "Mensagem de texto"
                    } catch {
                        // Ignore and continue
                    }
                }
            }
        }

        if savedCount > 0 {
            state.importedCount = savedCount
            state.fileName = lastFileName
            state.status = .ready
        } else {
            state.status = .error("Compartilhe um áudio do WhatsApp (.opus, .m4a, .mp3, .wav) ou texto.")
        }
    }

    private func loadFileURL(from provider: NSItemProvider, typeIdentifier: String) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                // Copy immediately to temp because the system deletes the callback URL after returning
                let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
                let tempCopy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(UUID().uuidString).\(ext)")
                do {
                    try FileManager.default.copyItem(at: url, to: tempCopy)
                    continuation.resume(returning: tempCopy)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadText(from provider: NSItemProvider) async -> String? {
        guard provider.canLoadObject(ofClass: NSString.self) else { return nil }
        return await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: NSString.self) { item, _ in
                if let text = item as? String {
                    continuation.resume(returning: text)
                } else if let nsString = item as? NSString {
                    continuation.resume(returning: nsString as String)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func openHostAppAndComplete() {
        let deepLink = AppConstants.deepLinkURL(for: .importInbox)
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(deepLink, options: [:], completionHandler: nil)
                break
            }
            responder = current.next
        }
        extensionContext?.completeRequest(returningItems: nil)
    }
}

@Observable
final class ShareImportState {
    enum Status {
        case loading
        case ready
        case error(String)
    }

    var status: Status = .loading
    var importedCount = 0
    var fileName: String?
}

private struct ShareSheetContentView: View {
    let state: ShareImportState
    let onOpenApp: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Capsule()
                .fill(.secondary.opacity(0.35))
                .frame(width: 40, height: 5)
                .padding(.top, 10)

            HStack(spacing: 12) {
                Image(systemName: "brain.head.profile")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(
                        LinearGradient(
                            colors: [.indigo, .purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Cérebro Local")
                        .font(.headline)
                    Label("100% no iPhone • Privacidade total", systemImage: "lock.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                Spacer()
            }

            switch state.status {
            case .loading:
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("Importando áudio do WhatsApp localmente...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 20)

            case .ready:
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(.green)

                    Text(
                        state.importedCount == 1
                            ? "Áudio pronto para transcrever e resumir!"
                            : "\(state.importedCount) áudios prontos para resumir!"
                    )
                    .font(.headline)
                    .multilineTextAlignment(.center)

                    if let fileName = state.fileName {
                        Text(fileName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, 8)

                VStack(spacing: 10) {
                    Button(action: onOpenApp) {
                        Label("Abrir e Transcrever Agora", systemImage: "sparkles")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Concluir em segundo plano", action: onCancel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

            case .error(let message):
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.orange)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Fechar", action: onCancel)
                        .buttonStyle(.bordered)
                }
                .padding(.vertical, 12)
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
