import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pendingExport: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "RenoJotExport") else { return }
    let channel = FlutterMethodChannel(name: "renojot/export", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "export", let path = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self = self, self.pendingExport == nil,
            let presenter = registrar.viewController, presenter.presentedViewController == nil else {
        result(FlutterError(code: "picker", message: "无法打开系统保存窗口", details: nil))
        return
      }
      self.pendingExport = result
      let picker = UIDocumentPickerViewController(forExporting: [URL(fileURLWithPath: path)], asCopy: true)
      picker.delegate = self
      picker.isModalInPresentation = true
      presenter.present(picker, animated: true)
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let result = pendingExport
    pendingExport = nil
    if urls.isEmpty {
      result?(FlutterError(code: "save", message: "系统未返回保存位置", details: nil))
    } else {
      result?(true)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let result = pendingExport
    pendingExport = nil
    result?(false)
  }
}
