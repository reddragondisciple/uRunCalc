import CoreLocation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let liveStartZone = LiveStartZoneIos()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let result = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    liveStartZone.restoreMonitoringIfNeeded()
    return result
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LiveStartZone") {
      let channel = FlutterMethodChannel(
        name: "uruncalc/live_start_zone",
        binaryMessenger: registrar.messenger()
      )
      liveStartZone.attach(channel: channel)
    }
  }
}

/// Фоновая геозона старта на iOS: выход из круга после назначенного времени
/// сохраняет якорь старта, а приложение забирает его при следующем открытии.
final class LiveStartZoneIos: NSObject, CLLocationManagerDelegate {
  private let regionId = "uruncalc_start_zone"
  private let keyActive = "uruncalc_live_start_active"
  private let keyInside = "uruncalc_live_start_inside"
  private let keyNotBeforeMs = "uruncalc_live_start_not_before_ms"
  private let keyCenterLat = "uruncalc_live_start_center_lat"
  private let keyCenterLon = "uruncalc_live_start_center_lon"
  private let keyRadius = "uruncalc_live_start_radius"
  private let keyPendingTimeMs = "uruncalc_live_start_pending_time_ms"
  private let keyPendingLat = "uruncalc_live_start_pending_lat"
  private let keyPendingLon = "uruncalc_live_start_pending_lon"

  private let defaults = UserDefaults.standard
  private let locationManager = CLLocationManager()
  private var channel: FlutterMethodChannel?
  private var inside = false
  private var awaitingLocation = false
  private var pendingExitTimeMs: Double?

  override init() {
    super.init()
    locationManager.delegate = self
    locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }

  func attach(channel: FlutterMethodChannel) {
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      guard
        let lat = (args["centerLat"] as? NSNumber)?.doubleValue,
        let lon = (args["centerLon"] as? NSNumber)?.doubleValue,
        let radius = (args["radiusM"] as? NSNumber)?.doubleValue,
        let notBefore = (args["notBeforeMs"] as? NSNumber)?.int64Value
      else {
        result(false)
        return
      }
      let initiallyInside = (args["initiallyInside"] as? Bool) ?? false
      startMonitoring(
        lat: lat,
        lon: lon,
        radiusM: radius,
        notBeforeMs: notBefore,
        initiallyInside: initiallyInside
      )
      result(CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self))
    case "stop":
      stopMonitoring(clearPending: true)
      result(nil)
    case "takePendingAnchor":
      result(takePendingAnchor())
    case "requestBackgroundPermission":
      result(requestBackgroundPermission())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startMonitoring(
    lat: Double,
    lon: Double,
    radiusM: Double,
    notBeforeMs: Int64,
    initiallyInside: Bool
  ) {
    stopRegionMonitoringOnly()
    defaults.set(true, forKey: keyActive)
    defaults.set(initiallyInside, forKey: keyInside)
    defaults.set(notBeforeMs, forKey: keyNotBeforeMs)
    defaults.set(lat, forKey: keyCenterLat)
    defaults.set(lon, forKey: keyCenterLon)
    defaults.set(radiusM, forKey: keyRadius)
    inside = initiallyInside
    awaitingLocation = false
    pendingExitTimeMs = nil
    registerRegion(lat: lat, lon: lon, radiusM: radiusM)
  }

