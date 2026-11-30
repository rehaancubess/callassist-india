import Flutter
import UIKit
import PushKit
import CallKit
import AVFoundation
import WebRTC
import FirebaseAuth
import FirebaseCore
import flutter_callkit_incoming

@main
@objc class AppDelegate: FlutterAppDelegate, PKPushRegistryDelegate, CallkitIncomingAppDelegate {
  private var registry: PKPushRegistry?
  private var answers: [String: CXAnswerCallAction] = [:]

  override func application(_ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    if FirebaseApp.app() == nil && Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
      FirebaseApp.configure()
    }
    GeneratedPluginRegistrant.register(with: self)
    // Dormant. Calls to an assistant number are answered by the assistant on
    // the PBX, so no VoIP push is ever sent and the handset never rings.
    // Info.plist therefore does NOT declare the "voip" background mode: App
    // Review rejected build 7 (guideline 2.5.4) for declaring it with no VoIP
    // push feature, and outgoing calls stay alive through "audio". The day
    // [callassist-incoming] is routed to ring the handset, add "voip" back —
    // iOS delivers VoIP pushes only to apps that declare it.
    let registry = PKPushRegistry(queue: .main)
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
    self.registry = registry
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(name: "callassist/audio", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { [weak self] call, result in
          if call.method == "connected", let id = call.arguments as? String {
            self?.answers.removeValue(forKey: id.lowercased())?.fulfill()
            result(nil)
          } else { result(FlutterMethodNotImplemented) }
        }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
    let token = credentials.token.map { String(format: "%02x", $0) }.joined()
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(token)
  }

  func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
  }

  func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                    for type: PKPushType, completion: @escaping () -> Void) {
    guard type == .voIP else { completion(); return }
    let info = payload.dictionaryPayload
    // Every incoming VoIP push must be reported to CallKit immediately, even
    // if the user signed out while the push was in flight; then end it.
    let id = (info["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
    let caller = info["caller"] as? String ?? "Unknown caller"
    let data = flutter_callkit_incoming.Data(id: id.uuidString, nameCaller: caller, handle: caller, type: 0)
    data.extra = ["uid": info["uid"] as? String ?? ""]
    data.supportsHolding = false
    data.supportsGrouping = false
    data.supportsUngrouping = false
    data.includesCallsInRecents = false
    data.duration = 45000
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.showCallkitIncoming(data, fromPushKit: true) { _ in
      let expires = info["expiresAt"] as? Int ?? 0
      if info["uid"] as? String != Auth.auth().currentUser?.uid || expires <= Int(Date().timeIntervalSince1970) {
        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.endCall(data)
      }
      completion()
    }
  }

  func onAccept(_ call: flutter_callkit_incoming.Call, _ action: CXAnswerCallAction) {
    // Reporting our own outgoing call as connected makes the plugin "answer"
    // it. Nothing is being picked up, and Dart has already said "connected"
    // before this arrives, so held here it was never fulfilled: the 25 s
    // guard below then failed it and ended every outgoing call 25 seconds
    // after the other person answered.
    if call.isOutGoing {
      action.fulfill()
      return
    }
    answers[call.uuid.uuidString.lowercased()] = action
    DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
      if let pending = self?.answers.removeValue(forKey: call.uuid.uuidString.lowercased()) {
        pending.fail()
        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.endCall(call.data)
      }
    }
  }
  func onDecline(_ call: flutter_callkit_incoming.Call, _ action: CXEndCallAction) {
    endOnServer(call); action.fulfill()
  }
  func onEnd(_ call: flutter_callkit_incoming.Call, _ action: CXEndCallAction) {
    endOnServer(call); action.fulfill()
  }
  func onTimeOut(_ call: flutter_callkit_incoming.Call) { endOnServer(call) }
  func providerDidReset() {
    answers.values.forEach { $0.fail() }; answers.removeAll()
  }
  func didActivateAudioSession(_ audioSession: AVAudioSession) {
    RTCAudioSession.sharedInstance().audioSessionDidActivate(audioSession)
    RTCAudioSession.sharedInstance().isAudioEnabled = true
  }
  func didDeactivateAudioSession(_ audioSession: AVAudioSession) {
    RTCAudioSession.sharedInstance().audioSessionDidDeactivate(audioSession)
    RTCAudioSession.sharedInstance().isAudioEnabled = false
  }
  private func endOnServer(_ call: flutter_callkit_incoming.Call) {
    answers.removeValue(forKey: call.uuid.uuidString.lowercased())?.fail()
    guard let base = UserDefaults.standard.string(forKey: "flutter.account.apiUrl"),
          let url = URL(string: base + "/v1/calls/action"), url.scheme == "https" else { return }
    Auth.auth().currentUser?.getIDToken { token, _ in
      guard let token = token else { return }
      var request = URLRequest(url: url)
      request.httpMethod = "POST"
      request.timeoutInterval = 10
      request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try? JSONSerialization.data(withJSONObject: ["id": call.uuid.uuidString.lowercased(), "action": "end"])
      URLSession.shared.dataTask(with: request).resume()
    }
  }
}
