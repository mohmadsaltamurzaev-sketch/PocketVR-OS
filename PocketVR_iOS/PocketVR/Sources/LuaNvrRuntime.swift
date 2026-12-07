import Foundation
import SceneKit
import UIKit
import CLua

/// Real C Lua 5.4 runtime hosting `.nvr` games + built-in engines (city, terrain, sky, lights, anim, NPCs)
/// + custom `.lua` module loading (`vr.useEngine` / `require` / `dofile` across `.nvr` & `Documents/engines`).
final class LuaNvrRuntime {
    let scene: SCNScene
    let rootNode = SCNNode()
    private let archive: NvrArchive
    private var L: OpaquePointer?

    private var objects: [Int: SCNNode] = [:]
    private var nextObjId = 1
    private var npcAgents: [(node: SCNNode, waypoints: [SIMD2<Float>], wpIdx: Int, speed: Float)] = []
    private var hudTextHandler: ((String) -> Void)?
    private var headPositionProvider: (() -> SIMD3<Float>)?
    private var floorY: Float = 0

    init?(
        nvrUrl: URL,
        scene: SCNScene,
        headPositionProvider: @escaping () -> SIMD3<Float>,
        hudTextHandler: @escaping (String) -> Void
    ) {
        guard let arch = NvrArchive(url: nvrUrl) else { return nil }
        self.archive = arch
        self.scene = scene
        self.headPositionProvider = headPositionProvider
        self.hudTextHandler = hudTextHandler
        scene.rootNode.addChildNode(rootNode)
        self.L = pvr_lua_newstate()
        guard let state = self.L else { return nil }
        pvr_lua_set_registry_ptr(state, "__pvr_rt", Unmanaged.passUnretained(self).toOpaque())
        bindApi(state)
    }

    deinit {
        stop()
    }

    func start() {
        guard let L = L else { return }
        let entryScript: String
        if let manifestText = archive.readText(path: "manifest.json"),
           let data = manifestText.data(using: .utf8),
           let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let entry = json["entry"] as? String {
            entryScript = entry
        } else {
            entryScript = "main.lua"
        }

        guard let code = archive.readText(path: entryScript) else {
            hudTextHandler?("Ошибка .NVR: не найден \(entryScript)")
            return
        }
        let status = code.withCString { cStr in
            pvr_lua_loadbuffer(L, cStr, strlen(cStr), entryScript)
        }
        if status != 0 || pvr_lua_pcall(L, 0, 0) != 0 {
            let err = pvr_lua_tostring(L, -1).map { String(cString: $0) } ?? "Lua error"
            hudTextHandler?("Ошибка: \(err)")
            pvr_lua_pop(L, 1)
            return
        }
        lua_getglobal(L, "onInit")
        if pvr_lua_isfunction(L, -1) != 0 {
            if pvr_lua_pcall(L, 0, 0) != 0 {
                let err = pvr_lua_tostring(L, -1).map { String(cString: $0) } ?? "onInit error"
                hudTextHandler?("onInit: \(err)")
                pvr_lua_pop(L, 1)
            }
        } else {
            pvr_lua_pop(L, 1)
        }
    }

    func step(dt: Float) {
        for i in npcAgents.indices {
            var npc = npcAgents[i]
            guard !npc.waypoints.isEmpty else { continue }
            let wp = npc.waypoints[npc.wpIdx % npc.waypoints.count]
            let pos = npc.node.simdPosition
            let dx = wp.x - pos.x
            let dz = wp.y - pos.z
            let d = hypot(dx, dz)
            if d < 0.6 {
                npc.wpIdx = (npc.wpIdx + 1) % npc.waypoints.count
            } else {
                let s = min(d, npc.speed * dt)
                npc.node.simdPosition = SIMD3<Float>(pos.x + (dx / d) * s, floorY, pos.z + (dz / d) * s)
                npc.node.simdEulerAngles.y = atan2(dx, dz)
            }
            npcAgents[i] = npc
        }

        guard let L = L else { return }
        lua_getglobal(L, "onUpdate")
        if pvr_lua_isfunction(L, -1) != 0 {
            lua_pushnumber(L, Double(dt))
            if pvr_lua_pcall(L, 1, 0) != 0 {
                pvr_lua_pop(L, 1)
            }
        } else {
            pvr_lua_pop(L, 1)
        }
    }

