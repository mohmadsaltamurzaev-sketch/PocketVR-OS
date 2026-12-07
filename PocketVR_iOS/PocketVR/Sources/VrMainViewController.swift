import UIKit
import SceneKit
import ARKit
import UniformTypeIdentifiers
import simd

/// Main iPhone Stereo VR + Passthrough + Black 3D Hand Tracking + .NVR Runtime Controller.
final class VrMainViewController: UIViewController, SCNSceneRendererDelegate, UIDocumentPickerDelegate {
    private let scene = SCNScene()
    private let leftEyeView = SCNView()
    private let rightEyeView = SCNView()
    private let passthroughView = UIImageView()

    private let headRigNode = SCNNode()
    private let leftCamNode = SCNNode()
    private let rightCamNode = SCNNode()

    private let handTracker = HandTrackingManager()
    private let headTracker = HeadTracker6DoF()
    private let leftHandNode = SolidBlackHandNode()
    private let rightHandNode = SolidBlackHandNode()

    private var spatialPanelNode: SCNNode?
    private var panelButtonNodes: [(id: String, title: String, node: SCNNode, normalTex: UIImage, hovTex: UIImage)] = []
    private var luaRuntime: LuaNvrRuntime?

    private var stereoSbsEnabled = true
    private var passthroughEnabled = false
    private var showHandLaser = true
    private var ipdMeters: Float = 0.064
    private var wasPinched = [false, false]
    private var hoveredBtnId: String?
    private var pressedBtnId: String?

    private let hudBannerLabel = UILabel()
    private let topControlsStack = UIStackView()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var passthroughFrameCounter = 0

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        StoragePaths.ensureDirectoriesAndSeedAssets()

        setupSceneAndEyes()
        setupHandsAndSpatialUi()
        setupTopBarOverlay()

        headTracker.handConsumer = handTracker
        headTracker.onPassthroughPixelBuffer = { [weak self] pb in
            guard let self = self, self.passthroughEnabled else { return }
            self.passthroughFrameCounter &+= 1
            if (self.passthroughFrameCounter & 1) != 0 { return }
            autoreleasepool {
                let ci = CIImage(cvPixelBuffer: pb)
                if let cg = self.ciContext.createCGImage(ci, from: ci.extent) {
                    let img = UIImage(cgImage: cg)
                    DispatchQueue.main.async { self.passthroughView.image = img }
                }
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        headTracker.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        headTracker.stop()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        passthroughView.frame = b
        if let io = view.window?.windowScene?.interfaceOrientation {
            switch io {
            case .landscapeRight: headTracker.visionOrientation = .up
            case .landscapeLeft: headTracker.visionOrientation = .down
            case .portrait: headTracker.visionOrientation = .right
            case .portraitUpsideDown: headTracker.visionOrientation = .left
            default: headTracker.visionOrientation = .up
            }
        }
        if stereoSbsEnabled {
            rightEyeView.isHidden = false
            leftEyeView.frame = CGRect(x: 0, y: 0, width: b.width * 0.5, height: b.height)
            rightEyeView.frame = CGRect(x: b.width * 0.5, y: 0, width: b.width * 0.5, height: b.height)
        } else {
            rightEyeView.isHidden = true
            leftEyeView.frame = b
        }
    }

    private func setupSceneAndEyes() {
        passthroughView.contentMode = .scaleAspectFill
        passthroughView.isHidden = true
        view.addSubview(passthroughView)

        scene.background.contents = UIColor(red: 0.015, green: 0.025, blue: 0.07, alpha: 1)

        // Add subtle stars sky field
        let floorPlane = SCNNode(geometry: SCNFloor())
        let floorMat = SCNMaterial()
        floorMat.diffuse.contents = UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 0.75)
        floorPlane.geometry?.materials = [floorMat]
        scene.rootNode.addChildNode(floorPlane)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1200
        sun.simdEulerAngles = SIMD3<Float>(-0.9, 0.4, 0)
        scene.rootNode.addChildNode(sun)

        let amb = SCNNode()
        amb.light = SCNLight()
        amb.light?.type = .ambient
        amb.light?.intensity = 450
        scene.rootNode.addChildNode(amb)

        // Stereo Cameras with 4000m open-world far clip
        let camL = SCNCamera(); camL.zNear = 0.05; camL.zFar = 4000; camL.fieldOfView = 70
        let camR = SCNCamera(); camR.zNear = 0.05; camR.zFar = 4000; camR.fieldOfView = 70
        leftCamNode.camera = camL
        rightCamNode.camera = camR
        leftCamNode.simdPosition = SIMD3<Float>(-ipdMeters * 0.5, 0, 0)
        rightCamNode.simdPosition = SIMD3<Float>(ipdMeters * 0.5, 0, 0)
        headRigNode.simdPosition = SIMD3<Float>(0, 1.6, 0)
        headRigNode.addChildNode(leftCamNode)
        headRigNode.addChildNode(rightCamNode)
        scene.rootNode.addChildNode(headRigNode)

        for (v, cam) in [(leftEyeView, leftCamNode), (rightEyeView, rightCamNode)] {
            v.scene = scene
            v.pointOfView = cam
            v.backgroundColor = .clear
            v.isPlaying = true
            v.antialiasingMode = .multisampling2X
            view.addSubview(v)
        }
        leftEyeView.delegate = self
    }

