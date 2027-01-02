import AVFoundation
import Foundation
import UserNotifications

enum RestNotificationManager {
    static let restIdentifier = "com.coach.rest-finished"

    static func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func scheduleRestEnd(at endDate: Date, exerciseName: String, nextLabel: String) {
        cancelRestNotification()
        let interval = endDate.timeIntervalSinceNow
        guard interval > 1 else { return }

        let content = UNMutableNotificationContent()
        content.title = "Dinlenme bitti"
        content.body = "Sıradaki: \(exerciseName) (\(nextLabel))"
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: restIdentifier, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    static func cancelRestNotification() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [restIdentifier])
    }

    static func playForegroundChime() {
        // Use ambient + mixWithOthers so background music (Spotify / Apple Music) never pauses.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        AudioServicesPlaySystemSound(1057) // Crisp short tick/chime
    }
}
