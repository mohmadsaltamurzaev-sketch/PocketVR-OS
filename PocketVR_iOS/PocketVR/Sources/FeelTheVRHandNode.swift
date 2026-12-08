import Foundation
import SceneKit
import UIKit
import simd

/// Single seamless stitched manifold 3D knitted-fabric hand renderer matching FeelTheVR & Android `Capsule3DHandRenderer`.
/// Features curved sleeve cuff, sculpted palm + thenar pad, U-shaped inter-finger webs, Catmull-Rom spline fingers with dome tips,
/// procedural knitted wool micro-texture, and two-pass depth-prepass semi-transparency without internal triangle double-blending.
final class FeelTheVRHandNode: SCNNode {
    private let depthPrepassNode = SCNNode()
    private let gloveColorNode = SCNNode()
    private let laserBeamNode = SCNNode()
    private let laserDotNode = SCNNode()
    private let saberBladeNode = SCNNode()

    private let prepassMat: SCNMaterial
    private let colorMat: SCNMaterial
    private let laserMat: SCNMaterial

    private static let fingerMcpIdx = [5, 9, 13, 17]
    private static let fingerBaseMm: [Float] = [0.0098, 0.0101, 0.0093, 0.0082]
    private static let fingerTipMm: [Float]  = [0.0066, 0.0069, 0.0063, 0.0056]
    private static let thumbBaseMm: Float = 0.0124
    private static let thumbTipMm: Float  = 0.0080
    private static let ringVerts = 12
    private static let lowerRingVerts = 60
    private static let upperRingVerts = 48
    private static let splineRings = 10
    private static let domeRings = 3

    private static let sharedKnitTextures: (albedo: UIImage, normal: UIImage) = FeelTheVRHandNode.generateKnitTextures()

    var skinIndex: Int = 0 {
        didSet {
            if oldValue != skinIndex { applySkinAppearance(pinched: false) }
        }
    }
    var thicknessScale: Float = 1.0
    var saberModeColor: UIColor? {
        didSet {
            if let col = saberModeColor {
                saberBladeNode.isHidden = false
                saberBladeNode.geometry?.firstMaterial?.diffuse.contents = col
                saberBladeNode.geometry?.firstMaterial?.emission.contents = col
            } else {
                saberBladeNode.isHidden = true
            }
        }
    }

    private var posBuf: [SIMD3<Float>] = []
    private var normBuf: [SIMD3<Float>] = []
    private var uvBuf: [CGPoint] = []
    private var idxBuf: [Int32] = []