    private func setupHandsAndSpatialUi() {
        scene.rootNode.addChildNode(leftHandNode)
        scene.rootNode.addChildNode(rightHandNode)

        let panelRoot = SCNNode()
        panelRoot.simdPosition = SIMD3<Float>(0, 1.58, -1.65)
        let bg = SCNBox(width: 1.55, height: 0.85, length: 0.03, chamferRadius: 0.03)
        let bgMat = SCNMaterial()
        bgMat.diffuse.contents = UIColor(red: 0.05, green: 0.09, blue: 0.16, alpha: 0.90)
        bg.materials = [bgMat]
        panelRoot.addChildNode(SCNNode(geometry: bg))

        let btns: [(String, String, Float, Float)] = [
            ("library", "🎮 Игры .NVR", -0.45, 0.16),
            ("demo", "🚕 Демо Город", 0.0, 0.16),
            ("crystal", "💎 Кристаллы .NVR", 0.45, 0.16),
            ("recenter", "↺ Центр", -0.45, -0.14),
            ("passthrough", "📷 AR Камера", 0.0, -0.14),
            ("sbs", "🥽 VR / Моно", 0.45, -0.14)
        ]

        for (bid, title, bx, by) in btns {
            let nTex = makeButtonTexture(text: title, highlighted: false)
            let hTex = makeButtonTexture(text: title, highlighted: true)
            let card = SCNBox(width: 0.40, height: 0.20, length: 0.025, chamferRadius: 0.02)
            let mat = SCNMaterial()
            mat.diffuse.contents = nTex
            card.materials = [mat]
            let n = SCNNode(geometry: card)
            n.name = "btn_\(bid)"
            n.categoryBitMask = 1 << 2
            n.simdPosition = SIMD3<Float>(bx, by, 0.022)
            panelRoot.addChildNode(n)
            panelButtonNodes.append((bid, title, n, nTex, hTex))
        }

        scene.rootNode.addChildNode(panelRoot)
        spatialPanelNode = panelRoot
    }

    private func setupTopBarOverlay() {
        hudBannerLabel.text = "PocketVR OS (iOS) · FeelTheVR Hands"
        hudBannerLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        hudBannerLabel.textColor = UIColor(red: 0.62, green: 0.93, blue: 1, alpha: 1)
        hudBannerLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        hudBannerLabel.textAlignment = .center
        hudBannerLabel.layer.cornerRadius = 10
        hudBannerLabel.clipsToBounds = true
        hudBannerLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hudBannerLabel)

        topControlsStack.axis = .horizontal
        topControlsStack.spacing = 8
        topControlsStack.translatesAutoresizingMaskIntoConstraints = false

