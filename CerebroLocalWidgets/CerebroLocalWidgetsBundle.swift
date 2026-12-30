import ActivityKit
import AppIntents
import Foundation
import SwiftUI
import WidgetKit

@main
struct CerebroLocalWidgetsBundle: WidgetBundle {
    var body: some Widget {
        QuickRecordControlWidget()
        CerebroLocalStatusWidget()
        RecordingLiveActivityWidget()
    }
}

// MARK: - Lock Screen & Control Center Quick Record Control (iPhone 18)

struct QuickRecordControlWidget: ControlWidget {
    static let kind = "WFP.AppleApp.QuickRecordControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: StartVoiceCaptureIntent(source: "lockscreen")) {
                Label("Gravar Ideia", systemImage: "mic.badge.plus")
            }
        }
        .displayName("Gravar no Cérebro Local")
        .description("Inicia uma gravação instantânea com transcrição e resumo 100% locais.")
    }
}

// MARK: - Lock Screen & Home Screen Status Widget

struct CerebroLocalEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct CerebroLocalProvider: TimelineProvider {
    func placeholder(in context: Context) -> CerebroLocalEntry {
        CerebroLocalEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (CerebroLocalEntry) -> Void) {
        let snapshot = context.isPreview ? WidgetSnapshot.placeholder : WidgetSnapshotStore.load()
        completion(CerebroLocalEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CerebroLocalEntry>) -> Void) {
        let entry = CerebroLocalEntry(date: .now, snapshot: WidgetSnapshotStore.load())
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

struct CerebroLocalStatusWidget: Widget {
    static let kind = "WFP.AppleApp.StatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: CerebroLocalProvider()) { entry in
            CerebroLocalWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Cérebro Local")
        .description("Grave ideias direto da Tela de Bloqueio e acompanhe tarefas extraídas dos seus áudios.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .systemSmall,
            .systemMedium
        ])
    }
}

private struct CerebroLocalWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CerebroLocalEntry

    private var recordDeepLink: URL {
        AppConstants.deepLinkURL(for: .record(source: "lockscreen"))
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: "mic.fill")
                        .font(.headline)
                    if entry.snapshot.pendingTasksCount > 0 {
                        Text("\(entry.snapshot.pendingTasksCount)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                    }
                }
            }
            .widgetURL(recordDeepLink)

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "brain.head.profile")
                    Text("Cérebro Local")
                        .font(.caption.weight(.bold))
                }
                if let nextTask = entry.snapshot.nextTaskTitle {
                    Text(nextTask)
                        .font(.caption2)
                        .lineLimit(2)
                } else {
                    Text("Toque para gravar uma ideia offline")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(recordDeepLink)

        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "brain.head.profile")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.indigo)
                    Spacer()
                    Image(systemName: "lock.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                Spacer(minLength: 0)

                Text("\(entry.snapshot.pendingTasksCount) tarefas")
                    .font(.headline.monospacedDigit())
                Text("\(entry.snapshot.upcomingEventsCount) eventos • \(entry.snapshot.totalNotes) áudios")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Link(destination: recordDeepLink) {
                    Label("Gravar", systemImage: "mic.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.indigo, in: Capsule())
                        .foregroundStyle(.white)
                }
            }

        default:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "brain.head.profile")
                            .foregroundStyle(.indigo)
                        Text("Cérebro Local")
                            .font(.subheadline.weight(.bold))
                    }

                    if let title = entry.snapshot.latestNoteTitle {
                        Text(title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }

                    Text(
                        entry.snapshot.latestNoteSummary
                            ?? "Compartilhe áudios do WhatsApp ou grave uma ideia na rua."
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)

                    Spacer(minLength: 0)

                    HStack(spacing: 10) {
                        Label("\(entry.snapshot.pendingTasksCount) tarefas", systemImage: "checklist")
                        Label("\(entry.snapshot.upcomingEventsCount) agenda", systemImage: "calendar")
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                }

                Link(destination: recordDeepLink) {
                    VStack(spacing: 6) {
                        Image(systemName: "mic.fill")
                            .font(.title2)
                        Text("Gravar")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 78)
                    .frame(maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [.indigo, .purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                }
            }
        }
    }
}

// MARK: - Dynamic Island & Lock Screen Live Activity

struct RecordingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            LockScreenRecordingBanner(context: context)
                .activityBackgroundTint(.black.opacity(0.86))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(AppConstants.deepLinkURL(for: .record(source: "lockscreen")))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.isPaused ? "pause.circle.fill" : "mic.fill")
                            .foregroundStyle(context.state.isPaused ? .orange : .red)
                        Text(context.attributes.sourceLabel)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    LiveDurationLabel(state: context.state)
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(context.state.isPaused ? .orange : .white)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .font(.caption2)
                            .foregroundStyle(.green)

                        Text(
                            context.state.transcriptPreview.isEmpty
                                ? "Gravando e transcrevendo 100% no iPhone..."
                                : context.state.transcriptPreview
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                        Spacer(minLength: 0)
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "waveform")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(context.state.isPaused ? .orange : .red)
            } compactTrailing: {
                LiveDurationLabel(state: context.state)
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(context.state.isPaused ? .orange : .white)
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "mic.fill")
                    .foregroundStyle(context.state.isPaused ? .orange : .red)
            }
            .widgetURL(AppConstants.deepLinkURL(for: .record(source: "lockscreen")))
        }
    }
}

private struct LockScreenRecordingBanner: View {
    let context: ActivityViewContext<RecordingActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: context.state.isPaused ? "pause.circle.fill" : "mic.circle.fill")
                    .font(.title2)
                    .foregroundStyle(context.state.isPaused ? .orange : .red)

                VStack(alignment: .leading, spacing: 1) {
                    Text(context.state.isPaused ? "Gravação Pausada" : "Cérebro Local Gravando")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Label("\(context.attributes.sourceLabel) • 100% no iPhone", systemImage: "lock.shield.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }

                Spacer()

                LiveDurationLabel(state: context.state)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
            }

            if !context.state.transcriptPreview.isEmpty {
                Text(context.state.transcriptPreview)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(2)
            }
        }
        .padding(14)
    }
}

private struct LiveDurationLabel: View {
    let state: RecordingActivityAttributes.ContentState

    var body: some View {
        if state.isPaused {
            let total = max(0, Int(state.accumulatedSeconds.rounded()))
            Text(String(format: "%d:%02d", total / 60, total % 60))
        } else {
            let adjustedStart = state.recordingStartDate.addingTimeInterval(-state.accumulatedSeconds)
            Text(timerInterval: adjustedStart...Date.distantFuture, countsDown: false)
        }
    }
}
