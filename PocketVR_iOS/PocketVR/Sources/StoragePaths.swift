import Foundation

/// iOS-compatible sandbox directory layout (exposed in Apple Files app via UIFileSharingEnabled).
enum StoragePaths {
    static var documentsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    static var cachesDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
    }

    static var gamesDir: URL {
        documentsDir.appendingPathComponent("games", isDirectory: true)
    }

    static var enginesDir: URL {
        documentsDir.appendingPathComponent("engines", isDirectory: true)
    }

    static var backupsDir: URL {
        documentsDir.appendingPathComponent("backups", isDirectory: true)
    }

    static var nvrCacheDir: URL {
        cachesDir.appendingPathComponent("nvr_cache", isDirectory: true)
    }

    static func ensureDirectoriesAndSeedAssets() {
        let fm = FileManager.default
        for dir in [gamesDir, enginesDir, backupsDir, nvrCacheDir] {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
        seedBundledNvrIfNeeded()
        seedStarterLuaEnginesIfNeeded()
        seedOpenCityDemoIfNeeded()
    }

    private static func seedBundledNvrIfNeeded() {
        let fm = FileManager.default
        if let src = Bundle.main.url(forResource: "crystal_grab_demo", withExtension: "nvr") {
            let dst = gamesDir.appendingPathComponent("crystal_grab_demo.nvr")
            if !fm.fileExists(atPath: dst.path) {
                try? fm.copyItem(at: src, to: dst)
            }
        }
    }

    private static func seedStarterLuaEnginesIfNeeded() {
        let fm = FileManager.default
        let drift = enginesDir.appendingPathComponent("drift_physics.lua")
        if !fm.fileExists(atPath: drift.path) {
            let code = """
            -- Пользовательский движок дрифта для PocketVR OS (iOS)
            local M = {}
            function M.applyDrift(steerInput, speed)
              return math.abs(steerInput) * math.min(1.0, math.abs(speed) / 14.0)
            end
            return M
            """
            try? code.data(using: .utf8)?.write(to: drift)
        }
        let meter = enginesDir.appendingPathComponent("taxi_meter.lua")
        if !fm.fileExists(atPath: meter.path) {
            let code = """
            -- Счётчик такси (пример внешнего движка в Файлы -> PocketVR OS -> engines)
            local M = { fare = 2.5, dist = 0.0 }
            function M.update(speed, dt)
              M.dist = M.dist + math.abs(speed) * dt
              M.fare = 2.5 + M.dist * 0.12
              return M.fare, M.dist
            end
            return M
            """
            try? code.data(using: .utf8)?.write(to: meter)
        }
    }

    static func seedOpenCityDemoIfNeeded() {
        let dst = gamesDir.appendingPathComponent("PocketVR_OpenCity_Demo.nvr")
        if FileManager.default.fileExists(atPath: dst.path) { return }

        let manifest = #"{"id":"pro_opencity_ios","name":"OpenCity VR (Город + Небо + NPC)","version":"2.0","author":"PocketVR OS","entry":"main.lua","runtime":"lua","apiVersion":1,"description":"Открытый 3D город, закатное небо, авто, NPC-пешеходы и свой .lua движок"}"#
        let mainLua = """
        local timer = 0
        local carId, meter
        function onInit()
            vr.sky.setPreset("sunset")
            vr.setFloorY(0.0)
            local city = vr.world.createCity({ blocks = 5, blockSize = 30, roadWidth = 10, streetLights = true })
            local car = vr.prefabs.createCar({ x = 0, z = -12, r = 0.98, g = 0.56, b = 0.08, headlights = true })
            carId = car and car.id or nil
            vr.npc.spawn({ x = -6, z = 4, speed = 1.7, r = 0.2, g = 0.72, b = 0.96, patrol = {{-6, 4}, {18, 4}, {18, -10}, {-6, -10}} })
            vr.npc.spawn({ x = 10, z = -6, speed = 1.9, r = 0.95, g = 0.35, b = 0.45, patrol = {{10, -6}, {-10, -6}, {-10, 6}} })
            meter = vr.useEngine("taxi_meter")
            vr.ui.panel("hdr", { text = "POCKETVR iOS · OPEN CITY VR", x = 0.04, y = 0.04 })
        end
        function onUpdate(dt)
            timer = timer + dt
            if carId then
                local x = math.sin(timer * 0.35) * 14
                local z = -12 + math.cos(timer * 0.35) * 14
                local yaw = math.deg(math.atan2(math.cos(timer * 0.35), -math.sin(timer * 0.35)))
                vr.setPosition(carId, x, 0.5, z)
                vr.setRotation(carId, 0, yaw, 0)
            end
            if meter then
                local fare = meter.update(6.5, dt)
                vr.ui.panel("hdr", { text = string.format("OPEN CITY · ТАКСИ $%.2f", fare) })
            end
        end
        """
        let files: [(String, Data)] = [
            ("manifest.json", Data(manifest.utf8)),
            ("main.lua", Data(mainLua.utf8))
        ]
        if let zipData = NvrZipWriter.makeStoredZip(entries: files) {
            try? zipData.write(to: dst)
        }
    }

    static func installedNvrUrls() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: gamesDir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return items
            .filter { $0.pathExtension.lowercased() == "nvr" }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }
}
