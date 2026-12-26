import Flutter
import UIKit
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate {
    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GeneratedPluginRegistrant.register(with: self)
        ReminderManager.shared.setup()

        if let registrar = self.registrar(forPlugin: "PlannerNative") {
            // Keep the App Group and key used by existing installations.
            let widget = FlutterMethodChannel(
                name: "com.planner.app/widget",
                binaryMessenger: registrar.messenger()
            )
            widget.setMethodCallHandler { call, result in
                guard let defaults = UserDefaults(suiteName: "group.com.planner.app") else {
                    result(FlutterError(code: "app_group", message: "Widget storage unavailable", details: nil))
                    return
                }
                switch call.method {
                case "read":
                    result(defaults.string(forKey: "planner_state_json"))
                case "publish":
                    guard let args = call.arguments as? [String: Any],
                          let raw = args["json"] as? String else {
                        result(FlutterError(code: "bad_args", message: "json required", details: nil))
                        return
                    }
                    defaults.set(raw, forKey: "planner_state_json")
                    if #available(iOS 14.0, *) {
                        WidgetCenter.shared.reloadTimelines(ofKind: "PlannerWidget")
                    }
                    result(true)
                default:
                    result(FlutterMethodNotImplemented)
                }
            }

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
