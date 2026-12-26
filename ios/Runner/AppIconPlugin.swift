import Flutter
import UIKit

final class AppIconPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.example.pilinara/app_icon"

  private static let idToAssetName: [String: String?] = [
    "default": nil,
    "tv_pink": "AppIconTvPink",
    "tv_green": "AppIconTvGreen",
    "wordmark_pink": "AppIconWordmarkPink",
    "wordmark_green": "AppIconWordmarkGreen",
  ]

  private static let assetNameToId: [String: String] = [
    "AppIconTvPink": "tv_pink",
    "AppIconTvGreen": "tv_green",
    "AppIconWordmarkPink": "wordmark_pink",
    "AppIconWordmarkGreen": "wordmark_green",
  ]

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = AppIconPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getAppIcon":
      if let current = UIApplication.shared.alternateIconName,
         let id = Self.assetNameToId[current] {
        result(id)
      } else {
        result("default")
      }
    case "setAppIcon":
      guard UIApplication.shared.supportsAlternateIcons else {
        result(false)
        return
      }
      let args = call.arguments as? [String: Any] ?? [:]
      let iconId = args["icon"] as? String ?? "default"
      guard let targetName = Self.idToAssetName[iconId] else {
        result(false)
        return
      }
      if UIApplication.shared.alternateIconName == targetName {
        result(true)
        return
      }
      UIApplication.shared.setAlternateIconName(targetName) { error in
        DispatchQueue.main.async {
          result(error == nil)
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