    func stop() {
        rootNode.removeFromParentNode()
        objects.removeAll()
        if let state = L {
            pvr_lua_close(state)
            L = nil
        }
    }

    // MARK: - Lua Bindings
    private static func rt(_ L: OpaquePointer?) -> LuaNvrRuntime? {
        guard let L = L, let ptr = pvr_lua_get_registry_ptr(L, "__pvr_rt") else { return nil }
        return Unmanaged<LuaNvrRuntime>.fromOpaque(ptr).takeUnretainedValue()
    }

    private func bindApi(_ L: OpaquePointer) {
        let polyfill = "math.atan2 = math.atan2 or math.atan\nunpack = unpack or table.unpack\n"
        _ = polyfill.withCString { c in
            if pvr_lua_loadbuffer(L, c, strlen(c), "compat") == 0 {
                _ = pvr_lua_pcall(L, 0, 0)
            } else {
                pvr_lua_pop(L, 1)
            }
        }

        pvr_lua_newtable(L) // vr

        registerFn(L, "createPrimitive") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            let shape = pvr_lua_tostring(L, 1).map { String(cString: $0) } ?? "box"
            let geom: SCNGeometry
            switch shape.lowercased() {
            case "sphere": geom = SCNSphere(radius: 0.5)
            case "cylinder": geom = SCNCylinder(radius: 0.5, height: 1.0)
            case "cone": geom = SCNCone(topRadius: 0, bottomRadius: 0.5, height: 1.0)
            case "plane": geom = SCNPlane(width: 1, height: 1)
            case "torus": geom = SCNTorus(ringRadius: 0.45, pipeRadius: 0.12)
            default: geom = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
            }
            let node = SCNNode(geometry: geom)
            if pvr_lua_istable(L, 2) != 0 {
                self.applyOptsTable(L, idx: 2, to: node)
            }
            let oid = self.registerObject(node)
            lua_pushinteger(L, lua_Integer(oid))
            return 1
        }

