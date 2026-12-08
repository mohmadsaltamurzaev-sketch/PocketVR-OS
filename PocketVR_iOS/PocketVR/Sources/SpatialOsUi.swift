import Foundation
import SceneKit
import UIKit

/// Complete 7-panel PocketVR OS spatial interface (`leftStorePanel`, `centerHubPanel`, `rightControlPanel`,
/// `bottomDockPanel`, `gameHudPanel`, `keyboardPanel`, `geminiPanel`) mirroring Android `SpatialUiManager.kt`.
final class SpatialOsUi {
    let rootNode = SCNNode()

    var leftStorePanel: SpatialPanelNode!
    var centerHubPanel: SpatialPanelNode!
    var rightControlPanel: SpatialPanelNode!
    var bottomDockPanel: SpatialPanelNode!
    var gameHudPanel: SpatialPanelNode!
    var keyboardPanel: SpatialPanelNode!
    var geminiPanel: SpatialPanelNode!

    var allPanels: [SpatialPanelNode] {
        [leftStorePanel, centerHubPanel, rightControlPanel, bottomDockPanel, gameHudPanel, keyboardPanel, geminiPanel]
    }

    enum LeftTab { case store, nvr }
    var leftTab: LeftTab = .store
    var storePage: Int = 0
    var nvrPage: Int = 0
    var fps: Int = 60
    var arStatus: String = "ARKit 6DoF"
    var activeGameTitle: String = ""
    var activeGameId: String = ""
    var score: Int = 0
    var combo: Int = 0
    var showMainPanels: Bool = true
    var showGemini: Bool = false
    var showKeyboard: Bool = false
    var geminiResponse: String = "✨ Привет! Я Gemini — твой ИИ в пространстве PocketVR.\nДобавь API-ключ в Настройках или нажми быстрый вопрос ниже."
    var keyboardText: String = ""
    var keyboardLayout: String = "RU"
    var keyboardModeTitle: String = "Ввод запроса / URL"
    var nvrGames: [(name: String, url: URL, sizeKb: Int)] = []

    // Callbacks wired by VrMainViewController
    var onLaunchItem: ((StoreItemModel) -> Void)?
    var onAddSite: (() -> Void)?
    var onToggleStereo: (() -> Void)?
    var onToggleArCamera: (() -> Void)?
    var onToggleHands: (() -> Void)?
    var onToggleHandLaser: (() -> Void)?
    var onToggleGyro: (() -> Void)?
    var onToggle6Dof: (() -> Void)?
    var onCycleOptics: (() -> Void)?
    var onRecenter: (() -> Void)?
    var onExitGame: (() -> Void)?
    var onCycleEnvironment: (() -> Void)?
    var onScreenshot: (() -> Void)?
    var onStartVoice: (() -> Void)?
    var onAskGemini: ((String) -> Void)?
    var onKeyboardSubmit: ((String) -> Void)?
    var onLaunchNvr: ((URL) -> Void)?
    var onDeleteNvr: ((URL) -> Void)?
    var onImportNvr: (() -> Void)?
    var onCycleRoll: (() -> Void)?
    var onCycleGameTrack: (() -> Void)?
    var onRestartGame: (() -> Void)?

    private let prefs = PrefsStore.shared
    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    init() {
        buildPanels()
        syncVisibility()
    }

