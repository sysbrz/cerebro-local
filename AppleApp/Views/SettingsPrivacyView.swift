import EventKit
import Foundation
import Speech
import SwiftData
import SwiftUI

struct SettingsPrivacyView: View {
    @Environment(VoiceNoteCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var modelContext

    @Query private var notes: [VoiceNote]

    @State private var autoSyncCalendar = AppConstants.sharedDefaults.bool(forKey: AppConstants.autoSyncCalendarKey)
    @State private var permissionNotice: String?
    @State private var isShowingOnboarding = false
    @State private var isConfirmingPurge = false
    @State private var storageBytes: Int64 = 0

    private var formattedStorageSize: String {
        ByteCountFormatter.string(fromByteCount: storageBytes, countStyle: .file)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "lock.shield.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.green)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Privacidade Total no iPhone")
                                .font(.headline)
                            Text("Zero servidores externos. Zero nuvem. Seus áudios do WhatsApp, transcrições e resumos nunca saem do aparelho.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)

                    LabeledContent("Dados enviados à nuvem") {
                        Text("0 bytes")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.green)
                    }

                    LabeledContent("Áudios armazenados localmente") {
                        Text("\(notes.count)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }

                    LabeledContent("Espaço usado por arquivos de áudio") {
                        Text(formattedStorageSize)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }

                    if storageBytes > 0 {
                        Button(role: .destructive) {
                            isConfirmingPurge = true
                        } label: {
                            Label("Liberar arquivos de áudio (manter resumos)", systemImage: "internaldrive")
                        }
                    }
                } header: {
                    Text("Garantia de Privacidade")
                }

                Section {
                    LabeledContent("Motor de Resumo") {
                        Text(LocalIntelligenceService.activeEngineDisplayName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(LocalIntelligenceService.isAppleIntelligenceAvailable ? .green : .secondary)
                    }

                    LabeledContent("Speech Framework (pt-BR)") {
                        Text(
                            SpeechTranscriptionService.supportsModernSpeechAnalyzer
                                ? "SpeechAnalyzer (iOS 27)"
                                : (SpeechTranscriptionService.supportsOnDevicePortuguese ? "Offline Ativo" : "Padrão iOS")
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.green)
                    }

                    LabeledContent("Busca no Spotlight") {
                        Text("Indexação Local Ativa")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.green)
                    }

                    Toggle(isOn: $autoSyncCalendar) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Agendar datas automaticamente")
                            Text("Salva no Calendário assim que uma data for extraída")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: autoSyncCalendar) { _, newValue in
                        coordinator.autoSyncCalendar = newValue
                    }
                } header: {
                    Text("Inteligência & Automação Local")
                }

                Section {
                    Button {
                        Task {
                            let speech = await SpeechTranscriptionService.requestAuthorization()
                            let cal = (try? await coordinator.calendarService.requestCalendarAccess()) ?? false
                            let rem = (try? await coordinator.calendarService.requestRemindersAccess()) ?? false
                            permissionNotice = "Fala: \(speech ? "OK" : "Negado") • Calendário: \(cal ? "OK" : "Negado") • Lembretes: \(rem ? "OK" : "Negado")"
                        }
                    } label: {
                        Label("Verificar permissões do iPhone", systemImage: "checkmark.shield")
                    }

                    if let permissionNotice {
                        Text(permissionNotice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Permissões Nativas")
                }

                Section {
                    SetupGuideRow(
                        icon: "message.badge.waveform.fill",
                        tint: Color(red: 0.14, green: 0.72, blue: 0.39),
                        title: "Áudios do WhatsApp (Share Sheet)",
                        detail: "Segure um áudio no WhatsApp → Encaminhar → toque no ícone Compartilhar → escolha \"Cérebro Local\"."
                    )

                    SetupGuideRow(
                        icon: "button.vertical.left.press.fill",
                        tint: .pink,
                        title: "Botão de Ação (iPhone 18)",
                        detail: "Ajustes → Botão de Ação → Atalho → escolha \"Gravar Ideia no Cérebro Local\" para capturar ideias com um toque."
                    )

                    SetupGuideRow(
                        icon: "lock.fill",
                        tint: .orange,
                        title: "Tela de Bloqueio & Central de Controle",
                        detail: "Segure a Tela de Bloqueio → Personalizar → adicione o controle ou widget \"Gravar Ideia\" do Cérebro Local."
                    )
                } header: {
                    Text("Integração Nativa iPhone 18")
                }

                Section {
                    Button {
                        Task {
                            await coordinator.insertDemoSamples(modelContext: modelContext)
                        }
                    } label: {
                        Label("Inserir 3 áudios de exemplo", systemImage: "wand.and.stars")
                    }

                    Button {
                        isShowingOnboarding = true
                    } label: {
                        Label("Rever tela de boas-vindas", systemImage: "sparkles.rectangle.stack")
                    }
                } header: {
                    Text("Testes Rápidos")
                }
            }
            .navigationTitle("Privacidade & Ajustes")
            .onAppear {
                storageBytes = coordinator.localAudioStorageBytes()
            }
            .sheet(isPresented: $isShowingOnboarding) {
                OnboardingView {
                    isShowingOnboarding = false
                }
                .environment(coordinator)
            }
            .confirmationDialog(
                "Liberar arquivos de áudio já transcritos?",
                isPresented: $isConfirmingPurge,
                titleVisibility: .visible
            ) {
                Button("Liberar espaço agora", role: .destructive) {
                    _ = coordinator.purgeTranscribedAudioFiles(notes: notes, modelContext: modelContext)
                    storageBytes = coordinator.localAudioStorageBytes()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Todos os resumos em tópicos, tarefas, datas e transcrições continuam salvos no iPhone.")
            }
        }
    }
}

private struct SetupGuideRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
