import Foundation

struct StoreItemModel: Codable, Identifiable {
    let id: String
    let title: String
    let category: String
    let url: String
    let iconType: String
    let description: String
}

/// Persistent preferences mirroring Android PocketVR OS `Prefs.kt` + V19 Pro hand/player controls.
final class PrefsStore {
    static let shared = PrefsStore()
    private let defaults = UserDefaults.standard

    static let envNames: [String] = [
        "Космос",
        "Киберпанк",
        "Комната",
        "Смешанная (MR)",
        "Контур мира (MR+)",
        "Синтвейв",
        "Северное сияние",
        "Матрица"
    ]

    static let opticsNames: [String] = [
        "Cardboard",
        "Shinecon VR",
        "OpenXR Flat"
    ]

    static let skinNames: [String] = [
        "Перчатка (FeelTheVR)",
        "Неон",
        "Кибер",
        "Золото",
        "Стекло",
        "Жемчуг"
    ]

    var stereoEnabled: Bool {
        get { defaults.object(forKey: "stereo_enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "stereo_enabled") }
    }

    var arCameraEnabled: Bool {
        get { defaults.object(forKey: "ar_camera_enabled") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "ar_camera_enabled") }
    }

    var gyroEnabled: Bool {
        get { defaults.object(forKey: "gyro_enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "gyro_enabled") }
    }

    var ar6DofEnabled: Bool {
        get { defaults.object(forKey: "ar_6dof") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "ar_6dof") }
    }

    var handTrackingEnabled: Bool {
        get { defaults.object(forKey: "hand_tracking") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "hand_tracking") }
    }

    var dwellEnabled: Bool {
        get { defaults.object(forKey: "dwell_enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "dwell_enabled") }
    }

    var handLaserEnabled: Bool {
        get { defaults.object(forKey: "hand_laser") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "hand_laser") }
    }

    var opticsProfile: Int {
        get { (defaults.object(forKey: "optics_profile") as? Int ?? 1) % 3 }
        set { defaults.set(((newValue % 3) + 3) % 3, forKey: "optics_profile") }
    }

    var ipdMm: Int {
        get {
            let v = defaults.object(forKey: "ipd_mm") as? Int ?? 64
            return min(76, max(54, v))
        }
        set { defaults.set(min(76, max(54, newValue)), forKey: "ipd_mm") }
    }

    var envMode: Int {
        get {
            let v = defaults.object(forKey: "env_mode") as? Int ?? 2 // Default: Комната / Cozy VR Room or user's chosen world
            return ((v % Self.envNames.count) + Self.envNames.count) % Self.envNames.count
        }
        set {
            let count = Self.envNames.count
            defaults.set(((newValue % count) + count) % count, forKey: "env_mode")
        }
    }

    var screenRollDeg: Int {
        get { defaults.object(forKey: "screen_roll") as? Int ?? 0 }
        set { defaults.set(((newValue % 360) + 360) % 360, forKey: "screen_roll") }
    }

    var handSkin: Int {
        get {
            let v = defaults.object(forKey: "hand_skin") as? Int ?? 0
            return min(Self.skinNames.count - 1, max(0, v))
        }
        set { defaults.set(min(Self.skinNames.count - 1, max(0, newValue)), forKey: "hand_skin") }
    }

    var handThicknessScale: Float {
        get {
            let v = defaults.object(forKey: "hand_thickness") as? Float ?? 1.0
            return min(1.35, max(0.75, v))
        }
        set { defaults.set(min(1.35, max(0.75, newValue)), forKey: "hand_thickness") }
    }

    var playerHeightOffset: Float {
        get {
            let v = defaults.object(forKey: "player_height_offset") as? Float ?? 0.0
            return min(0.70, max(-0.55, v))
        }
        set { defaults.set(min(0.70, max(-0.55, newValue)), forKey: "player_height_offset") }
    }

    var geminiApiKey: String {
        get { defaults.string(forKey: "gemini_api_key") ?? "" }
        set { defaults.set(newValue, forKey: "gemini_api_key") }
    }

    var geminiModel: String {
        get { defaults.string(forKey: "gemini_model") ?? "gemini-2.5-flash" }
        set { defaults.set(newValue, forKey: "gemini_model") }
    }

    var customApps: [StoreItemModel] {
        get {
            guard let data = defaults.data(forKey: "custom_apps_json"),
                  let items = try? JSONDecoder().decode([StoreItemModel].self, from: data) else {
                return []
            }
            return items
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "custom_apps_json")
            }
        }
    }

    func envLabel() -> String {
        Self.envNames[envMode]
    }

    func opticsLabel() -> String {
        Self.opticsNames[opticsProfile]
    }

    func skinLabel() -> String {
        Self.skinNames[handSkin]
    }

    func lensK1K2() -> (Float, Float) {
        switch opticsProfile {
        case 0: return (0.22, 0.14)  // Cardboard
        case 1: return (0.14, 0.08)  // Shinecon VR
        default: return (0.0, 0.0)   // OpenXR Flat
        }
    }
}
