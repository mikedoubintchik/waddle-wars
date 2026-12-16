import UIKit
import UserNotifications

@MainActor
@objc(WWMeasurementDialog)
public final class WWMeasurementDialog: NSObject {
    private static weak var activeAlert: UIAlertController?

    // One acknowledgment, or Skip / affirmative. The caller owns the
    // consent state; UIKit only reports which of the supplied actions was tapped.
    @objc(presentFrom:title:message:buttons:completion:)
    public static func present(from presenter: UIViewController, title: String,
                               message: String, buttons: [String],
                               completion: @escaping (Int) -> Void) -> Bool {
        guard (1...2).contains(buttons.count),
              !title.isEmpty, !message.isEmpty, buttons.allSatisfy({ !$0.isEmpty }),
              UIApplication.shared.applicationState == .active,
              let window = presenter.viewIfLoaded?.window, window.isKeyWindow,
              presenter.presentedViewController == nil, !presenter.isBeingDismissed,
              !presenter.isBeingPresented, activeAlert == nil else { return false }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.isModalInPresentation = true
        for (index, label) in buttons.enumerated() {
            alert.addAction(UIAlertAction(title: label, style: index == 0 ? .cancel : .default) {
                [weak alert] _ in
                guard let alert = alert else { return }
                Task { @MainActor in
                    // UIKit automatically dismisses action alerts. A follow-up alert or
                    // App Tracking Transparency prompt must wait for the window to detach.
                    while alert.presentingViewController != nil || alert.viewIfLoaded?.window != nil {
                        try await Task.sleep(nanoseconds: 25_000_000)
                    }
                    guard activeAlert === alert else { return }
                    activeAlert = nil
                    completion(index)
                }
            })
        }
        activeAlert = alert
        presenter.present(alert, animated: true)
        return presenter.presentedViewController === alert
    }
}

@MainActor
@objc(WWShareBridge)
public final class WWShareBridge: NSObject {
    @objc(presentFrom:text:)
    public static func present(from rootPresenter: UIViewController, text: String) {
        guard !text.isEmpty, rootPresenter.viewIfLoaded?.window != nil else { return }
        var presenter = rootPresenter
        while let child = presenter.presentedViewController {
            presenter = child
        }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(sheet, animated: true)
    }
}

public enum WWStreakReminderPolicy {
    public static func clampedTime(hour: Int, minute: Int) -> (hour: Int, minute: Int) {
        return (min(max(hour, 0), 23), min(max(minute, 0), 59))
    }

    public static func nextTriggerDate(from now: Date, hour: Int, minute: Int,
                                       skipToday: Bool, calendar: Calendar = .current) -> Date {
        let time = clampedTime(hour: hour, minute: minute)
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = time.hour
        components.minute = time.minute
        components.second = 0
        let todayTarget = calendar.date(from: components) ?? now
        if skipToday || todayTarget <= now {
            return calendar.date(byAdding: .day, value: 1, to: todayTarget)
                ?? now.addingTimeInterval(86_400)
        }
        return todayTarget
    }

    public static func followupTriggerDate(after primaryDate: Date, calendar: Calendar = .current) -> Date {
        return calendar.date(byAdding: .day, value: 1, to: primaryDate)
            ?? primaryDate.addingTimeInterval(86_400)
    }

    public static func authorizationStatusString(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return "authorized"
        case .denied:
            return "denied"
        case .notDetermined:
            return "not_determined"
        @unknown default:
            return "not_determined"
        }
    }
}

@MainActor
@objc(WWStreakReminderBridge)
public final class WWStreakReminderBridge: NSObject {
    @objc public static let shared = WWStreakReminderBridge()
    @objc public var eventHandler: ((String, String) -> Void)?

    public static let reminderIdentifier = "waddlewars.daily_streak_reminder"
    public static let followupIdentifier = "waddlewars.daily_streak_reminder.followup"

    private var cachedStatus: String = "not_determined"
    private var activeTask: Task<Void, Never>?

    @objc public func start() {
        refreshStatus(notify: false)
    }

    @objc public func stop() {
        eventHandler = nil
        activeTask?.cancel()
        activeTask = nil
    }

    @objc public func permissionStatus() -> String {
        refreshStatus(notify: false)
        return cachedStatus
    }

    @objc public func requestPermission() {
        activeTask?.cancel()
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            guard !Task.isCancelled else { return }
            let settings = await center.notificationSettings()
            guard !Task.isCancelled else { return }
            let status = WWStreakReminderPolicy.authorizationStatusString(settings.authorizationStatus)
            self.cachedStatus = status
            self.emitStatus(status)
        }
    }

    @discardableResult
    @objc(scheduleWithHour:minute:skipToday:title:body:)
    public func schedule(hour: Int, minute: Int, skipToday: Bool, title: String, body: String) -> Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, !trimmedBody.isEmpty else { return false }
        activeTask?.cancel()
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard !Task.isCancelled else { return }
            let status = WWStreakReminderPolicy.authorizationStatusString(settings.authorizationStatus)
            if status != self.cachedStatus {
                self.cachedStatus = status
                self.emitStatus(status)
            }
            guard status == "authorized" else { return }
            center.removePendingNotificationRequests(withIdentifiers: [Self.reminderIdentifier, Self.followupIdentifier])

            let now = Date()
            let calendar = Calendar.current
            let primaryDate = WWStreakReminderPolicy.nextTriggerDate(
                from: now, hour: hour, minute: minute, skipToday: skipToday, calendar: calendar
            )
            let primaryComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: primaryDate)
            let primaryContent = Self.makeContent(title: trimmedTitle, body: trimmedBody)
            let primaryTrigger = UNCalendarNotificationTrigger(dateMatching: primaryComponents, repeats: false)
            let primaryRequest = UNNotificationRequest(
                identifier: Self.reminderIdentifier, content: primaryContent, trigger: primaryTrigger
            )
            try? await center.add(primaryRequest)

            let followupDate = WWStreakReminderPolicy.followupTriggerDate(after: primaryDate, calendar: calendar)
            let followupComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: followupDate)
            let followupContent = Self.makeContent(
                title: trimmedTitle,
                body: "Jump in for a quick run on the trail today!"
            )
            let followupTrigger = UNCalendarNotificationTrigger(dateMatching: followupComponents, repeats: false)
            let followupRequest = UNNotificationRequest(
                identifier: Self.followupIdentifier, content: followupContent, trigger: followupTrigger
            )
            try? await center.add(followupRequest)
        }
        return true
    }

    @objc public func cancel() {
        activeTask?.cancel()
        activeTask = nil
        let center = UNUserNotificationCenter.current()
        let ids = [Self.reminderIdentifier, Self.followupIdentifier]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    private func refreshStatus(notify: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            let status = WWStreakReminderPolicy.authorizationStatusString(settings.authorizationStatus)
            let changed = status != self.cachedStatus
            self.cachedStatus = status
            if notify || changed {
                self.emitStatus(status)
            }
        }
    }

    private func emitStatus(_ status: String) {
        guard let handler = eventHandler,
              let data = try? JSONSerialization.data(withJSONObject: ["status": status]),
              let json = String(data: data, encoding: .utf8) else { return }
        handler("notification_permission_updated", json)
    }

    private static func makeContent(title: String, body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return content
    }
}