    override init() {
        let pm = SCNMaterial()
        pm.lightingModel = .constant
        pm.colorBufferWriteMask = []
        pm.writesToDepthBuffer = true
        pm.readsFromDepthBuffer = true
        pm.cullMode = .back
        // Pull depth prepass inward 0.12mm so the blended color pass strictly satisfies z < depthBuffer on all Metal GPUs.
        pm.shaderModifiers = [
            .geometry: "_geometry.position = vec4(_geometry.position.xyz - normalize(_geometry.normal + vec3(0.0, 0.0, 0.0001)) * 0.00012, 1.0);"
        ]
        self.prepassMat = pm

        let cm = SCNMaterial()
        cm.lightingModel = .physicallyBased
        cm.diffuse.contents = Self.sharedKnitTextures.albedo
        cm.diffuse.wrapS = .repeat
        cm.diffuse.wrapT = .repeat
        cm.normal.contents = Self.sharedKnitTextures.normal
        cm.normal.wrapS = .repeat
        cm.normal.wrapT = .repeat
        cm.normal.intensity = 0.42
        cm.roughness.contents = 0.90
        cm.metalness.contents = 0.03
        cm.writesToDepthBuffer = false
        cm.readsFromDepthBuffer = true
        cm.cullMode = .back
        cm.transparency = 0.89
        cm.blendMode = .alpha
        cm.shaderModifiers = [
            .surface: """
            float fresnel = pow(1.0 - max(dot(normalize(_surface.normal), normalize(_surface.view)), 0.0), 2.8);
            _surface.emission.rgb += vec3(0.045, 0.052, 0.065) * fresnel;
            """
        ]
        self.colorMat = cm

        let lm = SCNMaterial()
        lm.lightingModel = .constant
        lm.diffuse.contents = UIColor(red: 0.30, green: 0.72, blue: 0.96, alpha: 0.16)
        lm.writesToDepthBuffer = false
        self.laserMat = lm

        super.init()

        posBuf.reserveCapacity(1400)
        normBuf.reserveCapacity(1400)
        uvBuf.reserveCapacity(1400)
        idxBuf.reserveCapacity(7800)

        depthPrepassNode.renderingOrder = 90
        depthPrepassNode.categoryBitMask = 1 << 4
        gloveColorNode.renderingOrder = 91
        gloveColorNode.categoryBitMask = 1 << 4
        addChildNode(depthPrepassNode)
        addChildNode(gloveColorNode)

        let rayCyl = SCNCylinder(radius: 0.0016, height: 1.0)
        rayCyl.radialSegmentCount = 8
        rayCyl.materials = [lm]
        laserBeamNode.geometry = rayCyl
        laserBeamNode.categoryBitMask = 1 << 4
        laserBeamNode.renderingOrder = 95
        addChildNode(laserBeamNode)

        let dotSph = SCNSphere(radius: 0.009)
        dotSph.materials = [lm]
        laserDotNode.geometry = dotSph
        laserDotNode.categoryBitMask = 1 << 4
        laserDotNode.renderingOrder = 96
        addChildNode(laserDotNode)

        // Optional Beat Saber / blade attachment aligned to wrist->index
        let bladeGeo = SCNCylinder(radius: 0.016, height: 0.95)
        let bladeMat = SCNMaterial()
        bladeMat.lightingModel = .constant
        bladeGeo.materials = [bladeMat]
        saberBladeNode.geometry = bladeGeo
        saberBladeNode.isHidden = true
        addChildNode(saberBladeNode)

        applySkinAppearance(pinched: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(hand: TrackedHandState, headTransform: simd_float4x4, hitWorldPos: SIMD3<Float>?, overButton: Bool, showLaser: Bool) {
        isHidden = !hand.tracked
        guard hand.tracked else { return }

        var ptsWorld = [SIMD3<Float>](repeating: .zero, count: 21)
        for i in 0..<21 {
            let hp = hand.visualJointsHeadSpace[i]
            let wp = headTransform * SIMD4<Float>(hp.x, hp.y, hp.z, 1)
            ptsWorld[i] = SIMD3<Float>(wp.x, wp.y, wp.z)
        }

        if skinIndex != 0 {
            applySkinAppearance(pinched: hand.pinched)
        }

        if let built = buildSeamlessGloveGeometry(pts: ptsWorld) {
            depthPrepassNode.geometry = built.depthGeo
            gloveColorNode.geometry = built.colorGeo
        }

        if !saberBladeNode.isHidden {
            let palm = (ptsWorld[0] + ptsWorld[9]) * 0.5
            let fwd = ptsWorld[8] - ptsWorld[0]
            let dir = simd_length(fwd) > 1e-4 ? simd_normalize(fwd) : SIMD3<Float>(0, 0, -1)
            saberBladeNode.simdPosition = palm + dir * 0.48
            saberBladeNode.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: dir)
        }

        laserBeamNode.isHidden = !showLaser
        laserDotNode.isHidden = !(showLaser && hitWorldPos != nil)
        if showLaser {
            let orig4 = headTransform * SIMD4<Float>(hand.laserOriginHead.x, hand.laserOriginHead.y, hand.laserOriginHead.z, 1)
            let dir4 = headTransform * SIMD4<Float>(hand.laserDirHead.x, hand.laserDirHead.y, hand.laserDirHead.z, 0)
            let startW = SIMD3<Float>(orig4.x, orig4.y, orig4.z)
            let dirW = simd_normalize(SIMD3<Float>(dir4.x, dir4.y, dir4.z))
            let endW = hitWorldPos ?? (startW + dirW * 1.4)
            let span = endW - startW
            let dist = max(0.01, simd_length(span))
            laserBeamNode.simdPosition = (startW + endW) * 0.5
            let beamRadiusScale: Float = (hitWorldPos != nil) ? (hand.pinched ? 1.55 : (overButton ? 1.35 : 1.15)) : 0.72
            laserBeamNode.simdScale = SIMD3<Float>(beamRadiusScale, dist, beamRadiusScale)
            laserBeamNode.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: span / dist)

            if let hit = hitWorldPos {
                laserDotNode.simdPosition = hit
                laserMat.diffuse.contents = hand.pinched
                    ? UIColor(red: 0.15, green: 1.0, blue: 0.52, alpha: 0.96)
                    : (overButton
                        ? UIColor(red: 0.22, green: 0.92, blue: 1.0, alpha: 0.92)
                        : UIColor(red: 0.28, green: 0.78, blue: 1.0, alpha: 0.70))
            } else {
                laserMat.diffuse.contents = UIColor(red: 0.30, green: 0.72, blue: 0.96, alpha: 0.16)
            }
        }
    }