        let items: [(String, Selector)] = [
            ("Библиотека .NVR", #selector(openLibraryDialog)),
            ("Добавить .NVR", #selector(openFilePicker)),
            ("Движки", #selector(openEnginesInfo)),
            ("VR / Моно", #selector(toggleStereo)),
            ("AR", #selector(togglePassthrough)),
            ("Центр", #selector(recenterAction))
        ]
        for (title, sel) in items {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
            b.setTitleColor(.white, for: .normal)
            b.backgroundColor = UIColor(red: 0.08, green: 0.16, blue: 0.28, alpha: 0.85)
            b.layer.cornerRadius = 8
            b.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
            b.addTarget(self, action: sel, for: .touchUpInside)
            topControlsStack.addArrangedSubview(b)
        }
        view.addSubview(topControlsStack)

        NSLayoutConstraint.activate([
            hudBannerLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            hudBannerLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 14),
            hudBannerLabel.heightAnchor.constraint(equalToConstant: 28),
            hudBannerLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 240),

            topControlsStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            topControlsStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14)
        ])
    }

    // MARK: - SCNSceneRendererDelegate (60Hz VR Loop)
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let headMat = headTracker.headTransformMatrix()
        headRigNode.simdTransform = headMat

        let hands = handTracker.snapshotHands()
        var currentHover: String?

        for (slot, handNode) in [(0, leftHandNode), (1, rightHandNode)] {
            let h = hands[slot]
            var hitPos: SIMD3<Float>?
            var isBtn = false

            if h.tracked && showHandLaser {
                let o4 = headMat * SIMD4<Float>(h.laserOriginHead.x, h.laserOriginHead.y, h.laserOriginHead.z, 1)
                let d4 = headMat * SIMD4<Float>(h.laserDirHead.x, h.laserDirHead.y, h.laserDirHead.z, 0)
                let orig = SIMD3<Float>(o4.x, o4.y, o4.z)
                let dir = simd_normalize(SIMD3<Float>(d4.x, d4.y, d4.z))
                let hits = scene.rootNode.hitTestWithSegment(
                    from: SCNVector3(orig.x, orig.y, orig.z),
                    to: SCNVector3(orig.x + dir.x * 5, orig.y + dir.y * 5, orig.z + dir.z * 5),
                    options: [
                        SCNHitTestOption.categoryBitMask.rawValue: (1 << 2),
                        SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.closest.rawValue
                    ]
                )
                if let first = hits.first {
                    hitPos = SIMD3<Float>(Float(first.worldCoordinates.x), Float(first.worldCoordinates.y), Float(first.worldCoordinates.z))
                    if let nm = first.node.name, nm.hasPrefix("btn_") {
                        let bid = String(nm.dropFirst(4))
                        isBtn = true
                        currentHover = bid
                        if h.pinched && !wasPinched[slot] {
                            pressedBtnId = bid
                        } else if !h.pinched && wasPinched[slot] && pressedBtnId == bid {
                            pressedBtnId = nil
                            DispatchQueue.main.async { [weak self] in self?.handleSpatialButton(bid) }
                        }
                    }
                }
            }
            if !h.pinched { wasPinched[slot] = false } else { wasPinched[slot] = true }
            handNode.update(hand: h, headTransform: headMat, hitWorldPos: hitPos, overButton: isBtn, showLaser: showHandLaser)
        }

        if currentHover != hoveredBtnId {
            hoveredBtnId = currentHover
            for item in panelButtonNodes {
                let isHov = (item.id == currentHover)
                item.node.geometry?.firstMaterial?.diffuse.contents = isHov ? item.hovTex : item.normalTex
            }
        }

        luaRuntime?.step(dt: 1.0 / 60.0)
    }

    // MARK: - Actions & .NVR Launcher
    func launchNvrUrl(_ url: URL) {
        luaRuntime?.stop()
        spatialPanelNode?.isHidden = true
        let rt = LuaNvrRuntime(
            nvrUrl: url,
            scene: scene,
            headPositionProvider: { [weak self] in
                guard let m = self?.headTracker.headTransformMatrix() else { return .zero }
                return SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z)
            },
            hudTextHandler: { [weak self] msg in
                self?.hudBannerLabel.text = msg
            }
        )
        luaRuntime = rt
        rt?.start()
        hudBannerLabel.text = "Запущено: \(url.lastPathComponent)"
    }

    private func handleSpatialButton(_ id: String) {
        switch id {
        case "library": openLibraryDialog()
        case "demo":
            let demo = StoragePaths.gamesDir.appendingPathComponent("PocketVR_OpenCity_Demo.nvr")
            launchNvrUrl(demo)
        case "crystal":
            let cry = StoragePaths.gamesDir.appendingPathComponent("crystal_grab_demo.nvr")
            launchNvrUrl(cry)
        case "recenter": recenterAction()
        case "passthrough": togglePassthrough()
        case "sbs": toggleStereo()
        default: break
        }
    }

