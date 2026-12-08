import Foundation
import SceneKit
import UIKit
import simd

/// Hosts all native built-in Android PocketVR OS 3D VR games (`Beat Saber`, `Basket & Future Pong`,
/// `Fruit/Candy Ninja`, `Archery / Shooter`, `AirHockey 3D`, `N-Body Gravity`, `FPV Drone`,
/// `Horror Flashlight`, `Mineforge Voxels`, `HandBox / Particles`) with 3D hand collisions.
final class NativeVrGames {
    let rootNode = SCNNode()
    private(set) var activeId: String?

    private func safeNorm(_ v: SIMD3<Float>, fallback: SIMD3<Float> = SIMD3<Float>(0, 0, -1)) -> SIMD3<Float> {
        let l2 = simd_length_squared(v)
        return l2 > 1e-6 ? v / sqrt(l2) : fallback
    }

    private func safeQuat(from a: SIMD3<Float>, to b: SIMD3<Float>) -> simd_quatf {
        let na = safeNorm(a, fallback: SIMD3<Float>(0, 0, -1))
        let nb = safeNorm(b, fallback: na)
        if simd_dot(na, nb) < -0.999 {
            return simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0))
        }
        return simd_quatf(from: na, to: nb)
    }
    private(set) var title: String = ""
    private(set) var score: Int = 0
    private(set) var combo: Int = 1

    private var trackIdx: Int = 0
    private let tracks: [(name: String, bpm: Double)] = [
        ("Neon Rush", 118), ("Cyber Pulse", 132), ("Hyper Drive", 146)
    ]

    private var elapsed: Float = 0
    private var spawnTimer: Float = 0
    private var wasPinched = [false, false]
    private var prevHandPos: [SIMD3<Float>?] = [nil, nil]

    private struct DynBody {
        let node: SCNNode
        var vel: SIMD3<Float>
        var kind: Int // 0 = left/red cube, 1 = right/blue cube, 2 = projectile, 3 = target, 4 = orb/fruit, 5 = drone/ring
        var radius: Float
        var gravity: Float
        var mass: Float = 1.0
    }
    private var bodies: [DynBody] = []
    private var extraNodes: [SCNNode] = []

    // Specific refs for AirHockey & Horror & Basketball
    private var hockeyPuckNode: SCNNode?
    private var hockeyPuckVel = SIMD2<Float>(1.4, 2.2)
    private var playerPaddleNode: SCNNode?
    private var aiPaddleNode: SCNNode?
    private var flashlightSpot: SCNNode?
    private var heldBallIdx: Int?
    private var droneNode: SCNNode?

    var onScoreChanged: ((Int, Int) -> Void)?

    func start(gameId: String, title: String) {
        stop()
        self.activeId = canonicalId(gameId)
        self.title = title
        self.score = 0
        self.combo = 1
        self.elapsed = 0
        self.spawnTimer = 0
        onScoreChanged?(score, combo)

        switch self.activeId {
        case "beatsaber": setupBeatSaber()
        case "basket": setupBasket()
        case "ninja": setupNinja()
        case "shooter": setupShooter()
        case "airhockey": setupAirHockey()
        case "gravity": setupGravity()
        case "fpvdrone": setupFpvDrone()
        case "horror": setupHorror()
        case "voxel": setupVoxels()
        default: setupHandBox()
        }
    }

    func stop() {
        SynthAudioEngine.shared.stopBeatSaberMusic()
        for b in bodies { b.node.removeFromParentNode() }
        for n in extraNodes { n.removeFromParentNode() }
        bodies.removeAll()
        extraNodes.removeAll()
        hockeyPuckNode = nil
        playerPaddleNode = nil
        aiPaddleNode = nil
        flashlightSpot = nil
        heldBallIdx = nil
        droneNode = nil
        activeId = nil
    }

    func cycleTrackOrMode() {
        guard activeId != nil else { return }
        trackIdx = (trackIdx + 1) % tracks.count
        if activeId == "beatsaber" {
            SynthAudioEngine.shared.startBeatSaberMusic(bpm: tracks[trackIdx].bpm)
        } else if activeId == "gravity" {
            spawnPlanet(at: SIMD3<Float>(Float.random(in: -0.9...0.9), 1.5, Float.random(in: -3.2 ... -1.8)), vel: SIMD3<Float>(Float.random(in: -1.6...1.6), 0.1, Float.random(in: -1.2...1.2)))
        }
    }

    func restart() {
        guard let id = activeId else { return }
        start(gameId: id, title: title)
    }

    var isSaberMode: Bool { activeId == "beatsaber" }

    private func canonicalId(_ raw: String) -> String {
        let s = raw.lowercased()
        if s.contains("saber") || s.contains("hub") || s.contains("taichi") { return "beatsaber" }
        if s.contains("basket") || s.contains("pong") { return "basket" }
        if s.contains("candy") || s.contains("fruit") || s.contains("blade") || s.contains("gorn") || s.contains("knockout") || s.contains("rockpaper") { return "ninja" }
        if s.contains("archery") || s.contains("shoot") || s.contains("thrill") || s.contains("pistol") || s.contains("finger") || s.contains("daemon") || s.contains("target") { return "shooter" }
        if s.contains("hockey") || s.contains("tennis") { return "airhockey" }
        if s.contains("grav") || s.contains("impact") { return "gravity" }
        if s.contains("drone") || s.contains("portal") || s.contains("climb") { return "fpvdrone" }
        if s.contains("horror") || s.contains("ieytd") { return "horror" }
        if s.contains("mine") || s.contains("voxel") || s.contains("soma") { return "voxel" }
        return "handbox"
    }

    // MARK: - Scene Setups
    private func setupBeatSaber() {
        let runway = SCNNode(geometry: SCNBox(width: 2.2, height: 0.04, length: 22.0, chamferRadius: 0))
        runway.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.05, green: 0.08, blue: 0.18, alpha: 1)
        runway.simdPosition = SIMD3<Float>(0, 0.02, -10)
        addExtra(runway)

        for sx in [-1.1, 1.1] as [Float] {
            let rail = SCNNode(geometry: SCNBox(width: 0.05, height: 0.06, length: 22.0, chamferRadius: 0))
            let col = sx < 0 ? UIColor(red: 1.0, green: 0.18, blue: 0.25, alpha: 1) : UIColor(red: 0.12, green: 0.72, blue: 1.0, alpha: 1)
            rail.geometry?.firstMaterial?.lightingModel = .constant
            rail.geometry?.firstMaterial?.diffuse.contents = col
            rail.simdPosition = SIMD3<Float>(sx, 0.06, -10)
            addExtra(rail)
        }
        SynthAudioEngine.shared.startBeatSaberMusic(bpm: tracks[trackIdx].bpm)
    }

    private func setupBasket() {
        let pole = SCNNode(geometry: SCNCylinder(radius: 0.06, height: 2.6))
        pole.geometry?.firstMaterial?.diffuse.contents = UIColor.darkGray
        pole.simdPosition = SIMD3<Float>(0, 1.3, -3.7)
        addExtra(pole)

        let board = SCNNode(geometry: SCNBox(width: 1.25, height: 0.85, length: 0.05, chamferRadius: 0.02))
        board.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.12, green: 0.22, blue: 0.42, alpha: 0.85)
        board.simdPosition = SIMD3<Float>(0, 2.55, -3.55)
        addExtra(board)

        let rim = SCNNode(geometry: SCNTorus(ringRadius: 0.28, pipeRadius: 0.022))
        rim.geometry?.firstMaterial?.lightingModel = .constant
        rim.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 1.0, green: 0.45, blue: 0.08, alpha: 1)
        rim.simdPosition = SIMD3<Float>(0, 2.30, -3.22)
        addExtra(rim)

        spawnBasketball()
    }

    private func spawnBasketball() {
        let sph = SCNSphere(radius: 0.125)
        let m = SCNMaterial()
        m.diffuse.contents = UIColor(red: 0.96, green: 0.44, blue: 0.10, alpha: 1)
        m.roughness.contents = 0.55
        sph.materials = [m]
        let n = SCNNode(geometry: sph)
        n.simdPosition = SIMD3<Float>(0, 1.32, -0.58)
        rootNode.addChildNode(n)
        bodies.append(DynBody(node: n, vel: .zero, kind: 4, radius: 0.125, gravity: 0))
    }

    private func setupNinja() {
        spawnTimer = 0.2
    }

    private func setupShooter() {
        for i in 0..<5 {
            spawnTarget(phaseOffset: Float(i) * 1.25)
        }
    }

    private func spawnTarget(phaseOffset: Float) {
        let torus = SCNTorus(ringRadius: 0.24, pipeRadius: 0.045)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 1.0, green: 0.24, blue: 0.45, alpha: 1)
        torus.materials = [m]
        let n = SCNNode(geometry: torus)
        n.simdEulerAngles.x = .pi * 0.5
        n.simdPosition = SIMD3<Float>(Float.random(in: -1.8...1.8), Float.random(in: 1.2...2.3), Float.random(in: -4.8 ... -2.6))
        rootNode.addChildNode(n)
        bodies.append(DynBody(node: n, vel: SIMD3<Float>(cos(phaseOffset) * 0.9, sin(phaseOffset) * 0.35, 0), kind: 3, radius: 0.28, gravity: 0))
    }

    private func setupAirHockey() {
        let table = SCNNode(geometry: SCNBox(width: 1.35, height: 0.08, length: 2.35, chamferRadius: 0.02))
        table.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.06, green: 0.14, blue: 0.28, alpha: 1)
        table.simdPosition = SIMD3<Float>(0, 0.92, -1.65)
        addExtra(table)

        let pMat = SCNMaterial()
        pMat.lightingModel = .constant
        pMat.diffuse.contents = UIColor(red: 0.15, green: 0.92, blue: 1.0, alpha: 1)
        let pPaddle = SCNNode(geometry: SCNCylinder(radius: 0.10, height: 0.04))
        pPaddle.geometry?.materials = [pMat]
        pPaddle.simdPosition = SIMD3<Float>(0, 0.98, -0.75)
        addExtra(pPaddle)
        playerPaddleNode = pPaddle

        let aiMat = SCNMaterial()
        aiMat.lightingModel = .constant
        aiMat.diffuse.contents = UIColor(red: 1.0, green: 0.25, blue: 0.45, alpha: 1)
        let aiPaddle = SCNNode(geometry: SCNCylinder(radius: 0.10, height: 0.04))
        aiPaddle.geometry?.materials = [aiMat]
        aiPaddle.simdPosition = SIMD3<Float>(0, 0.98, -2.55)
        addExtra(aiPaddle)
        aiPaddleNode = aiPaddle

        let puck = SCNNode(geometry: SCNCylinder(radius: 0.07, height: 0.03))
        puck.geometry?.firstMaterial?.lightingModel = .constant
        puck.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.22, green: 1.0, blue: 0.52, alpha: 1)
        puck.simdPosition = SIMD3<Float>(0, 0.98, -1.65)
        addExtra(puck)
        hockeyPuckNode = puck
        hockeyPuckVel = SIMD2<Float>(1.15, -1.9)
    }

    private func setupGravity() {
        let star = SCNNode(geometry: SCNSphere(radius: 0.24))
        star.geometry?.firstMaterial?.lightingModel = .constant
        star.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 1.0, green: 0.78, blue: 0.22, alpha: 1)
        star.simdPosition = SIMD3<Float>(0, 1.55, -2.8)
        addExtra(star)

        for i in 0..<4 {
            let r = Float(0.75 + Float(i) * 0.42)
            let speed = sqrt(2.8 / r)
            spawnPlanet(at: SIMD3<Float>(r, 1.55, -2.8), vel: SIMD3<Float>(0, 0.12 * Float(i % 2), -speed))
        }
    }

    private func spawnPlanet(at pos: SIMD3<Float>, vel: SIMD3<Float>) {
        let sph = SCNSphere(radius: 0.075)
        let col = [UIColor.systemCyan, UIColor.systemPink, UIColor.systemMint, UIColor.systemOrange].randomElement()!
        sph.firstMaterial?.diffuse.contents = col
        let n = SCNNode(geometry: sph)
        n.simdPosition = pos
        rootNode.addChildNode(n)
        bodies.append(DynBody(node: n, vel: vel, kind: 4, radius: 0.08, gravity: 0, mass: 1.0))
    }

    private func setupFpvDrone() {
        let body = SCNNode(geometry: SCNBox(width: 0.22, height: 0.06, length: 0.22, chamferRadius: 0.02))
        body.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.18, green: 0.85, blue: 1.0, alpha: 1)
        body.simdPosition = SIMD3<Float>(0, 1.5, -1.8)
        addExtra(body)
        droneNode = body

        for i in 0..<5 {
            let ring = SCNNode(geometry: SCNTorus(ringRadius: 0.45, pipeRadius: 0.035))
            ring.geometry?.firstMaterial?.lightingModel = .constant
            ring.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.15, green: 1.0, blue: 0.55, alpha: 1)
            ring.simdEulerAngles.x = .pi * 0.5
            ring.simdPosition = SIMD3<Float>(sin(Float(i)) * 1.4, 1.4 + cos(Float(i)) * 0.35, -3.2 - Float(i) * 2.2)
            rootNode.addChildNode(ring)
            bodies.append(DynBody(node: ring, vel: .zero, kind: 5, radius: 0.45, gravity: 0))
        }
    }

    private func setupHorror() {
        let spotHolder = SCNNode()
        let light = SCNLight()
        light.type = .spot
        light.intensity = 2400
        light.spotInnerAngle = 14
        light.spotOuterAngle = 36
        light.color = UIColor(red: 1.0, green: 0.96, blue: 0.82, alpha: 1)
        spotHolder.light = light
        addExtra(spotHolder)
        flashlightSpot = spotHolder

        for i in 0..<4 {
            let ghost = SCNNode(geometry: SCNSphere(radius: 0.18))
            ghost.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.72, green: 0.10, blue: 0.20, alpha: 1)
            ghost.simdPosition = SIMD3<Float>(Float.random(in: -2.2...2.2), 1.5, -4.5 - Float(i))
            rootNode.addChildNode(ghost)
            bodies.append(DynBody(node: ghost, vel: .zero, kind: 3, radius: 0.20, gravity: 0))
        }
    }

    private func setupVoxels() {
        let palette: [UIColor] = [.systemCyan, .systemGreen, .systemOrange, .systemPurple]
        for ix in -2...2 {
            for iz in 0...2 {
                let b = SCNNode(geometry: SCNBox(width: 0.14, height: 0.14, length: 0.14, chamferRadius: 0.01))
                b.geometry?.firstMaterial?.diffuse.contents = palette[(ix + iz + 10) % palette.count]
                b.simdPosition = SIMD3<Float>(Float(ix) * 0.18, 1.25, -0.68 - Float(iz) * 0.18)
                rootNode.addChildNode(b)
                bodies.append(DynBody(node: b, vel: .zero, kind: 3, radius: 0.10, gravity: 0))
            }
        }
    }

    private func setupHandBox() {
        for i in 0..<6 {
            let b = SCNNode(geometry: i % 2 == 0 ? SCNSphere(radius: 0.10) : SCNBox(width: 0.17, height: 0.17, length: 0.17, chamferRadius: 0.02))
            b.geometry?.firstMaterial?.diffuse.contents = [UIColor.systemCyan, UIColor.systemPink, UIColor.systemYellow][i % 3]
            b.simdPosition = SIMD3<Float>(Float(i - 3) * 0.24 + 0.12, 1.38, -0.68)
            rootNode.addChildNode(b)
            bodies.append(DynBody(node: b, vel: .zero, kind: 4, radius: 0.11, gravity: 0))
        }
    }

    private func addExtra(_ node: SCNNode) {
        rootNode.addChildNode(node)
        extraNodes.append(node)
    }

    // MARK: - 60Hz Simulation Step
    func step(dt: Float, hands: [TrackedHandState], headTransform: simd_float4x4) {
        guard let gameId = activeId else { return }
        elapsed += dt

        // World positions of palms & index fingertips
        var worldPalms: [SIMD3<Float>?] = [nil, nil]
        var worldTips: [SIMD3<Float>?] = [nil, nil]
        var worldAimDirs: [SIMD3<Float>] = [SIMD3<Float>(0, 0, -1), SIMD3<Float>(0, 0, -1)]
        var worldVels: [SIMD3<Float>] = [.zero, .zero]

        for slot in 0..<2 where hands[slot].tracked {
            let p4 = headTransform * SIMD4<Float>(hands[slot].palmCenterHead.x, hands[slot].palmCenterHead.y, hands[slot].palmCenterHead.z, 1)
            let t4 = headTransform * SIMD4<Float>(hands[slot].laserOriginHead.x, hands[slot].laserOriginHead.y, hands[slot].laserOriginHead.z, 1)
            let d4 = headTransform * SIMD4<Float>(hands[slot].laserDirHead.x, hands[slot].laserDirHead.y, hands[slot].laserDirHead.z, 0)
            let pW = SIMD3<Float>(p4.x, p4.y, p4.z)
            worldPalms[slot] = pW
            worldTips[slot] = SIMD3<Float>(t4.x, t4.y, t4.z)
            worldAimDirs[slot] = simd_length(SIMD3<Float>(d4.x, d4.y, d4.z)) > 1e-4 ? simd_normalize(SIMD3<Float>(d4.x, d4.y, d4.z)) : SIMD3<Float>(0, 0, -1)
            if let prev = prevHandPos[slot], dt > 1e-4 {
                worldVels[slot] = (pW - prev) / dt
            }
            prevHandPos[slot] = pW
        }

        switch gameId {
        case "beatsaber":
            stepBeatSaber(dt: dt, palms: worldPalms, tips: worldTips)
        case "basket":
            stepBasket(dt: dt, hands: hands, palms: worldPalms, vels: worldVels)
        case "ninja":
            stepNinja(dt: dt, palms: worldPalms, tips: worldTips, vels: worldVels)
        case "shooter":
            stepShooter(dt: dt, hands: hands, tips: worldTips, dirs: worldAimDirs)
        case "airhockey":
            stepAirHockey(dt: dt, palms: worldPalms)
        case "gravity":
            stepGravity(dt: dt, hands: hands, tips: worldTips, dirs: worldAimDirs)
        case "fpvdrone":
            stepFpvDrone(dt: dt, hands: hands, palms: worldPalms)
        case "horror":
            stepHorror(dt: dt, palms: worldPalms, dirs: worldAimDirs, headTransform: headTransform)
        case "voxel":
            stepVoxels(hands: hands, tips: worldTips)
        default:
            stepHandBox(dt: dt, hands: hands, palms: worldPalms, vels: worldVels)
        }

        for slot in 0..<2 { wasPinched[slot] = hands[slot].tracked && hands[slot].pinched }
    }

    private func stepBeatSaber(dt: Float, palms: [SIMD3<Float>?], tips: [SIMD3<Float>?]) {
        spawnTimer -= dt
        let interval = Float(60.0 / tracks[trackIdx].bpm)
        if spawnTimer <= 0 {
            spawnTimer = interval
            let isRightCube = Bool.random()
            let box = SCNBox(width: 0.24, height: 0.24, length: 0.24, chamferRadius: 0.03)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = isRightCube ? UIColor(red: 0.14, green: 0.78, blue: 1.0, alpha: 1) : UIColor(red: 1.0, green: 0.20, blue: 0.28, alpha: 1)
            box.materials = [m]
            let n = SCNNode(geometry: box)
            let laneX: Float = isRightCube ? 0.34 : -0.34
            let laneY: Float = [1.18, 1.48, 1.72].randomElement()!
            n.simdPosition = SIMD3<Float>(laneX + Float.random(in: -0.08...0.08), laneY, -13.5)
            rootNode.addChildNode(n)
            bodies.append(DynBody(node: n, vel: SIMD3<Float>(0, 0, 5.4), kind: isRightCube ? 1 : 0, radius: 0.28, gravity: 0))
        }

        for i in stride(from: bodies.count - 1, through: 0, by: -1) {
            bodies[i].node.simdPosition += bodies[i].vel * dt
            let pos = bodies[i].node.simdPosition
            var sliced = false
            for slot in 0..<2 {
                guard let tip = tips[slot], let palm = palms[slot] else { continue }
                let bladeTip = palm + safeNorm(tip - palm, fallback: SIMD3<Float>(0, 1, 0)) * 0.75
                let mid = (palm + bladeTip) * 0.5
                if min(simd_distance(pos, mid), simd_distance(pos, bladeTip)) < bodies[i].radius {
                    if bodies[i].kind == slot {
                        score += 100 * combo
                        combo = min(16, combo + 1)
                        SynthAudioEngine.shared.playSaberCut(combo: combo)
                    } else {
                        combo = 1
                    }
                    onScoreChanged?(score, combo)
                    sliced = true
                    break
                }
            }
            if sliced || pos.z > 1.2 {
                if !sliced && pos.z > 1.2 { combo = 1; onScoreChanged?(score, combo) }
                bodies[i].node.removeFromParentNode()
                bodies.remove(at: i)
            }
        }
    }

    private func stepBasket(dt: Float, hands: [TrackedHandState], palms: [SIMD3<Float>?], vels: [SIMD3<Float>]) {
        guard !bodies.isEmpty else { spawnBasketball(); return }
        if let held = heldBallIdx, held < bodies.count {
            let slot = hands[1].tracked && hands[1].pinched ? 1 : (hands[0].tracked && hands[0].pinched ? 0 : -1)
            if slot >= 0, let p = palms[slot] {
                bodies[held].node.simdPosition = p
                bodies[held].vel = vels[slot] * 1.45 + SIMD3<Float>(0, 0.9, -1.6)
            } else {
                bodies[held].gravity = 9.0
                heldBallIdx = nil
            }
        } else {
            for slot in 0..<2 where hands[slot].tracked && hands[slot].pinched {
                if let p = palms[slot], simd_distance(p, bodies[0].node.simdPosition) < 0.35 {
                    heldBallIdx = 0
                    bodies[0].gravity = 0
                    break
                }
            }
            if heldBallIdx == nil && bodies[0].gravity > 0 {
                let oldY = bodies[0].node.simdPosition.y
                bodies[0].vel.y -= bodies[0].gravity * dt
                bodies[0].node.simdPosition += bodies[0].vel * dt
                let pos = bodies[0].node.simdPosition
                if oldY >= 2.30 && pos.y < 2.30 && hypot(pos.x, pos.z + 3.22) < 0.30 {
                    score += 2
                    combo += 1
                    SynthAudioEngine.shared.playBasketScore()
                    onScoreChanged?(score, combo)
                }
                if pos.y < 0.15 {
                    bodies[0].node.simdPosition.y = 0.15
                    bodies[0].vel.y = abs(bodies[0].vel.y) * 0.55
                }
                if simd_length(pos) > 8 || (pos.y <= 0.16 && abs(bodies[0].vel.y) < 0.25 && elapsed.truncatingRemainder(dividingBy: 3) < 0.05) {
                    bodies[0].node.simdPosition = SIMD3<Float>(0, 1.32, -0.58)
                    bodies[0].vel = .zero
                    bodies[0].gravity = 0
                }
            }
        }
    }

    private func stepNinja(dt: Float, palms: [SIMD3<Float>?], tips: [SIMD3<Float>?], vels: [SIMD3<Float>]) {
        spawnTimer -= dt
        if spawnTimer <= 0 {
            spawnTimer = 1.05
            let sph = SCNSphere(radius: 0.13)
            let cols: [UIColor] = [.systemRed, .systemOrange, .systemGreen, .systemYellow, .systemPurple]
            sph.firstMaterial?.diffuse.contents = cols.randomElement()!
            let n = SCNNode(geometry: sph)
            n.simdPosition = SIMD3<Float>(Float.random(in: -0.75...0.75), 0.75, Float.random(in: -1.15 ... -0.65))
            rootNode.addChildNode(n)
            bodies.append(DynBody(node: n, vel: SIMD3<Float>(Float.random(in: -0.35...0.35), Float.random(in: 2.3...3.1), 0), kind: 4, radius: 0.24, gravity: 3.4))
        }
        for i in stride(from: bodies.count - 1, through: 0, by: -1) {
            bodies[i].vel.y -= bodies[i].gravity * dt
            bodies[i].node.simdPosition += bodies[i].vel * dt
            let pos = bodies[i].node.simdPosition
            var hit = false
            for slot in 0..<2 {
                if let t = tips[slot], simd_distance(pos, t) < bodies[i].radius { hit = true; break }
                if let p = palms[slot], simd_distance(pos, p) < bodies[i].radius && simd_length(vels[slot]) > 0.25 { hit = true; break }
            }
            if hit {
                score += 10 * combo
                combo = min(12, combo + 1)
                SynthAudioEngine.shared.playSaberCut(combo: combo)
                onScoreChanged?(score, combo)
                bodies[i].node.removeFromParentNode()
                bodies.remove(at: i)
            } else if pos.y < 0.2 {
                combo = 1
                onScoreChanged?(score, combo)
                bodies[i].node.removeFromParentNode()
                bodies.remove(at: i)
            }
        }
    }

    private func stepShooter(dt: Float, hands: [TrackedHandState], tips: [SIMD3<Float>?], dirs: [SIMD3<Float>]) {
        for slot in 0..<2 where hands[slot].tracked && hands[slot].pinched && !wasPinched[slot] {
            guard let t = tips[slot] else { continue }
            let shot = SCNNode(geometry: SCNSphere(radius: 0.04))
            shot.geometry?.firstMaterial?.lightingModel = .constant
            shot.geometry?.firstMaterial?.diffuse.contents = UIColor.cyan
            shot.simdPosition = t
            rootNode.addChildNode(shot)
            bodies.append(DynBody(node: shot, vel: dirs[slot] * 14.0, kind: 2, radius: 0.06, gravity: 1.5))
            SynthAudioEngine.shared.playLaserShot()
        }

        for i in stride(from: bodies.count - 1, through: 0, by: -1) {
            if bodies[i].kind == 3 {
                bodies[i].node.simdPosition.x += sin(elapsed + Float(i)) * 1.2 * dt
            } else if bodies[i].kind == 2 {
                bodies[i].vel.y -= bodies[i].gravity * dt
                bodies[i].node.simdPosition += bodies[i].vel * dt
                let sp = bodies[i].node.simdPosition
                var hitTarget = false
                for tIdx in stride(from: bodies.count - 1, through: 0, by: -1) where bodies[tIdx].kind == 3 {
                    if simd_distance(sp, bodies[tIdx].node.simdPosition) < 0.34 {
                        score += 25
                        combo += 1
                        SynthAudioEngine.shared.playBasketScore()
                        onScoreChanged?(score, combo)
                        bodies[tIdx].node.simdPosition = SIMD3<Float>(Float.random(in: -1.8...1.8), Float.random(in: 1.2...2.4), Float.random(in: -5.2 ... -2.6))
                        hitTarget = true
                        break
                    }
                }
                if hitTarget || simd_length(sp) > 15 {
                    bodies[i].node.removeFromParentNode()
                    bodies.remove(at: i)
                }
            }
        }
    }

    private func stepAirHockey(dt: Float, palms: [SIMD3<Float>?]) {
        guard let puck = hockeyPuckNode, let pPaddle = playerPaddleNode, let aiPaddle = aiPaddleNode else { return }
        if let p = palms[1] ?? palms[0] {
            pPaddle.simdPosition.x = min(0.55, max(-0.55, p.x))
            pPaddle.simdPosition.z = min(-0.62, max(-1.55, p.z))
        }
        aiPaddle.simdPosition.x += (puck.simdPosition.x - aiPaddle.simdPosition.x) * min(1, dt * 4.5)
        aiPaddle.simdPosition.x = min(0.55, max(-0.55, aiPaddle.simdPosition.x))

        puck.simdPosition.x += hockeyPuckVel.x * dt
        puck.simdPosition.z += hockeyPuckVel.y * dt
        if abs(puck.simdPosition.x) > 0.60 {
            puck.simdPosition.x = (puck.simdPosition.x > 0 ? 0.60 : -0.60)
            hockeyPuckVel.x *= -1
            SynthAudioEngine.shared.playAirHockeyHit()
        }
        for pad in [pPaddle, aiPaddle] {
            let dx = puck.simdPosition.x - pad.simdPosition.x
            let dz = puck.simdPosition.z - pad.simdPosition.z
            let d = hypot(dx, dz)
            if d < 0.18 && d > 1e-4 {
                let speed = max(2.2, hypot(hockeyPuckVel.x, hockeyPuckVel.y))
                hockeyPuckVel = SIMD2<Float>((dx / d) * speed, (dz / d) * speed)
                SynthAudioEngine.shared.playAirHockeyHit()
            }
        }
        if puck.simdPosition.z < -2.75 {
            score += 1; combo += 1; SynthAudioEngine.shared.playBasketScore(); onScoreChanged?(score, combo)
            puck.simdPosition = SIMD3<Float>(0, 0.98, -1.65)
            hockeyPuckVel = SIMD2<Float>(Float.random(in: -1.1...1.1), 1.8)
        } else if puck.simdPosition.z > -0.52 {
            combo = 1; onScoreChanged?(score, combo)
            puck.simdPosition = SIMD3<Float>(0, 0.98, -1.65)
            hockeyPuckVel = SIMD2<Float>(Float.random(in: -1.1...1.1), -1.8)
        }
    }

    private func stepGravity(dt: Float, hands: [TrackedHandState], tips: [SIMD3<Float>?], dirs: [SIMD3<Float>]) {
        if let slot = [1, 0].first(where: { hands[$0].tracked && hands[$0].pinched && !wasPinched[$0] }), let t = tips[slot] {
            spawnPlanet(at: t + dirs[slot] * 0.4, vel: dirs[slot] * 1.4 + SIMD3<Float>(0.6, 0, 0))
            score += 5; onScoreChanged?(score, combo)
        }
        let starPos = SIMD3<Float>(0, 1.55, -2.8)
        for i in bodies.indices {
            let rVec = starPos - bodies[i].node.simdPosition
            let d2 = max(0.08, simd_length_squared(rVec))
            let acc = safeNorm(rVec, fallback: .zero) * (2.8 / d2)
            bodies[i].vel += acc * dt
            bodies[i].node.simdPosition += bodies[i].vel * dt
        }
    }

    private func stepFpvDrone(dt: Float, hands: [TrackedHandState], palms: [SIMD3<Float>?]) {
        guard let drone = droneNode else { return }
        if let p = palms[1] ?? palms[0] {
            drone.simdPosition = simd_mix(drone.simdPosition, SIMD3<Float>(p.x * 2.2, max(0.6, p.y), p.z - 1.1), SIMD3<Float>(repeating: min(1, dt * 6)))
        }
        for i in stride(from: bodies.count - 1, through: 0, by: -1) {
            bodies[i].node.simdPosition.z += 2.6 * dt
            if simd_distance(drone.simdPosition, bodies[i].node.simdPosition) < 0.50 {
                score += 50; combo += 1
                SynthAudioEngine.shared.playBasketScore()
                onScoreChanged?(score, combo)
                bodies[i].node.simdPosition = SIMD3<Float>(Float.random(in: -1.3...1.3), Float.random(in: 1.1...2.2), -10.5)
            } else if bodies[i].node.simdPosition.z > 0.5 {
                bodies[i].node.simdPosition.z = -10.5
            }
        }
    }

    private func stepHorror(dt: Float, palms: [SIMD3<Float>?], dirs: [SIMD3<Float>], headTransform: simd_float4x4) {
        if let spot = flashlightSpot {
            if let p = palms[1] ?? palms[0] {
                spot.simdPosition = p
                spot.simdOrientation = safeQuat(from: SIMD3<Float>(0, 0, -1), to: dirs[palms[1] != nil ? 1 : 0])
            } else {
                spot.simdTransform = headTransform
            }
        }
        let lightPos = flashlightSpot?.simdPosition ?? .zero
        let fwd = (flashlightSpot?.simdWorldFront) ?? SIMD3<Float>(0, 0, -1)
        for i in bodies.indices {
            let dirToPlayer = safeNorm(lightPos - bodies[i].node.simdPosition, fallback: SIMD3<Float>(0, 0, 1))
            bodies[i].node.simdPosition += dirToPlayer * (0.45 * dt)
            let rayDot = simd_dot(fwd, safeNorm(bodies[i].node.simdPosition - lightPos, fallback: SIMD3<Float>(0, 0, -1)))
            if rayDot > 0.94 && simd_distance(lightPos, bodies[i].node.simdPosition) < 4.5 {
                score += 15; onScoreChanged?(score, combo)
                SynthAudioEngine.shared.playLaserShot()
                bodies[i].node.simdPosition = SIMD3<Float>(Float.random(in: -2.4...2.4), Float.random(in: 1.1...2.2), Float.random(in: -6.5 ... -4.5))
            } else if simd_distance(lightPos, bodies[i].node.simdPosition) < 0.4 {
                combo = 1; onScoreChanged?(score, combo)
                bodies[i].node.simdPosition = SIMD3<Float>(Float.random(in: -2.4...2.4), 1.5, -5.5)
            }
        }
    }

    private func stepVoxels(hands: [TrackedHandState], tips: [SIMD3<Float>?]) {
        for slot in 0..<2 where hands[slot].tracked && hands[slot].pinched && !wasPinched[slot] {
            guard let t = tips[slot] else { continue }
            var removed = false
            for i in stride(from: bodies.count - 1, through: 0, by: -1) {
                if simd_distance(t, bodies[i].node.simdPosition) < 0.14 {
                    bodies[i].node.removeFromParentNode(); bodies.remove(at: i)
                    score += 5; SynthAudioEngine.shared.playUiClick(); onScoreChanged?(score, combo)
                    removed = true; break
                }
            }
            if !removed {
                let snapped = SIMD3<Float>(round(t.x / 0.16) * 0.16, round(t.y / 0.16) * 0.16, round(t.z / 0.16) * 0.16)
                let b = SCNNode(geometry: SCNBox(width: 0.14, height: 0.14, length: 0.14, chamferRadius: 0.01))
                b.geometry?.firstMaterial?.diffuse.contents = slot == 1 ? UIColor.systemCyan : UIColor.systemOrange
                b.simdPosition = snapped
                rootNode.addChildNode(b)
                bodies.append(DynBody(node: b, vel: .zero, kind: 3, radius: 0.10, gravity: 0))
                score += 5; SynthAudioEngine.shared.playUiClick(); onScoreChanged?(score, combo)
            }
        }
    }

    private func stepHandBox(dt: Float, hands: [TrackedHandState], palms: [SIMD3<Float>?], vels: [SIMD3<Float>]) {
        for i in bodies.indices {
            for slot in 0..<2 {
                guard let p = palms[slot] else { continue }
                let d = simd_distance(p, bodies[i].node.simdPosition)
                if d < 0.22 {
                    bodies[i].vel = vels[slot] * 1.2 + safeNorm(bodies[i].node.simdPosition - p, fallback: SIMD3<Float>(0, 1, 0)) * 1.2
                    score += 1; onScoreChanged?(score, combo)
                }
            }
            bodies[i].vel *= max(0, 1.0 - dt * 1.5)
            bodies[i].node.simdPosition += bodies[i].vel * dt
            if bodies[i].node.simdPosition.y < 0.5 || bodies[i].node.simdPosition.y > 2.4 { bodies[i].vel.y *= -0.8 }
            if abs(bodies[i].node.simdPosition.x) > 1.8 { bodies[i].vel.x *= -0.8 }
        }
    }
}
