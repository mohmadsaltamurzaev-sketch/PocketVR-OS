import Foundation

/// iOS sandbox directory layout for `.ftvr` game packages and Lua engines.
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
        cachesDir.appendingPathComponent("ftvr_cache", isDirectory: true)
    }

    static func ensureDirectoriesAndSeedAssets() {
        let fm = FileManager.default
        for dir in [gamesDir, enginesDir, backupsDir, nvrCacheDir] {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
        migrateLegacyNvrExtensions()
        seedBundledFtvrIfNeeded()
        seedStarterLuaEnginesIfNeeded()
        seedOpenCityDemoIfNeeded()
        seedNeonPortalDashIfNeeded()
        seedHorizonHandSynthIfNeeded()
    }

    private static func migrateLegacyNvrExtensions() {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: gamesDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for url in items where url.pathExtension.lowercased() == "nvr" {
            let target = url.deletingPathExtension().appendingPathExtension("ftvr")
            if !fm.fileExists(atPath: target.path) {
                try? fm.moveItem(at: url, to: target)
            }
        }
    }

    private static func seedBundledFtvrIfNeeded() {
        let fm = FileManager.default
        if let src = Bundle.main.url(forResource: "crystal_grab_demo", withExtension: "ftvr")
            ?? Bundle.main.url(forResource: "crystal_grab_demo", withExtension: "nvr") {
            let dst = gamesDir.appendingPathComponent("crystal_grab_demo.ftvr")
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
            -- Пользовательский движок дрифта для PocketVR OS (iOS .FTVR)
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
        let dst = gamesDir.appendingPathComponent("PocketVR_OpenCity_Demo.ftvr")
        if FileManager.default.fileExists(atPath: dst.path) { return }

        let manifest = #"{"id":"pro_opencity_ftvr","name":"OpenCity VR (FTVR Город)","version":"2.1","author":"PocketVR OS","entry":"main.lua","runtime":"lua","apiVersion":1,"description":"Открытый 3D город FTVR, закатное небо, авто и NPC"}"#
        let mainLua = """
        local timer = 0
        local carId, meter
        function onInit()
            ftvr.sky.setPreset("sunset")
            ftvr.setFloorY(0.0)
            ftvr.world.createCity({ blocks = 5, blockSize = 30, roadWidth = 10, streetLights = true })
            local car = ftvr.prefabs.createCar({ x = 0, z = -12, r = 0.98, g = 0.56, b = 0.08, headlights = true })
            carId = car and car.id or nil
            ftvr.npc.spawn({ x = -6, z = 4, speed = 1.7, r = 0.2, g = 0.72, b = 0.96, patrol = {{-6, 4}, {18, 4}, {18, -10}, {-6, -10}} })
            ftvr.npc.spawn({ x = 10, z = -6, speed = 1.9, r = 0.95, g = 0.35, b = 0.45, patrol = {{10, -6}, {-10, -6}, {-10, 6}} })
            meter = ftvr.useEngine("taxi_meter")
            ftvr.ui.panel("hdr", { text = "FTVR · OPEN CITY VR", x = 0.04, y = 0.04 })
        end
        function onUpdate(dt)
            timer = timer + dt
            if carId then
                local x = math.sin(timer * 0.35) * 14
                local z = -12 + math.cos(timer * 0.35) * 14
                local yaw = math.deg(math.atan2(math.cos(timer * 0.35), -math.sin(timer * 0.35)))
                ftvr.setPosition(carId, x, 0.5, z)
                ftvr.setRotation(carId, 0, yaw, 0)
            end
            if meter then
                local fare = meter.update(6.5, dt)
                ftvr.ui.panel("hdr", { text = string.format("FTVR CITY · $%.2f", fare) })
            end
        end
        """
        writeFtvrArchive(to: dst, manifest: manifest, mainLua: mainLua)
    }

    static func seedNeonPortalDashIfNeeded() {
        let dst = gamesDir.appendingPathComponent("Neon_Portal_Dash.ftvr")
        if FileManager.default.fileExists(atPath: dst.path) { return }

        let manifest = #"{"id":"ftvr_neon_dash","name":"Neon Portal Dash (FTVR)","version":"1.0","author":"PocketVR OS","entry":"main.lua","runtime":"lua","apiVersion":1,"description":"Аркада FTVR: собирай энерго-орбы руками сквозь неоновые кольца!"}"#
        let mainLua = """
        local orbs = {}
        local t = 0
        function onInit()
            ftvr.sky.setPreset("neon")
            ftvr.setFloorY(0.0)
            ftvr.setHudText("NEON PORTAL DASH · Собирай сферы руками!")
            for i = 1, 8 do
                local ang = (i - 1) * 0.785
                local id = ftvr.createPrimitive("sphere", {
                    pos = { math.sin(ang) * 1.15, 1.35 + (i % 3) * 0.25, -1.6 - (i % 2) * 0.6 },
                    scale = { 0.20, 0.20, 0.20 },
                    color = { 0.15, 0.92, 1.0 }
                })
                table.insert(orbs, { id = id, baseY = 1.35 + (i % 3) * 0.25, phase = ang })
            end
        end
        function onUpdate(dt)
            t = t + dt
            local hands = ftvr.getHands and ftvr.getHands() or nil
            for idx, o in ipairs(orbs) do
                local ox = math.sin(t * 0.8 + o.phase) * 1.25
                local oy = o.baseY + math.sin(t * 2.2 + o.phase) * 0.18
                local oz = -1.75 + math.cos(t * 0.8 + o.phase) * 0.55
                ftvr.setPosition(o.id, ox, oy, oz)
                if hands then
                    for _, h in ipairs(hands) do
                        if h.tracked and h.pos then
                            local dx = h.pos[1] - ox
                            local dy = h.pos[2] - oy
                            local dz = h.pos[3] - oz
                            if (dx*dx + dy*dy + dz*dz) < 0.065 then
                                ftvr.addScore(25)
                                ftvr.vibrate()
                                o.phase = o.phase + 2.1
                                ftvr.setColor(o.id, math.random(), 0.9, 1.0)
                            end
                        end
                    end
                end
            end
        end
        """
        writeFtvrArchive(to: dst, manifest: manifest, mainLua: mainLua)
    }

    static func seedHorizonHandSynthIfNeeded() {
        let dst = gamesDir.appendingPathComponent("Horizon_Hand_Synth.ftvr")
        if FileManager.default.fileExists(atPath: dst.path) { return }

        let manifest = #"{"id":"ftvr_hand_synth","name":"Horizon Hand Synth (FTVR)","version":"1.0","author":"PocketVR OS","entry":"main.lua","runtime":"lua","apiVersion":1,"description":"Интерактивная 3D-студия: касайся парящих кристаллов руками!"}"#
        let mainLua = """
        local pads = {}
        local cooldown = {}
        local t = 0
        function onInit()
            ftvr.sky.setPreset("night")
            ftvr.setHudText("HORIZON HAND SYNTH · Касайся кристаллов пальцами")
            local palette = {
                {0.2, 0.85, 1.0}, {0.45, 0.55, 1.0}, {0.85, 0.35, 1.0},
                {1.0, 0.45, 0.65}, {0.25, 1.0, 0.65}
            }
            for i = 1, 5 do
                local px = (i - 3) * 0.34
                local id = ftvr.createPrimitive("box", {
                    pos = { px, 1.38, -1.15 },
                    scale = { 0.22, 0.22, 0.22 },
                    color = palette[i]
                })
                table.insert(pads, { id = id, x = px, y = 1.38, z = -1.15, col = palette[i] })
                cooldown[i] = 0
            end
        end
        function onUpdate(dt)
            t = t + dt
            local hands = ftvr.getHands and ftvr.getHands() or nil
            for i, p in ipairs(pads) do
                cooldown[i] = math.max(0, cooldown[i] - dt)
                ftvr.setRotation(p.id, t * 25 + i * 18, t * 40, 0)
                if hands and cooldown[i] <= 0 then
                    for _, h in ipairs(hands) do
                        if h.tracked and h.pos then
                            local dx = h.pos[1] - p.x
                            local dy = h.pos[2] - p.y
                            local dz = h.pos[3] - p.z
                            if (dx*dx + dy*dy + dz*dz) < 0.05 then
                                cooldown[i] = 0.28
                                ftvr.addScore(10)
                                ftvr.vibrate()
                                ftvr.emitBurst(p.x, p.y, p.z, p.col[1], p.col[2], p.col[3])
                            end
                        end
                    end
                end
            end
        end
        """
        writeFtvrArchive(to: dst, manifest: manifest, mainLua: mainLua)
    }

    private static func writeFtvrArchive(to dst: URL, manifest: String, mainLua: String) {
        let files: [(String, Data)] = [
            ("manifest.json", Data(manifest.utf8)),
            ("main.lua", Data(mainLua.utf8))
        ]
        if let zipData = NvrZipWriter.makeStoredZip(entries: files) {
            try? zipData.write(to: dst)
        }
    }

    static func installedNvrUrls() -> [URL] {
        installedFtvrUrls()
    }

    static func installedFtvrUrls() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: gamesDir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return items
            .filter {
                let ext = $0.pathExtension.lowercased()
                return ext == "ftvr" || ext == "nvr"
            }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }
}