    @objc private func openLibraryDialog() {
        let urls = StoragePaths.installedNvrUrls()
        let ac = UIAlertController(title: "Библиотека .NVR (iOS)", message: "Файлы можно добавлять через приложение «Файлы» -> PocketVR OS -> games", preferredStyle: .alert)
        for u in urls {
            ac.addAction(UIAlertAction(title: "▶ \(u.deletingPathExtension().lastPathComponent)", style: .default) { [weak self] _ in
                self?.launchNvrUrl(u)
            })
        }
        if luaRuntime != nil {
            ac.addAction(UIAlertAction(title: "⏹ Закрыть игру (в меню)", style: .destructive) { [weak self] _ in
                self?.luaRuntime?.stop()
                self?.luaRuntime = nil
                self?.spatialPanelNode?.isHidden = false
                self?.scene.background.contents = UIColor(red: 0.015, green: 0.025, blue: 0.07, alpha: 1)
                self?.hudBannerLabel.text = "PocketVR OS (iOS) · Главное меню"
            })
        }
        ac.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        present(ac, animated: true)
    }

    @objc private func openFilePicker() {
        let nvrType = UTType(filenameExtension: "nvr") ?? .zip
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [nvrType, .zip], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let src = urls.first else { return }
        let dst = StoragePaths.gamesDir.appendingPathComponent(src.lastPathComponent)
        try? FileManager.default.removeItem(at: dst)
        do {
            try FileManager.default.copyItem(at: src, to: dst)
            launchNvrUrl(dst)
        } catch {
            hudBannerLabel.text = "Ошибка импорта .NVR"
        }
    }

    @objc private func openEnginesInfo() {
        let engs = (try? FileManager.default.contentsOfDirectory(at: StoragePaths.enginesDir, includingPropertiesForKeys: nil)) ?? []
        let list = engs.map { "• \($0.lastPathComponent)" }.joined(separator: "\n")
        let msg = """
        Встроенные движки:
        vr.world.createCity · vr.sky.setPreset · vr.prefabs · vr.npc · vr.loadGlb · vr.useEngine

        Папка ваших .lua движков (приложение «Файлы» -> PocketVR OS -> engines):
        \(list.isEmpty ? "(пусто)" : list)
        """
        let ac = UIAlertController(title: "Движки .NVR (iOS)", message: msg, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }

    @objc private func toggleStereo() {
        stereoSbsEnabled.toggle()
        view.setNeedsLayout()
    }

    @objc private func togglePassthrough() {
        passthroughEnabled.toggle()
        passthroughView.isHidden = !passthroughEnabled
        scene.background.contents = passthroughEnabled
            ? UIColor.clear
            : UIColor(red: 0.015, green: 0.025, blue: 0.07, alpha: 1)
    }

    @objc private func recenterAction() {
        headTracker.recenter()
        hudBannerLabel.text = "Вид отцентрирован (\(headTracker.modeLabel))"
    }

    private func makeButtonTexture(text: String, highlighted: Bool) -> UIImage {
        let sz = CGSize(width: 320, height: 160)
        return UIGraphicsImageRenderer(size: sz).image { ctx in
            let r = CGRect(origin: .zero, size: sz)
            let bg = highlighted ? UIColor(red: 0.12, green: 0.45, blue: 0.90, alpha: 1) : UIColor(red: 0.09, green: 0.14, blue: 0.24, alpha: 1)
            bg.setFill()
            UIBezierPath(roundedRect: r.insetBy(dx: 4, dy: 4), cornerRadius: 22).fill()

            let border = highlighted ? UIColor(red: 0.48, green: 0.92, blue: 1, alpha: 1) : UIColor(red: 0.25, green: 0.55, blue: 0.85, alpha: 0.65)
            border.setStroke()
            let p = UIBezierPath(roundedRect: r.insetBy(dx: 4, dy: 4), cornerRadius: 22)
            p.lineWidth = highlighted ? 5 : 2.5
            p.stroke()

            let para = NSMutableParagraphStyle()
            para.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 28),
                .foregroundColor: UIColor.white,
                .paragraphStyle: para
            ]
            let txtSize = (text as NSString).size(withAttributes: attrs)
            (text as NSString).draw(in: CGRect(x: 12, y: (sz.height - txtSize.height) * 0.5, width: sz.width - 24, height: txtSize.height), withAttributes: attrs)
        }
    }
}
