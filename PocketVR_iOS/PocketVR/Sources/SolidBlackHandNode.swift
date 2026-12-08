import Foundation
import SceneKit
import UIKit
import simd

/// Solid jet-black 3D volumetric hand renderer + crisp aiming laser ray for SceneKit.
final class SolidBlackHandNode: SCNNode {
    var saberModeColor: UIColor?

    private let palmNode = SCNNode()
    private var boneNodes: [SCNNode] = []
    private var jointNodes: [SCNNode] = []
    private let laserBeamNode = SCNNode()
    private let laserDotNode = SCNNode()
    private let saberBladeNode = SCNNode()

    private let blackMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: 0.025, green: 0.028, blue: 0.036, alpha: 1.0)
        m.roughness.contents = 0.58
        m.metalness.contents = 0.08
        m.emission.contents = UIColor(red: 0.02, green: 0.025, blue: 0.035, alpha: 1.0)
        m.shaderModifiers = [
            .surface: """
            float fresnel = pow(1.0 - max(dot(normalize(_surface.normal), normalize(_surface.view)), 0.0), 2.8);
            _surface.emission.rgb += vec3(0.18, 0.22, 0.28) * fresnel;
            """
        ]
        return m
    }()

    private let pinchTipMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 0.12, green: 0.94, blue: 0.55, alpha: 1.0)
        return m
    }()

    private let laserMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 0.18, green: 0.90, blue: 1.0, alpha: 0.88)
        m.writesToDepthBuffer = false
        return m
    }()

    private let fingerChains: [(Int, Int)] = [
        (1,2),(2,3),(3,4),
        (5,6),(6,7),(7,8),
        (9,10),(10,11),(11,12),
        (13,14),(14,15),(15,16),
        (17,18),(18,19),(19,20)
    ]

    private let jointRadii: [Float] = [
        0.0200,
        0.0155, 0.0126, 0.0108, 0.0094,
        0.0124, 0.0102, 0.0088, 0.0076,
        0.0126, 0.0104, 0.0090, 0.0078,
        0.0118, 0.0098, 0.0084, 0.0074,
        0.0108, 0.0090, 0.0078, 0.0068
    ]

    override init() {
        super.init()
        categoryBitMask = 1 << 4
        palmNode.categoryBitMask = 1 << 4
        addChildNode(palmNode)

        for (ia, ib) in fingerChains {
            let r = CGFloat(0.5 * (jointRadii[ia] + jointRadii[ib]) * 0.94)
            let cyl = SCNCylinder(radius: r, height: 1.0)
            cyl.radialSegmentCount = 14
            cyl.materials = [blackMaterial]
            let n = SCNNode(geometry: cyl)
            n.categoryBitMask = 1 << 4
            boneNodes.append(n)
            addChildNode(n)
        }

        for k in 0..<21 {
            let sph = SCNSphere(radius: CGFloat(jointRadii[k]))
            sph.segmentCount = 12
            sph.materials = [blackMaterial]
            let n = SCNNode(geometry: sph)
            n.categoryBitMask = 1 << 4
            n.isHidden = (k == 0)
            jointNodes.append(n)
            addChildNode(n)
        }

        let rayCyl = SCNCylinder(radius: 0.0022, height: 1.0)
        rayCyl.radialSegmentCount = 8
        rayCyl.materials = [laserMaterial]
        laserBeamNode.geometry = rayCyl
        laserBeamNode.categoryBitMask = 1 << 4
        addChildNode(laserBeamNode)

        let dotSph = SCNSphere(radius: 0.011)
        dotSph.materials = [laserMaterial]
        laserDotNode.geometry = dotSph
        laserDotNode.categoryBitMask = 1 << 4
        addChildNode(laserDotNode)

        let bladeCyl = SCNCylinder(radius: 0.016, height: 0.95)
        bladeCyl.radialSegmentCount = 12
        let bladeMat = SCNMaterial()
        bladeMat.lightingModel = .constant
        bladeMat.diffuse.contents = UIColor.cyan
        bladeMat.emission.contents = UIColor.cyan
        bladeCyl.materials = [bladeMat]
        saberBladeNode.geometry = bladeCyl
        saberBladeNode.categoryBitMask = 1 << 4
        saberBladeNode.isHidden = true
        addChildNode(saberBladeNode)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(hand: TrackedHandState, headTransform: simd_float4x4, hitWorldPos: SIMD3<Float>?, overButton: Bool, showLaser: Bool) {
        isHidden = !hand.tracked
        guard hand.tracked else { return }

        // Transform hand points from head space -> world space
        var ptsWorld = [SIMD3<Float>](repeating: .zero, count: 21)
        for i in 0..<21 {
            let hp = hand.jointsHeadSpace[i]
            let wp = headTransform * SIMD4<Float>(hp.x, hp.y, hp.z, 1)
            ptsWorld[i] = SIMD3<Float>(wp.x, wp.y, wp.z)
        }

        palmNode.geometry = buildSolidPalmGeometry(p: ptsWorld)

        for (idx, (ia, ib)) in fingerChains.enumerated() {
            let a = ptsWorld[ia], b = ptsWorld[ib]
            let d = b - a
            let len = simd_length(d)
            let node = boneNodes[idx]
            guard len > 1e-4 else {
                node.isHidden = true
                continue
            }
            node.isHidden = false
            node.simdPosition = (a + b) * 0.5
            node.simdScale = SIMD3<Float>(1, len, 1)
            node.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(d))
        }

        for k in 1..<21 {
            let n = jointNodes[k]
            n.simdPosition = ptsWorld[k]
            let mat = (hand.pinched && (k == 4 || k == 8)) ? pinchTipMaterial : blackMaterial
            if n.geometry?.firstMaterial !== mat {
                n.geometry?.materials = [mat]
            }
        }

        if let saberCol = saberModeColor {
            let wrist = ptsWorld[0]
            let midMcp = ptsWorld[9]
            let rawDir = midMcp - wrist
            let dir = simd_length_squared(rawDir) > 1e-6 ? simd_normalize(rawDir) : SIMD3<Float>(0, 0, -1)
            let up = SIMD3<Float>(0, 1, 0)
            saberBladeNode.simdPosition = midMcp + dir * 0.47
            if simd_dot(up, dir) < -0.999 {
                saberBladeNode.simdOrientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
            } else {
                saberBladeNode.simdOrientation = simd_quatf(from: up, to: dir)
            }
            saberBladeNode.geometry?.firstMaterial?.diffuse.contents = saberCol
            saberBladeNode.geometry?.firstMaterial?.emission.contents = saberCol
            saberBladeNode.isHidden = false
        } else {
            saberBladeNode.isHidden = true
        }

        laserBeamNode.isHidden = !showLaser
        laserDotNode.isHidden = !(showLaser && hitWorldPos != nil)
        if showLaser {
            let orig4 = headTransform * SIMD4<Float>(hand.laserOriginHead.x, hand.laserOriginHead.y, hand.laserOriginHead.z, 1)
            let dir4 = headTransform * SIMD4<Float>(hand.laserDirHead.x, hand.laserDirHead.y, hand.laserDirHead.z, 0)
            let startW = SIMD3<Float>(orig4.x, orig4.y, orig4.z)
            let dirW = simd_normalize(SIMD3<Float>(dir4.x, dir4.y, dir4.z))
            let endW = hitWorldPos ?? (startW + dirW * 1.6)
            let span = endW - startW
            let len = max(0.01, simd_length(span))
            laserBeamNode.simdPosition = (startW + endW) * 0.5
            laserBeamNode.simdScale = SIMD3<Float>(1, len, 1)
            laserBeamNode.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: span / len)

            if let hit = hitWorldPos {
                laserDotNode.simdPosition = hit
                laserMaterial.diffuse.contents = hand.pinched
                    ? UIColor(red: 0.15, green: 1.0, blue: 0.52, alpha: 0.98)
                    : (overButton
                        ? UIColor(red: 0.22, green: 0.92, blue: 1.0, alpha: 0.94)
                        : UIColor(red: 0.28, green: 0.78, blue: 1.0, alpha: 0.72))
            } else {
                laserMaterial.diffuse.contents = UIColor(red: 0.30, green: 0.72, blue: 0.96, alpha: 0.36)
            }
        }
    }

    private func buildSolidPalmGeometry(p: [SIMD3<Float>]) -> SCNGeometry {
        let sumA: SIMD3<Float> = p[0] * Float(1.1) + p[5] + p[9]
        let sumB: SIMD3<Float> = p[13] + p[17]
        let cx: SIMD3<Float> = (sumA + sumB) / Float(5.1)
        let fwdRaw = p[9] - p[0]
        let fx = simd_length(fwdRaw) > 1e-4 ? simd_normalize(fwdRaw) : SIMD3<Float>(0, 1, 0)
        let across = p[17] - p[5]
        let normRaw = simd_cross(across, fx)
        let n = simd_length(normRaw) > 1e-5 ? simd_normalize(normRaw) : SIMD3<Float>(0, 0, 1)
        var s = simd_normalize(simd_cross(fx, n))
        if simd_dot(p[1] - p[0], s) < 0 { s = -s }

        let ring: [SIMD3<Float>] = [
            expandPt(p[0] - fx * 0.026 + s * 0.022, c: cx, amt: 0.008),
            expandPt(p[1], c: cx, amt: 0.011),
            expandPt(simd_mix(p[2], p[5], SIMD3<Float>(repeating: 0.30)), c: cx, amt: 0.008),
            expandPt(p[5], c: cx, amt: 0.011),
            expandPt(p[9], c: cx, amt: 0.011),
            expandPt(p[13], c: cx, amt: 0.010),
            expandPt(p[17], c: cx, amt: 0.010),
            expandPt(simd_mix(p[17], p[0], SIMD3<Float>(repeating: 0.45)) - s * 0.010, c: cx, amt: 0.009),
            expandPt(p[0] - fx * 0.026 - s * 0.022, c: cx, amt: 0.008),
            expandPt(p[0] - fx * 0.030, c: cx, amt: 0.006)
        ]

        let domeH: Float = 0.0135
        let edgeH: Float = 0.0082
        let fDome = cx + n * domeH
        let bDome = cx - n * domeH

        var verts: [SIMD3<Float>] = []
        var norms: [SIMD3<Float>] = []
        verts.reserveCapacity(120)
        norms.reserveCapacity(120)

        func addTri(_ a: SIMD3<Float>, _ na: SIMD3<Float>, _ b: SIMD3<Float>, _ nb: SIMD3<Float>, _ c: SIMD3<Float>, _ nc: SIMD3<Float>) {
            verts.append(a); verts.append(b); verts.append(c)
            norms.append(na); norms.append(nb); norms.append(nc)
        }

        let count = ring.count
        for i in 0..<count {
            let j = (i + 1) % count
            let r0 = ring[i], r1 = ring[j]
            let rad0 = simd_normalize(r0 - cx)
            let rad1 = simd_normalize(r1 - cx)

            let f0 = r0 + n * edgeH, f1 = r1 + n * edgeH
            let b0 = r0 - n * edgeH, b1 = r1 - n * edgeH
            let frontBase: SIMD3<Float> = n * Float(0.78)
            let backBase: SIMD3<Float> = -n * Float(0.78)
            let radScaled0: SIMD3<Float> = rad0 * Float(0.62)
            let radScaled1: SIMD3<Float> = rad1 * Float(0.62)
            let fn0 = simd_normalize(frontBase + radScaled0)
            let fn1 = simd_normalize(frontBase + radScaled1)
            let bn0 = simd_normalize(backBase + radScaled0)
            let bn1 = simd_normalize(backBase + radScaled1)

            addTri(fDome, n, f0, fn0, f1, fn1)
            addTri(bDome, -n, b1, bn1, b0, bn0)
            addTri(f0, fn0, b0, bn0, f1, fn1)
            addTri(f1, fn1, b0, bn0, b1, bn1)
        }

        let vSrc = SCNGeometrySource(vertices: verts.map { SCNVector3($0.x, $0.y, $0.z) })
        let nSrc = SCNGeometrySource(normals: norms.map { SCNVector3($0.x, $0.y, $0.z) })
        let indices = Array(0..<Int32(verts.count))
        let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let geom = SCNGeometry(sources: [vSrc, nSrc], elements: [elem])
        geom.materials = [blackMaterial]
        return geom
    }

    private func expandPt(_ pt: SIMD3<Float>, c: SIMD3<Float>, amt: Float) -> SIMD3<Float> {
        let d = pt - c
        let len = simd_length(d)
        return len > 1e-5 ? pt + (d / len) * amt : pt
    }
}