    private func applySkinAppearance(pinched: Bool) {
        switch skinIndex {
        case 1: // Neon
            colorMat.diffuse.contents = UIColor(red: 0.06, green: 0.68, blue: 0.98, alpha: 1.0)
            colorMat.normal.intensity = 0.1
            colorMat.transparency = pinched ? 0.96 : 0.90
            colorMat.shaderModifiers = [
                .surface: "_surface.emission.rgb += vec3(0.08, 0.32, 0.48);"
            ]
        case 2: // Cyber
            colorMat.diffuse.contents = UIColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 1.0)
            colorMat.normal.intensity = 0.2
            colorMat.transparency = 0.95
            colorMat.shaderModifiers = [
                .surface: "float fr = pow(1.0 - max(dot(normalize(_surface.normal), normalize(_surface.view)), 0.0), 2.5); _surface.emission.rgb += vec3(0.10, 0.75, 0.95) * fr;"
            ]
        case 3: // Gold
            colorMat.diffuse.contents = UIColor(red: 0.84, green: 0.62, blue: 0.20, alpha: 1.0)
            colorMat.roughness.contents = 0.28
            colorMat.metalness.contents = 0.75
            colorMat.transparency = 1.0
            colorMat.shaderModifiers = nil
        case 4: // Glass
            colorMat.diffuse.contents = UIColor(red: 0.10, green: 0.48, blue: 0.82, alpha: 1.0)
            colorMat.roughness.contents = 0.15
            colorMat.transparency = 0.62
            colorMat.shaderModifiers = [
                .surface: "float fr = pow(1.0 - max(dot(normalize(_surface.normal), normalize(_surface.view)), 0.0), 2.2); _surface.emission.rgb += vec3(0.35, 0.82, 1.0) * fr;"
            ]
        case 5: // Pearl
            colorMat.diffuse.contents = UIColor(red: 0.90, green: 0.92, blue: 0.95, alpha: 1.0)
            colorMat.roughness.contents = 0.35
            colorMat.metalness.contents = 0.08
            colorMat.transparency = 0.94
            colorMat.shaderModifiers = nil
        default: // 0: FeelTheVR Knitted Charcoal Glove
            colorMat.diffuse.contents = Self.sharedKnitTextures.albedo
            colorMat.normal.contents = Self.sharedKnitTextures.normal
            colorMat.normal.intensity = 0.42
            colorMat.roughness.contents = 0.90
            colorMat.metalness.contents = 0.03
            colorMat.transparency = 0.89
            colorMat.shaderModifiers = [
                .surface: "float fr = pow(1.0 - max(dot(normalize(_surface.normal), normalize(_surface.view)), 0.0), 2.8); _surface.emission.rgb += vec3(0.045, 0.052, 0.065) * fr;"
            ]
        }
        depthPrepassNode.isHidden = (colorMat.transparency >= 0.99)
    }

    // MARK: - Stitched Manifold Anatomical Mesh Builder (1:1 port of Capsule3DHandRenderer.java)
    private func buildSeamlessGloveGeometry(pts p: [SIMD3<Float>]) -> (depthGeo: SCNGeometry, colorGeo: SCNGeometry)? {
        posBuf.removeAll(keepingCapacity: true)
        normBuf.removeAll(keepingCapacity: true)
        uvBuf.removeAll(keepingCapacity: true)
        idxBuf.removeAll(keepingCapacity: true)

        let w = p[0]
        let kAvg = (p[5] + p[9] + p[13] + p[17]) * 0.25
        let fwdRaw = kAvg - w
        let palmLen = simd_length(fwdRaw)
        guard palmLen > 0.025 else { return nil }
        let F = fwdRaw / palmLen

        var latRaw = p[17] - p[5]
        latRaw -= F * simd_dot(latRaw, F)
        let knuckleSpan = simd_length(latRaw)
        guard knuckleSpan > 0.020 else { return nil }
        let L = latRaw / knuckleSpan

        let nRaw = simd_cross(L, F)
        let nLen = simd_length(nRaw)
        guard nLen > 1e-4 else { return nil }
        let V = nRaw / nLen

        let sScale = min(1.45, max(0.55, palmLen / 0.088))
        let tScale = min(1.8, max(0.35, thicknessScale))
        let palmThick = 0.0135 * sScale * tScale

        var fRoots = Array(repeating: SIMD3<Float>.zero, count: 4)
        var fDirs = Array(repeating: F, count: 4)
        var fBaseRad = Array(repeating: Float(0), count: 4)
        for f in 0..<4 {
            let mcp = p[Self.fingerMcpIdx[f]]
            let pip = p[Self.fingerMcpIdx[f] + 1]
            fRoots[f] = simd_mix(mcp, pip, SIMD3<Float>(repeating: 0.14))
            let d = pip - mcp
            fDirs[f] = simd_length(d) > 1e-4 ? simd_normalize(d) : F
            fBaseRad[f] = Self.fingerBaseMm[f] * sScale * tScale
        }

        for f in 0..<3 {
            let gap = simd_distance(fRoots[f], fRoots[f + 1])
            let maxSum = gap * 0.84
            let curSum = fBaseRad[f] + fBaseRad[f + 1]
            if curSum > maxSum && curSum > 1e-4 {
                let k = maxSum / curSum
                fBaseRad[f] *= k
                fBaseRad[f + 1] *= k
            }
        }

        func addVert(_ pt: SIMD3<Float>, _ u: Float, _ v: Float) -> Int {
            let idx = posBuf.count
            posBuf.append(pt)
            uvBuf.append(CGPoint(x: CGFloat(u), y: CGFloat(v)))
            return idx
        }
        func addTri(_ a: Int, _ b: Int, _ c: Int) {
            idxBuf.append(Int32(a)); idxBuf.append(Int32(b)); idxBuf.append(Int32(c))
        }
        func addQuad(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
            addTri(a, b, c); addTri(a, c, d)
        }

        var fingerRootRings = Array(repeating: Array(repeating: 0, count: Self.ringVerts), count: 4)
        for f in 0..<4 {
            let d = fDirs[f]
            let e1Raw = L - d * simd_dot(L, d)
            let e1 = simd_length(e1Raw) > 1e-4 ? simd_normalize(e1Raw) : L
            let e2 = simd_normalize(simd_cross(e1, d))
            let rx = fBaseRad[f] * 1.03
            let rz = fBaseRad[f] * 0.96
            let c = fRoots[f]
            for k in 0..<Self.ringVerts {
                let ang = Float(k) * (2.0 * .pi / Float(Self.ringVerts))
                let ca = -cos(ang), sa = sin(ang)
                let pt = c + e1 * (rx * ca) + e2 * (rz * sa)
                let uRing: Float = (k <= 6) ? (Float(k) / 6.0) : (Float(Self.ringVerts - k) / 6.0)
                fingerRootRings[f][k] = addVert(pt, uRing * 2.0, 3.0)
            }
        }

        var upperRings = Array(repeating: Array(repeating: 0, count: Self.upperRingVerts), count: 4)
        upperRings[3][0] = fingerRootRings[0][0]
        for k in 1...5 { upperRings[3][k] = fingerRootRings[0][k] }
        for k in 1...5 { upperRings[3][6 + k] = fingerRootRings[1][k] }
        for k in 1...5 { upperRings[3][12 + k] = fingerRootRings[2][k] }
        for k in 1...5 { upperRings[3][18 + k] = fingerRootRings[3][k] }
        upperRings[3][24] = fingerRootRings[3][6]
        for k in 0..<5 { upperRings[3][25 + k] = fingerRootRings[3][7 + k] }
        for k in 0..<5 { upperRings[3][31 + k] = fingerRootRings[2][7 + k] }
        for k in 0..<5 { upperRings[3][37 + k] = fingerRootRings[1][7 + k] }
        for k in 0..<5 { upperRings[3][43 + k] = fingerRootRings[0][7 + k] }

        var wmVerts = [0, 0, 0]
        for wIdx in 0..<3 {
            let fA = wIdx, fB = wIdx + 1
            let webDip = -0.0062 * sScale
            let pD = (posBuf[fingerRootRings[fA][5]] + posBuf[fingerRootRings[fB][1]]) * 0.5 + F * (webDip * 0.65)
            let pP = (posBuf[fingerRootRings[fA][7]] + posBuf[fingerRootRings[fB][11]]) * 0.5 + F * (webDip * 0.65)
            let dCol = 6 + wIdx * 6
            let pCol = Self.upperRingVerts - dCol
            upperRings[3][dCol] = addVert(pD, Float(dCol) * 0.125, 2.85)
            upperRings[3][pCol] = addVert(pP, Float(dCol) * 0.125, 2.85)
            let pM = (posBuf[fingerRootRings[fA][6]] + posBuf[fingerRootRings[fB][0]]) * 0.5 + F * webDip
            wmVerts[wIdx] = addVert(pM, Float(dCol) * 0.125, 2.75)
        }

        // Thumb anchor near purlicue
        var tRoot = simd_mix(p[1], p[2], SIMD3<Float>(repeating: 0.36))
        let tDirRaw = p[2] - p[1]
        let tDir = simd_length(tDirRaw) > 1e-4 ? simd_normalize(tDirRaw) : simd_normalize(F - L * 0.6)
        let te1Raw = L - tDir * simd_dot(L, tDir)
        let te1 = simd_length(te1Raw) > 1e-4 ? simd_normalize(te1Raw) : V
        let te2 = simd_normalize(simd_cross(te1, tDir))

        let radMid = w + (fRoots[0] - w) * 0.42 - L * (fBaseRad[0] * 0.60)
        let ulnMid = w + (fRoots[3] - w) * 0.42 + L * (fBaseRad[3] * 0.90)

        var upperCenter = Array(repeating: SIMD3<Float>.zero, count: 25)
        for u in 0...24 {
            upperCenter[u] = simd_mix(radMid, ulnMid, SIMD3<Float>(repeating: Float(u) / 24.0))
        }

        for r in 0..<3 {
            let tRow: Float = (r == 0) ? 0.0 : (r == 1 ? 0.38 : 0.72)
            let rowU = 1.4 + Float(r) * 0.55
            let latRound = 0.25 * (1.0 - tRow)
            let kSmooth = tRow * tRow * (3.0 - 2.0 * tRow)

            for u in 0..<Self.upperRingVerts {
                let topP = posBuf[upperRings[3][u]]
                let sideIdx = (u <= 24) ? u : (Self.upperRingVerts - u)
                let baseR = upperCenter[sideIdx]
                let thickSign: Float = (u == 0 || u == 24) ? 0.0 : ((u < 24) ? 1.0 : -1.0)
                let sideSpan = sin((Float(sideIdx) / 24.0) * .pi)
                let th = palmThick * (0.42 + 0.66 * sideSpan)
                let latFlare: Float = (u == 0) ? (-0.0045 * sScale) : (u == 24 ? (0.0045 * sScale) : 0.0)
                let bx = baseR + V * (thickSign * th) + L * latFlare
                let pt = simd_mix(bx, topP, SIMD3<Float>(repeating: kSmooth)) - V * (thickSign * palmThick * 0.06 * latRound)
                upperRings[r][u] = addVert(pt, Float(sideIdx) * 0.125, rowU)
            }
        }

        let thumbSep = simd_distance(tRoot, radMid)
        let minThumbSep = 0.022 * sScale
        if thumbSep < minThumbSep && thumbSep > 1e-4 {
            tRoot += (tRoot - radMid) * ((minThumbSep - thumbSep) / thumbSep)
        }

        var thumbRootRing = Array(repeating: 0, count: Self.ringVerts)
        let thumbRx = Self.thumbBaseMm * sScale * tScale * 1.12
        let thumbRz = Self.thumbBaseMm * sScale * tScale * 0.96
        for k in 0..<Self.ringVerts {
            let ang = Float(k) * (2.0 * .pi / Float(Self.ringVerts))
            let pt = tRoot + te1 * (thumbRx * (-cos(ang))) + te2 * (thumbRz * sin(ang))
            let uRing: Float = (k <= 6) ? (Float(k) / 6.0) : (Float(Self.ringVerts - k) / 6.0)
            thumbRootRing[k] = addVert(pt, uRing * 2.0, 1.4)
        }

        let uRadV = upperRings[0][0], uDorsV = upperRings[0][1], uPalmV = upperRings[0][47]
        let t5V = thumbRootRing[5], t6V = thumbRootRing[6], t7V = thumbRootRing[7]
        let pDip = -0.0075 * sScale
        let wtD = addVert((posBuf[t5V] + posBuf[uDorsV]) * 0.5 + F * (pDip * 0.55), 0.0, 1.32)
        let wtP = addVert((posBuf[t7V] + posBuf[uPalmV]) * 0.5 + F * (pDip * 0.55), 0.0, 1.32)
        let wtM = addVert((posBuf[t6V] + posBuf[uRadV]) * 0.5 + F * pDip, 0.0, 1.25)

        var lowerRings = Array(repeating: Array(repeating: 0, count: Self.lowerRingVerts), count: 3)
        lowerRings[2][0] = wtP
        for i in 0..<5 { lowerRings[2][1 + i] = thumbRootRing[7 + i] }
        lowerRings[2][6] = thumbRootRing[0]
        for i in 0..<5 { lowerRings[2][7 + i] = thumbRootRing[1 + i] }
        lowerRings[2][12] = wtD
        for u in 1..<Self.upperRingVerts { lowerRings[2][12 + u] = upperRings[0][u] }

        let palmMid = (radMid + ulnMid) * 0.5 + L * (0.002 * sScale)
        let wristC = w + (palmMid - w) * 0.08
        let cuffC = wristC - F * (0.036 * sScale)
        let wristRx = min(0.042 * sScale, max(0.029 * sScale, knuckleSpan * 0.49))
        let wristRz = 0.0145 * sScale * tScale
        let cuffRx = wristRx * 0.96
        let cuffRz = wristRz * 0.94
        let r2C = tRoot * 0.35 + palmMid * 0.65

        var cuffLipRing = Array(repeating: 0, count: Self.lowerRingVerts)
        for i in 0..<Self.lowerRingVerts {
            let p2 = posBuf[lowerRings[2][i]]
            let d = p2 - r2C
            let phi = atan2(simd_dot(d, V), simd_dot(d, L))
            let cp = cos(phi), sp = sin(phi)

            let wEll = wristC + L * (wristRx * cp) + V * (wristRz * sp)
            lowerRings[1][i] = addVert(simd_mix(wEll, p2, SIMD3<Float>(repeating: 0.24)), Float(i) * 0.125, 0.72)

            let hemWave = cos(2.0 * phi) * 0.0038 * sScale
            let cEll = cuffC + L * (cuffRx * cp) + V * (cuffRz * sp) + F * hemWave
            lowerRings[0][i] = addVert(cEll, Float(i) * 0.125, 0.0)

            let lipPt = cuffC + L * (cuffRx * 0.86 * cp) + V * (cuffRz * 0.84 * sp) + F * (hemWave + 0.002 * sScale)
            cuffLipRing[i] = addVert(lipPt, Float(i) * 0.125, -0.05)
        }
        let cuffCenterV = addVert(cuffC + F * (0.004 * sScale), 0.0, -0.1)

        // Stitch wrist cuff, palm rings, and U-saddles
        for i in 0..<Self.lowerRingVerts {
            let j = (i + 1) % Self.lowerRingVerts
            addTri(cuffCenterV, cuffLipRing[j], cuffLipRing[i])
            addQuad(cuffLipRing[i], cuffLipRing[j], lowerRings[0][j], lowerRings[0][i])
        }
        for r in 0..<2 {
            for i in 0..<Self.lowerRingVerts {
                let j = (i + 1) % Self.lowerRingVerts
                addQuad(lowerRings[r][i], lowerRings[r][j], lowerRings[r + 1][j], lowerRings[r + 1][i])
            }
        }
        for r in 0..<3 {
            for u in 0..<Self.upperRingVerts {
                let v = (u + 1) % Self.upperRingVerts
                addQuad(upperRings[r][u], upperRings[r][v], upperRings[r + 1][v], upperRings[r + 1][u])
            }
        }

        addQuad(t6V, t5V, wtD, wtM)
        addQuad(wtM, wtD, uDorsV, uRadV)
        addQuad(t7V, t6V, wtM, wtP)
        addQuad(wtP, wtM, uRadV, uPalmV)

        for wIdx in 0..<3 {
            let fA = wIdx, fB = wIdx + 1, wm = wmVerts[wIdx]
            let dCol = 6 + wIdx * 6
            let pCol = Self.upperRingVerts - dCol
            let wd = upperRings[3][dCol], wp = upperRings[3][pCol]
            addQuad(fingerRootRings[fA][6], fingerRootRings[fA][5], wd, wm)
            addQuad(wm, wd, fingerRootRings[fB][1], fingerRootRings[fB][0])
            addQuad(fingerRootRings[fA][7], fingerRootRings[fA][6], wm, wp)
            addQuad(wp, wm, fingerRootRings[fB][0], fingerRootRings[fB][11])
        }

        func evalCatmull(_ ctrl: [SIMD3<Float>], _ uNorm: Float) -> SIMD3<Float> {
            let n = ctrl.count
            let scaled = min(1, max(0, uNorm)) * Float(n - 1)
            let seg = min(Int(scaled), n - 2)
            let t = scaled - Float(seg)
            let p0 = ctrl[max(0, seg - 1)], p1 = ctrl[seg], p2 = ctrl[seg + 1], p3 = ctrl[min(n - 1, seg + 2)]
            let t2 = t * t, t3 = t2 * t
            let a = Float(2) * p1
            let b = (-p0 + p2) * t
            let c = (Float(2) * p0 - Float(5) * p1 + Float(4) * p2 - p3) * t2
            let d = (-p0 + Float(3) * p1 - Float(3) * p2 + p3) * t3
            return Float(0.5) * (a + b + c + d)
        }

        func loftDigit(rootRing: [Int], ctrl: [SIMD3<Float>], baseRad: Float, tipRad: Float, initE1: SIMD3<Float>, baseU: Float) {
            var prevRing = rootRing
            var totalLen: Float = 0
            for i in 0..<(ctrl.count - 1) { totalLen += simd_distance(ctrl[i], ctrl[i + 1]) }
            totalLen = max(totalLen, tipRad * 1.4)
            let maxBodyS = max(Float(0.45), 1.0 - (tipRad * 0.78) / totalLen)

            var e1 = initE1
            var rowU = baseU
            var prevPt = ctrl[0]
            var curPt = ctrl[0]
            var curT = SIMD3<Float>(0, 1, 0)

            for step in 1...Self.splineRings {
                let tNorm = Float(step) / Float(Self.splineRings)
                curPt = evalCatmull(ctrl, tNorm * maxBodyS)
                let delta = curPt - prevPt
                let dLen = simd_length(delta)
                if dLen > 1e-4 {
                    curT = delta / dLen
                    rowU += dLen * 110.0 / (2.0 * .pi)
                } else if simd_distance(ctrl.last!, ctrl[0]) > 1e-4 {
                    curT = simd_normalize(ctrl.last! - ctrl[0])
                }
                prevPt = curPt

                let ne1 = e1 - curT * simd_dot(e1, curT)
                if simd_length(ne1) > 1e-4 { e1 = simd_normalize(ne1) }
                let e2 = simd_normalize(simd_cross(e1, curT))

                let taper = baseRad + (tipRad - baseRad) * pow(tNorm, 0.82)
                let rx = taper, rz = taper * 0.93
                var curRing = Array(repeating: 0, count: Self.ringVerts)
                for k in 0..<Self.ringVerts {
                    let ang = Float(k) * (2.0 * .pi / Float(Self.ringVerts))
                    let pt = curPt + e1 * (rx * (-cos(ang))) + e2 * (rz * sin(ang))
                    let uRing: Float = (k <= 6) ? (Float(k) / 6.0) : (Float(Self.ringVerts - k) / 6.0)
                    curRing[k] = addVert(pt, uRing * 2.0, rowU)
                }
                for k in 0..<Self.ringVerts {
                    let kn = (k + 1) % Self.ringVerts
                    addQuad(prevRing[k], prevRing[kn], curRing[kn], curRing[k])
                }
                prevRing = curRing
            }

            let tipGap = ctrl.last! - curPt
            let capDist = simd_length(tipGap)
            if capDist > 1e-4 { curT = tipGap / capDist }
            let domeLen = max(tipRad * 0.85, capDist)
            let e2 = simd_normalize(simd_cross(e1, curT))

            for d in 1...Self.domeRings {
                let phi = Float(d) * (.pi * 0.5 / (Float(Self.domeRings) + 0.65))
                let rMul = cos(phi)
                let dc = curPt + curT * (sin(phi) * domeLen)
                rowU += (domeLen * 0.25) * 110.0 / (2.0 * .pi)
                var curRing = Array(repeating: 0, count: Self.ringVerts)
                for k in 0..<Self.ringVerts {
                    let ang = Float(k) * (2.0 * .pi / Float(Self.ringVerts))
                    let pt = dc + e1 * (tipRad * rMul * (-cos(ang))) + e2 * (tipRad * 0.93 * rMul * sin(ang))
                    let uRing: Float = (k <= 6) ? (Float(k) / 6.0) : (Float(Self.ringVerts - k) / 6.0)
                    curRing[k] = addVert(pt, uRing * 2.0, rowU)
                }
                for k in 0..<Self.ringVerts {
                    let kn = (k + 1) % Self.ringVerts
                    addQuad(prevRing[k], prevRing[kn], curRing[kn], curRing[k])
                }
                prevRing = curRing
            }
            let apexV = addVert(curPt + curT * domeLen, 1.0, rowU + 0.35)
            for k in 0..<Self.ringVerts {
                addTri(prevRing[k], prevRing[(k + 1) % Self.ringVerts], apexV)
            }
        }

        loftDigit(rootRing: thumbRootRing, ctrl: [tRoot, p[2], p[3], p[4]], baseRad: Self.thumbBaseMm * sScale * tScale * 1.04, tipRad: Self.thumbTipMm * sScale * tScale, initE1: te1, baseU: 1.4)
        for f in 0..<4 {
            let d = fDirs[f]
            let e1Raw = L - d * simd_dot(L, d)
            let e1 = simd_length(e1Raw) > 1e-4 ? simd_normalize(e1Raw) : L
            let pipIdx = Self.fingerMcpIdx[f] + 1
            loftDigit(rootRing: fingerRootRings[f], ctrl: [fRoots[f], p[pipIdx], p[pipIdx + 1], p[pipIdx + 2]], baseRad: fBaseRad[f], tipRad: Self.fingerTipMm[f] * sScale * tScale, initE1: e1, baseU: 3.0)
        }

        // Compute edge-averaged smooth vertex normals
        normBuf = Array(repeating: .zero, count: posBuf.count)
        for i in stride(from: 0, to: idxBuf.count, by: 3) {
            let i0 = Int(idxBuf[i]), i1 = Int(idxBuf[i + 1]), i2 = Int(idxBuf[i + 2])
            let fn = simd_cross(posBuf[i1] - posBuf[i0], posBuf[i2] - posBuf[i0])
            normBuf[i0] += fn; normBuf[i1] += fn; normBuf[i2] += fn
        }
        for v in normBuf.indices {
            let nl = simd_length(normBuf[v])
            normBuf[v] = nl > 1e-6 ? (normBuf[v] / nl) : SIMD3<Float>(0, 0, 1)
        }

        let vSrc = SCNGeometrySource(vertices: posBuf.map { SCNVector3($0.x, $0.y, $0.z) })
        let nSrc = SCNGeometrySource(normals: normBuf.map { SCNVector3($0.x, $0.y, $0.z) })
        let tSrc = SCNGeometrySource(textureCoordinates: uvBuf)
        let elem = SCNGeometryElement(indices: idxBuf, primitiveType: .triangles)

        let depthGeo = SCNGeometry(sources: [vSrc, nSrc], elements: [elem])
        depthGeo.materials = [prepassMat]
        let colorGeo = SCNGeometry(sources: [vSrc, nSrc, tSrc], elements: [elem])
        colorGeo.materials = [colorMat]
        return (depthGeo, colorGeo)
    }

    // Generates a seamless 256x256 tileable charcoal wool knit albedo & normal map matching FeelTheVR screenshot.
    private static func generateKnitTextures() -> (albedo: UIImage, normal: UIImage) {
        let size = 256
        var albBytes = [UInt8](repeating: 0, count: size * size * 4)
        var nrmBytes = [UInt8](repeating: 0, count: size * size * 4)
        var heights = [Float](repeating: 0, count: size * size)

        let twoPi: Float = 2.0 * .pi
        for y in 0..<size {
            let v = (Float(y) / Float(size)) * 16.0 * twoPi
            for x in 0..<size {
                let u = (Float(x) / Float(size)) * 16.0 * twoPi
                let stitch = 0.5 + 0.5 * sin(v + 0.85 * sin(u))
                let rib = 0.5 + 0.5 * cos(u * 2.0)
                let h = stitch * 0.66 + rib * 0.34
                heights[y * size + x] = h

                let k: Float = 0.88 + 0.16 * h
                let idx = (y * size + x) * 4
                albBytes[idx]     = UInt8(min(255, max(0, Int(0.190 * 255.0 * k))))
                albBytes[idx + 1] = UInt8(min(255, max(0, Int(0.200 * 255.0 * k))))
                albBytes[idx + 2] = UInt8(min(255, max(0, Int(0.220 * 255.0 * k))))
                albBytes[idx + 3] = 255
            }
        }

        for y in 0..<size {
            let ym = (y - 1 + size) & 255
            let yp = (y + 1) & 255
            for x in 0..<size {
                let xm = (x - 1 + size) & 255
                let xp = (x + 1) & 255
                let gx = (heights[y * size + xp] - heights[y * size + xm]) * 1.4
                let gy = (heights[yp * size + x] - heights[ym * size + x]) * 1.4
                let n = simd_normalize(SIMD3<Float>(-gx, -gy, 1.0))
                let idx = (y * size + x) * 4
                nrmBytes[idx]     = UInt8(min(255, max(0, Int((n.x * 0.5 + 0.5) * 255.0))))
                nrmBytes[idx + 1] = UInt8(min(255, max(0, Int((n.y * 0.5 + 0.5) * 255.0))))
                nrmBytes[idx + 2] = UInt8(min(255, max(0, Int((n.z * 0.5 + 0.5) * 255.0))))
                nrmBytes[idx + 3] = 255
            }
        }

        func makeImg(_ bytes: [UInt8]) -> UIImage {
            let cf = Data(bytes) as CFData
            let provider = CGDataProvider(data: cf)!
            let cg = CGImage(
                width: size, height: size,
                bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
            )!
            return UIImage(cgImage: cg)
        }
        return (makeImg(albBytes), makeImg(nrmBytes))
    }
}
