import UIKit
import SceneKit
import ARKit
import Speech
import AVFoundation
import Photos
import UniformTypeIdentifiers
import simd

/// Full Android-parity PocketVR OS iOS ViewController:
/// - Horizon-style frosted translucent Library ("Библиотека") + Floating Dock
/// - All 9 VR/MR/MR+ environments including bright architectural Studio Loft
/// - Solid black 3D cylindrical+spherical hands + pinch clicking + dual aiming laser
/// - Built-in 3D VR mini-games (Beat Saber, Basket, Fruit Ninja, Archery, AirHockey, Gravity, FPV Drone, Horror, Voxels)
/// - In-VR Dual-Eye SBS WebView browser (YouTube, Google, VK, Telegram, VRChat, Roblox)
/// - Full `.FTVR` / C Lua 5.4 Pro runtime
final class VrMainViewController: UIViewController, SCNSceneRendererDelegate, UIDocumentPickerDelegate {
    private let scene = SCNScene()
    private let leftEyeView = SCNView()
    private let rightEyeView = SCNView()
    private let passthroughView = UIImageView()
    private let leftOpticsMaskLayer = CAShapeLayer()
    private let rightOpticsMaskLayer = CAShapeLayer()

    private let headRigNode = SCNNode()
    private let leftCamNode = SCNNode()
    private let rightCamNode = SCNNode()
    private let gazeReticleNode = SCNNode()

    private let handTracker = HandTrackingManager()
    private let headTracker = HeadTracker6DoF()
    private let leftHandNode = SolidBlackHandNode()
    private let rightHandNode = SolidBlackHandNode()

    private let environments = VrEnvironments()
    private let spatialUi = SpatialOsUi()
    private let vrGames = NativeVrGames()
    private let webOverlay = StereoWebOverlay()
    private var luaRuntime: LuaNvrRuntime?

    private let prefs = PrefsStore.shared
    private let hudToastLabel = UILabel()
    private let cornerMenuButton = UIButton(type: .system)
    private let sceneLock = NSRecursiveLock()

    private var monoPanYaw: Float = 0
    private var monoPanPitch: Float = 0
    private var lastPanPoint: CGPoint = .zero

    private var wasPinched = [false, false]
    private var pressedButtonBySlot: [(panel: SpatialPanelNode, id: String)?] = [nil, nil]
    private var lastFrameTime: TimeInterval = 0
    private var fpsSmooth: Float = 60
    private var frameCounter: Int = 0
    private var keyboardTargetAction: ((String) -> Void)?