  private func registerRegion(lat: Double, lon: Double, radiusM: Double) {
    guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
      return
    }
    if locationManager.monitoredRegions.contains(where: { $0.identifier == regionId }) {
      return
    }
    let region = CLCircularRegion(
      center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
      radius: max(radiusM, 100),
      identifier: regionId
    )
    region.notifyOnEntry = true
    region.notifyOnExit = true
    locationManager.startMonitoring(for: region)
  }

  private func stopRegionMonitoringOnly() {
    for region in Array(locationManager.monitoredRegions) where region.identifier == regionId {
      locationManager.stopMonitoring(for: region)
    }
  }

  private func stopMonitoring(clearPending: Bool) {
    stopRegionMonitoringOnly()
    awaitingLocation = false
    pendingExitTimeMs = nil
    inside = false
    defaults.set(false, forKey: keyActive)
    defaults.set(false, forKey: keyInside)
    if clearPending {
      defaults.removeObject(forKey: keyPendingTimeMs)
      defaults.removeObject(forKey: keyPendingLat)
      defaults.removeObject(forKey: keyPendingLon)
    }
  }

  private func takePendingAnchor() -> [String: Any]? {
    guard let timeMs = defaults.object(forKey: keyPendingTimeMs) as? NSNumber else {
      return nil
    }
    let lat = defaults.double(forKey: keyPendingLat)
    let lon = defaults.double(forKey: keyPendingLon)
    defaults.removeObject(forKey: keyPendingTimeMs)
    defaults.removeObject(forKey: keyPendingLat)
    defaults.removeObject(forKey: keyPendingLon)
    return ["timeMs": timeMs, "lat": lat, "lon": lon]
  }

  private func requestBackgroundPermission() -> Bool {
    switch locationManager.authorizationStatus {
    case .authorizedAlways:
      return true
    case .authorizedWhenInUse, .notDetermined:
      locationManager.requestAlwaysAuthorization()
      return true
    case .denied, .restricted:
      return false
    @unknown default:
      return false
    }
  }

  func restoreMonitoringIfNeeded() {
    guard defaults.bool(forKey: keyActive) else { return }
    let lat = defaults.double(forKey: keyCenterLat)
    let lon = defaults.double(forKey: keyCenterLon)
    let radius = defaults.double(forKey: keyRadius)
    guard radius > 0 else { return }
    inside = defaults.bool(forKey: keyInside)
    registerRegion(lat: lat, lon: lon, radiusM: radius)
  }

  private func saveAnchor(timeMs: Double, lat: Double, lon: Double) {
    defaults.set(NSNumber(value: Int64(timeMs)), forKey: keyPendingTimeMs)
    defaults.set(lat, forKey: keyPendingLat)
    defaults.set(lon, forKey: keyPendingLon)
    stopMonitoring(clearPending: false)
  }

  private func fallbackAnchor() {
    guard let exitTimeMs = pendingExitTimeMs else { return }
    let lat = defaults.double(forKey: keyCenterLat)
    let lon = defaults.double(forKey: keyCenterLon)
    pendingExitTimeMs = nil
    awaitingLocation = false
    saveAnchor(timeMs: exitTimeMs, lat: lat, lon: lon)
  }

  func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
    guard region.identifier == regionId, defaults.bool(forKey: keyActive) else { return }
    inside = true
    defaults.set(true, forKey: keyInside)
  }

  func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
    guard region.identifier == regionId, defaults.bool(forKey: keyActive) else { return }
    let wasInside = inside
    inside = false
    defaults.set(false, forKey: keyInside)
    guard wasInside else { return }
    let nowMs = Date().timeIntervalSince1970 * 1000
    let notBeforeMs = defaults.double(forKey: keyNotBeforeMs)
    guard nowMs >= notBeforeMs else { return }
    pendingExitTimeMs = nowMs
    awaitingLocation = true
    manager.requestLocation()
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard awaitingLocation, let exitTimeMs = pendingExitTimeMs, let location = locations.last else {
      return
    }
    awaitingLocation = false
    pendingExitTimeMs = nil
    let locationTimeMs = location.timestamp.timeIntervalSince1970 * 1000
    let notBeforeMs = defaults.double(forKey: keyNotBeforeMs)
    if locationTimeMs >= notBeforeMs {
      saveAnchor(timeMs: locationTimeMs, lat: location.coordinate.latitude, lon: location.coordinate.longitude)
    } else {
      saveAnchor(timeMs: exitTimeMs, lat: defaults.double(forKey: keyCenterLat), lon: defaults.double(forKey: keyCenterLon))
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    if awaitingLocation {
      fallbackAnchor()
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    if defaults.bool(forKey: keyActive) {
      restoreMonitoringIfNeeded()
    }
  }
}
