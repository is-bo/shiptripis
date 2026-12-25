import Flutter
import ImageIO
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Set before super registers the plugins. Firebase Messaging leaves a
    // delegate that is a FlutterAppLifeCycleProvider in place instead of
    // replacing it, and Flutter forwards each delegate call to the plugins,
    // so taps still reach Firebase.
    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The UIScene lifecycle (Info.plist `UIApplicationSceneManifest`, see
  /// https://flutter.dev/to/uiscene-migration) creates the engine after launch,
  /// so plugins and the photo channel are registered when it is ready.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerPhotoPrepare(engineBridge.pluginRegistry)
    registerReminderActions(engineBridge.pluginRegistry)
    registerTimeZone(engineBridge.pluginRegistry)
  }

  /// `wassla/time_zone`: the zone's IANA name, which the server reads as the
  /// place of a payment.
  private func registerTimeZone(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "WasslaTimeZone") else { return }
    let channel = FlutterMethodChannel(
      name: "wassla/time_zone",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      result(
        call.method == "current"
          ? TimeZone.autoupdatingCurrent.identifier : FlutterMethodNotImplemented)
    }
  }

  /// `wassla/photo_prepare`: `prepare(path)` answers the path of a new upright
  /// JPEG of at most 1024 px with no metadata (see `PhotoPrepare`).
  private func registerPhotoPrepare(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "WasslaPhotoPrepare") else { return }
    // The cutoff is taken here, now, and not when the sweep gets to run: a sweep
    // that starts late must still leave alone a photo prepared in the meantime.
    let sweepCutoff = Date()
    DispatchQueue.global(qos: .utility).async { PhotoPrepare.removeLeftovers(before: sweepCutoff) }
    let channel = FlutterMethodChannel(
      name: "wassla/photo_prepare",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "prepare" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
        let path = arguments["path"] as? String, !path.isEmpty
      else {
        result(FlutterError(code: "bad_arguments", message: "A path is needed", details: nil))
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let prepared = try PhotoPrepare.prepare(path: path)
          DispatchQueue.main.async { result(prepared) }
        } catch let error as PhotoPrepareError {
          DispatchQueue.main.async {
            result(FlutterError(code: error.code, message: error.message, details: nil))
          }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "failed", message: "\(error)", details: nil))
          }
        }
      }
    }
  }

  /// `wassla/reminder_actions`: the trip reminder's three answer buttons,
  /// registered as iOS notification categories in the app's language, with the
  /// lines an answer replaces the alert with (see `reminder_notifications.dart`).
  /// The push's `apns_category` names the set its mode and step use.
  private func registerReminderActions(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "WasslaReminderActions") else { return }
    let channel = FlutterMethodChannel(
      name: "wassla/reminder_actions",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "configure" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let arguments = call.arguments as? [String: Any],
        let apiBaseUrl = arguments["apiBaseUrl"] as? String, !apiBaseUrl.isEmpty,
        let sent = arguments["sent"] as? String, !sent.isEmpty,
        let snoozed = arguments["snoozed"] as? String, !snoozed.isEmpty,
        let already = arguments["already"] as? String, !already.isEmpty,
        let failed = arguments["failed"] as? String, !failed.isEmpty,
        let entries = arguments["categories"] as? [Any], !entries.isEmpty
      else {
        result(
          FlutterError(
            code: "bad_arguments",
            message: "The reminder answer configuration is incomplete",
            details: nil
          )
        )
        return
      }
      var categories = Set<UNNotificationCategory>()
      for entry in entries {
        guard
          let values = entry as? [String: Any],
          let id = values["id"] as? String, !id.isEmpty,
          let yes = values["yes"] as? String, !yes.isEmpty,
          let late = values["late"] as? String, !late.isEmpty,
          let later = values["later"] as? String, !later.isEmpty
        else {
          result(
            FlutterError(
              code: "bad_arguments",
              message: "A reminder answer category is incomplete",
              details: nil
            )
          )
          return
        }
        categories.insert(
          UNNotificationCategory(
            identifier: id,
            actions: [
              // "Yes" and "Ask me later" answer in the background.
              UNNotificationAction(identifier: "yes", title: yes, options: []),
              // "I'm running late" opens the app, on the delay sheet.
              UNNotificationAction(identifier: "late", title: late, options: [.foreground]),
              UNNotificationAction(identifier: "later", title: later, options: []),
            ],
            intentIdentifiers: [],
            options: []
          )
        )
      }
      let defaults = UserDefaults.standard
      defaults.set(apiBaseUrl, forKey: ReminderKey.apiBaseUrl)
      defaults.set(sent, forKey: ReminderKey.sent)
      defaults.set(snoozed, forKey: ReminderKey.snoozed)
      defaults.set(already, forKey: ReminderKey.already)
      defaults.set(failed, forKey: ReminderKey.failed)
      UNUserNotificationCenter.current().setNotificationCategories(categories)
      result(nil)
    }
  }

  /// A reminder answered from its own alert. "Yes" and "Ask me later" are
  /// posted here, without a sign-in (the push carries its own token), and the
  /// delivered alert is replaced by what the server said. Every other
  /// interaction — a plain tap, "I'm running late", another channel — is
  /// Flutter's and goes to super unchanged.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    let action = response.actionIdentifier
    let defaults = UserDefaults.standard
    if (action == "yes" || action == "later"),
      (userInfo["channel"] as? String) == "journey.leg_reminder",
      let token = userInfo["answer_token"] as? String, !token.isEmpty,
      let apiBaseUrl = defaults.string(forKey: ReminderKey.apiBaseUrl), !apiBaseUrl.isEmpty,
      let lines = ReminderLines(defaults: defaults)
    {
      answerReminder(
        token: token,
        answer: action,
        apiBaseUrl: apiBaseUrl,
        lines: lines,
        response: response,
        center: center,
        completionHandler: completionHandler
      )
      return
    }
    super.userNotificationCenter(
      center,
      didReceive: response,
      withCompletionHandler: completionHandler
    )
  }

  private func answerReminder(
    token: String,
    answer: String,
    apiBaseUrl: String,
    lines: ReminderLines,
    response: UNNotificationResponse,
    center: UNUserNotificationCenter,
    completionHandler: @escaping () -> Void
  ) {
    let request = response.notification.request
    let notificationIdentifier = request.identifier
    let title = request.content.title
    let userInfo = request.content.userInfo
    // Same id: iOS replaces the delivered alert instead of stacking a second
    // one. The original userInfo keeps a tap opening the question.
    func replace(_ line: String) {
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = line
      content.userInfo = userInfo
      content.sound = nil
      center.add(
        UNNotificationRequest(identifier: notificationIdentifier, content: content, trigger: nil)
      ) { _ in
        DispatchQueue.main.async { completionHandler() }
      }
    }
    guard let url = URL(string: "\(apiBaseUrl)/api/journeys/reminder-answer") else {
      replace(lines.failed)
      return
    }
    var post = URLRequest(url: url)
    post.httpMethod = "POST"
    post.timeoutInterval = 15
    post.setValue("application/json", forHTTPHeaderField: "Content-Type")
    guard
      let body = try? JSONSerialization.data(
        withJSONObject: ["token": token, "answer": answer]
      )
    else {
      replace(lines.failed)
      return
    }
    post.httpBody = body
    URLSession.shared.dataTask(with: post) { data, urlResponse, error in
      replace(Self.answerLine(error: error, data: data, response: urlResponse, lines: lines))
    }.resume()
  }

  /// Reads the endpoint's answer the way the app's `parseReminderAnswer`
  /// does: only a 200 with a known result — and, for a snooze, a readable
  /// instant — is worded as something that happened. Anything else is failed.
  private static func answerLine(
    error: Error?,
    data: Data?,
    response: URLResponse?,
    lines: ReminderLines
  ) -> String {
    guard
      error == nil,
      let http = response as? HTTPURLResponse,
      http.statusCode == 200,
      let data = data,
      let parsed = try? JSONSerialization.jsonObject(with: data),
      let body = parsed as? [String: Any],
      let result = body["result"] as? String
    else {
      return lines.failed
    }
    switch result {
    case "reported":
      return lines.sent
    case "already_answered":
      return lines.already
    case "snoozed":
      guard
        let raw = body["snoozed_until"] as? String,
        let until = reminderInstant(raw)
      else {
        return lines.failed
      }
      return snoozedLine(lines.snoozed, until: until)
    default:
      return lines.failed
    }
  }

  /// The snooze line with the instant written on the phone's clock, "HH:mm".
  private static func snoozedLine(_ line: String, until: Date) -> String {
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.timeZone = TimeZone.current
    clock.dateFormat = "HH:mm"
    return line.replacingOccurrences(of: "{time}", with: clock.string(from: until))
  }

  /// An ISO-8601 instant from the server. Django writes microseconds, which
  /// the formatter's fractional-seconds mode does not always take, so a
  /// fraction it refuses is dropped: the line shows minutes.
  private static func reminderInstant(_ raw: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    if let date = formatter.date(from: raw) { return date }
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: raw) { return date }
    guard let dot = raw.firstIndex(of: ".") else { return nil }
    var end = raw.index(after: dot)
    while end < raw.endIndex, raw[end].isNumber {
      end = raw.index(after: end)
    }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: String(raw[..<dot]) + String(raw[end...]))
  }
}

