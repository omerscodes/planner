import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GeneratedPluginRegistrant.register(with: self)
        ReminderManager.shared.setup()

        if let registrar = self.registrar(forPlugin: "PlannerNative") {
            let lock = FlutterMethodChannel(
                name: "com.planner.app/lockscreen",
                binaryMessenger: registrar.messenger()
            )
            lock.setMethodCallHandler { call, result in
                guard #available(iOS 16.2, *) else {
                    result(false)
                    return
                }
                Task { @MainActor in
                    switch call.method {
                    case "start": await LiveActivityManager.shared.start(); result(true)
                    case "refresh": await LiveActivityManager.shared.refresh(); result(true)
                    case "stop": await LiveActivityManager.shared.stopAll(); result(true)
                    default: result(FlutterMethodNotImplemented)
                    }
                }
            }

            let reminders = FlutterMethodChannel(
                name: "com.planner.app/reminders",
                binaryMessenger: registrar.messenger()
            )
            reminders.setMethodCallHandler { call, result in
                let args = call.arguments as? [String: Any]
                switch call.method {
                case "schedule":
                    guard let id = args?["id"] as? String,
                          let ms = args?["at"] as? NSNumber else {
                        result(FlutterError(code: "bad_args", message: "id and at are required", details: nil))
                        return
                    }
                    let title = args?["title"] as? String ?? "Task"
                    ReminderManager.shared.schedule(
                        id: id, at: Date(timeIntervalSince1970: ms.doubleValue / 1000), title: title)
                    result(true)
                case "cancel":
                    if let id = args?["id"] as? String { ReminderManager.shared.cancel(id: id) }
                    result(true)
                default:
                    result(FlutterMethodNotImplemented)
                }
            }
        }
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
}
