import AppIntents
import Flutter
import UIKit
import UserNotifications

// ── "Hey Siri, Crew Call with 1MedCall" ─────────────────────────────────
// Siri asks "What's the message?", then opens the app with it ready in a
// Crew Call. Nothing is sent until you pick the crew and tap Send.

extension Notification.Name {
  static let crewVoicePending = Notification.Name("crewVoicePending")
}

@available(iOS 16.0, *)
struct CrewCallIntent: AppIntent {
  static let title: LocalizedStringResource = "Crew Call"
  static let openAppWhenRun: Bool = true

  @Parameter(title: "Message", requestValueDialog: IntentDialog("What's the message?"))
  var message: String

  @MainActor
  func perform() async throws -> some IntentResult {
    UserDefaults.standard.set(message, forKey: "crew_voice_pending")
    NotificationCenter.default.post(name: .crewVoicePending, object: nil)
    return .result()
  }
}

@available(iOS 16.0, *)
struct CrewShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: CrewCallIntent(),
      phrases: [
        "Crew Call with \(.applicationName)",
        "Send a Crew Call with \(.applicationName)",
        "\(.applicationName) Crew Call",
      ]
    )
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  // Where buttons tapped on an alert are sent. Each alert carries its own
  // one-message, one-person pass, so no keys live in this file.
  private let actionURL = URL(
    string: "https://onemedcall-relay.goldenapexapps.workers.dev/push/action")!

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    registerCrewCategories()
    // Set before plugins start so Firebase keeps passing taps along to us.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private var voiceChannel: FlutterMethodChannel?

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Hands the Siri message to the app.
    if let reg = engineBridge.pluginRegistry.registrar(forPlugin: "CrewVoice") {
      let ch = FlutterMethodChannel(name: "onemedcall/voice", binaryMessenger: reg.messenger())
      ch.setMethodCallHandler { call, result in
        guard call.method == "takePending" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let d = UserDefaults.standard
        let m = d.string(forKey: "crew_voice_pending")
        d.removeObject(forKey: "crew_voice_pending")
        result(m)
      }
      voiceChannel = ch
      NotificationCenter.default.addObserver(
        forName: .crewVoicePending, object: nil, queue: .main
      ) { [weak self] _ in
        self?.voiceChannel?.invokeMethod("voicePending", arguments: nil)
      }
    }
  }

  // Buttons that show on the lock screen and Apple Watch.
  private func registerCrewCategories() {
    let gotIt = UNNotificationAction(identifier: "GOT_IT", title: "✓ Got it", options: [])
    let onMyWay = UNNotificationAction(identifier: "ON_MY_WAY", title: "🚚 On my way", options: [])
    let cant = UNNotificationAction(identifier: "CANT", title: "✗ Can't make it", options: [.destructive])
    let all = UNNotificationCategory(
      identifier: "CREW_ALL", actions: [gotIt], intentIdentifiers: [], options: [])
    let call = UNNotificationCategory(
      identifier: "CREW_CALL", actions: [onMyWay, cant], intentIdentifiers: [], options: [])
    UNUserNotificationCenter.current().setNotificationCategories([all, call])
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let reaction: String?
    switch response.actionIdentifier {
    case "GOT_IT": reaction = "gotit"
    case "ON_MY_WAY": reaction = "onmyway"
    case "CANT": reaction = "cant"
    default: reaction = nil
    }

    guard let r = reaction else {
      // A normal tap on the alert. If we're the delegate ourselves, let
      // Flutter's plugins (Firebase) open the job. If Firebase passed it to
      // us, it already did that, so just finish.
      if center.delegate === self {
        super.userNotificationCenter(
          center, didReceive: response, withCompletionHandler: completionHandler)
      } else {
        completionHandler()
      }
      return
    }

    sendReaction(r, info: response.notification.request.content.userInfo) {
      completionHandler()
    }
  }

  /// Tells the relay about a button tap, right from the lock screen or watch,
  /// without opening the app.
  private func sendReaction(
    _ r: String, info: [AnyHashable: Any], done: @escaping () -> Void
  ) {
    guard
      let m = info["m"] as? String,
      let jobId = info["jobId"] as? String,
      let seq = info["seq"] as? String,
      let exp = info["exp"] as? String,
      let act = info["act"] as? String
    else {
      done()
      return
    }
    var req = URLRequest(url: actionURL)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.timeoutInterval = 20
    let body: [String: Any] = [
      "m": m, "jobId": jobId, "seq": seq, "exp": exp, "act": act, "r": r,
    ]
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)

    // Keep running long enough to finish the send even if the app was asleep.
    var task: UIBackgroundTaskIdentifier = .invalid
    task = UIApplication.shared.beginBackgroundTask {
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
    URLSession.shared.dataTask(with: req) { _, _, _ in
      DispatchQueue.main.async {
        done()
        if task != .invalid {
          UIApplication.shared.endBackgroundTask(task)
          task = .invalid
        }
      }
    }.resume()
  }
}
