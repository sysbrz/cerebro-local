import AVFoundation
import EventKit
import Foundation
import Speech
import SwiftUI

struct OnboardingView: View {
    let onFinish: () -> Void

    @Environment(VoiceNoteCoordinator.self) private var coordinator
    @State private var currentPage = 0
    @State private var micGranted = false
    @State private var speechGranted = false
    @State private var calendarGranted = false
    @State private var isRequestingPermissions = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Pular") {
                    onFinish()
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)

            TabView(selection: $currentPage) {
                onboardingPage(
                    icon: "message.badge.waveform.fill",
                    accent: Color(red: 0.14, green: 0.72, blue: 0.39),
                    title: "Áudios do WhatsApp\nviram ação em segundos",
                    subtitle: "Encaminhe áudios longos pelo menu Compartilhar ou grave ideias na rua usando o Botão de Ação e a Tela de Bloqueio do iPhone 18.",
                    highlights: [
                        ("list.bullet.rectangle.portrait.fill", "Resumo direto em tópicos clicáveis"),
                        ("checklist", "Extração automática de tarefas e prioridades"),
                        ("calendar.badge.plus", "Datas enviadas direto para o seu Calendário")
                    ]
                )
                .tag(0)

                onboardingPage(
                    icon: "lock.shield.fill",
                    accent: .green,
                    title: "Privacidade Radical:\n0 bytes na nuvem",
                    subtitle: "Diferente de apps que enviam suas conversas para servidores externos, o Cérebro Local processa voz e IA 100% dentro do seu iPhone.",
                    highlights: [
                        ("cpu", LocalIntelligenceService.activeEngineDisplayName),
                        ("waveform", "Speech Framework nativo em Português (pt-BR)"),
                        ("magnifyingglass", "Busca instantânea no Spotlight sem sair do aparelho")
                    ]
                )
                .tag(1)

                permissionsPage
                    .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            VStack(spacing: 12) {
                if currentPage < 2 {
                    Button {
                        withAnimation(.snappy) {
                            currentPage += 1
                        }
                    } label: {
                        Text("Continuar")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        onFinish()
                    } label: {
                        Text("Começar a Usar o Cérebro Local")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func onboardingPage(
        icon: String,
        accent: Color,
        title: String,
        subtitle: String,
        highlights: [(String, String)]
    ) -> some View {
        VStack(spacing: 24) {
            Spacer(minLength: 16)

            Image(systemName: icon)
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 112, height: 112)
                .background(
                    LinearGradient(
                        colors: [accent, Color.indigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 30, style: .continuous)
                )
                .shadow(color: accent.opacity(0.32), radius: 16, y: 8)

            VStack(spacing: 10) {
                Text(title)
                    .font(.title.weight(.bold))
                    .multilineTextAlignment(.center)

                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(highlights.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 12) {
                        Image(systemName: item.0)
                            .font(.headline)
                            .foregroundStyle(accent)
                            .frame(width: 30)
                        Text(item.1)
                            .font(.subheadline.weight(.medium))
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private var permissionsPage: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 16)

            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 106, height: 106)
                .background(
                    LinearGradient(
                        colors: [Color.accentColor, .indigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 28, style: .continuous)
                )

            VStack(spacing: 8) {
                Text("Permissões no iPhone")
                    .font(.title.weight(.bold))
                Text("Autorize o acesso local para gravar ideias, transcrever áudios e salvar compromissos no seu Calendário.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 12) {
                PermissionStatusRow(
                    icon: "mic.fill",
                    title: "Microfone",
                    detail: "Para capturar ideias pela Tela de Bloqueio e Botão de Ação",
                    isGranted: micGranted
                )
                PermissionStatusRow(
                    icon: "waveform",
                    title: "Reconhecimento de Fala",
                    detail: "Para transcrever áudios em Português 100% offline",
                    isGranted: speechGranted
                )
                PermissionStatusRow(
                    icon: "calendar",
                    title: "Calendário & Lembretes",
                    detail: "Para salvar automaticamente datas e tarefas extraídas",
                    isGranted: calendarGranted
                )
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            Button {
                requestAllPermissions()
            } label: {
                HStack(spacing: 8) {
                    if isRequestingPermissions {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "hand.raised.fill")
                    }
                    Text("Autorizar Permissões Agora")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.bordered)
            .disabled(isRequestingPermissions)

            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private func requestAllPermissions() {
        isRequestingPermissions = true
        Task {
            defer { isRequestingPermissions = false }
            micGranted = await AVAudioApplication.requestRecordPermission()
            speechGranted = await SpeechTranscriptionService.requestAuthorization()
            let cal = (try? await coordinator.calendarService.requestCalendarAccess()) ?? false
            let rem = (try? await coordinator.calendarService.requestRemindersAccess()) ?? false
            calendarGranted = cal || rem
        }
    }
}

private struct PermissionStatusRow: View {
    let icon: String
    let title: String
    let detail: String
    let isGranted: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(isGranted ? .green : Color.accentColor)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: isGranted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isGranted ? .green : .secondary)
        }
    }
}