/// The answer origin and lines `registerReminderActions` stores, under keys
/// prefixed `wassla.reminder.`.
private enum ReminderKey {
  static let apiBaseUrl = "wassla.reminder.apiBaseUrl"
  static let sent = "wassla.reminder.sent"
  static let snoozed = "wassla.reminder.snoozed"
  static let already = "wassla.reminder.already"
  static let failed = "wassla.reminder.failed"
}

/// The four answer lines the app registered, in its language.
private struct ReminderLines {
  let sent: String
  let snoozed: String
  let already: String
  let failed: String

  init?(defaults: UserDefaults) {
    guard
      let sent = defaults.string(forKey: ReminderKey.sent), !sent.isEmpty,
      let snoozed = defaults.string(forKey: ReminderKey.snoozed), !snoozed.isEmpty,
      let already = defaults.string(forKey: ReminderKey.already), !already.isEmpty,
      let failed = defaults.string(forKey: ReminderKey.failed), !failed.isEmpty
    else { return nil }
    self.sent = sent
    self.snoozed = snoozed
    self.already = already
    self.failed = failed
  }
}

/// What went wrong, as a code the Dart side maps: `not_found`, `unsupported`
/// or `failed`.
enum PhotoPrepareError: Error {
  case notFound
  case unsupported
  case failed