        registerFn(L, "loadGlb") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            guard let cPath = pvr_lua_tostring(L, 1) else { return 0 }
            let path = String(cString: cPath)
            var tSize: Float = 0, center = false, ground = false
            if pvr_lua_istable(L, 2) != 0 {
                lua_getfield(L, 2, "targetSize")
                if pvr_lua_isnil(L, -1) == 0 { tSize = Float(pvr_lua_tonumber(L, -1)) }
                pvr_lua_pop(L, 1)
                lua_getfield(L, 2, "center")
                if pvr_lua_isnil(L, -1) == 0 { center = lua_toboolean(L, -1) != 0 }
                pvr_lua_pop(L, 1)
                lua_getfield(L, 2, "ground")
                if pvr_lua_isnil(L, -1) == 0 { ground = lua_toboolean(L, -1) != 0 }
                pvr_lua_pop(L, 1)
            }
            guard let node = GlbLoader.loadNode(archive: self.archive, path: path, targetSize: tSize, center: center, ground: ground) else {
                return 0
            }
            let oid = self.registerObject(node)
            pvr_lua_newtable(L)
            lua_pushinteger(L, lua_Integer(oid))
            lua_setfield(L, -2, "id")
            return 1
        }

        registerFn(L, "setPosition") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            let oid = Int(pvr_lua_tointeger(L, 1))
            if let n = self.objects[oid] {
                n.simdPosition = SIMD3<Float>(Float(pvr_lua_tonumber(L, 2)), Float(pvr_lua_tonumber(L, 3)), Float(pvr_lua_tonumber(L, 4)))
            }
            return 0
        }

        registerFn(L, "setRotation") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            let oid = Int(pvr_lua_tointeger(L, 1))
            let deg2rad = Float.pi / 180.0
            if let n = self.objects[oid] {
                n.simdEulerAngles = SIMD3<Float>(
                    Float(pvr_lua_tonumber(L, 2)) * deg2rad,
                    Float(pvr_lua_tonumber(L, 3)) * deg2rad,
                    Float(pvr_lua_tonumber(L, 4)) * deg2rad
                )
            }
            return 0
        }

        registerFn(L, "setParent") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            let cid = Int(pvr_lua_tointeger(L, 1))
            let pid = Int(pvr_lua_tointeger(L, 2))
            if let c = self.objects[cid], let p = self.objects[pid] {
                p.addChildNode(c)
            }
            return 0
        }

        registerFn(L, "setFloorY") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            self.floorY = Float(pvr_lua_tonumber(L, 1))
            return 0
        }

        registerFn(L, "setSkyColor") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            let r = CGFloat(pvr_lua_tonumber(L, 1))
            let g = CGFloat(pvr_lua_tonumber(L, 2))
            let b = CGFloat(pvr_lua_tonumber(L, 3))
            self.scene.background.contents = UIColor(red: r, green: g, blue: b, alpha: 1.0)
            return 0
        }

        registerFn(L, "useEngine") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L,
                  let cName = pvr_lua_tostring(L, 1) else { return 0 }
            return self.loadLuaModule(L, name: String(cString: cName))
        }

        // Subtable: vr.sky
        pvr_lua_newtable(L)
        registerFn(L, "setPreset") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            let preset = pvr_lua_tostring(L, 1).map { String(cString: $0).lowercased() } ?? "day"
            switch preset {
            case "sunset":
                self.scene.background.contents = UIColor(red: 0.85, green: 0.42, blue: 0.25, alpha: 1)
                self.scene.fogColor = UIColor(red: 0.72, green: 0.38, blue: 0.28, alpha: 1)
            case "night":
                self.scene.background.contents = UIColor(red: 0.02, green: 0.03, blue: 0.08, alpha: 1)
                self.scene.fogColor = UIColor(red: 0.04, green: 0.06, blue: 0.12, alpha: 1)
            case "neon":
                self.scene.background.contents = UIColor(red: 0.12, green: 0.03, blue: 0.22, alpha: 1)
                self.scene.fogColor = UIColor(red: 0.14, green: 0.05, blue: 0.24, alpha: 1)
            default:
                self.scene.background.contents = UIColor(red: 0.36, green: 0.66, blue: 0.94, alpha: 1)
                self.scene.fogColor = UIColor(red: 0.56, green: 0.76, blue: 0.95, alpha: 1)
            }
            self.scene.fogStartDistance = 35
            self.scene.fogEndDistance = 420
            return 0
        }
        lua_setfield(L, -2, "sky")

        // Subtable: vr.world
        pvr_lua_newtable(L)
        registerFn(L, "createCity") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            var blocks = 5
            var blockSize: Float = 30
            var roadW: Float = 10
            if pvr_lua_istable(L, 1) != 0 {
                lua_getfield(L, 1, "blocks"); if pvr_lua_isnil(L, -1) == 0 { blocks = max(2, min(12, Int(pvr_lua_tointeger(L, -1)))) }; pvr_lua_pop(L, 1)
                lua_getfield(L, 1, "blockSize"); if pvr_lua_isnil(L, -1) == 0 { blockSize = Float(pvr_lua_tonumber(L, -1)) }; pvr_lua_pop(L, 1)
                lua_getfield(L, 1, "roadWidth"); if pvr_lua_isnil(L, -1) == 0 { roadW = Float(pvr_lua_tonumber(L, -1)) }; pvr_lua_pop(L, 1)
            }
            let step = blockSize + roadW
            let span = Float(blocks) * step + roadW
            let ground = SCNNode(geometry: SCNBox(width: CGFloat(span + 60), height: 0.4, length: CGFloat(span + 60), chamferRadius: 0))
            ground.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.14, green: 0.16, blue: 0.20, alpha: 1)
            ground.simdPosition = SIMD3<Float>(0, -0.2, 0)
            self.rootNode.addChildNode(ground)

            let startC = -span * 0.5 + roadW + blockSize * 0.5
            for bx in 0..<blocks {
                for bz in 0..<blocks {
                    let cx = startC + Float(bx) * step
                    let cz = startC + Float(bz) * step
                    for sx in [-1, 1] {
                        for sz in [-1, 1] {
                            let bh = Float(10 + ((bx * 7 + bz * 13 + sx + sz) & 15) * 2)
                            let bw = blockSize * 0.36
                            let box = SCNBox(width: CGFloat(bw), height: CGFloat(bh), length: CGFloat(bw), chamferRadius: 0)
                            let mat = SCNMaterial()
                            mat.diffuse.contents = UIColor(red: 0.25, green: 0.34, blue: 0.48, alpha: 1)
                            box.materials = [mat]
                            let bn = SCNNode(geometry: box)
                            bn.simdPosition = SIMD3<Float>(cx + Float(sx) * blockSize * 0.22, bh * 0.5, cz + Float(sz) * blockSize * 0.22)
                            self.rootNode.addChildNode(bn)
                        }
                    }
                }
            }
            pvr_lua_newtable(L)
            lua_pushnumber(L, Double(span))
            lua_setfield(L, -2, "size")
            return 1
        }
        lua_setfield(L, -2, "world")

        // Subtable: vr.prefabs
        pvr_lua_newtable(L)
        registerFn(L, "createCar") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            let car = SCNNode()
            let body = SCNNode(geometry: SCNBox(width: 1.9, height: 0.6, length: 4.2, chamferRadius: 0.08))
            body.geometry?.firstMaterial?.diffuse.contents = UIColor.orange
            body.simdPosition = SIMD3<Float>(0, 0.55, 0)
            car.addChildNode(body)

            let cabin = SCNNode(geometry: SCNBox(width: 1.6, height: 0.5, length: 2.0, chamferRadius: 0.08))
            cabin.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.88, green: 0.48, blue: 0.08, alpha: 1)
            cabin.simdPosition = SIMD3<Float>(0, 1.05, -0.1)
            car.addChildNode(cabin)

            for (wx, wz) in [(-0.95, 1.3), (0.95, 1.3), (-0.95, -1.3), (0.95, -1.3)] as [(Float, Float)] {
                let w = SCNNode(geometry: SCNCylinder(radius: 0.36, height: 0.26))
                w.geometry?.firstMaterial?.diffuse.contents = UIColor.black
                w.simdPosition = SIMD3<Float>(wx, 0.36, wz)
                w.simdEulerAngles.z = .pi / 2
                car.addChildNode(w)
            }
            let oid = self.registerObject(car)
            pvr_lua_newtable(L)
            lua_pushinteger(L, lua_Integer(oid))
            lua_setfield(L, -2, "id")
            return 1
        }
        lua_setfield(L, -2, "prefabs")

        // Subtable: vr.npc
        pvr_lua_newtable(L)
        registerFn(L, "spawn") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            var x: Float = 0, z: Float = 0, speed: Float = 1.8
            var pts: [SIMD2<Float>] = []
            if pvr_lua_istable(L, 1) != 0 {
                lua_getfield(L, 1, "x"); x = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
                lua_getfield(L, 1, "z"); z = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
                lua_getfield(L, 1, "speed"); if pvr_lua_isnil(L, -1) == 0 { speed = Float(pvr_lua_tonumber(L, -1)) }; pvr_lua_pop(L, 1)
                lua_getfield(L, 1, "patrol")
                if pvr_lua_istable(L, -1) != 0 {
                    let n = pvr_lua_rawlen(L, -1)
                    for idx in 1...max(1, n) {
                        lua_rawgeti(L, -1, lua_Integer(idx))
                        if pvr_lua_istable(L, -1) != 0 {
                            lua_rawgeti(L, -1, 1); let px = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
                            lua_rawgeti(L, -1, 2); let pz = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
                            pts.append(SIMD2<Float>(px, pz))
                        }
                        pvr_lua_pop(L, 1)
                    }
                }
                pvr_lua_pop(L, 1)
            }
            let npcNode = SCNNode()
            let torso = SCNNode(geometry: SCNBox(width: 0.44, height: 0.65, length: 0.25, chamferRadius: 0.04))
            torso.geometry?.firstMaterial?.diffuse.contents = UIColor.systemCyan
            torso.simdPosition = SIMD3<Float>(0, 0.9, 0)
            let head = SCNNode(geometry: SCNSphere(radius: 0.16))
            head.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.92, green: 0.76, blue: 0.64, alpha: 1)
            head.simdPosition = SIMD3<Float>(0, 1.42, 0)
            npcNode.addChildNode(torso); npcNode.addChildNode(head)
            npcNode.simdPosition = SIMD3<Float>(x, self.floorY, z)
            _ = self.registerObject(npcNode)
            self.npcAgents.append((npcNode, pts, 0, speed))
            return 0
        }
        lua_setfield(L, -2, "spawn")

        // Subtable: vr.ui
        pvr_lua_newtable(L)
        registerFn(L, "panel") { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L else { return 0 }
            if pvr_lua_istable(L, 2) != 0 {
                lua_getfield(L, 2, "text")
                if let c = pvr_lua_tostring(L, -1) {
                    let s = String(cString: c)
                    DispatchQueue.main.async { self.hudTextHandler?(s) }
                }
                pvr_lua_pop(L, 1)
            }
            return 0
        }
        lua_setfield(L, -2, "ui")

        lua_setglobal(L, "vr")

        // Expose require() loading .nvr engines + Documents/engines/
        pvr_lua_pushcfunction(L) { L in
            guard let self = LuaNvrRuntime.rt(L), let L = L,
                  let cName = pvr_lua_tostring(L, 1) else { return 0 }
            return self.loadLuaModule(L, name: String(cString: cName))
        }
        lua_setglobal(L, "require")
    }

    private func registerFn(_ L: OpaquePointer, _ name: String, fn: @convention(c) (OpaquePointer?) -> Int32) {
        pvr_lua_pushcfunction(L, fn)
        lua_setfield(L, -2, name)
    }

    private func registerObject(_ node: SCNNode) -> Int {
        let id = nextObjId
        nextObjId += 1
        objects[id] = node
        rootNode.addChildNode(node)
        return id
    }

    private func applyOptsTable(_ L: OpaquePointer, idx: Int32, to node: SCNNode) {
        lua_getfield(L, idx, "pos")
        if pvr_lua_istable(L, -1) != 0 {
            lua_rawgeti(L, -1, 1); let x = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            lua_rawgeti(L, -1, 2); let y = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            lua_rawgeti(L, -1, 3); let z = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            node.simdPosition = SIMD3<Float>(x, y, z)
        }
        pvr_lua_pop(L, 1)

        lua_getfield(L, idx, "scale")
        if pvr_lua_istable(L, -1) != 0 {
            lua_rawgeti(L, -1, 1); let sx = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            lua_rawgeti(L, -1, 2); let sy = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            lua_rawgeti(L, -1, 3); let sz = Float(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            node.simdScale = SIMD3<Float>(sx, sy, sz)
        }
        pvr_lua_pop(L, 1)

        lua_getfield(L, idx, "color")
        if pvr_lua_istable(L, -1) != 0 {
            lua_rawgeti(L, -1, 1); let r = CGFloat(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            lua_rawgeti(L, -1, 2); let g = CGFloat(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            lua_rawgeti(L, -1, 3); let b = CGFloat(pvr_lua_tonumber(L, -1)); pvr_lua_pop(L, 1)
            node.geometry?.firstMaterial?.diffuse.contents = UIColor(red: r, green: g, blue: b, alpha: 1)
        }
        pvr_lua_pop(L, 1)
    }

    private func loadLuaModule(_ L: OpaquePointer, name: String) -> Int32 {
        let short = name.replacingOccurrences(of: "\\", with: "/")
            .replacingOccurrences(of: ".lua", with: "")
            .replacingOccurrences(of: ".", with: "/")
        let candidates = ["\(short).lua", "engines/\(short).lua", "libs/\(short).lua"]
        var sourceCode: String?
        for c in candidates {
            if let t = archive.readText(path: c) { sourceCode = t; break }
        }
        if sourceCode == nil {
            let fileName = (short as NSString).lastPathComponent + ".lua"
            let extUrl = StoragePaths.enginesDir.appendingPathComponent(fileName)
            sourceCode = try? String(contentsOf: extUrl, encoding: .utf8)
        }
        guard let code = sourceCode else { return 0 }
        let loadOk = code.withCString { cStr in
            pvr_lua_loadbuffer(L, cStr, strlen(cStr), name)
        }
        if loadOk == 0 && pvr_lua_pcall(L, 0, 1) == 0 {
            return 1
        }
        pvr_lua_pop(L, 1)
        return 0
    }
}