    func reloadNvrList() {
        nvrGames = StoragePaths.installedNvrUrls().map { url in
            let sz = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0) / 1024
            return (url.deletingPathExtension().lastPathComponent, url, max(1, sz))
        }
        leftStorePanel.markDirty()
    }

    func markAllDirty() {
        allPanels.forEach { $0.markDirty() }
    }

    func syncVisibility() {
        let inMenu = showMainPanels && !showGemini
        leftStorePanel.isHidden = !inMenu
        centerHubPanel.isHidden = !inMenu
        rightControlPanel.isHidden = !inMenu
        geminiPanel.isHidden = !(showMainPanels && showGemini)
        bottomDockPanel.isHidden = !showMainPanels
        gameHudPanel.isHidden = showMainPanels
        keyboardPanel.isHidden = !showKeyboard
    }

    func updateAndRedraw(now: TimeInterval) {
        syncVisibility()
        for p in allPanels where !p.isHidden {
            let period: TimeInterval = (p.panelId == "hub" || p.panelId == "gamehud" || p.panelId == "controls") ? 0.5 : 0
            p.redrawIfNeeded(now: now, periodicSeconds: period)
        }
    }

    private func buildPanels() {
        leftStorePanel = SpatialPanelNode(
            id: "store", widthMeters: 1.24, heightMeters: 0.88, curveRadius: 2.4,
            cw: 760, ch: 540, angleDeg: -37.0, posY: 0.24, arcDist: 2.25
        ) { [weak self] panel, ctx, sz in
            self?.drawLeftStore(panel: panel, ctx: ctx, sz: sz)
        }

        centerHubPanel = SpatialPanelNode(
            id: "hub", widthMeters: 1.36, heightMeters: 0.88, curveRadius: 2.4,
            cw: 860, ch: 540, angleDeg: 0, posY: 0.24, arcDist: 2.25
        ) { [weak self] panel, ctx, sz in
            self?.drawCenterHub(panel: panel, ctx: ctx, sz: sz)
        }

        rightControlPanel = SpatialPanelNode(
            id: "controls", widthMeters: 1.24, heightMeters: 0.88, curveRadius: 2.4,
            cw: 760, ch: 540, angleDeg: 37.0, posY: 0.24, arcDist: 2.25
        ) { [weak self] panel, ctx, sz in
            self?.drawRightControls(panel: panel, ctx: ctx, sz: sz)
        }

        bottomDockPanel = SpatialPanelNode(
            id: "dock", widthMeters: 1.18, heightMeters: 0.21, curveRadius: 2.4,
            cw: 780, ch: 136, angleDeg: 0, posY: -0.38, arcDist: 2.02, tiltXDeg: -10.0
        ) { [weak self] panel, ctx, sz in
            self?.drawBottomDock(panel: panel, ctx: ctx, sz: sz)
        }

        gameHudPanel = SpatialPanelNode(
            id: "gamehud", widthMeters: 1.32, heightMeters: 0.29, curveRadius: 3.0,
            cw: 820, ch: 180, angleDeg: 0, posY: 0.96, arcDist: 2.50
        ) { [weak self] panel, ctx, sz in
            self?.drawGameHud(panel: panel, ctx: ctx, sz: sz)
        }

        keyboardPanel = SpatialPanelNode(
            id: "keyboard", widthMeters: 1.25, heightMeters: 0.58, curveRadius: 2.0,
            cw: 860, ch: 420, angleDeg: 0, posY: -0.32, arcDist: 1.35, tiltXDeg: -30.0
        ) { [weak self] panel, ctx, sz in
            self?.drawKeyboard(panel: panel, ctx: ctx, sz: sz)
        }

        geminiPanel = SpatialPanelNode(
            id: "geminipanel", widthMeters: 1.34, heightMeters: 0.88, curveRadius: 2.4,
            cw: 860, ch: 540, angleDeg: 0, posY: 0.24, arcDist: 2.25
        ) { [weak self] panel, ctx, sz in
            self?.drawGemini(panel: panel, ctx: ctx, sz: sz)
        }

        allPanels.forEach { rootNode.addChildNode($0) }
    }

    // MARK: - Shared Drawing Helpers
    private func drawGlassBackground(ctx: CGContext, sz: CGSize, accent: UIColor = UIColor(red: 0.22, green: 0.74, blue: 0.98, alpha: 0.72)) {
        UIGraphicsPushContext(ctx)
        let r = CGRect(origin: .zero, size: sz).insetBy(dx: 4, dy: 4)
        UIColor(red: 0.045, green: 0.075, blue: 0.145, alpha: 0.92).setFill()
        let path = UIBezierPath(roundedRect: r, cornerRadius: 28)
        path.fill()
        accent.setStroke()
        path.lineWidth = 3.0
        path.stroke()
        UIGraphicsPopContext()
    }

    private func drawPillButton(
        panel: SpatialPanelNode, id: String, rect: CGRect,
        title: String, subtitle: String? = nil, badge: String? = nil,
        active: Bool = false, danger: Bool = false, fontSize: CGFloat = 18,
        action: @escaping () -> Void
    ) {
        let hovered = (panel.hoveredButtonId == id)
        panel.addButton(id, rect: rect, action: action)

        let bg: UIColor
        let border: UIColor
        if danger {
            bg = hovered ? UIColor(red: 0.82, green: 0.20, blue: 0.26, alpha: 0.90) : UIColor(red: 0.55, green: 0.14, blue: 0.20, alpha: 0.65)
            border = UIColor(red: 1.0, green: 0.45, blue: 0.52, alpha: 0.85)
        } else if active {
            bg = hovered ? UIColor(red: 0.14, green: 0.56, blue: 0.92, alpha: 0.94) : UIColor(red: 0.10, green: 0.40, blue: 0.72, alpha: 0.82)
            border = UIColor(red: 0.42, green: 0.92, blue: 1.0, alpha: 0.95)
        } else {
            bg = hovered ? UIColor(white: 1.0, alpha: 0.26) : UIColor(white: 1.0, alpha: 0.12)
            border = hovered ? UIColor(red: 0.42, green: 0.90, blue: 1.0, alpha: 0.92) : UIColor(white: 1.0, alpha: 0.28)
        }

        let p = UIBezierPath(roundedRect: rect, cornerRadius: 16)
        bg.setFill(); p.fill()
        border.setStroke(); p.lineWidth = hovered ? 3.2 : 1.6; p.stroke()

        var textX = rect.minX + 14
        if let badge = badge {
            let bRect = CGRect(x: rect.minX + 12, y: rect.midY - 14, width: 64, height: 28)
            UIColor(red: 0.14, green: 0.68, blue: 0.96, alpha: 0.28).setFill()
            UIBezierPath(roundedRect: bRect, cornerRadius: 8).fill()
            drawText(badge, in: bRect, size: 12, weight: .bold, color: UIColor(red: 0.48, green: 0.92, blue: 1, alpha: 1), align: .center)
            textX = bRect.maxX + 12
        }

        if let sub = subtitle {
            drawText(title, in: CGRect(x: textX, y: rect.minY + 10, width: rect.maxX - textX - 12, height: 26), size: fontSize, weight: .bold, color: .white, align: .left)
            drawText(sub, in: CGRect(x: textX, y: rect.minY + 38, width: rect.maxX - textX - 12, height: 24), size: max(13, fontSize - 5), weight: .regular, color: UIColor(white: 0.82, alpha: 1), align: .left)
        } else {
            drawText(title, in: CGRect(x: badge == nil ? rect.minX + 8 : textX, y: rect.minY, width: badge == nil ? rect.width - 16 : rect.maxX - textX - 8, height: rect.height), size: fontSize, weight: .semibold, color: .white, align: badge == nil ? .center : .left)
        }
    }

    private func drawText(_ text: String, in rect: CGRect, size: CGFloat, weight: UIFont.Weight, color: UIColor, align: NSTextAlignment) {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        let s = text as NSString
        let bound = s.boundingRect(with: CGSize(width: rect.width, height: rect.height), options: [.usesLineFragmentOrigin], attributes: attrs, context: nil)
        let yOff = rect.minY + max(0, (rect.height - bound.height) * 0.5)
        s.draw(in: CGRect(x: rect.minX, y: yOff, width: rect.width, height: bound.height + 2), withAttributes: attrs)
    }

    // MARK: - Panel 1: Left Store & .NVR Library
    private func drawLeftStore(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawGlassBackground(ctx: ctx, sz: sz)
        UIGraphicsPushContext(ctx)

        drawText("Каталог VR Игр и .NVR", in: CGRect(x: 24, y: 18, width: 340, height: 34), size: 24, weight: .bold, color: .white, align: .left)

        drawPillButton(panel: panel, id: "tab_store", rect: CGRect(x: 24, y: 62, width: 170, height: 44), title: "VR Игры", active: leftTab == .store, fontSize: 17) { [weak self] in
            self?.leftTab = .store; self?.leftStorePanel.markDirty()
        }
        drawPillButton(panel: panel, id: "tab_nvr", rect: CGRect(x: 206, y: 62, width: 180, height: 44), title: ".NVR (\(nvrGames.count))", active: leftTab == .nvr, fontSize: 17) { [weak self] in
            self?.reloadNvrList(); self?.leftTab = .nvr; self?.leftStorePanel.markDirty()
        }

        if leftTab == .store {
            drawPillButton(panel: panel, id: "add_site", rect: CGRect(x: 520, y: 62, width: 216, height: 44), title: "+ Добавить сайт", active: false, fontSize: 16) { [weak self] in
                self?.onAddSite?()
            }
            let items = StoreCatalog.allItems(prefs: prefs)
            let perPage = 4
            let totalPages = max(1, (items.count + perPage - 1) / perPage)
            storePage = min(max(0, storePage), totalPages - 1)
            let slice = items.dropFirst(storePage * perPage).prefix(perPage)
            var y: CGFloat = 122
            for item in slice {
                let rowR = CGRect(x: 24, y: y, width: 576, height: 78)
                drawPillButton(panel: panel, id: "st_\(item.id)", rect: rowR, title: item.title, subtitle: "\(item.category) • \(item.description)", badge: item.iconType, fontSize: 18) { [weak self] in
                    self?.onLaunchItem?(item)
                }
                let actTitle = item.url.hasPrefix("http") ? "Открыть" : "Играть"
                drawPillButton(panel: panel, id: "play_\(item.id)", rect: CGRect(x: 612, y: y, width: 124, height: 78), title: actTitle, active: true, fontSize: 17) { [weak self] in
                    self?.onLaunchItem?(item)
                }
                y += 88
            }
            drawPillButton(panel: panel, id: "store_prev", rect: CGRect(x: 24, y: 478, width: 150, height: 42), title: "◀ Назад", fontSize: 16) { [weak self] in
                guard let self = self else { return }
                self.storePage = (self.storePage - 1 + totalPages) % totalPages
                self.leftStorePanel.markDirty()
            }
            drawText("Стр. \(storePage + 1) из \(totalPages) (Всего: \(items.count))", in: CGRect(x: 184, y: 478, width: 392, height: 42), size: 16, weight: .medium, color: UIColor(white: 0.8, alpha: 1), align: .center)
            drawPillButton(panel: panel, id: "store_next", rect: CGRect(x: 586, y: 478, width: 150, height: 42), title: "Вперёд ▶", fontSize: 16) { [weak self] in
                guard let self = self else { return }
                self.storePage = (self.storePage + 1) % totalPages
                self.leftStorePanel.markDirty()
            }
        } else {
            drawPillButton(panel: panel, id: "nvr_import", rect: CGRect(x: 520, y: 62, width: 216, height: 44), title: "+ Импорт .nvr", active: true, fontSize: 16) { [weak self] in
                self?.onImportNvr?()
            }
            let perPage = 4
            let totalPages = max(1, (nvrGames.count + perPage - 1) / perPage)
            nvrPage = min(max(0, nvrPage), totalPages - 1)
            let slice = nvrGames.dropFirst(nvrPage * perPage).prefix(perPage)
            if slice.isEmpty {
                drawText("Библиотека .NVR пуста\nНажмите '+ Импорт .nvr' или добавьте через Файлы", in: CGRect(x: 40, y: 200, width: 680, height: 120), size: 20, weight: .medium, color: UIColor(white: 0.78, alpha: 1), align: .center)
            } else {
                var y: CGFloat = 122
                for (idx, g) in slice.enumerated() {
                    let gid = "\(nvrPage * perPage + idx)"
                    drawPillButton(panel: panel, id: "nvr_row_\(gid)", rect: CGRect(x: 24, y: y, width: 472, height: 78), title: g.name, subtitle: "Архив .NVR • \(g.sizeKb) КБ", badge: "NVR", fontSize: 18) { [weak self] in
                        self?.onLaunchNvr?(g.url)
                    }
                    drawPillButton(panel: panel, id: "nvr_play_\(gid)", rect: CGRect(x: 506, y: y, width: 112, height: 78), title: "Играть", active: true, fontSize: 16) { [weak self] in
                        self?.onLaunchNvr?(g.url)
                    }
                    drawPillButton(panel: panel, id: "nvr_del_\(gid)", rect: CGRect(x: 626, y: y, width: 110, height: 78), title: "Удалить", danger: true, fontSize: 15) { [weak self] in
                        self?.onDeleteNvr?(g.url)
                    }
                    y += 88
                }
            }
            drawPillButton(panel: panel, id: "nvr_prev", rect: CGRect(x: 24, y: 478, width: 150, height: 42), title: "◀ Назад", fontSize: 16) { [weak self] in
                guard let self = self else { return }
                self.nvrPage = (self.nvrPage - 1 + totalPages) % totalPages
                self.leftStorePanel.markDirty()
            }
            drawText(".NVR Стр. \(nvrPage + 1) / \(totalPages)", in: CGRect(x: 184, y: 478, width: 392, height: 42), size: 16, weight: .medium, color: UIColor(white: 0.8, alpha: 1), align: .center)
            drawPillButton(panel: panel, id: "nvr_next", rect: CGRect(x: 586, y: 478, width: 150, height: 42), title: "Вперёд ▶", fontSize: 16) { [weak self] in
                guard let self = self else { return }
                self.nvrPage = (self.nvrPage + 1) % totalPages
                self.leftStorePanel.markDirty()
            }
        }
        UIGraphicsPopContext()
    }

    // MARK: - Panel 2: Center Hub
    private func drawCenterHub(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawGlassBackground(ctx: ctx, sz: sz)
        UIGraphicsPushContext(ctx)

        let clock = timeFormatter.string(from: Date())
        drawText("PocketVR OS  •  \(clock)  •  \(fps) FPS", in: CGRect(x: 28, y: 20, width: 520, height: 38), size: 25, weight: .bold, color: .white, align: .left)

        drawPillButton(panel: panel, id: "hub_gemini", rect: CGRect(x: 560, y: 18, width: 144, height: 42), title: "✨ Gemini AI", active: showGemini, fontSize: 15) { [weak self] in
            self?.showGemini = true; self?.markAllDirty()
        }
        drawPillButton(panel: panel, id: "hub_kbd", rect: CGRect(x: 714, y: 18, width: 120, height: 42), title: "⌨ Ввод", active: showKeyboard, fontSize: 15) { [weak self] in
            self?.showKeyboard.toggle(); self?.markAllDirty()
        }

        // Featured Beat Saber Hero Banner
        let hero = CGRect(x: 28, y: 74, width: 806, height: 112)
        let heroGrad = UIBezierPath(roundedRect: hero, cornerRadius: 20)
        UIColor(red: 0.08, green: 0.22, blue: 0.44, alpha: 0.85).setFill(); heroGrad.fill()
        UIColor(red: 0.28, green: 0.86, blue: 1.0, alpha: 0.80).setStroke(); heroGrad.lineWidth = 2; heroGrad.stroke()
        drawText("Beat Saber VR  •  Дуал-сабли в твоих руках", in: CGRect(x: 48, y: 92, width: 540, height: 32), size: 22, weight: .bold, color: .white, align: .left)
        drawText("Разрубайте летящие кубы руками под ритм-синтезатор прямо в VR!", in: CGRect(x: 48, y: 128, width: 540, height: 28), size: 16, weight: .regular, color: UIColor(white: 0.85, alpha: 1), align: .left)
        drawPillButton(panel: panel, id: "hub_saber_btn", rect: CGRect(x: 646, y: 94, width: 166, height: 72), title: "▶ Играть", active: true, fontSize: 20) { [weak self] in
            if let s = StoreCatalog.builtInItems.first(where: { $0.id == "vrgameshub" }) { self?.onLaunchItem?(s) }
        }

        drawText("Быстрый запуск VR-хитов и браузера:", in: CGRect(x: 28, y: 202, width: 600, height: 28), size: 17, weight: .semibold, color: UIColor(red: 0.65, green: 0.90, blue: 1, alpha: 1), align: .left)

        let featuredIds = ["basket100", "candyhunt", "archery", "airhockey", "youtube", "roblox"]
        let items = featuredIds.compactMap { id in StoreCatalog.builtInItems.first { $0.id == id } }
        for (i, item) in items.enumerated() {
            let col = i % 2
            let row = i / 2
            let x = CGFloat(28 + col * 408)
            let y = CGFloat(242 + row * 94)
            drawPillButton(panel: panel, id: "hub_\(item.id)", rect: CGRect(x: x, y: y, width: 396, height: 82), title: item.title, subtitle: item.category, badge: item.iconType, fontSize: 17) { [weak self] in
                self?.onLaunchItem?(item)
            }
        }
        UIGraphicsPopContext()
    }

    // MARK: - Panel 3: Right Control Center
    private func drawRightControls(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawGlassBackground(ctx: ctx, sz: sz)
        UIGraphicsPushContext(ctx)

        drawText("Центр управления", in: CGRect(x: 24, y: 18, width: 340, height: 34), size: 24, weight: .bold, color: .white, align: .left)
        drawPillButton(panel: panel, id: "ctrl_ctr", rect: CGRect(x: 520, y: 16, width: 216, height: 42), title: "↺ Центрировать", active: true, fontSize: 16) { [weak self] in
            self?.onRecenter?()
        }

        let w: CGFloat = 348, h: CGFloat = 54
        let c1: CGFloat = 24, c2: CGFloat = 388

        drawPillButton(panel: panel, id: "ctrl_gyro", rect: CGRect(x: c1, y: 74, width: w, height: h), title: "Гироскоп: \(prefs.gyroEnabled ? "ВКЛ" : "ВЫКЛ")", active: prefs.gyroEnabled, fontSize: 17) { [weak self] in self?.onToggleGyro?() }
        drawPillButton(panel: panel, id: "ctrl_hands", rect: CGRect(x: c2, y: 74, width: w, height: h), title: "3D-руки: \(prefs.handTrackingEnabled ? "ВКЛ" : "ВЫКЛ")", active: prefs.handTrackingEnabled, fontSize: 17) { [weak self] in self?.onToggleHands?() }

        drawPillButton(panel: panel, id: "ctrl_ar", rect: CGRect(x: c1, y: 138, width: w, height: h), title: "AR Камера: \(prefs.arCameraEnabled ? "ВКЛ" : "ВЫКЛ")", active: prefs.arCameraEnabled, fontSize: 17) { [weak self] in self?.onToggleArCamera?() }
        drawPillButton(panel: panel, id: "ctrl_sbs", rect: CGRect(x: c2, y: 138, width: w, height: h), title: "VR (SBS): \(prefs.stereoEnabled ? "ВКЛ" : "ВЫКЛ")", active: prefs.stereoEnabled, fontSize: 17) { [weak self] in self?.onToggleStereo?() }

        drawPillButton(panel: panel, id: "ctrl_6dof", rect: CGRect(x: c1, y: 202, width: w, height: h), title: "ARKit 6DoF: \(prefs.ar6DofEnabled ? "ВКЛ" : "ВЫКЛ")", active: prefs.ar6DofEnabled, fontSize: 17) { [weak self] in self?.onToggle6Dof?() }
        drawPillButton(panel: panel, id: "ctrl_laser", rect: CGRect(x: c2, y: 202, width: w, height: h), title: "Луч рук: \(prefs.handLaserEnabled ? "ВКЛ" : "ВЫКЛ")", active: prefs.handLaserEnabled, fontSize: 16) { [weak self] in self?.onToggleHandLaser?() }

        drawPillButton(panel: panel, id: "ctrl_env", rect: CGRect(x: c1, y: 266, width: w, height: h), title: "Мир: \(prefs.envLabel())", active: true, fontSize: 17) { [weak self] in self?.onCycleEnvironment?() }
        drawPillButton(panel: panel, id: "ctrl_opt", rect: CGRect(x: c2, y: 266, width: w, height: h), title: "Оптика: \(prefs.opticsLabel())", fontSize: 16) { [weak self] in self?.onCycleOptics?() }

        // IPD Stepper Row
        drawText("IPD (межзрачковое): \(prefs.ipdMm) мм", in: CGRect(x: c1, y: 336, width: 320, height: 44), size: 17, weight: .semibold, color: .white, align: .left)
        drawPillButton(panel: panel, id: "ipd_m", rect: CGRect(x: 388, y: 334, width: 166, height: 48), title: "− 2 мм", fontSize: 17) { [weak self] in
            guard let self = self else { return }
            self.prefs.ipdMm -= 2; self.rightControlPanel.markDirty()
        }
        drawPillButton(panel: panel, id: "ipd_p", rect: CGRect(x: 570, y: 334, width: 166, height: 48), title: "+ 2 мм", fontSize: 17) { [weak self] in
            guard let self = self else { return }
            self.prefs.ipdMm += 2; self.rightControlPanel.markDirty()
        }

        // Player Height Stepper Row + Shot
        let cm = Int(round(prefs.playerHeightOffset * 100))
        drawText("Рост (смещение): \(cm >= 0 ? "+" : "")\(cm) см", in: CGRect(x: c1, y: 398, width: 320, height: 44), size: 17, weight: .semibold, color: .white, align: .left)
        drawPillButton(panel: panel, id: "h_m", rect: CGRect(x: 388, y: 396, width: 110, height: 48), title: "− 5 см", fontSize: 16) { [weak self] in
            guard let self = self else { return }
            self.prefs.playerHeightOffset -= 0.05; self.rightControlPanel.markDirty()
        }
        drawPillButton(panel: panel, id: "h_p", rect: CGRect(x: 508, y: 396, width: 110, height: 48), title: "+ 5 см", fontSize: 16) { [weak self] in
            guard let self = self else { return }
            self.prefs.playerHeightOffset += 0.05; self.rightControlPanel.markDirty()
        }
        drawPillButton(panel: panel, id: "ctrl_shot", rect: CGRect(x: 626, y: 396, width: 110, height: 48), title: "📸 Фото", fontSize: 15) { [weak self] in
            self?.onScreenshot?()
        }

        drawText("Статус: \(arStatus) • \(fps) FPS • 3D Hands", in: CGRect(x: 24, y: 472, width: 712, height: 34), size: 15, weight: .medium, color: UIColor(red: 0.65, green: 0.90, blue: 1, alpha: 1), align: .center)
        UIGraphicsPopContext()
    }

    // MARK: - Panel 4: Bottom Curved Dock
    private func drawBottomDock(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawGlassBackground(ctx: ctx, sz: sz)
        UIGraphicsPushContext(ctx)

        let items: [(String, String, () -> Void)] = [
            ("dock_home", "⌂ Домой", { [weak self] in self?.showGemini = false; self?.markAllDirty() }),
            ("dock_saber", "⚔ Сабли", { [weak self] in if let i = StoreCatalog.builtInItems.first(where: { $0.id == "vrgameshub" }) { self?.onLaunchItem?(i) } }),
            ("dock_basket", "🏀 Поинт", { [weak self] in if let i = StoreCatalog.builtInItems.first(where: { $0.id == "basket100" }) { self?.onLaunchItem?(i) } }),
            ("dock_ninja", "🔪 Ниндзя", { [weak self] in if let i = StoreCatalog.builtInItems.first(where: { $0.id == "candyhunt" }) { self?.onLaunchItem?(i) } }),
            ("dock_env", "🌌 Мир", { [weak self] in self?.onCycleEnvironment?() }),
            ("dock_ai", "✨ Gemini", { [weak self] in self?.showGemini.toggle(); self?.markAllDirty() }),
            ("dock_vr", "🥽 VR/SBS", { [weak self] in self?.onToggleStereo?() })
        ]
        let btnW: CGFloat = 98, gap: CGFloat = 10
        let startX: CGFloat = 18
        for (idx, it) in items.enumerated() {
            let x = startX + CGFloat(idx) * (btnW + gap)
            drawPillButton(panel: panel, id: it.0, rect: CGRect(x: x, y: 24, width: btnW, height: 88), title: it.1, fontSize: 14, action: it.2)
        }
        UIGraphicsPopContext()
    }

    // MARK: - Panel 5: In-Game HUD
    private func drawGameHud(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawGlassBackground(ctx: ctx, sz: sz)
        UIGraphicsPushContext(ctx)
        drawText("\(activeGameTitle)   •   СЧЁТ: \(score)   •   КОМБО: x\(max(1, combo))   •   \(fps) FPS", in: CGRect(x: 24, y: 18, width: 772, height: 38), size: 22, weight: .bold, color: .white, align: .center)
        drawPillButton(panel: panel, id: "gh_track", rect: CGRect(x: 28, y: 80, width: 220, height: 68), title: "🎵 Сменить трек / мир", fontSize: 16) { [weak self] in self?.onCycleGameTrack?() }
        drawPillButton(panel: panel, id: "gh_restart", rect: CGRect(x: 268, y: 80, width: 170, height: 68), title: "↻ Заново", fontSize: 17) { [weak self] in self?.onRestartGame?() }
        drawPillButton(panel: panel, id: "gh_ctr", rect: CGRect(x: 458, y: 80, width: 160, height: 68), title: "↺ Центр", fontSize: 17) { [weak self] in self?.onRecenter?() }
        drawPillButton(panel: panel, id: "exit_game", rect: CGRect(x: 638, y: 80, width: 154, height: 68), title: "⌂ В меню", danger: true, fontSize: 18) { [weak self] in self?.onExitGame?() }
        UIGraphicsPopContext()
    }

    // MARK: - Panel 6: Spatial Virtual Keyboard
    private func drawKeyboard(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawGlassBackground(ctx: ctx, sz: sz)
        UIGraphicsPushContext(ctx)

        drawText("\(keyboardModeTitle):  \(keyboardText)█", in: CGRect(x: 24, y: 16, width: 690, height: 42), size: 19, weight: .semibold, color: .white, align: .left)
        drawPillButton(panel: panel, id: "kbd_close", rect: CGRect(x: 724, y: 16, width: 112, height: 42), title: "✕ Закрыть", danger: true, fontSize: 15) { [weak self] in
            self?.showKeyboard = false; self?.markAllDirty()
        }

        let rows: [[String]] = keyboardLayout == "RU" ? [
            ["Й","Ц","У","К","Е","Н","Г","Ш","Щ","З","Х"],
            ["Ф","Ы","В","А","П","Р","О","Л","Д","Ж","Э"],
            ["Я","Ч","С","М","И","Т","Ь","Б","Ю",".","/"]
        ] : [
            ["Q","W","E","R","T","Y","U","I","O","P","-"],
            ["A","S","D","F","G","H","J","K","L",":","/"],
            ["Z","X","C","V","B","N","M",".",",","?","!"]
        ]

        var y: CGFloat = 74
        for (rIdx, row) in rows.enumerated() {
            let w: CGFloat = 68, h: CGFloat = 58, gap: CGFloat = 6
            let startX: CGFloat = 24
            for (cIdx, ch) in row.enumerated() {
                let x = startX + CGFloat(cIdx) * (w + gap)
                drawPillButton(panel: panel, id: "k_\(rIdx)_\(cIdx)", rect: CGRect(x: x, y: y, width: w, height: h), title: ch, fontSize: 20) { [weak self] in
                    self?.keyboardText.append(ch.lowercased())
                    self?.keyboardPanel.markDirty()
                }
            }
            y += 66
        }

        // Bottom control row
        drawPillButton(panel: panel, id: "k_lang", rect: CGRect(x: 24, y: 290, width: 130, height: 56), title: keyboardLayout, active: true, fontSize: 18) { [weak self] in
            self?.keyboardLayout = (self?.keyboardLayout == "RU") ? "EN" : "RU"
            self?.keyboardPanel.markDirty()
        }
        drawPillButton(panel: panel, id: "k_space", rect: CGRect(x: 166, y: 290, width: 320, height: 56), title: "Пробел", fontSize: 18) { [weak self] in
            self?.keyboardText.append(" "); self?.keyboardPanel.markDirty()
        }
        drawPillButton(panel: panel, id: "k_bksp", rect: CGRect(x: 498, y: 290, width: 130, height: 56), title: "⌫ Стереть", fontSize: 16) { [weak self] in
            if !(self?.keyboardText.isEmpty ?? true) { self?.keyboardText.removeLast() }
            self?.keyboardPanel.markDirty()
        }
        drawPillButton(panel: panel, id: "k_enter", rect: CGRect(x: 640, y: 290, width: 196, height: 56), title: "✓ Готово", active: true, fontSize: 18) { [weak self] in
            guard let self = self else { return }
            let txt = self.keyboardText.trimmingCharacters(in: .whitespacesAndNewlines)
            self.showKeyboard = false
            self.markAllDirty()
            if !txt.isEmpty { self.onKeyboardSubmit?(txt) }
        }
        UIGraphicsPopContext()
    }

    // MARK: - Panel 7: Gemini AI Panel
    private func drawGemini(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawGlassBackground(ctx: ctx, sz: sz)
        UIGraphicsPushContext(ctx)

        drawPillButton(panel: panel, id: "gemini_back", rect: CGRect(x: 24, y: 18, width: 130, height: 42), title: "← Назад", fontSize: 16) { [weak self] in
            self?.showGemini = false; self?.markAllDirty()
        }
        drawText("✨ Gemini AI Ассистент", in: CGRect(x: 170, y: 18, width: 460, height: 42), size: 24, weight: .bold, color: .white, align: .center)

        let respBox = CGRect(x: 24, y: 76, width: 812, height: 220)
        UIColor(white: 0.0, alpha: 0.35).setFill()
        UIBezierPath(roundedRect: respBox, cornerRadius: 18).fill()
        drawText(geminiResponse, in: respBox.insetBy(dx: 16, dy: 12), size: 17, weight: .regular, color: UIColor(white: 0.94, alpha: 1), align: .left)

        let q1 = "Как ходить в VR в PocketVR и управлять руками?"
        let q2 = "Что такое .NVR игры и Beat Saber в PocketVR?"
        let q3 = "Какие режимы окружения и 3D-игры есть здесь?"
        drawPillButton(panel: panel, id: "g_q1", rect: CGRect(x: 24, y: 314, width: 262, height: 68), title: "🚶 Как ходить и руки?", fontSize: 15) { [weak self] in self?.onAskGemini?(q1) }
        drawPillButton(panel: panel, id: "g_q2", rect: CGRect(x: 300, y: 314, width: 262, height: 68), title: "⚡ Про Beat Saber / .NVR", fontSize: 15) { [weak self] in self?.onAskGemini?(q2) }
        drawPillButton(panel: panel, id: "g_q3", rect: CGRect(x: 576, y: 314, width: 260, height: 68), title: "🎮 Миры и VR-игры", fontSize: 15) { [weak self] in self?.onAskGemini?(q3) }

        drawPillButton(panel: panel, id: "g_voice", rect: CGRect(x: 24, y: 400, width: 398, height: 68), title: "🎙️ Голосовой вопрос (Микрофон)", active: true, fontSize: 17) { [weak self] in self?.onStartVoice?() }
        drawPillButton(panel: panel, id: "g_type", rect: CGRect(x: 438, y: 400, width: 398, height: 68), title: "⌨ Набрать вопрос клавиатурой", fontSize: 17) { [weak self] in
            self?.keyboardModeTitle = "Вопрос для Gemini"
            self?.showKeyboard = true
            self?.markAllDirty()
        }
        UIGraphicsPopContext()
    }
}