  var code: String {
    switch self {
    case .notFound: return "not_found"
    case .unsupported: return "unsupported"
    case .failed: return "failed"
    }
  }

  var message: String {
    switch self {
    case .notFound: return "The picked photo is gone"
    case .unsupported: return "The photo cannot be decoded"
    case .failed: return "The photo could not be prepared"
    }
  }
}

/// Makes an upright JPEG of at most 1024 px, with no metadata, from a picked
/// photo. ImageIO builds the thumbnail straight from the file, decoding at the
/// reduced size, applying the orientation (mirrored ones too) and reading HEIC
/// like any other format, so the full picture is never held in memory.
enum PhotoPrepare {
  static let maxEdge = 1024
  static let quality = 0.88
  static let prefix = "wassla-photo-"

  /// Deletes prepared photos an earlier run left behind. Called once, when the
  /// engine starts: a new engine owns no prepared file, so every one that is
  /// still here belongs to a run that ended. Only files last written before
  /// [cutoff], a moment the caller took when the engine started and not when the
  /// sweep got to run, go: a photo prepared meanwhile is never taken.
  static func removeLeftovers(before cutoff: Date) {
    let directory = FileManager.default.temporaryDirectory
    guard
      let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
    else { return }
    for name in names where name.hasPrefix(prefix) && name.hasSuffix(".jpg") {
      let url = directory.appendingPathComponent(name)
      let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
      guard let modified = attributes?[.modificationDate] as? Date, modified < cutoff else {
        continue
      }
      try? FileManager.default.removeItem(at: url)
    }
  }

  static func prepare(path: String) throws -> String {
    guard FileManager.default.fileExists(atPath: path) else {
      throw PhotoPrepareError.notFound
    }
    let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
    guard
      let source = CGImageSourceCreateWithURL(
        URL(fileURLWithPath: path) as CFURL, sourceOptions as CFDictionary),
      CGImageSourceGetCount(source) > 0
    else {
      throw PhotoPrepareError.unsupported
    }

    // Never enlarge a small picture: ask for the smaller of the two edges.
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
    let longEdge = max(width, height)
    let edge = longEdge > 0 ? min(maxEdge, longEdge) : maxEdge

    let thumbnailOptions: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: edge,
    ]
    guard
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(
        source, 0, thumbnailOptions as CFDictionary)
    else {
      throw PhotoPrepareError.unsupported
    }
    let image = try flattened(thumbnail)

    let target = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(prefix)\(UUID().uuidString).jpg")
    guard
      let destination = CGImageDestinationCreateWithURL(
        target as CFURL, "public.jpeg" as CFString, 1, nil)
    else {
      throw PhotoPrepareError.failed
    }
    // No properties are passed with the image, so the JPEG carries no metadata.
    let writeOptions: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
    CGImageDestinationAddImage(destination, image, writeOptions as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      try? FileManager.default.removeItem(at: target)
      throw PhotoPrepareError.failed
    }
    return target.path
  }

  /// A JPEG has no alpha: transparent pixels become white, as the server does.
  private static func flattened(_ image: CGImage) throws -> CGImage {
    switch image.alphaInfo {
    case .none, .noneSkipFirst, .noneSkipLast:
      return image
    default:
      break
    }
    guard
      let context = CGContext(
        data: nil,
        width: image.width,
        height: image.height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else {
      throw PhotoPrepareError.failed
    }
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    context.setFillColor(UIColor.white.cgColor)
    context.fill(rect)
    context.draw(image, in: rect)
    guard let flat = context.makeImage() else {
      throw PhotoPrepareError.failed
    }
    return flat
  }
}
