import EventKit
import Foundation
import Observation

enum CalendarSyncError: LocalizedError {
    case calendarAccessDenied
    case remindersAccessDenied
    case noDefaultCalendar
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .calendarAccessDenied:
            return "Acesso ao Calendário negado. Permita em Ajustes > Cérebro Local."
        case .remindersAccessDenied:
            return "Acesso aos Lembretes negado. Permita em Ajustes > Cérebro Local."
        case .noDefaultCalendar:
            return "Nenhum calendário padrão encontrado neste iPhone."
        case .saveFailed(let reason):
            return "Não foi possível salvar: \(reason)"
        }
    }
}

@Observable
final class CalendarSyncService {
    private let eventStore = EKEventStore()

    var calendarAuthorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    var remindersAuthorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .reminder)
    }

    func requestCalendarAccess() async throws -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .fullAccess || status == .writeOnly {
            return true
        }
        return try await eventStore.requestFullAccessToEvents()
    }

    func requestRemindersAccess() async throws -> Bool {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if status == .fullAccess {
            return true
        }
        return try await eventStore.requestFullAccessToReminders()
    }

    @discardableResult
    func exportEventToCalendar(_ extractedEvent: ExtractedEvent) async throws -> String {
        let granted = try await requestCalendarAccess()
        guard granted else {
            throw CalendarSyncError.calendarAccessDenied
        }

        guard let targetCalendar = eventStore.defaultCalendarForNewEvents else {
            throw CalendarSyncError.noDefaultCalendar
        }

        let ekEvent = EKEvent(eventStore: eventStore)
        ekEvent.calendar = targetCalendar
        ekEvent.title = extractedEvent.title
        ekEvent.startDate = extractedEvent.startDate
        ekEvent.endDate = extractedEvent.endDate
        ekEvent.location = extractedEvent.location
        ekEvent.notes = extractedEvent.notes.isEmpty
            ? "Criado automaticamente pelo Cérebro Local (processamento 100% no iPhone)."
            : "\(extractedEvent.notes)\n\n— Extraído pelo Cérebro Local"
        ekEvent.addAlarm(EKAlarm(relativeOffset: -15 * 60))

        do {
            try eventStore.save(ekEvent, span: .thisEvent)
            extractedEvent.exportedToCalendarID = ekEvent.eventIdentifier
            return ekEvent.eventIdentifier
        } catch {
            throw CalendarSyncError.saveFailed(error.localizedDescription)
        }
    }

    @discardableResult
    func exportTaskToReminders(_ extractedTask: ExtractedTask) async throws -> String {
        let granted = try await requestRemindersAccess()
        guard granted else {
            throw CalendarSyncError.remindersAccessDenied
        }

        guard let targetList = eventStore.defaultCalendarForNewReminders() else {
            throw CalendarSyncError.noDefaultCalendar
        }

        let reminder = EKReminder(eventStore: eventStore)
        reminder.calendar = targetList
        reminder.title = extractedTask.title
        reminder.priority = extractedTask.priority.eventKitPriority
        reminder.notes = "Extraído pelo Cérebro Local (100% no iPhone)"

        if let dueDate = extractedTask.dueDate {
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: dueDate
            )
            reminder.addAlarm(EKAlarm(absoluteDate: dueDate))
        }

        do {
            try eventStore.save(reminder, commit: true)
            extractedTask.exportedToRemindersID = reminder.calendarItemIdentifier
            return reminder.calendarItemIdentifier
        } catch {
            throw CalendarSyncError.saveFailed(error.localizedDescription)
        }
    }
}
