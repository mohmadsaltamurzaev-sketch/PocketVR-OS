import Foundation
import SceneKit
import UIKit
import CoreImage
import simd

/// Implements all 8 PocketVR OS Android environments (`Космос`, `Киберпанк`, `Комната`, `Смешанная (MR)`,
/// `Контур мира (MR+)`, `Синтвейв`, `Северное сияние`, `Матрица`) plus MR+ Sobel neon contour processor.
final class VrEnvironments {
    let rootNode = SCNNode()

    private let gridNode = SCNNode()
    private let starsNode = SCNNode()
    private let cyberCityNode = SCNNode()
    private let cozyRoomNode = SCNNode()
    private let loftRoomNode = SCNNode()
    private let skyDomeNode = SCNNode()

    private let synthSkyMat: SCNMaterial
    private let auroraSkyMat: SCNMaterial
    private let matrixSkyMat: SCNMaterial

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    init() {
        synthSkyMat = Self.makeShaderSkyMaterial(fragmentSnippet: """
        vec2 uv = _surface.diffuseTexcoord.xy;
        float dirY = clamp(1.0 - uv.y * 2.0, -1.0, 1.0);
        float ang = uv.x * 6.2831853;
        vec3 sky = mix(vec3(0.45, 0.06, 0.42), vec3(0.04, 0.01, 0.14), clamp(dirY * 1.3, 0.0, 1.0));
        vec3 horizonGlow = vec3(1.0, 0.35, 0.15) * exp(-abs(dirY) * 9.0);
        float dAng = abs(fract(uv.x + 0.5) - 0.5) * 6.2831853;
        float sunDist = length(vec2(dAng * 2.2, (dirY - 0.16) * 2.5));
        float sunMask = 1.0 - smoothstep(0.32, 0.36, sunDist);
        float stripe = step(0.32, fract(dirY * 42.0 - u_time * 0.4));
        float cut = mix(1.0, stripe, step(dirY, 0.16));
        vec3 sunCol = mix(vec3(1.0, 0.15, 0.55), vec3(1.0, 0.9, 0.25), clamp((dirY - 0.04) * 5.0, 0.0, 1.0));
        vec3 ground = vec3(0.03, 0.01, 0.09);
        vec3 col = mix(ground, sky + horizonGlow, step(-0.01, dirY));
        col = mix(col, sunCol, sunMask * cut);
        _surface.emission.rgb = col;
        """)

        auroraSkyMat = Self.makeShaderSkyMaterial(fragmentSnippet: """
        vec2 uv = _surface.diffuseTexcoord.xy;
        float dirY = clamp(1.0 - uv.y * 2.0, -1.0, 1.0);
        float ang = uv.x * 6.2831853;
        vec3 night = mix(vec3(0.01, 0.02, 0.06), vec3(0.03, 0.07, 0.14), clamp(1.0 - abs(dirY), 0.0, 1.0));
        float w1 = sin(ang * 4.0 + u_time * 0.55 + sin(ang * 2.0 - u_time * 0.3));
        float w2 = cos(ang * 6.0 - u_time * 0.4 + dirY * 5.0);
        float band = exp(-pow((dirY - (0.28 + 0.12 * w1)) * 7.5, 2.0));
        float band2 = exp(-pow((dirY - (0.42 + 0.10 * w2)) * 8.5, 2.0));
        vec3 aur1 = vec3(0.08, 0.96, 0.52) * band * 0.85;
        vec3 aur2 = vec3(0.55, 0.22, 0.98) * band2 * 0.70;
        vec2 stCell = floor(vec2(ang * 28.0, dirY * 28.0));
        float h = fract(sin(dot(stCell, vec2(12.9898, 78.233))) * 43758.5453);
        float star = step(0.992, h) * step(0.02, dirY);
        _surface.emission.rgb = night + aur1 + aur2 + vec3(star * 0.85);
        """)

        matrixSkyMat = Self.makeShaderSkyMaterial(fragmentSnippet: """
        vec2 uv = _surface.diffuseTexcoord.xy;
        float dirY = clamp(1.0 - uv.y * 2.0, -1.0, 1.0);
        float colId = floor(uv.x * 112.0);
        float rnd1 = fract(sin(colId * 127.1) * 43758.5453);
        float rnd2 = fract(sin(colId * 269.5) * 43758.5453);
        float speed = 0.55 + rnd1 * 1.1;
        float cellY = dirY * 8.0 + u_time * speed + rnd2 * 10.0;
        float trail = fract(cellY);
        float cell = fract(sin(dot(vec2(colId, floor(dirY * 28.0 + u_time * speed * 2.0)), vec2(12.9898, 78.233))) * 43758.5453);
        float drop = smoothstep(0.65, 1.0, trail) * step(0.35, cell);
        float head = smoothstep(0.96, 1.0, trail) * step(0.45, cell);
        vec3 col = vec3(0.0, 0.85, 0.28) * drop * 0.78 + vec3(0.7, 1.0, 0.8) * head;
        _surface.emission.rgb = vec3(0.0, 0.025, 0.01) + col;
        """)

        buildGeometry()
    }