    private var speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))
    private let speechSynth = AVSpeechSynthesizer()
    private var recEngine: AVAudioEngine?
    private var recTask: SFSpeechRecognitionTask?
    private var isListening = false

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        prefs.stereoEnabled ? .landscape : .allButUpsideDown
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        StoragePaths.ensureDirectoriesAndSeedAssets()

        setupSceneAndEyes()
        setupSpatialWorld()
        setupOverlays()
        wireCallbacks()
        applyAllPrefs()

        headTracker.handConsumer = handTracker
        headTracker.onPassthroughPixelBuffer = { [weak self] pb in
            guard let self = self else { return }
            let needCamera = self.prefs.arCameraEnabled || self.prefs.envMode == 3 || self.prefs.envMode == 4
            guard needCamera else { return }
            self.frameCounter &+= 1
            if (self.frameCounter & 1) != 0 { return }
            autoreleasepool {
                let edgeMode = (self.prefs.envMode == 4)
                if let img = self.environments.makePassthroughImage(from: pb, edgeContourMode: edgeMode) {
                    DispatchQueue.main.async { self.passthroughView.image = img }
                }
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        headTracker.start()
        spatialUi.reloadNvrList()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        stopRecordingSpeechSafe()
        headTracker.stop()
        sceneLock.lock()
        vrGames.stop()
        luaRuntime?.stop()
        sceneLock.unlock()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        passthroughView.frame = b
        webOverlay.frame = b
        updateStereoLayout()

        if let io = view.window?.windowScene?.interfaceOrientation {
            switch io {
            case .landscapeRight: headTracker.visionOrientation = .up
            case .landscapeLeft: headTracker.visionOrientation = .down
            case .portrait: headTracker.visionOrientation = .right
            case .portraitUpsideDown: headTracker.visionOrientation = .left
            default: headTracker.visionOrientation = .up
            }
        }
    }

    // MARK: - Scene Setup
    private func setupSceneAndEyes() {
        passthroughView.contentMode = .scaleAspectFill
        passthroughView.isHidden = true
        view.addSubview(passthroughView)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1150
        sun.simdEulerAngles = SIMD3<Float>(-0.85, 0.42, 0)
        scene.rootNode.addChildNode(sun)

        let amb = SCNNode()
        amb.light = SCNLight()
        amb.light?.type = .ambient
        amb.light?.intensity = 460
        scene.rootNode.addChildNode(amb)

        let camL = SCNCamera(); camL.zNear = 0.04; camL.zFar = 4000; camL.fieldOfView = 72
        let camR = SCNCamera(); camR.zNear = 0.04; camR.zFar = 4000; camR.fieldOfView = 72
        leftCamNode.camera = camL
        rightCamNode.camera = camR
        headRigNode.simdPosition = SIMD3<Float>(0, 1.6, 0)
        headRigNode.addChildNode(leftCamNode)
        headRigNode.addChildNode(rightCamNode)

        let dot = SCNSphere(radius: 0.006)
        dot.firstMaterial?.lightingModel = .constant
        dot.firstMaterial?.diffuse.contents = UIColor(white: 1, alpha: 0.65)
        dot.firstMaterial?.readsFromDepthBuffer = false
        gazeReticleNode.geometry = dot
        gazeReticleNode.renderingOrder = 99
        gazeReticleNode.simdPosition = SIMD3<Float>(0, 0, -1.8)
        headRigNode.addChildNode(gazeReticleNode)

        scene.rootNode.addChildNode(headRigNode)

        for (v, cam, mask) in [(leftEyeView, leftCamNode, leftOpticsMaskLayer), (rightEyeView, rightCamNode, rightOpticsMaskLayer)] {
            v.scene = scene
            v.pointOfView = cam
            v.backgroundColor = .clear
            v.isPlaying = true
            v.antialiasingMode = .multisampling2X
            mask.fillRule = .evenOdd
            v.layer.mask = mask
            view.addSubview(v)
        }
        leftEyeView.delegate = self
    }

    private func setupSpatialWorld() {
        scene.rootNode.addChildNode(environments.rootNode)
        spatialUi.rootNode.simdPosition = SIMD3<Float>(0, 1.48, 0)
        scene.rootNode.addChildNode(spatialUi.rootNode)
        scene.rootNode.addChildNode(vrGames.rootNode)
        scene.rootNode.addChildNode(leftHandNode)
        scene.rootNode.addChildNode(rightHandNode)
    }

    private func setupOverlays() {
        webOverlay.frame = view.bounds
        webOverlay.onClose = { [weak self] in self?.returnToMenu() }
        view.addSubview(webOverlay)

        // Subtle corner return button (visible ONLY inside an active game/browser)
        cornerMenuButton.setTitle("⌂ Меню", for: .normal)
        cornerMenuButton.setTitleColor(.white, for: .normal)
        cornerMenuButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        cornerMenuButton.backgroundColor = UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 0.58)
        cornerMenuButton.layer.cornerRadius = 15
        cornerMenuButton.layer.borderWidth = 1.0
        cornerMenuButton.layer.borderColor = UIColor(white: 1.0, alpha: 0.24).cgColor
        cornerMenuButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        cornerMenuButton.translatesAutoresizingMaskIntoConstraints = false
        cornerMenuButton.isHidden = true
        cornerMenuButton.addTarget(self, action: #selector(menuPillTapped), for: .touchUpInside)
        view.addSubview(cornerMenuButton)

        hudToastLabel.textColor = UIColor.white
        hudToastLabel.backgroundColor = UIColor(red: 0.09, green: 0.11, blue: 0.15, alpha: 0.72)
        hudToastLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        hudToastLabel.textAlignment = .center
        hudToastLabel.layer.cornerRadius = 14
        hudToastLabel.clipsToBounds = true
        hudToastLabel.isHidden = true
        hudToastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hudToastLabel)

        NSLayoutConstraint.activate([
            cornerMenuButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            cornerMenuButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 14),
            hudToastLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            hudToastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hudToastLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 240),
            hudToastLabel.heightAnchor.constraint(equalToConstant: 30)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(screenTapped(_:)))
        view.addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(screenPanned(_:)))
        view.addGestureRecognizer(pan)
    }

    private func wireCallbacks() {
        spatialUi.onLaunchItem = { [weak self] item in self?.launchStoreItem(item) }
        spatialUi.onAddSite = { [weak self] in self?.promptAddCustomSite() }
        spatialUi.onToggleStereo = { [weak self] in self?.toggleStereoAction() }
        spatialUi.onToggleArCamera = { [weak self] in
            guard let self = self else { return }
            self.prefs.arCameraEnabled.toggle()
            self.applyAllPrefs()
        }
        spatialUi.onToggleHands = { [weak self] in
            guard let self = self else { return }
            self.prefs.handTrackingEnabled.toggle()
            self.applyAllPrefs()
        }
        spatialUi.onToggleHandLaser = { [weak self] in self?.toggleLaserAction() }
        spatialUi.onToggleGyro = { [weak self] in
            guard let self = self else { return }
            self.prefs.gyroEnabled.toggle()
            self.applyAllPrefs()
        }
        spatialUi.onToggle6Dof = { [weak self] in
            guard let self = self else { return }
            self.prefs.ar6DofEnabled.toggle()
            self.headTracker.useArKit6DoF = self.prefs.ar6DofEnabled
            self.applyAllPrefs()
        }
        spatialUi.onCycleOptics = { [weak self] in
            guard let self = self else { return }
            self.prefs.opticsProfile += 1
            self.applyAllPrefs()
        }
        spatialUi.onCycleEnvironment = { [weak self] in self?.cycleEnvAction() }
        spatialUi.onSelectEnvironment = { [weak self] mode in
            guard let self = self else { return }
            self.prefs.envMode = mode
            self.applyAllPrefs()
            self.showToast("Мир: \(self.prefs.envLabel())")
        }
        spatialUi.onCycleRoll = { [weak self] in
            guard let self = self else { return }
            self.prefs.screenRollDeg = (self.prefs.screenRollDeg + 90) % 360
            self.applyAllPrefs()
        }
        spatialUi.onOpenSearchKeyboard = { [weak self] in
            guard let self = self else { return }
            self.spatialUi.keyboardModeTitle = "Поиск в библиотеке"
            self.spatialUi.keyboardText = self.spatialUi.searchQuery
            self.keyboardTargetAction = { [weak self] txt in
                self?.spatialUi.searchQuery = txt
                self?.spatialUi.page = 0
                self?.spatialUi.centerHubPanel.markDirty()
            }
            self.spatialUi.showKeyboard = true
            self.spatialUi.markAllDirty()
        }
        spatialUi.onRecenter = { [weak self] in self?.recenterAction() }
        spatialUi.onExitGame = { [weak self] in self?.returnToMenu() }
        spatialUi.onScreenshot = { [weak self] in self?.takeScreenshot() }
        spatialUi.onImportNvr = { [weak self] in self?.openNvrPicker() }
        spatialUi.onLaunchNvr = { [weak self] url in self?.launchNvrUrl(url) }
        spatialUi.onDeleteNvr = { [weak self] url in
            try? FileManager.default.removeItem(at: url)
            self?.spatialUi.reloadNvrList()
            self?.showToast("Удалено: \(url.lastPathComponent)")
        }
        spatialUi.onCycleGameTrack = { [weak self] in
            guard let self = self else { return }
            if self.vrGames.activeId != nil {
                self.vrGames.cycleTrackOrMode()
            } else {
                self.cycleEnvAction()
            }
        }
        spatialUi.onRestartGame = { [weak self] in self?.vrGames.restart() }
        spatialUi.onStartVoice = { [weak self] in self?.toggleVoiceRecognition() }
        spatialUi.onAskGemini = { [weak self] prompt in self?.askGemini(prompt) }
        spatialUi.onKeyboardSubmit = { [weak self] text in
            guard let self = self else { return }
            if let cb = self.keyboardTargetAction {
                self.keyboardTargetAction = nil
                cb(text)
            } else {
                self.askGemini(text)
            }
        }

        vrGames.onScoreChanged = { [weak self] s, c in
            self?.spatialUi.score = s
            self?.spatialUi.combo = c
            self?.spatialUi.gameHudPanel.markDirty()
        }
    }

    // MARK: - Main 60Hz Loop
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt: Float
        if lastFrameTime > 0 {
            dt = min(0.05, max(0.001, Float(time - lastFrameTime)))
            fpsSmooth = fpsSmooth * 0.92 + (1.0 / dt) * 0.08
        } else {
            dt = 1.0 / 60.0
        }
        lastFrameTime = time
        spatialUi.fps = Int(round(fpsSmooth))

        var headMat = headTracker.headTransformMatrix()
        if !prefs.stereoEnabled && (abs(monoPanYaw) > 0.0001 || abs(monoPanPitch) > 0.0001) {
            let panQ = simd_quatf(angle: monoPanYaw, axis: SIMD3<Float>(0, 1, 0))
                * simd_quatf(angle: monoPanPitch, axis: SIMD3<Float>(1, 0, 0))
            headMat = headMat * simd_float4x4(panQ)
        }
        headMat.columns.3.y += prefs.playerHeightOffset
        headRigNode.simdTransform = headMat

        let ipdM = Float(prefs.ipdMm) * 0.001
        leftCamNode.simdPosition = SIMD3<Float>(-ipdM * 0.5, 0, 0)
        rightCamNode.simdPosition = SIMD3<Float>(ipdM * 0.5, 0, 0)

        let handsEnabled = prefs.handTrackingEnabled
        let hands = handsEnabled ? handTracker.snapshotHands() : [TrackedHandState(), TrackedHandState()]

        var activeHoveredPanel: [SpatialPanelNode: String] = [:]

        for (slot, handNode) in [(0, leftHandNode), (1, rightHandNode)] {
            let h = hands[slot]
            var hitWorld: SIMD3<Float>?
            var hitBtnPanel: SpatialPanelNode?
            var hitBtn: SpatialPanelButton?

            if h.tracked {
                let o4 = headMat * SIMD4<Float>(h.laserOriginHead.x, h.laserOriginHead.y, h.laserOriginHead.z, 1)
                let d4 = headMat * SIMD4<Float>(h.laserDirHead.x, h.laserDirHead.y, h.laserDirHead.z, 0)
                let orig = SIMD3<Float>(o4.x, o4.y, o4.z)
                let rawDir = SIMD3<Float>(d4.x, d4.y, d4.z)
                let dir = simd_length_squared(rawDir) > 1e-6 ? simd_normalize(rawDir) : SIMD3<Float>(0, 0, -1)

                let hits = scene.rootNode.hitTestWithSegment(
                    from: SCNVector3(orig.x, orig.y, orig.z),
                    to: SCNVector3(orig.x + dir.x * 6, orig.y + dir.y * 6, orig.z + dir.z * 6),
                    options: [
                        SCNHitTestOption.categoryBitMask.rawValue: (1 << 2),
                        SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.closest.rawValue
                    ]
                )
                if let first = hits.first, let panel = first.node as? SpatialPanelNode, !panel.isHidden {
                    hitWorld = SIMD3<Float>(Float(first.worldCoordinates.x), Float(first.worldCoordinates.y), Float(first.worldCoordinates.z))
                    let uv = first.textureCoordinates(withMappingChannel: 0)
                    if let btn = panel.buttonAt(uv: uv) {
                        hitBtn = btn
                        hitBtnPanel = panel
                        activeHoveredPanel[panel] = btn.id
                    }
                }

                let isPinchOrPoke = h.pinched || (hitWorld != nil && simd_distance(orig, hitWorld!) < 0.075)
                if isPinchOrPoke && !wasPinched[slot] {
                    if let hp = hitBtnPanel, let hb = hitBtn {
                        pressedButtonBySlot[slot] = (hp, hb.id)
                    }
                } else if !isPinchOrPoke && wasPinched[slot] {
                    if let pr = pressedButtonBySlot[slot], let hp = hitBtnPanel, let hb = hitBtn, hp === pr.panel && hb.id == pr.id {
                        pressedButtonBySlot[slot] = nil
                        DispatchQueue.main.async {
                            SynthAudioEngine.shared.playUiClick()
                            SynthAudioEngine.shared.vibrateLight()
                            hb.action()
                        }
                    } else {
                        pressedButtonBySlot[slot] = nil
                    }
                }
                wasPinched[slot] = isPinchOrPoke
            } else {
                wasPinched[slot] = false
                pressedButtonBySlot[slot] = nil
            }

            let showLaser = prefs.handLaserEnabled && spatialUi.showMainPanels
            handNode.update(hand: h, headTransform: headMat, hitWorldPos: hitWorld, overButton: hitBtn != nil, showLaser: showLaser)
        }

        // Gaze ray fallback hover (allows screen tapping when no hands in view)
        if !hands[0].tracked && !hands[1].tracked {
            let eyePos = SIMD3<Float>(headMat.columns.3.x, headMat.columns.3.y, headMat.columns.3.z)
            let rawFwd = SIMD3<Float>(-headMat.columns.2.x, -headMat.columns.2.y, -headMat.columns.2.z)
            let fwd = simd_length_squared(rawFwd) > 1e-6 ? simd_normalize(rawFwd) : SIMD3<Float>(0, 0, -1)
            let hits = scene.rootNode.hitTestWithSegment(
                from: SCNVector3(eyePos.x, eyePos.y, eyePos.z),
                to: SCNVector3(eyePos.x + fwd.x * 6, eyePos.y + fwd.y * 6, eyePos.z + fwd.z * 6),
                options: [
                    SCNHitTestOption.categoryBitMask.rawValue: (1 << 2),
                    SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.closest.rawValue
                ]
            )
            if let first = hits.first, let panel = first.node as? SpatialPanelNode, !panel.isHidden,
               let btn = panel.buttonAt(uv: first.textureCoordinates(withMappingChannel: 0)) {
                activeHoveredPanel[panel] = btn.id
            }
        }

        for p in spatialUi.allPanels {
            p.hoveredButtonId = activeHoveredPanel[p]
        }
        spatialUi.arStatus = headTracker.modeLabel
        let bLvl = UIDevice.current.batteryLevel
        spatialUi.batteryPercent = (bLvl >= 0) ? Int(round(bLvl * 100)) : -1

        DispatchQueue.main.async { [weak self] in
            self?.spatialUi.updateAndRedraw(now: time)
        }

        sceneLock.lock()
        vrGames.step(dt: dt, hands: hands, headTransform: headMat)
        luaRuntime?.step(dt: dt)
        sceneLock.unlock()
    }

    // MARK: - Launchers & Navigation
    private func launchStoreItem(_ item: StoreItemModel) {
        if item.url.hasPrefix("http://") || item.url.hasPrefix("https://") {
            sceneLock.lock()
            vrGames.stop()
            luaRuntime?.stop()
            luaRuntime = nil
            sceneLock.unlock()
            leftHandNode.saberModeColor = nil
            rightHandNode.saberModeColor = nil
            webOverlay.open(urlString: item.url, sbsEnabled: prefs.stereoEnabled)
            cornerMenuButton.isHidden = false
            return
        }

        webOverlay.close()
        sceneLock.lock()
        luaRuntime?.stop()
        luaRuntime = nil
        vrGames.start(gameId: item.id, title: item.title)
        sceneLock.unlock()

        spatialUi.showMainPanels = false
        spatialUi.showGemini = false
        spatialUi.showKeyboard = false
        spatialUi.activeGameId = item.id
        spatialUi.activeGameTitle = item.title
        spatialUi.score = 0
        spatialUi.combo = 1
        spatialUi.markAllDirty()
        cornerMenuButton.isHidden = false

        if vrGames.isSaberMode {
            leftHandNode.saberModeColor = UIColor(red: 1.0, green: 0.18, blue: 0.28, alpha: 1)
            rightHandNode.saberModeColor = UIColor(red: 0.14, green: 0.78, blue: 1.0, alpha: 1)
        } else {
            leftHandNode.saberModeColor = nil
            rightHandNode.saberModeColor = nil
        }
        showToast("Запущено: \(item.title)")
    }

    func launchNvrUrl(_ url: URL) {
        webOverlay.close()
        sceneLock.lock()
        vrGames.stop()
        luaRuntime?.stop()
        luaRuntime = nil
        sceneLock.unlock()

        leftHandNode.saberModeColor = nil
        rightHandNode.saberModeColor = nil
        spatialUi.showMainPanels = false
        spatialUi.showGemini = false
        spatialUi.showKeyboard = false
        spatialUi.activeGameTitle = url.deletingPathExtension().lastPathComponent
        spatialUi.score = 0
        spatialUi.combo = 1
        spatialUi.markAllDirty()
        cornerMenuButton.isHidden = false

        let rt = LuaNvrRuntime(
            nvrUrl: url,
            scene: scene,
            headPositionProvider: { [weak self] in
                guard let m = self?.headTracker.headTransformMatrix() else { return .zero }
                return SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z)
            },
            headDirectionProvider: { [weak self] in
                guard let m = self?.headTracker.headTransformMatrix() else { return SIMD3<Float>(0, 0, -1) }
                let raw = SIMD3<Float>(-m.columns.2.x, -m.columns.2.y, -m.columns.2.z)
                return simd_length_squared(raw) > 1e-6 ? simd_normalize(raw) : SIMD3<Float>(0, 0, -1)
            },
            hudTextHandler: { [weak self] msg in
                DispatchQueue.main.async { self?.showToast(msg) }
            },
            scoreHandler: { [weak self] sc in
                DispatchQueue.main.async {
                    self?.spatialUi.score = sc
                    self?.spatialUi.gameHudPanel.markDirty()
                }
            }
        )
        sceneLock.lock()
        luaRuntime = rt
        rt?.start()
        sceneLock.unlock()
        showToast("FTVR запущен: \(url.lastPathComponent)")
    }

    @objc private func menuPillTapped() {
        returnToMenu()
    }

    private func returnToMenu() {
        webOverlay.close()
        sceneLock.lock()
        vrGames.stop()
        luaRuntime?.stop()
        luaRuntime = nil
        sceneLock.unlock()
        leftHandNode.saberModeColor = nil
        rightHandNode.saberModeColor = nil
        spatialUi.showMainPanels = true
        cornerMenuButton.isHidden = true
        spatialUi.markAllDirty()
        applyAllPrefs()
    }

    // MARK: - Actions & Settings
    private func applyAllPrefs() {
        headTracker.useArKit6DoF = prefs.ar6DofEnabled
        headTracker.useCameraHands = prefs.handTrackingEnabled || prefs.arCameraEnabled || prefs.envMode == 3 || prefs.envMode == 4

        let showCamera = prefs.arCameraEnabled || prefs.envMode == 3 || prefs.envMode == 4
        passthroughView.isHidden = !showCamera
        environments.apply(envMode: prefs.envMode, scene: scene, passthroughActive: prefs.arCameraEnabled)

        updateStereoLayout()
        spatialUi.markAllDirty()
    }

    private func updateStereoLayout() {
        let b = view.bounds
        let sbs = prefs.stereoEnabled
        rightEyeView.isHidden = !sbs
        if sbs {
            leftEyeView.frame = CGRect(x: 0, y: 0, width: b.width * 0.5, height: b.height)
            rightEyeView.frame = CGRect(x: b.width * 0.5, y: 0, width: b.width * 0.5, height: b.height)
        } else {
            leftEyeView.frame = b
        }

        let rollRad = CGFloat(prefs.screenRollDeg) * .pi / 180.0
        leftEyeView.transform = CGAffineTransform(rotationAngle: rollRad)
        rightEyeView.transform = CGAffineTransform(rotationAngle: rollRad)

        // Apply Cardboard / Shinecon binocular aperture mask
        for (v, mask) in [(leftEyeView, leftOpticsMaskLayer), (rightEyeView, rightOpticsMaskLayer)] {
            if prefs.opticsProfile == 2 || !sbs {
                mask.path = nil
                v.layer.mask = nil
            } else {
                let inset: CGFloat = prefs.opticsProfile == 0 ? 18 : 6
                let cr: CGFloat = prefs.opticsProfile == 0 ? min(v.bounds.width, v.bounds.height) * 0.45 : 36
                mask.frame = v.bounds
                mask.path = UIBezierPath(roundedRect: v.bounds.insetBy(dx: inset, dy: inset), cornerRadius: cr).cgPath
                v.layer.mask = mask
            }
        }
    }

    @objc private func toggleStereoAction() {
        prefs.stereoEnabled.toggle()
        applyAllPrefs()
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    @objc private func cycleEnvAction() {
        prefs.envMode += 1
        applyAllPrefs()
        showToast("Мир: \(prefs.envLabel())")
    }

    @objc private func toggleLaserAction() {
        prefs.handLaserEnabled.toggle()
        applyAllPrefs()
        showToast("Луч рук: \(prefs.handLaserEnabled ? "ВКЛ" : "ВЫКЛ")")
    }

    @objc private func recenterAction() {
        monoPanYaw = 0
        monoPanPitch = 0
        headTracker.recenter()
        let hm = headTracker.headTransformMatrix()
        let rawFwd = SIMD3<Float>(-hm.columns.2.x, 0, -hm.columns.2.z)
        let fwd = simd_length_squared(rawFwd) > 1e-6 ? simd_normalize(rawFwd) : SIMD3<Float>(0, 0, -1)
        let yaw = atan2(-fwd.x, -fwd.z)
        spatialUi.rootNode.simdPosition = SIMD3<Float>(hm.columns.3.x, 1.48 + prefs.playerHeightOffset, hm.columns.3.z)
        spatialUi.rootNode.simdOrientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        showToast("Вид и меню отцентрированы")
    }

    @objc private func screenTapped(_ sender: UITapGestureRecognizer) {
        if !prefs.stereoEnabled {
            let pt = sender.location(in: leftEyeView)
            let hits = leftEyeView.hitTest(pt, options: [
                SCNHitTestOption.categoryBitMask.rawValue: (1 << 2),
                SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.closest.rawValue
            ])
            if let first = hits.first, let panel = first.node as? SpatialPanelNode, !panel.isHidden,
               let btn = panel.buttonAt(uv: first.textureCoordinates(withMappingChannel: 0)) {
                SynthAudioEngine.shared.playUiClick()
                btn.action()
                return
            }
        }

        // Trigger whichever panel button is currently targeted by gaze/laser
        if let hitPanel = spatialUi.allPanels.first(where: { !$0.isHidden && $0.hoveredButtonId != nil }),
           let id = hitPanel.hoveredButtonId,
           let btn = hitPanel.buttons.first(where: { $0.id == id }) {
            SynthAudioEngine.shared.playUiClick()
            btn.action()
        }
    }

    @objc private func screenPanned(_ sender: UIPanGestureRecognizer) {
        guard !prefs.stereoEnabled else { return }
        let pt = sender.translation(in: view)
        if sender.state == .began {
            lastPanPoint = .zero
            return
        }
        let dx = Float(pt.x - lastPanPoint.x)
        let dy = Float(pt.y - lastPanPoint.y)
        lastPanPoint = pt
        monoPanYaw += dx * 0.0042
        monoPanPitch = max(-1.1, min(1.1, monoPanPitch + dy * 0.0036))
    }

    @objc private func openQuickSettings() {
        let ac = UIAlertController(title: "Настройки PocketVR OS", message: "Среда: \(prefs.envLabel()) • Руки: \(prefs.handTrackingEnabled ? "ВКЛ" : "ВЫКЛ") • Оптика: \(prefs.opticsLabel())", preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "🔑 Ввести Gemini API-ключ", style: .default) { [weak self] _ in self?.promptGeminiKey() })
        ac.addAction(UIAlertAction(title: "🌐 Добавить свой сайт", style: .default) { [weak self] _ in self?.promptAddCustomSite() })
        ac.addAction(UIAlertAction(title: "📦 Импорт .FTVR из Файлов", style: .default) { [weak self] _ in self?.openNvrPicker() })
        ac.addAction(UIAlertAction(title: "👁 Профиль оптики (\(prefs.opticsLabel()))", style: .default) { [weak self] _ in
            self?.prefs.opticsProfile += 1; self?.applyAllPrefs()
        })
        ac.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        present(ac, animated: true)
    }

    private func promptGeminiKey() {
        let ac = UIAlertController(title: "Gemini API Key", message: "Получите бесплатный ключ в Google AI Studio", preferredStyle: .alert)
        ac.addTextField { tf in
            tf.placeholder = "AIza..."
            tf.text = self.prefs.geminiApiKey
        }
        ac.addAction(UIAlertAction(title: "Сохранить", style: .default) { [weak self] _ in
            self?.prefs.geminiApiKey = ac.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self?.showToast("Gemini API ключ сохранён")
        })
        ac.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(ac, animated: true)
    }

    private func promptAddCustomSite() {
        let ac = UIAlertController(title: "Добавить сайт в VR", message: "Введите название и URL адрес", preferredStyle: .alert)
        ac.addTextField { $0.placeholder = "Название (например, Twitch)" }
        ac.addTextField { $0.placeholder = "https://..." }
        ac.addAction(UIAlertAction(title: "Добавить", style: .default) { [weak self] _ in
            guard let self = self,
                  let name = ac.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  let url = ac.textFields?.last?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else { return }
            var list = self.prefs.customApps
            list.append(StoreItemModel(id: "site_\(Int(Date().timeIntervalSince1970))", title: name, category: "Сайт VR", url: url, iconType: "WEB", description: "Пользовательский сайт в VR"))
            self.prefs.customApps = list
            self.spatialUi.centerHubPanel.markDirty()
        })
        ac.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(ac, animated: true)
    }

    // MARK: - Gemini AI & Voice
    private func askGemini(_ question: String) {
        let key = prefs.geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            let reply = offlineGeminiAnswer(question)
            spatialUi.geminiResponse = reply
            spatialUi.geminiPanel.markDirty()
            speakText(reply)
            return
        }

        spatialUi.geminiResponse = "⏳ Спрашиваю Gemini (\(prefs.geminiModel))..."
        spatialUi.geminiPanel.markDirty()

        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(prefs.geminiModel):generateContent?key=\(key)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "contents": [["parts": [["text": "Ты встроенный ИИ-помощник PocketVR OS. Отвечай кратко по-русски. Вопрос: \(question)"]]]]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { [weak self] data, _, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let data = data,
                   let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let cands = json["candidates"] as? [[String: Any]],
                   let content = cands.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]],
                   let txt = parts.first?["text"] as? String {
                    self.spatialUi.geminiResponse = txt
                    self.speakText(txt)
                } else {
                    self.spatialUi.geminiResponse = "Ошибка Gemini: \(err?.localizedDescription ?? "проверьте ключ/интернет")"
                }
                self.spatialUi.geminiPanel.markDirty()
            }
        }.resume()
    }

    private func offlineGeminiAnswer(_ q: String) -> String {
        let low = q.lowercased()
        if low.contains("ход") || low.contains("рук") {
            return "🚶 Включай ARKit 6DoF — ты можешь ходить по комнате в реальном масштабе.\n🖐 Трекинг рук: смотри в центр меню, наводи луч пальцем и своди большой+указательный палец для нажатия. В режиме Моно нажимай прямо по иконкам и свайпай для обзора."
        }
        if low.contains("saber") || low.contains("ftvr") || low.contains("nvr") {
            return "⚔ Beat Saber встроен в Каталог VR (руби кубы взмахами рук). А .FTVR — пакеты 3D-игр на Lua 5.4: добавляй свои через '+ Импорт .FTVR' или приложение «Файлы»!"
        }
        return "🌌 Доступны 9 миров (включая светлую Студию Loft, Космос, Киберпанк, Комнату, MR, Контур, Синтвейв, Аврору и Матрицу), VR-игры, SBS-браузер и 3D-руки!\nДобавь Gemini API-ключ в Настройках для онлайн-ответов."
    }

    private func speakText(_ text: String) {
        let ut = AVSpeechUtterance(string: text)
        ut.voice = AVSpeechSynthesisVoice(language: "ru-RU")
        ut.rate = 0.50
        speechSynth.stopSpeaking(at: .immediate)
        speechSynth.speak(ut)
    }

    private func toggleVoiceRecognition() {
        if isListening {
            stopRecordingSpeechSafe()
            showToast("Голос остановлен")
            return
        }
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self, status == .authorized else {
                    self?.showToast("Разрешите доступ к речи в настройках iPhone")
                    return
                }
                self.startRecordingSpeech()
            }
        }
    }

    private func stopRecordingSpeechSafe() {
        if let eng = recEngine {
            if eng.isRunning { eng.stop() }
            eng.inputNode.removeTap(onBus: 0)
        }
        recTask?.cancel()
        recTask = nil
        recEngine = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func startRecordingSpeech() {
        stopRecordingSpeechSafe()
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            showToast("Распознавание речи временно недоступно")
            return
        }
        do {
            let sess = AVAudioSession.sharedInstance()
            try sess.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth])
            try sess.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = false
            let node = engine.inputNode
            let fmt = node.outputFormat(forBus: 0)
            guard fmt.sampleRate > 0 && fmt.channelCount > 0 else {
                showToast("Микрофон недоступен")
                return
            }
            node.removeTap(onBus: 0)
            node.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in req.append(buf) }
            engine.prepare()
            try engine.start()
            self.recEngine = engine
            self.isListening = true
            showToast("🎙️ Слушаю... говорите")

            recTask = recognizer.recognitionTask(with: req) { [weak self] res, err in
                if let res = res, res.isFinal {
                    let text = res.bestTranscription.formattedString
                    DispatchQueue.main.async {
                        self?.stopRecordingSpeechSafe()
                        self?.askGemini(text)
                    }
                } else if err != nil {
                    DispatchQueue.main.async {
                        self?.stopRecordingSpeechSafe()
                    }
                }
            }
        } catch {
            stopRecordingSpeechSafe()
            showToast("Ошибка микрофона")
        }
    }

    // MARK: - Files / Screenshot
    private func openNvrPicker() {
        let ftvrType = UTType(filenameExtension: "ftvr") ?? .zip
        let nvrType = UTType(filenameExtension: "nvr") ?? .zip
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [ftvrType, nvrType, .zip], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let src = urls.first else { return }
        var dstName = src.lastPathComponent
        if dstName.lowercased().hasSuffix(".nvr") {
            dstName = String(dstName.dropLast(4)) + ".ftvr"
        }
        let dst = StoragePaths.gamesDir.appendingPathComponent(dstName)
        try? FileManager.default.removeItem(at: dst)
        do {
            try FileManager.default.copyItem(at: src, to: dst)
            spatialUi.reloadNvrList()
            launchNvrUrl(dst)
        } catch {
            showToast("Ошибка импорта .FTVR")
        }
    }

    private func takeScreenshot() {
        let performSave: () -> Void = { [weak self] in
            guard let self = self else { return }
            let img = self.leftEyeView.snapshot()
            UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
            self.showToast("📸 Скриншот сохранён в Фото")
        }
        let cur = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if cur == .authorized || cur == .limited {
            performSave()
        } else {
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
                DispatchQueue.main.async {
                    if status == .authorized || status == .limited {
                        performSave()
                    } else {
                        self?.showToast("Разрешите сохранение в Фото в Настройках iPhone")
                    }
                }
            }
        }
    }

    private func showToast(_ text: String) {
        hudToastLabel.text = "  \(text)  "
        hudToastLabel.isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            if self?.hudToastLabel.text == "  \(text)  " {
                self?.hudToastLabel.isHidden = true
            }
        }
    }
}
