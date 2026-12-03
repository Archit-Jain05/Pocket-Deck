import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// A button press: one short, crisp tap, prepared ahead so it lands with the touch.
  private let click = UIImpactFeedbackGenerator(style: .rigid)
  /// The Mac over Bluetooth (BtLink.swift), kept for the app's life.
  private var bluetooth: BtLink?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let bt = engineBridge.pluginRegistry.registrar(forPlugin: "DeckBt") { bluetooth = BtLink(messenger: bt.messenger()) }
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DeckBuzz") else { return }
    let buzz = FlutterMethodChannel(name: "deck/buzz", binaryMessenger: registrar.messenger())
    click.prepare()
    buzz.setMethodCallHandler { [weak self] call, result in
      guard call.method == "click", let self else { return result(FlutterMethodNotImplemented) }
      self.click.impactOccurred()
      self.click.prepare()
      result(nil)
    }
  }
}

/// The whole screen is the deck: the home bar fades away, and swipes at the
/// edges reach the trackpad first (a second swipe still goes home).
class DeckViewController: FlutterViewController {
  override var prefersHomeIndicatorAutoHidden: Bool { true }
  override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
  override var prefersStatusBarHidden: Bool { true }
}
