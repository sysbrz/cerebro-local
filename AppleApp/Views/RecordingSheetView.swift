import Foundation
import SwiftData
import SwiftUI

struct RecordingSheetView: View {
    let source: AudioSource

    @Environment(VoiceNoteCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var recorder = AudioRecorderService()
    @State private var startupError: String?
    @State private var isManualFallbackMode = false
    @State private var manualText = ""
    @State private var isFinishing = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                headerBadges

                if isManualFallbackMode {
                    manualTextCaptureView
                } else {
                    liveAudioCaptureView
                }

                Spacer(minLength: 8)

                actionControls
            }
            .padding(20)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Captura Rápida")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        recorder.cancelRecording()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isManualFallbackMode ? "Usar Voz" : "Digitar") {
                        withAnimation(.snappy) {
                            if !isManualFallbackMode {
                                recorder.cancelRecording()
                                isManualFallbackMode = true
                            } else {
                                isManualFallbackMode = false
                                Task { await beginRecording() }
                            }
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
            }
            .task {
                if !isManualFallbackMode {
                    await beginRecording()
                }
            }
            .onDisappear {
                if recorder.isRecording && !isFinishing {
                    recorder.cancelRecording()
                }
            }
        }
    }

    private var headerBadges: some View {
        HStack(spacing: 8) {
            Label(source.label, systemImage: source.systemImage)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(source.badgeColor.opacity(0.15), in: Capsule())
                .foregroundStyle(source.badgeColor)

            Label(
                recorder.isUsingOnDeviceSpeech ? "Speech Local (pt-BR)" : "Speech iOS (pt-BR)",
                systemImage: "lock.shield.fill"
            )
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.green.opacity(0.14), in: Capsule())
            .foregroundStyle(.green)
        }
    }

    private var liveAudioCaptureView: some View {
        VStack(spacing: 20) {
            // Timer
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(recorder.isPaused ? Color.orange : Color.red)
                        .frame(width: 10, height: 10)
                        .opacity(recorder.isRecording ? 1 : 0.3)

                    Text(recorder.isPaused ? "PAUSADO" : (recorder.isRecording ? "GRAVANDO NO IPHONE" : "PREPARANDO..."))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .tracking(1.1)
                }

                Text(formatElapsed(recorder.elapsedTime))
                    .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
            }

            // Live Waveform
            WaveformVisualizerView(
                samples: recorder.waveformSamples,
                isActive: recorder.isRecording && !recorder.isPaused
            )
            .frame(height: 82)
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            if let startupError {
                VStack(spacing: 12) {
                    Label(startupError, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 10) {
                        Button("Tentar novamente") {
                            Task { await beginRecording() }
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Digitar ideia") {
                            isManualFallbackMode = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                // Live Transcript Box
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Transcrição ao vivo", systemImage: "captions.bubble.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("100% offline")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    ScrollView {
                        Text(
                            recorder.liveTranscript.isEmpty
                                ? "Fale naturalmente suas ideias, tarefas ou compromissos (ex: \"Reunião com João amanhã às 15h e preciso pagar a fatura hoje\")..."
                                : recorder.liveTranscript
                        )
                        .font(.body)
                        .foregroundStyle(recorder.liveTranscript.isEmpty ? .tertiary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 130, maxHeight: 220)
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private var manualTextCaptureView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Digite ou cole o texto da sua ideia ou transcrição:")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextEditor(text: $manualText)
                .padding(10)
                .frame(minHeight: 220)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private var actionControls: some View {
        Group {
            if isManualFallbackMode {
                Button {
                    let cleaned = manualText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleaned.isEmpty else { return }
                    isFinishing = true
                    dismiss()
                    Task {
                        let note = await coordinator.createQuickTextNote(
                            transcript: cleaned,
                            source: source,
                            modelContext: modelContext
                        )
                        coordinator.selectedNoteIDToOpen = note.id
                    }
                } label: {
                    Label("Resumir e Extrair Tarefas", systemImage: "sparkles")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(manualText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                HStack(spacing: 14) {
                    Button {
                        recorder.togglePause()
                    } label: {
                        Image(systemName: recorder.isPaused ? "play.fill" : "pause.fill")
                            .font(.title2)
                            .frame(width: 60, height: 60)
                            .background(Color(.secondarySystemGroupedBackground), in: Circle())
                    }
                    .disabled(!recorder.isRecording)
                    .accessibilityLabel(recorder.isPaused ? "Retomar gravação" : "Pausar gravação")

                    Button {
                        finishRecording()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "stop.circle.fill")
                                .font(.title2)
                            Text("Concluir e Resumir")
                                .font(.headline)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .background(
                            LinearGradient(
                                colors: [Color.accentColor, Color.indigo],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                    }
                    .disabled(!recorder.isRecording)
                }
            }
        }
    }

    private func beginRecording() async {
        startupError = nil
        do {
            try await recorder.startRecording(source: source, enableLiveTranscription: true)
        } catch {
            startupError = error.localizedDescription
        }
    }

    private func finishRecording() {
        isFinishing = true
        guard let result = recorder.stopRecording() else {
            dismiss()
            return
        }
        let created = coordinator.handleRecordedAudio(
            result: result,
            source: source,
            modelContext: modelContext
        )
        coordinator.selectedNoteIDToOpen = created.id
        dismiss()
    }

    private func formatElapsed(_ interval: TimeInterval) -> String {
        let totalTenths = Int(interval * 10)
        let minutes = totalTenths / 600
        let seconds = (totalTenths % 600) / 10
        let tenths = totalTenths % 10
        return String(format: "%02d:%02d.%d", minutes, seconds, tenths)
    }
}

private struct WaveformVisualizerView: View {
    let samples: [Float]
    let isActive: Bool

    var body: some View {
        GeometryReader { geometry in
            let barCount = max(1, samples.count)
            let spacing: CGFloat = 3
            let barWidth = max(2, (geometry.size.width - spacing * CGFloat(barCount - 1)) / CGFloat(barCount))

            HStack(alignment: .center, spacing: spacing) {
                ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                    Capsule()
                        .fill(
                            isActive
                                ? LinearGradient(
                                    colors: [Color.accentColor, Color.indigo],
                                    startPoint: .bottom,
                                    endPoint: .top
                                )
                                : LinearGradient(
                                    colors: [Color.secondary.opacity(0.4), Color.secondary.opacity(0.25)],
                                    startPoint: .bottom,
                                    endPoint: .top
                                )
                        )
                        .frame(
                            width: barWidth,
                            height: max(6, CGFloat(sample) * geometry.size.height)
                        )
                        .animation(.easeOut(duration: 0.1), value: sample)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