    private func buildGeometry() {
        // 1. Cyber Floor Grid (shared across Space / Cyberpunk / Synthwave / Aurora / Matrix)
        let floorPlane = SCNPlane(width: 90, height: 90)
        let floorMat = SCNMaterial()
        floorMat.lightingModel = .constant
        floorMat.diffuse.contents = Self.makeGridTexture(lineColor: UIColor(red: 0.12, green: 0.78, blue: 1.0, alpha: 0.75))
        floorMat.diffuse.wrapS = .repeat
        floorMat.diffuse.wrapT = .repeat
        floorMat.diffuse.contentsTransform = SCNMatrix4MakeScale(45, 45, 1)
        floorMat.isDoubleSided = true
        floorMat.writesToDepthBuffer = true
        floorPlane.materials = [floorMat]
        gridNode.geometry = floorPlane
        gridNode.simdEulerAngles.x = -.pi * 0.5
        gridNode.simdPosition = SIMD3<Float>(0, 0, 0)
        rootNode.addChildNode(gridNode)

        // 2. 3D Starfield (Space & Cyberpunk & Synthwave)
        var starPts: [SCNVector3] = []
        starPts.reserveCapacity(750)
        for i in 0..<750 {
            let t = Float(i)
            let theta = fmod(t * 2.3999632, 6.2831853)
            let phi = acos(1.0 - 2.0 * (Float(i) + 0.5) / 750.0)
            let r: Float = 38.0 + fmod(t * 7.13, 28.0)
            let y = cos(phi) * r
            if y > -4.0 {
                starPts.append(SCNVector3(sin(phi) * cos(theta) * r, y, sin(phi) * sin(theta) * r))
            }
        }
        let sSrc = SCNGeometrySource(vertices: starPts)
        let sIdx = Array(0..<Int32(starPts.count))
        let sElem = SCNGeometryElement(indices: sIdx, primitiveType: .point)
        sElem.pointSize = 3.2
        sElem.minimumPointScreenSpaceRadius = 1.5
        sElem.maximumPointScreenSpaceRadius = 4.5
        let starGeo = SCNGeometry(sources: [sSrc], elements: [sElem])
        let starMat = SCNMaterial()
        starMat.lightingModel = .constant
        starMat.diffuse.contents = UIColor(red: 0.78, green: 0.90, blue: 1.0, alpha: 0.92)
        starGeo.materials = [starMat]
        starsNode.geometry = starGeo
        rootNode.addChildNode(starsNode)

        // 3. Sky Dome for animated GPU sky modes (Synthwave, Aurora, Matrix)
        let sphere = SCNSphere(radius: 90)
        sphere.segmentCount = 48
        skyDomeNode.geometry = sphere
        skyDomeNode.renderingOrder = -50
        skyDomeNode.isHidden = true
        rootNode.addChildNode(skyDomeNode)

        // 4. Cyberpunk Skyline Pylons
        buildCyberCity()
        rootNode.addChildNode(cyberCityNode)

        // 5. Cozy VR Penthouse Living Room ("Комната", matching warm rug + coffee table + panorama vibe)
        buildCozyRoom()
        rootNode.addChildNode(cozyRoomNode)
    }

