import Flutter
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UIApplication.shared.isIdleTimerDisabled = true
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CamLinkHotspotPlugin") {
      let channel = FlutterMethodChannel(
        name: "com.camlink/hotspot",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleHotspotCall(call: call, result: result)
      }
    }
  }

  private func handleHotspotCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "joinHotspot":
      guard
        let args = call.arguments as? [String: Any],
        let ssid = args["ssid"] as? String,
        !ssid.isEmpty
      else {
        result([
          "joined": false,
          "copiedPassword": false,
          "message": "热点 SSID 为空",
        ])
        return
      }
      let password = (args["password"] as? String) ?? ""
      joinWifiHotspot(ssid: ssid, password: password, result: result)

    case "stopLocalOnlyHotspot", "unbindHotspotNetwork":
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func joinWifiHotspot(
    ssid: String,
    password: String,
    result: @escaping FlutterResult
  ) {
    let configuration: NEHotspotConfiguration
    if password.isEmpty {
      configuration = NEHotspotConfiguration(ssid: ssid)
    } else {
      configuration = NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
    }
    configuration.joinOnce = true

    NEHotspotConfigurationManager.shared.apply(configuration) { error in
      DispatchQueue.main.async {
        if let nsError = error as NSError? {
          // NEHotspotConfigurationErrorAlreadyAssociated == 13
          if nsError.domain == NEHotspotConfigurationErrorDomain && nsError.code == 13 {
            result([
              "joined": true,
              "copiedPassword": false,
              "message": "已连入热点 \(ssid)",
            ])
            return
          }

          if !password.isEmpty {
            UIPasteboard.general.string = password
          }
          result([
            "joined": false,
            "copiedPassword": !password.isEmpty,
            "message": "热点密码已自动复制，请在系统 Wi-Fi 中选择 \"\(ssid)\" 粘贴连接",
          ])
          return
        }

        result([
          "joined": true,
          "copiedPassword": false,
          "message": "已成功接入直连热点 \(ssid)",
        ])
      }
    }
  }
}
