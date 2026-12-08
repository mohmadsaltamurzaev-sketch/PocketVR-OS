import Foundation
import SceneKit
import UIKit
import simd

struct SpatialPanelButton {
    let id: String
    let rect: CGRect
    let action: () -> Void
}

/// Curved cylindrical spatial UI quad mirroring Android `SpatialPanel.kt`.
final class SpatialPanelNode: SCNNode {
    let panelId: String
    let widthMeters: Float
    let heightMeters: Float
    let curveRadius: Float
    let cw: Int
    let ch: Int
    let angleDeg: Float
    let posY: Float
    let arcDist: Float
    let tiltXDeg: Float

    var buttons: [SpatialPanelButton] = []
    private let stateLock = NSRecursiveLock()
    var hoveredButtonId: String? {
        didSet {
            if oldValue != hoveredButtonId { markDirty() }
        }
    }
    var dwellProgress: Float = 0

    private let contentMat = SCNMaterial()
    private var needsRedraw = true
    private var lastDrawTime: TimeInterval = 0
    private let drawBlock: (SpatialPanelNode, CGContext, CGSize) -> Void

    init(
        id: String,
        widthMeters: Float,
        heightMeters: Float,
        curveRadius: Float = 2.4,
        cw: Int,
        ch: Int,
        angleDeg: Float,
        posY: Float,
        arcDist: Float,
        tiltXDeg: Float = 0,
        drawBlock: @escaping (SpatialPanelNode, CGContext, CGSize) -> Void
    ) {
        self.panelId = id
        self.widthMeters = widthMeters
        self.heightMeters = heightMeters
        self.curveRadius = curveRadius
        self.cw = cw
        self.ch = ch
        self.angleDeg = angleDeg
        self.posY = posY
        self.arcDist = arcDist
        self.tiltXDeg = tiltXDeg
        self.drawBlock = drawBlock

        super.init()

        self.name = "panel_\(id)"
        self.categoryBitMask = 1 << 2
        self.geometry = Self.buildCurvedGeometry(
            w: widthMeters, h: heightMeters, r: curveRadius, material: contentMat
        )

        let rad = angleDeg * .pi / 180.0
        self.simdPosition = SIMD3<Float>(sin(rad) * arcDist, posY, -cos(rad) * arcDist)
        let rotY = simd_quatf(angle: -rad, axis: SIMD3<Float>(0, 1, 0))
        let rotX = simd_quatf(angle: tiltXDeg * .pi / 180.0, axis: SIMD3<Float>(1, 0, 0))
        self.simdOrientation = rotY * rotX

        contentMat.lightingModel = .constant
        contentMat.isDoubleSided = false
        contentMat.blendMode = .alpha
        contentMat.writesToDepthBuffer = false
        self.renderingOrder = (id == "dock" || id == "gamehud" || id == "keyboard" || id == "gemini") ? 14 : 10
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func markDirty() {
        stateLock.lock()
        needsRedraw = true
        stateLock.unlock()
    }

    func redrawIfNeeded(now: TimeInterval, periodicSeconds: TimeInterval = 0) {
        stateLock.lock()
        var doDraw = needsRedraw
        if !doDraw && periodicSeconds > 0 && (now - lastDrawTime) >= periodicSeconds {
            doDraw = true
        }
        if doDraw {
            needsRedraw = false
            lastDrawTime = now
        }
        stateLock.unlock()
        guard doDraw else { return }

        var newButtons: [SpatialPanelButton] = []
        let sz = CGSize(width: cw, height: ch)
        let renderer = UIGraphicsImageRenderer(size: sz)
        let img = renderer.image { ctx in
            stateLock.lock()
            self.buttons.removeAll(keepingCapacity: true)
            self.drawBlock(self, ctx.cgContext, sz)
            newButtons = self.buttons
            stateLock.unlock()
        }
        stateLock.lock()
        self.buttons = newButtons
        stateLock.unlock()
        contentMat.diffuse.contents = img
    }

    func addButton(_ id: String, rect: CGRect, action: @escaping () -> Void) {
        buttons.append(SpatialPanelButton(id: id, rect: rect, action: action))
    }

    func buttonAt(uv: CGPoint) -> SpatialPanelButton? {
        let px = uv.x * CGFloat(cw)
        let py = uv.y * CGFloat(ch)
        let pt = CGPoint(x: px, y: py)
        stateLock.lock()
        let hit = buttons.last(where: { $0.rect.contains(pt) })
        stateLock.unlock()
        return hit
    }

    private static func buildCurvedGeometry(w: Float, h: Float, r: Float, material: SCNMaterial) -> SCNGeometry {
        let cols = 20
        let halfH = h * 0.5
        let radTotal = w / max(0.4, r)
        var verts: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var norms: [SCNVector3] = []
        var indices: [Int32] = []

        for i in 0...cols {
            let u = Float(i) / Float(cols)
            let th = (u - 0.5) * radTotal
            let x = sin(th) * r
            let z = r - cos(th) * r
            let nx = -sin(th), nz = cos(th)
            verts.append(SCNVector3(x, halfH, z))
            verts.append(SCNVector3(x, -halfH, z))
            norms.append(SCNVector3(nx, 0, nz))
            norms.append(SCNVector3(nx, 0, nz))
            uvs.append(CGPoint(x: CGFloat(u), y: 0))
            uvs.append(CGPoint(x: CGFloat(u), y: 1))
        }

        for i in 0..<cols {
            let top0 = Int32(i * 2)
            let bot0 = top0 + 1
            let top1 = Int32((i + 1) * 2)
            let bot1 = top1 + 1
            indices.append(bot0); indices.append(bot1); indices.append(top1)
            indices.append(bot0); indices.append(top1); indices.append(top0)
        }

        let g = SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: verts),
                SCNGeometrySource(normals: norms),
                SCNGeometrySource(textureCoordinates: uvs)
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        g.materials = [material]
        return g
    }
}