    private func buildCyberCity() {
        let neonCyan = SCNMaterial()
        neonCyan.lightingModel = .constant
        neonCyan.diffuse.contents = UIColor(red: 0.08, green: 0.85, blue: 1.0, alpha: 0.85)
        let darkBuilding = SCNMaterial()
        darkBuilding.lightingModel = .physicallyBased
        darkBuilding.diffuse.contents = UIColor(red: 0.05, green: 0.04, blue: 0.14, alpha: 1.0)
        darkBuilding.emission.contents = UIColor(red: 0.04, green: 0.02, blue: 0.10, alpha: 1.0)

        for i in 0..<24 {
            let ang = Float(i) * (2.0 * .pi / 24.0)
            let dist: Float = 16.0 + Float((i * 5) % 9) * 1.4
            let h: Float = 5.0 + Float((i * 7) % 14) * 0.9
            let w: Float = 1.6 + Float(i % 3) * 0.7
            let b = SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(w), chamferRadius: 0)
            b.materials = [darkBuilding]
            let n = SCNNode(geometry: b)
            n.simdPosition = SIMD3<Float>(cos(ang) * dist, h * 0.5, sin(ang) * dist)

            let rim = SCNBox(width: CGFloat(w + 0.06), height: 0.12, length: CGFloat(w + 0.06), chamferRadius: 0)
            rim.materials = [neonCyan]
            let rn = SCNNode(geometry: rim)
            rn.simdPosition = SIMD3<Float>(0, h * 0.5 - 0.25, 0)
            n.addChildNode(rn)
            cyberCityNode.addChildNode(n)
        }
        cyberCityNode.isHidden = true
    }

    private func buildCozyRoom() {
        // Warm wood floor
        let woodPlane = SCNPlane(width: 14, height: 14)
        let woodMat = SCNMaterial()
        woodMat.lightingModel = .physicallyBased
        woodMat.diffuse.contents = Self.makeWoodFloorTexture()
        woodMat.diffuse.wrapS = .repeat
        woodMat.diffuse.wrapT = .repeat
        woodMat.diffuse.contentsTransform = SCNMatrix4MakeScale(7, 7, 1)
        woodMat.roughness.contents = 0.65
        woodPlane.materials = [woodMat]
        let woodNode = SCNNode(geometry: woodPlane)
        woodNode.simdEulerAngles.x = -.pi * 0.5
        cozyRoomNode.addChildNode(woodNode)

        // Textured woven area rug
        let rug = SCNBox(width: 4.4, height: 0.02, length: 3.6, chamferRadius: 0.01)
        let rugMat = SCNMaterial()
        rugMat.lightingModel = .physicallyBased
        rugMat.diffuse.contents = Self.makeRugTexture()
        rugMat.diffuse.wrapS = .repeat
        rugMat.diffuse.wrapT = .repeat
        rugMat.diffuse.contentsTransform = SCNMatrix4MakeScale(8, 8, 1)
        rugMat.roughness.contents = 0.95
        rug.materials = [rugMat]
        let rugNode = SCNNode(geometry: rug)
        rugNode.simdPosition = SIMD3<Float>(0, 0.01, -0.4)
        cozyRoomNode.addChildNode(rugNode)

        // Sleek side coffee table + bowl (left-front)
        let tblTop = SCNNode(geometry: SCNCylinder(radius: 0.44, height: 0.04))
        tblTop.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.14, green: 0.16, blue: 0.19, alpha: 1.0)
        tblTop.geometry?.firstMaterial?.roughness.contents = 0.25
        tblTop.simdPosition = SIMD3<Float>(-1.05, 0.48, -1.15)
        cozyRoomNode.addChildNode(tblTop)

        let tblLeg = SCNNode(geometry: SCNCylinder(radius: 0.12, height: 0.46))
        tblLeg.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.10, green: 0.08, blue: 0.07, alpha: 1.0)
        tblLeg.simdPosition = SIMD3<Float>(-1.05, 0.23, -1.15)
        cozyRoomNode.addChildNode(tblLeg)

        let bowl = SCNNode(geometry: SCNSphere(radius: 0.14))
        bowl.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.36, green: 0.24, blue: 0.15, alpha: 1.0)
        bowl.simdScale = SIMD3<Float>(1.15, 0.55, 1.15)
        bowl.simdPosition = SIMD3<Float>(-1.05, 0.53, -1.15)
        cozyRoomNode.addChildNode(bowl)

        // Panoramic curved dusk/twilight window sill + mullions
        let sill = SCNNode(geometry: SCNBox(width: 9.0, height: 0.35, length: 0.35, chamferRadius: 0.04))
        sill.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1.0)
        sill.simdPosition = SIMD3<Float>(0, 0.17, -4.4)
        cozyRoomNode.addChildNode(sill)

        for mx in [-3.2, -1.6, 0.0, 1.6, 3.2] as [Float] {
            let post = SCNNode(geometry: SCNBox(width: 0.08, height: 3.6, length: 0.10, chamferRadius: 0))
            post.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
            post.simdPosition = SIMD3<Float>(mx, 1.8, -4.4)
            cozyRoomNode.addChildNode(post)
        }
        let header = SCNNode(geometry: SCNBox(width: 9.0, height: 0.22, length: 0.35, chamferRadius: 0))
        header.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1.0)
        header.simdPosition = SIMD3<Float>(0, 3.55, -4.4)
        cozyRoomNode.addChildNode(header)

        // Distant twilight horizon band & subtle silhouette pines/city lights outside window
        let outerGlow = SCNNode(geometry: SCNPlane(width: 24, height: 8))
        let glowMat = SCNMaterial()
        glowMat.lightingModel = .constant
        glowMat.diffuse.contents = Self.makeTwilightBackdropTexture()
        outerGlow.geometry?.materials = [glowMat]
        outerGlow.simdPosition = SIMD3<Float>(0, 2.2, -12.0)
        cozyRoomNode.addChildNode(outerGlow)

        // 5. Minimalist sunlit Horizon Studio Loft (clean bright interior matching frosted glass menu)
        loftRoomNode.isHidden = true
        let lFloor = SCNNode(geometry: SCNFloor())
        lFloor.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.78, green: 0.73, blue: 0.67, alpha: 1.0)
        lFloor.geometry?.firstMaterial?.roughness.contents = 0.7
        loftRoomNode.addChildNode(lFloor)

        let lWall = SCNNode(geometry: SCNBox(width: 14, height: 6, length: 0.25, chamferRadius: 0))
        lWall.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.87, green: 0.89, blue: 0.92, alpha: 1.0)
        lWall.simdPosition = SIMD3<Float>(0, 3.0, -5.2)
        loftRoomNode.addChildNode(lWall)

        let lDesk = SCNNode(geometry: SCNBox(width: 2.2, height: 0.08, length: 0.9, chamferRadius: 0.03))
        lDesk.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.68, green: 0.56, blue: 0.44, alpha: 1.0)
        lDesk.simdPosition = SIMD3<Float>(0, 0.72, -3.5)
        loftRoomNode.addChildNode(lDesk)
        rootNode.addChildNode(loftRoomNode)
    }

    func apply(envMode: Int, scene: SCNScene, passthroughActive: Bool) {
        let isMr = (envMode == 3 || envMode == 4) || passthroughActive
        skyDomeNode.isHidden = true
        cyberCityNode.isHidden = true
        cozyRoomNode.isHidden = true
        loftRoomNode.isHidden = true
        starsNode.isHidden = true
        gridNode.isHidden = true

        if isMr {
            scene.background.contents = UIColor.clear
            // Show subtle subtle spatial floor ring so AR still feels anchored
            return
        }

        switch envMode {
        case 0: // Космос
            scene.background.contents = UIColor(red: 0.015, green: 0.025, blue: 0.070, alpha: 1)
            setGridColor(UIColor(red: 0.12, green: 0.75, blue: 1.0, alpha: 0.72))
            gridNode.isHidden = false
            starsNode.isHidden = false
        case 1: // Киберпанк
            scene.background.contents = UIColor(red: 0.07, green: 0.02, blue: 0.15, alpha: 1)
            setGridColor(UIColor(red: 0.96, green: 0.22, blue: 0.92, alpha: 0.85))
            gridNode.isHidden = false
            starsNode.isHidden = false
            cyberCityNode.isHidden = false
        case 2: // Комната
            scene.background.contents = UIColor(red: 0.05, green: 0.07, blue: 0.13, alpha: 1)
            cozyRoomNode.isHidden = false
            starsNode.isHidden = false
        case 5: // Синтвейв
            scene.background.contents = UIColor(red: 0.04, green: 0.01, blue: 0.14, alpha: 1)
            setGridColor(UIColor(red: 1.0, green: 0.25, blue: 0.75, alpha: 0.88))
            skyDomeNode.geometry?.materials = [synthSkyMat]
            skyDomeNode.isHidden = false
            gridNode.isHidden = false
        case 6: // Северное сияние
            scene.background.contents = UIColor(red: 0.01, green: 0.02, blue: 0.06, alpha: 1)
            setGridColor(UIColor(red: 0.15, green: 0.95, blue: 0.62, alpha: 0.68))
            skyDomeNode.geometry?.materials = [auroraSkyMat]
            skyDomeNode.isHidden = false
            gridNode.isHidden = false
        case 7: // Матрица
            scene.background.contents = UIColor(red: 0.0, green: 0.025, blue: 0.01, alpha: 1)
            setGridColor(UIColor(red: 0.05, green: 0.88, blue: 0.30, alpha: 0.78))
            skyDomeNode.geometry?.materials = [matrixSkyMat]
            skyDomeNode.isHidden = false
            gridNode.isHidden = false
        case 8: // Студия Loft
            scene.background.contents = UIColor(red: 0.84, green: 0.86, blue: 0.90, alpha: 1)
            loftRoomNode.isHidden = false
        default:
            scene.background.contents = UIColor(red: 0.015, green: 0.025, blue: 0.07, alpha: 1)
            gridNode.isHidden = false
            starsNode.isHidden = false
        }
    }

    /// Renders either plain live passthrough or MR+ neon Sobel contour edges matching `camFShader`.
    func makePassthroughImage(from pixelBuffer: CVPixelBuffer, edgeContourMode: Bool) -> UIImage? {
        let base = CIImage(cvPixelBuffer: pixelBuffer)
        let output: CIImage
        if edgeContourMode, let edges = CIFilter(name: "CIEdges", parameters: [kCIInputImageKey: base, kCIInputIntensityKey: 6.0])?.outputImage {
            // Tint neon cyan contours over darkened camera feed
            let darkBase = base.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.08, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 0.09, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0.14, w: 0)
            ])
            let cyanEdges = edges.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.10, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 0.95, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1.0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)
            ])
            output = cyanEdges.composited(over: darkBase)
        } else {
            output = base
        }
        guard let cg = ciContext.createCGImage(output, from: base.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    private func setGridColor(_ col: UIColor) {
        gridNode.geometry?.firstMaterial?.diffuse.contents = Self.makeGridTexture(lineColor: col)
    }

    private static func makeShaderSkyMaterial(fragmentSnippet: String) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.isDoubleSided = true
        m.cullMode = .front
        m.writesToDepthBuffer = false
        m.shaderModifiers = [.surface: fragmentSnippet]
        return m
    }

    private static func makeGridTexture(lineColor: UIColor) -> UIImage {
        let s: CGFloat = 128
        return UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { ctx in
            UIColor.clear.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
            lineColor.setStroke()
            let p = UIBezierPath()
            p.lineWidth = 3.0
            p.move(to: CGPoint(x: 0, y: 1.5)); p.addLine(to: CGPoint(x: s, y: 1.5))
            p.move(to: CGPoint(x: 1.5, y: 0)); p.addLine(to: CGPoint(x: 1.5, y: s))
            p.stroke()
        }
    }

    private static func makeWoodFloorTexture() -> UIImage {
        let s: CGFloat = 256
        return UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { ctx in
            UIColor(red: 0.22, green: 0.16, blue: 0.12, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
            let rows = 4
            for r in 0..<rows {
                let y = CGFloat(r) * (s / CGFloat(rows))
                let shade = CGFloat(r % 2 == 0 ? 0.20 : 0.24)
                UIColor(red: shade + 0.04, green: shade, blue: shade - 0.04, alpha: 1).setFill()
                ctx.fill(CGRect(x: 0, y: y + 1, width: s, height: s / CGFloat(rows) - 2))
            }
        }
    }

    private static func makeRugTexture() -> UIImage {
        let s: CGFloat = 128
        return UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { ctx in
            UIColor(red: 0.44, green: 0.34, blue: 0.24, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
            UIColor(red: 0.36, green: 0.27, blue: 0.19, alpha: 0.55).setStroke()
            let p = UIBezierPath()
            p.lineWidth = 4
            for y in stride(from: 4, to: Int(s), by: 12) {
                let fy = CGFloat(y)
                p.move(to: CGPoint(x: 0, y: fy)); p.addLine(to: CGPoint(x: s, y: fy))
            }
            p.stroke()
        }
    }

    private static func makeTwilightBackdropTexture() -> UIImage {
        let sz = CGSize(width: 512, height: 256)
        return UIGraphicsImageRenderer(size: sz).image { ctx in
            let cg = ctx.cgContext
            let cols = [
                UIColor(red: 0.05, green: 0.07, blue: 0.16, alpha: 1).cgColor,
                UIColor(red: 0.16, green: 0.13, blue: 0.24, alpha: 1).cgColor,
                UIColor(red: 0.35, green: 0.22, blue: 0.22, alpha: 1).cgColor
            ] as CFArray
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 0.6, 1])!
            cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: sz.height), options: [])
        }
    }
}
