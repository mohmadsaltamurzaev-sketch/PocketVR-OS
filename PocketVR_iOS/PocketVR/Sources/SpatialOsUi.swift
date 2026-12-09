import UIKit
import SceneKit

/// Transparent Spatial UI for iOS PocketVR OS:
/// - ZERO dark panel/dock card background ("убери в меню фон") — only floating buttons, screenshot icons & shadowed text
/// - Restores original 3-panel PocketVR layout:
///     * Left Panel ("store"): Horizon-style transparent Library ("Библиотека") with cropped screenshot icons & .FTVR tab
///     * Center Panel ("hub"): Original PocketVR OS Main Menu ("Главное меню": Beat Saber + Быстрый запуск)
///                             OR expanded Horizon Library when user clicks Библиотека / Dock 3x3 icon
///     * Right Panel ("controls"): Original Control Center ("Центр управления")
///     * Bottom Dock ("dock"): Transparent Floating Dock with cropped photo icons + clock / battery % / FPS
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

    enum HubTab: Int {
        case all = 0
        case apps = 1
        case worlds = 2
        case ftvr = 3
        case downloads = 4
        case store = 5
    }

    enum FilterKind: Int, CaseIterable {
        case all = 0
        case vrGames = 1
        case ftvrOnly = 2
        case webOnly = 3

        var title: String {
            switch self {
            case .all: return "Все"
            case .vrGames: return "Игры VR"
            case .ftvrOnly: return ".FTVR"
            case .webOnly: return "Веб"
            }
        }
    }

    enum SortKind: Int, CaseIterable {
        case recent = 0
        case alphabetical = 1
        case defaultOrder = 2

        var title: String {
            switch self {
            case .recent: return "Недавние"
            case .alphabetical: return "А–Я"
            case .defaultOrder: return "По умолч."
            }
        }
    }

    private struct PhotoTile {
        let id: String
        let iconAsset: String
        let title: String
        let badge: String
        let targetStoreId: String?
        let fallbackUrl: String?
        let categoryTag: String
    }

    private let screenshotTiles: [PhotoTile] = [
        PhotoTile(id: "ph_store", iconAsset: "tile_store", title: "Horizon Store", badge: "Магазин", targetStoreId: nil, fallbackUrl: "ACTION:TAB_STORE", categoryTag: "store"),
        PhotoTile(id: "ph_feed", iconAsset: "tile_feed", title: "Лента VR", badge: "Новости", targetStoreId: "vk", fallbackUrl: "https://vk.com", categoryTag: "web"),
        PhotoTile(id: "ph_browser", iconAsset: "tile_browser", title: "Браузер", badge: "Веб XR", targetStoreId: "google", fallbackUrl: "https://www.google.com", categoryTag: "web"),
        PhotoTile(id: "ph_batman", iconAsset: "tile_batman", title: "Batman Shadow", badge: "Экшен VR", targetStoreId: "horror", fallbackUrl: nil, categoryTag: "game"),
        PhotoTile(id: "ph_people", iconAsset: "tile_people", title: "Друзья / Чат", badge: "Соцсети", targetStoreId: "telegram", fallbackUrl: "https://web.telegram.org", categoryTag: "web"),
        PhotoTile(id: "ph_insta", iconAsset: "tile_instagram", title: "Instagram", badge: "Фото / Reels", targetStoreId: nil, fallbackUrl: "https://www.instagram.com", categoryTag: "web"),
        PhotoTile(id: "ph_gorilla", iconAsset: "tile_gorillatag", title: "Gorilla Tag", badge: "Паркур VR", targetStoreId: "gravity", fallbackUrl: nil, categoryTag: "game"),
        PhotoTile(id: "ph_beatsaber", iconAsset: "tile_beatsaber", title: "Beat Saber", badge: "Ритм Сабли", targetStoreId: "vrgameshub", fallbackUrl: nil, categoryTag: "game"),
        PhotoTile(id: "ph_animal", iconAsset: "tile_animalcompany", title: "Animal Company", badge: "Аркада VR", targetStoreId: "candyhunt", fallbackUrl: nil, categoryTag: "game"),
        PhotoTile(id: "ph_prime", iconAsset: "tile_primevideo", title: "Prime Video", badge: "Видео Кино", targetStoreId: "youtube", fallbackUrl: "https://www.youtube.com", categoryTag: "web"),
        PhotoTile(id: "ph_citadel", iconAsset: "tile_citadel", title: "Citadel", badge: "Шутер VR", targetStoreId: "archery", fallbackUrl: nil, categoryTag: "game"),
        PhotoTile(id: "ph_kaiju", iconAsset: "tile_kaiju", title: "Kaiju Showdown", badge: ".FTVR Монстры", targetStoreId: nil, fallbackUrl: "ACTION:FTVR_FIRST", categoryTag: "ftvr"),
        PhotoTile(id: "ph_music", iconAsset: "tile_amazonmusic", title: "Amazon Music", badge: "Музыка VR", targetStoreId: nil, fallbackUrl: "https://music.youtube.com", categoryTag: "web"),
        PhotoTile(id: "ph_fishing", iconAsset: "tile_bobberbay", title: "Bobber Fishing", badge: "Спорт VR", targetStoreId: "basket100", fallbackUrl: nil, categoryTag: "game"),
        PhotoTile(id: "ph_rumble", iconAsset: "tile_superrumble", title: "Super Rumble", badge: "Боевой VR", targetStoreId: "fpvdrone", fallbackUrl: nil, categoryTag: "game")
    ]

    private struct GridEntry {
        let id: String
        let title: String
        let badge: String
        let iconAsset: String
        let isFtvr: Bool
        let ftvrUrl: URL?
        let action: () -> Void
    }

    var centerLibraryMode: Bool = false
    var activeTab: HubTab = .all
    var filterKind: FilterKind = .all
    var sortKind: SortKind = .recent
    var searchQuery: String = ""
    var page: Int = 0
    var fps: Int = 60
    var batteryPercent: Int = 100
    var arStatus: String = "ARKit 6DoF"
    var activeGameTitle: String = ""
    var activeGameId: String = ""
    var score: Int = 0
    var combo: Int = 0
    var showMainPanels: Bool = true
    var showGemini: Bool = false
    var showKeyboard: Bool = false
    var geminiResponse: String = "✨ Привет! Я Gemini — твой ИИ в PocketVR OS.\nПодключи API-ключ в Настройках или задай вопрос голосом."
    var keyboardText: String = ""
    var keyboardLayout: String = "RU"
    var keyboardModeTitle: String = "Поиск или запрос"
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
    var onSelectEnvironment: ((Int) -> Void)?
    var onScreenshot: (() -> Void)?
    var onStartVoice: (() -> Void)?
    var onAskGemini: ((String) -> Void)?
    var onKeyboardSubmit: ((String) -> Void)?
    var onOpenSearchKeyboard: (() -> Void)?
    var onLaunchNvr: ((URL) -> Void)?
    var onDeleteNvr: ((URL) -> Void)?
    var onImportNvr: (() -> Void)?
    var onCycleRoll: (() -> Void)?
    var onCycleGameTrack: (() -> Void)?
    var onRestartGame: (() -> Void)?

    private var iconCache: [String: UIImage] = [:]
    private let prefs = PrefsStore.shared
    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    init() {
        buildPanels()
        reloadNvrList()
        syncVisibility()
    }

    func reloadNvrList() {
        nvrGames = StoragePaths.installedFtvrUrls().map { url in
            let sz = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0) / 1024
            return (url.deletingPathExtension().lastPathComponent, url, max(1, sz))
        }
        leftStorePanel.markDirty()
        centerHubPanel.markDirty()
    }

    func markAllDirty() {
        allPanels.forEach { $0.markDirty() }
        syncVisibility()
    }

    func syncVisibility() {
        let inMenu = showMainPanels && !showGemini
        leftStorePanel.isHidden = !(inMenu && !centerLibraryMode)
        centerHubPanel.isHidden = !inMenu
        rightControlPanel.isHidden = !inMenu
        bottomDockPanel.isHidden = !inMenu && !showGemini
        gameHudPanel.isHidden = showMainPanels
        geminiPanel.isHidden = !showGemini
        keyboardPanel.isHidden = !showKeyboard
    }

    func updateAndRedraw(now: TimeInterval) {
        syncVisibility()
        for p in allPanels where !p.isHidden {
            let period: TimeInterval = (p.panelId == "hub" || p.panelId == "dock" || p.panelId == "gamehud" || p.panelId == "controls") ? 0.5 : 0
            p.redrawIfNeeded(now: now, periodicSeconds: period)
        }
    }

    private func buildPanels() {
        leftStorePanel = SpatialPanelNode(
            id: "store", widthMeters: 1.56, heightMeters: 0.90, curveRadius: 2.5, cw: 1040, ch: 580,
            angleDeg: -46.0, posY: 0.22, arcDist: 2.15
        ) { [weak self] p, ctx, sz in self?.drawHorizonLibrary(panel: p, ctx: ctx, sz: sz, inCenter: false) }

        centerHubPanel = SpatialPanelNode(
            id: "hub", widthMeters: 1.58, heightMeters: 0.92, curveRadius: 2.6, cw: 1040, ch: 580,
            angleDeg: 0, posY: 0.22, arcDist: 2.04
        ) { [weak self] p, ctx, sz in
            guard let self = self else { return }
            if self.centerLibraryMode {
                self.drawHorizonLibrary(panel: p, ctx: ctx, sz: sz, inCenter: true)
            } else {
                self.drawOriginalMainMenu(panel: p, ctx: ctx, sz: sz)
            }
        }

        rightControlPanel = SpatialPanelNode(
            id: "controls", widthMeters: 1.24, heightMeters: 0.88, curveRadius: 2.4, cw: 760, ch: 540,
            angleDeg: 43.0, posY: 0.22, arcDist: 2.15
        ) { [weak self] p, ctx, sz in self?.drawControlCenter(panel: p, ctx: ctx, sz: sz) }

        bottomDockPanel = SpatialPanelNode(
            id: "dock", widthMeters: 1.48, heightMeters: 0.22, curveRadius: 2.6, cw: 960, ch: 140,
            angleDeg: 0, posY: -0.47, arcDist: 1.72, tiltXDeg: 10
        ) { [weak self] p, ctx, sz in self?.drawBottomDock(panel: p, ctx: ctx, sz: sz) }

        gameHudPanel = SpatialPanelNode(
            id: "gamehud", widthMeters: 1.10, heightMeters: 0.20, curveRadius: 2.5, cw: 720, ch: 130,
            angleDeg: 0, posY: 0.56, arcDist: 1.78, tiltXDeg: 12
        ) { [weak self] p, ctx, sz in self?.drawGameHud(panel: p, ctx: ctx, sz: sz) }

        keyboardPanel = SpatialPanelNode(
            id: "keyboard", widthMeters: 1.46, heightMeters: 0.64, curveRadius: 2.4, cw: 900, ch: 400,
            angleDeg: 0, posY: -0.22, arcDist: 1.52, tiltXDeg: 18
        ) { [weak self] p, ctx, sz in self?.drawKeyboard(panel: p, ctx: ctx, sz: sz) }

        geminiPanel = SpatialPanelNode(
            id: "geminipanel", widthMeters: 1.60, heightMeters: 0.92, curveRadius: 2.5, cw: 960, ch: 560,
            angleDeg: 0, posY: 0.20, arcDist: 1.90
        ) { [weak self] p, ctx, sz in self?.drawGemini(panel: p, ctx: ctx, sz: sz) }

        allPanels.forEach { rootNode.addChildNode($0) }
    }

    // MARK: - Asset Icons & Transparent UI Helpers
    private func loadIcon(_ name: String) -> UIImage? {
        if let img = iconCache[name] { return img }
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "horizon_icons")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        if let url = url, let img = UIImage(contentsOfFile: url.path) {
            iconCache[name] = img
            return img
        }
        return nil
    }

    private func drawPngIcon(_ name: String, in rect: CGRect, tintColor: UIColor? = nil, alpha: CGFloat = 1.0) {
        guard let img = loadIcon(name) else { return }
        if let tint = tintColor {
            img.withTintColor(tint, renderingMode: .alwaysTemplate).draw(in: rect, blendMode: .normal, alpha: alpha)
        } else {
            img.draw(in: rect, blendMode: .normal, alpha: alpha)
        }
    }

    private func drawFloatingPill(
        panel: SpatialPanelNode,
        id: String,
        rect: CGRect,
        title: String,
        subtitle: String? = nil,
        selected: Bool = false,
        solidWhiteSelected: Bool = false,
        cornerRadius: CGFloat = 20,
        fontSize: CGFloat = 15,
        align: NSTextAlignment = .center,
        leadingIcon: String? = nil,
        tintLeadingIcon: Bool = false,
        action: @escaping () -> Void
    ) {
        panel.addButton(id, rect: rect, action: action)
        let hovered = (panel.hoveredButtonId == id)

        let bg: UIColor
        let border: UIColor
        let textCol: UIColor
        if selected && solidWhiteSelected {
            bg = UIColor(white: 1.0, alpha: hovered ? 0.99 : 0.93)
            border = .white
            textCol = UIColor(red: 0.09, green: 0.10, blue: 0.14, alpha: 1.0)
        } else if selected {
            bg = UIColor(red: 0.16, green: 0.52, blue: 0.96, alpha: hovered ? 0.45 : 0.28)
            border = UIColor(red: 0.50, green: 0.80, blue: 1.0, alpha: 0.75)
            textCol = .white
        } else if hovered {
            bg = UIColor(white: 1.0, alpha: 0.28)
            border = UIColor(white: 1.0, alpha: 0.68)
            textCol = .white
        } else {
            bg = UIColor(red: 0.09, green: 0.12, blue: 0.17, alpha: 0.12)
            border = UIColor(white: 1.0, alpha: 0.22)
            textCol = .white
        }

        let path = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)
        bg.setFill(); path.fill()
        border.setStroke(); path.lineWidth = (hovered || selected) ? 1.9 : 1.0; path.stroke()

        var textLeft = rect.minX + 14
        if let iconName = leadingIcon {
            let iSz = max(18, min(34, rect.height * 0.56))
            let iRect = CGRect(x: rect.minX + 14, y: rect.midY - iSz * 0.5, width: iSz, height: iSz)
            drawPngIcon(iconName, in: iRect, tintColor: tintLeadingIcon ? textCol : nil)
            textLeft = iRect.maxX + 10
        }

        let useShadow = !(selected && solidWhiteSelected)
        let textW = max(16, rect.maxX - textLeft - 12)
        if let sub = subtitle, !sub.isEmpty {
            drawText(title, in: CGRect(x: textLeft, y: rect.minY + 7, width: textW, height: rect.height * 0.48), size: fontSize, weight: .semibold, color: textCol, align: .left, shadow: useShadow)
            drawText(sub, in: CGRect(x: textLeft, y: rect.minY + rect.height * 0.48, width: textW, height: rect.height * 0.42), size: max(11.5, fontSize - 2.5), weight: .regular, color: UIColor(white: 0.90, alpha: 0.85), align: .left, shadow: useShadow)
        } else {
            let boxX = (align == .left || leadingIcon != nil) ? textLeft : rect.minX + 10
            let boxW = (align == .left || leadingIcon != nil) ? textW : rect.width - 20
            drawText(title, in: CGRect(x: boxX, y: rect.minY + 4, width: boxW, height: rect.height - 8), size: fontSize, weight: selected ? .bold : .semibold, color: textCol, align: align, shadow: useShadow)
        }
    }

    private func drawText(_ text: String, in rect: CGRect, size: CGFloat, weight: UIFont.Weight, color: UIColor, align: NSTextAlignment, shadow: Bool = true) {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        if shadow {
            let sh = NSShadow()
            sh.shadowBlurRadius = 4.0
            sh.shadowOffset = CGSize(width: 0, height: 1.5)
            sh.shadowColor = UIColor.black.withAlphaComponent(0.78)
            attrs[.shadow] = sh
        }
        let s = text as NSString
        let bound = s.boundingRect(with: CGSize(width: rect.width, height: rect.height), options: [.usesLineFragmentOrigin], attributes: attrs, context: nil)
        let yOff = rect.minY + max(0, (rect.height - bound.height) * 0.5)
        s.draw(with: CGRect(x: rect.minX, y: yOff, width: rect.width, height: min(rect.height, bound.height + 2)), options: [.usesLineFragmentOrigin], attributes: attrs, context: nil)
    }

    // MARK: - Center Panel Mode A: Original PocketVR OS "Главное меню" (Transparent)
    private func drawOriginalMainMenu(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        _ = ctx
        let clock = timeFormatter.string(from: Date())
        let bat = batteryPercent >= 0 ? "🔋 \(batteryPercent)%" : "🔋 —"
        drawText("PocketVR OS  •  \(clock)  •  \(fps) FPS  •  \(bat)", in: CGRect(x: 26, y: 18, width: 530, height: 36), size: 23, weight: .bold, color: .white, align: .left)

        drawFloatingPill(panel: panel, id: "hub_lib", rect: CGRect(x: 568, y: 16, width: 178, height: 40), title: "Библиотека", selected: true, cornerRadius: 18, fontSize: 14, leadingIcon: "nav_all", tintLeadingIcon: true) { [weak self] in
            self?.centerLibraryMode = true
            self?.markAllDirty()
        }
        drawFloatingPill(panel: panel, id: "hub_gemini", rect: CGRect(x: 756, y: 16, width: 138, height: 40), title: "✨ Gemini AI", cornerRadius: 18, fontSize: 14) { [weak self] in
            self?.showGemini = true
            self?.markAllDirty()
        }
        drawFloatingPill(panel: panel, id: "hub_kbd", rect: CGRect(x: 904, y: 16, width: 114, height: 40), title: "⌨ Ввод", cornerRadius: 18, fontSize: 14) { [weak self] in
            self?.showKeyboard.toggle()
            self?.markAllDirty()
        }

        // Featured Beat Saber Hero Card
        let hero = CGRect(x: 26, y: 76, width: sz.width - 52, height: 122)
        let heroPath = UIBezierPath(roundedRect: hero, cornerRadius: 24)
        UIColor(red: 0.06, green: 0.17, blue: 0.36, alpha: 0.35).setFill(); heroPath.fill()
        UIColor(red: 0.31, green: 0.83, blue: 1.0, alpha: 0.72).setStroke(); heroPath.lineWidth = 2.0; heroPath.stroke()

        drawPngIcon("tile_beatsaber", in: CGRect(x: 46, y: 95, width: 84, height: 84))
        drawText("Beat Saber VR  •  Дуал-сабли в твоих руках", in: CGRect(x: 150, y: 94, width: 610, height: 34), size: 22, weight: .bold, color: .white, align: .left)
        drawText("Разрубайте летящие кубы руками под ритм прямо в VR!", in: CGRect(x: 150, y: 136, width: 610, height: 28), size: 15.5, weight: .regular, color: UIColor(white: 0.92, alpha: 0.92), align: .left)

        drawFloatingPill(panel: panel, id: "hub_saber_btn", rect: CGRect(x: sz.width - 208, y: 100, width: 164, height: 74), title: "▶ Играть", selected: true, solidWhiteSelected: true, cornerRadius: 20, fontSize: 19) { [weak self] in
            self?.launchStoreOrUrl(storeId: "vrgameshub", fallbackUrl: nil, label: "Beat Saber")
        }

        drawText("Быстрый запуск VR-хитов и .FTVR:", in: CGRect(x: 28, y: 214, width: 600, height: 28), size: 18, weight: .bold, color: UIColor(red: 0.66, green: 0.90, blue: 1.0, alpha: 1.0), align: .left)

        let quickEntries: [(String, String, String, String, String?, String?)] = [
            ("q_bob", "tile_bobberbay", "Баскет VR 100", "Спорт VR", "basket100", nil),
            ("q_candy", "tile_animalcompany", "Candy Hunt VR", "Аркада нарезания", "candyhunt", nil),
            ("q_ftvr", "tile_kaiju", "Игры .FTVR", "Библиотека .FTVR", nil, "ACTION:TAB_FTVR"),
            ("q_cit", "tile_citadel", "Лучник VR", "Тир / Шутер", "archery", nil),
            ("q_yt", "tile_primevideo", "YouTube / Видео", "Кинотеатр WebXR", "youtube", "https://www.youtube.com"),
            ("q_web", "tile_browser", "VR Браузер", "Интернет в VR", "google", "https://www.google.com")
        ]
        let cardW: CGFloat = 484
        let cardH: CGFloat = 96
        for (i, e) in quickEntries.enumerated() {
            let col = CGFloat(i % 2)
            let row = CGFloat(i / 2)
            let x: CGFloat = 26 + col * (cardW + 20)
            let y: CGFloat = 250 + row * (cardH + 14)
            drawFloatingPill(panel: panel, id: e.0, rect: CGRect(x: x, y: y, width: cardW, height: cardH), title: e.2, subtitle: e.3, cornerRadius: 22, fontSize: 17.5, align: .left, leadingIcon: e.1) { [weak self] in
                guard let self = self else { return }
                if e.5 == "ACTION:TAB_FTVR" {
                    self.activeTab = .ftvr
                    self.centerLibraryMode = true
                    self.markAllDirty()
                } else {
                    self.launchStoreOrUrl(storeId: e.4, fallbackUrl: e.5, label: e.2)
                }
            }
        }
    }

    // MARK: - Horizon-Style Transparent Library Panel ("Библиотека" + .FTVR + Photo Icons)
    private func drawHorizonLibrary(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize, inCenter: Bool) {
        // ZERO background surface drawn ("убери в меню фон")!
        drawText("Библиотека", in: CGRect(x: sz.width * 0.5 - 200, y: 12, width: 400, height: 34), size: 26, weight: .bold, color: .white, align: .center)

        if inCenter {
            drawFloatingPill(panel: panel, id: "lib_back_home", rect: CGRect(x: 22, y: 16, width: 178, height: 38), title: "← Главное меню", cornerRadius: 18, fontSize: 14) { [weak self] in
                self?.centerLibraryMode = false
                self?.markAllDirty()
            }
        }

        let searchR = CGRect(x: sz.width * 0.5 - 175, y: 54, width: 350, height: 34)
        let qEmpty = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        drawFloatingPill(panel: panel, id: "lib_search", rect: searchR, title: qEmpty ? "🔍  Поиск" : "🔍  \(searchQuery)", selected: !qEmpty, cornerRadius: 17, fontSize: 14, align: .center) { [weak self] in
            self?.onOpenSearchKeyboard?()
        }
        if !qEmpty {
            drawFloatingPill(panel: panel, id: "lib_search_clr", rect: CGRect(x: searchR.maxX + 8, y: 54, width: 36, height: 34), title: "✕", cornerRadius: 16, fontSize: 13.5) { [weak self] in
                self?.searchQuery = ""
                self?.page = 0
                self?.markAllDirty()
            }
        }

        // Left navigation list (exact icons from photo)
        let navTabs: [(HubTab, String, String)] = [
            (.all, "nav_all", "Все"),
            (.apps, "nav_apps", "Приложения"),
            (.worlds, "nav_worlds", "Миры"),
            (.ftvr, "nav_ftvr", ".FTVR"),
            (.downloads, "nav_downloads", "Загрузки"),
            (.store, "nav_store", "Магазин")
        ]
        var tabY: CGFloat = 112
        for (idx, t) in navTabs.enumerated() {
            if idx == 5 { tabY += 24 }
            let r = CGRect(x: 22, y: tabY, width: 190, height: 42)
            let isSel = (activeTab == t.0)
            let tint = (t.1 != "nav_store")
            drawFloatingPill(panel: panel, id: "tab_\(t.0.rawValue)", rect: r, title: t.2, selected: isSel, solidWhiteSelected: true, cornerRadius: 21, fontSize: 14.5, align: .left, leadingIcon: t.1, tintLeadingIcon: tint) { [weak self] in
                self?.activeTab = t.0
                self?.page = 0
                panel.markDirty()
            }
            tabY += 48
        }

        // Right Filter, Sort & Import .FTVR
        let rx: CGFloat = sz.width - 210
        let rw: CGFloat = 190
        drawFloatingPill(panel: panel, id: "lib_filter", rect: CGRect(x: rx, y: 112, width: rw, height: 40), title: "Фильтр: \(filterKind.title) ⌄", cornerRadius: 16, fontSize: 13, align: .left, leadingIcon: "icon_filter", tintLeadingIcon: true) { [weak self] in
            guard let self = self else { return }
            let next = (self.filterKind.rawValue + 1) % FilterKind.allCases.count
            self.filterKind = FilterKind(rawValue: next) ?? .all
            self.page = 0
            panel.markDirty()
        }
        drawFloatingPill(panel: panel, id: "lib_sort", rect: CGRect(x: rx, y: 162, width: rw, height: 40), title: "Сорт: \(sortKind.title) ⌄", cornerRadius: 16, fontSize: 13, align: .left, leadingIcon: "icon_sort", tintLeadingIcon: true) { [weak self] in
            guard let self = self else { return }
            let next = (self.sortKind.rawValue + 1) % SortKind.allCases.count
            self.sortKind = SortKind(rawValue: next) ?? .recent
            self.page = 0
            panel.markDirty()
        }
        drawFloatingPill(panel: panel, id: "lib_imp", rect: CGRect(x: rx, y: 224, width: rw, height: 42), title: "+ Импорт .FTVR", selected: true, cornerRadius: 16, fontSize: 13.5) { [weak self] in
            self?.onImportNvr?()
        }

        if activeTab == .worlds {
            drawWorldsGrid(panel: panel, ctx: ctx, startX: 236, gridW: sz.width - 468)
        } else {
            drawPhotoAndFtvrGrid(panel: panel, ctx: ctx, sz: sz)
        }
    }

    private func drawPhotoAndFtvrGrid(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        _ = ctx
        var entries: [GridEntry] = []

        if activeTab != .ftvr {
            for pt in screenshotTiles {
                if activeTab == .apps && pt.categoryTag == "store" { continue }
                if activeTab == .downloads && pt.categoryTag != "ftvr" && pt.categoryTag != "game" { continue }
                if activeTab == .store && pt.categoryTag != "store" && pt.categoryTag != "game" { continue }
                if activeTab == .all {
                    if filterKind == .vrGames && pt.categoryTag != "game" { continue }
                    if filterKind == .ftvrOnly && pt.categoryTag != "ftvr" { continue }
                    if filterKind == .webOnly && pt.categoryTag != "web" { continue }
                }
                entries.append(GridEntry(id: pt.id, title: pt.title, badge: pt.badge, iconAsset: pt.iconAsset, isFtvr: pt.categoryTag == "ftvr", ftvrUrl: nil) { [weak self] in
                    guard let self = self else { return }
                    if pt.fallbackUrl == "ACTION:TAB_STORE" {
                        self.activeTab = .store
                        self.page = 0
                        panel.markDirty()
                    } else if pt.fallbackUrl == "ACTION:FTVR_FIRST" {
                        if let first = self.nvrGames.first {
                            self.onLaunchNvr?(first.url)
                        } else {
                            self.activeTab = .ftvr
                            panel.markDirty()
                        }
                    } else {
                        self.launchStoreOrUrl(storeId: pt.targetStoreId, fallbackUrl: pt.fallbackUrl, label: pt.title)
                    }
                })
            }
        }

        if activeTab == .ftvr || activeTab == .all || activeTab == .downloads {
            let ftvrIcons = ["tile_kaiju", "tile_citadel", "tile_superrumble", "tile_bobberbay"]
            for (idx, g) in nvrGames.enumerated() {
                entries.append(GridEntry(id: "ftvr_\(g.url.lastPathComponent)", title: g.name, badge: ".FTVR", iconAsset: ftvrIcons[idx % ftvrIcons.count], isFtvr: true, ftvrUrl: g.url) { [weak self] in
                    self?.onLaunchNvr?(g.url)
                })
            }
        }

        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            entries = entries.filter { $0.title.lowercased().contains(q) || $0.badge.lowercased().contains(q) }
        }
        if sortKind == .alphabetical {
            entries.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }

        var topY: CGFloat = 112
        if activeTab == .ftvr {
            drawFloatingPill(panel: panel, id: "ftvr_cnt", rect: CGRect(x: 236, y: 110, width: 284, height: 42), title: "📦 Игры .FTVR (\(nvrGames.count))", selected: true, cornerRadius: 16, fontSize: 14) { [weak self] in
                self?.reloadNvrList()
            }
            drawFloatingPill(panel: panel, id: "ftvr_add", rect: CGRect(x: 534, y: 110, width: 270, height: 42), title: "+ Импорт .FTVR (Файлы)", cornerRadius: 16, fontSize: 14) { [weak self] in
                self?.onImportNvr?()
            }
            topY = 168
        }

        let perPage = activeTab == .ftvr ? 10 : 15
        let totalPages = max(1, (entries.count + perPage - 1) / perPage)
        page = max(0, min(page, totalPages - 1))
        let slice = Array(entries.dropFirst(page * perPage).prefix(perPage))

        if slice.isEmpty {
            drawText("Нет элементов. Нажмите '+ Импорт .FTVR'", in: CGRect(x: 260, y: 260, width: 520, height: 80), size: 17, weight: .semibold, color: .white, align: .center)
            return
        }

        let cols = 5
        let iconSz: CGFloat = 92
        let colStep: CGFloat = 114
        let rowStep: CGFloat = 136
        let startX: CGFloat = 242

        for (i, e) in slice.enumerated() {
            let col = CGFloat(i % cols)
            let row = CGFloat(i / cols)
            let ix = startX + col * colStep
            let iy = topY + row * rowStep
            let hitR = CGRect(x: ix - 8, y: iy - 6, width: iconSz + 16, height: iconSz + 38)
            let iconR = CGRect(x: ix, y: iy, width: iconSz, height: iconSz)
            panel.addButton(e.id, rect: hitR, action: e.action)

            let hovered = (panel.hoveredButtonId == e.id)
            drawPngIcon(e.iconAsset, in: iconR)
            if hovered {
                let b = UIBezierPath(roundedRect: iconR, cornerRadius: 21)
                UIColor.white.setStroke(); b.lineWidth = 3.0; b.stroke()
            }
            if e.isFtvr {
                let tagR = CGRect(x: iconR.minX + 6, y: iconR.minY + 6, width: 52, height: 19)
                UIColor(red: 0.09, green: 0.53, blue: 0.96, alpha: 0.85).setFill()
                UIBezierPath(roundedRect: tagR, cornerRadius: 8).fill()
                drawText(".FTVR", in: tagR, size: 10.5, weight: .bold, color: .white, align: .center, shadow: false)
            }

            drawText(e.title, in: CGRect(x: ix - 10, y: iy + iconSz + 4, width: iconSz + 20, height: 28), size: 12, weight: hovered ? .bold : .medium, color: .white, align: .center)

            if activeTab == .ftvr, let url = e.ftvrUrl {
                let delR = CGRect(x: iconR.maxX - 22, y: iconR.minY - 4, width: 26, height: 26)
                drawFloatingPill(panel: panel, id: "del_\(e.id)", rect: delR, title: "✕", cornerRadius: 13, fontSize: 11) { [weak self] in
                    self?.onDeleteNvr?(url)
                }
            }
        }

        if totalPages > 1 {
            drawFloatingPill(panel: panel, id: "pg_prev", rect: CGRect(x: sz.width * 0.5 - 130, y: 528, width: 76, height: 38), title: "◀", cornerRadius: 18, fontSize: 15) { [weak self] in
                guard let self = self else { return }
                self.page = (self.page - 1 + totalPages) % totalPages
                panel.markDirty()
            }
            drawText("\(page + 1) / \(totalPages)", in: CGRect(x: sz.width * 0.5 - 48, y: 528, width: 96, height: 38), size: 14, weight: .semibold, color: .white, align: .center)
            drawFloatingPill(panel: panel, id: "pg_next", rect: CGRect(x: sz.width * 0.5 + 54, y: 528, width: 76, height: 38), title: "▶", cornerRadius: 18, fontSize: 15) { [weak self] in
                guard let self = self else { return }
                self.page = (self.page + 1) % totalPages
                panel.markDirty()
            }
        }
    }

    private func drawWorldsGrid(panel: SpatialPanelNode, ctx: CGContext, startX: CGFloat, gridW: CGFloat) {
        let worlds: [(Int, String, String, UIColor, UIColor)] = [
            (8, "Студия Loft", "Светлый зал", UIColor(red: 0.84, green: 0.86, blue: 0.90, alpha: 1), UIColor(red: 0.62, green: 0.65, blue: 0.72, alpha: 1)),
            (2, "Комната", "Лаундж VR", UIColor(red: 0.48, green: 0.34, blue: 0.24, alpha: 1), UIColor(red: 0.18, green: 0.15, blue: 0.22, alpha: 1)),
            (0, "Космос", "Звёздная сетка", UIColor(red: 0.14, green: 0.22, blue: 0.56, alpha: 1), UIColor(red: 0.04, green: 0.06, blue: 0.16, alpha: 1)),
            (1, "Киберпанк", "Неон-сити", UIColor(red: 0.92, green: 0.20, blue: 0.62, alpha: 1), UIColor(red: 0.14, green: 0.08, blue: 0.32, alpha: 1)),
            (3, "MR Камера", "Сквозной вид", UIColor(red: 0.22, green: 0.68, blue: 0.84, alpha: 1), UIColor(red: 0.10, green: 0.24, blue: 0.36, alpha: 1)),
            (4, "MR+ Контур", "Неон границы", UIColor(red: 0.10, green: 0.86, blue: 0.78, alpha: 1), UIColor(red: 0.06, green: 0.16, blue: 0.24, alpha: 1)),
            (5, "Синтвейв", "Ретро закат", UIColor(red: 0.96, green: 0.42, blue: 0.24, alpha: 1), UIColor(red: 0.38, green: 0.10, blue: 0.44, alpha: 1)),
            (6, "Сев. сияние", "Аврора XR", UIColor(red: 0.16, green: 0.88, blue: 0.56, alpha: 1), UIColor(red: 0.06, green: 0.22, blue: 0.34, alpha: 1)),
            (7, "Матрица", "Цифровой код", UIColor(red: 0.12, green: 0.78, blue: 0.28, alpha: 1), UIColor(red: 0.02, green: 0.14, blue: 0.06, alpha: 1))
        ]
        let gap: CGFloat = 14
        let cardW = (gridW - gap * 2) / 3
        let cardH: CGFloat = 128
        for (i, w) in worlds.enumerated() {
            let col = CGFloat(i % 3)
            let row = CGFloat(i / 3)
            let x = startX + col * (cardW + gap)
            let y = 116 + row * (cardH + gap)
            let rect = CGRect(x: x, y: y, width: cardW, height: cardH)
            let bid = "world_\(w.0)"
            panel.addButton(bid, rect: rect) { [weak self] in
                self?.onSelectEnvironment?(w.0)
            }
            let active = (prefs.envMode == w.0)
            let hovered = (panel.hoveredButtonId == bid)
            let p = UIBezierPath(roundedRect: rect, cornerRadius: 20)
            ctx.saveGState()
            p.addClip()
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [w.3.cgColor, w.4.cgColor] as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
            }
            UIColor.black.withAlphaComponent(0.32).setFill()
            ctx.fill(CGRect(x: rect.minX, y: rect.maxY - 52, width: rect.width, height: 52))
            ctx.restoreGState()

            (active ? UIColor.white : UIColor(white: 1.0, alpha: hovered ? 0.75 : 0.30)).setStroke()
            p.lineWidth = active ? 3.2 : (hovered ? 2.2 : 1.2)
            p.stroke()

            if active {
                drawText("✓ Активен", in: CGRect(x: rect.minX + 12, y: rect.minY + 8, width: 110, height: 22), size: 12, weight: .bold, color: (w.0 == 8 ? UIColor(white: 0.15, alpha: 1) : .white), align: .left, shadow: w.0 != 8)
            }
            drawText(w.1, in: CGRect(x: rect.minX + 12, y: rect.maxY - 46, width: rect.width - 24, height: 22), size: 15, weight: .bold, color: .white, align: .left)
            drawText(w.2, in: CGRect(x: rect.minX + 12, y: rect.maxY - 24, width: rect.width - 24, height: 18), size: 11.5, weight: .medium, color: UIColor(white: 0.90, alpha: 0.85), align: .left)
        }
    }

    // MARK: - Right Panel: Original Control Center (Transparent)
    private func drawControlCenter(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        _ = ctx
        drawText("Центр управления", in: CGRect(x: 24, y: 18, width: 340, height: 34), size: 24, weight: .bold, color: .white, align: .left)
        drawFloatingPill(panel: panel, id: "ctrl_ctr", rect: CGRect(x: 520, y: 16, width: 216, height: 40), title: "↺ Центрировать", selected: true, cornerRadius: 18, fontSize: 15.5) { [weak self] in
            self?.onRecenter?()
        }

        let w: CGFloat = 348, h: CGFloat = 54
        let c1: CGFloat = 24, c2: CGFloat = 388
        drawFloatingPill(panel: panel, id: "ctrl_gyro", rect: CGRect(x: c1, y: 74, width: w, height: h), title: "Гироскоп: \(prefs.gyroEnabled ? "ВКЛ" : "ВЫКЛ")", selected: prefs.gyroEnabled, cornerRadius: 18, fontSize: 16.5) { [weak self] in self?.onToggleGyro?() }
        drawFloatingPill(panel: panel, id: "ctrl_hands", rect: CGRect(x: c2, y: 74, width: w, height: h), title: "3D-руки: \(prefs.handTrackingEnabled ? "ВКЛ" : "ВЫКЛ")", selected: prefs.handTrackingEnabled, cornerRadius: 18, fontSize: 16.5) { [weak self] in self?.onToggleHands?() }

        drawFloatingPill(panel: panel, id: "ctrl_ar", rect: CGRect(x: c1, y: 138, width: w, height: h), title: "AR Камера: \(prefs.arCameraEnabled ? "ВКЛ" : "ВЫКЛ")", selected: prefs.arCameraEnabled, cornerRadius: 18, fontSize: 16.5) { [weak self] in self?.onToggleArCamera?() }
        drawFloatingPill(panel: panel, id: "ctrl_sbs", rect: CGRect(x: c2, y: 138, width: w, height: h), title: "VR (SBS): \(prefs.stereoEnabled ? "ВКЛ" : "ВЫКЛ")", selected: prefs.stereoEnabled, cornerRadius: 18, fontSize: 16.5) { [weak self] in self?.onToggleStereo?() }

        drawFloatingPill(panel: panel, id: "ctrl_6dof", rect: CGRect(x: c1, y: 202, width: w, height: h), title: "ARKit 6DoF: \(prefs.ar6DofEnabled ? "ВКЛ" : "ВЫКЛ")", selected: prefs.ar6DofEnabled, cornerRadius: 18, fontSize: 16.5) { [weak self] in self?.onToggle6Dof?() }
        drawFloatingPill(panel: panel, id: "ctrl_laser", rect: CGRect(x: c2, y: 202, width: w, height: h), title: "Луч рук: \(prefs.handLaserEnabled ? "ВКЛ" : "ВЫКЛ")", selected: prefs.handLaserEnabled, cornerRadius: 18, fontSize: 16) { [weak self] in self?.onToggleHandLaser?() }

        drawFloatingPill(panel: panel, id: "ctrl_env", rect: CGRect(x: c1, y: 266, width: w, height: h), title: "Мир: \(prefs.envLabel())", selected: true, cornerRadius: 18, fontSize: 16) { [weak self] in self?.onCycleEnvironment?() }
        drawFloatingPill(panel: panel, id: "ctrl_opt", rect: CGRect(x: c2, y: 266, width: w, height: h), title: "Оптика: \(prefs.opticsLabel())", cornerRadius: 18, fontSize: 15.5) { [weak self] in self?.onCycleOptics?() }

        drawText("IPD (линзы): \(prefs.ipdMm) мм", in: CGRect(x: c1, y: 336, width: 320, height: 44), size: 17, weight: .semibold, color: .white, align: .left)
        drawFloatingPill(panel: panel, id: "ipd_m", rect: CGRect(x: 388, y: 334, width: 166, height: 48), title: "− 2 мм", cornerRadius: 18, fontSize: 16) { [weak self] in
            self?.prefs.ipdMm -= 2; panel.markDirty()
        }
        drawFloatingPill(panel: panel, id: "ipd_p", rect: CGRect(x: 570, y: 334, width: 166, height: 48), title: "+ 2 мм", cornerRadius: 18, fontSize: 16) { [weak self] in
            self?.prefs.ipdMm += 2; panel.markDirty()
        }

        let cm = Int(round(prefs.playerHeightOffset * 100))
        drawText("Рост: \(cm >= 0 ? "+" : "")\(cm) см", in: CGRect(x: c1, y: 398, width: 320, height: 44), size: 17, weight: .semibold, color: .white, align: .left)
        drawFloatingPill(panel: panel, id: "h_m", rect: CGRect(x: 388, y: 396, width: 110, height: 48), title: "− 5 см", cornerRadius: 18, fontSize: 15.5) { [weak self] in
            self?.prefs.playerHeightOffset -= 0.05; panel.markDirty()
        }
        drawFloatingPill(panel: panel, id: "h_p", rect: CGRect(x: 508, y: 396, width: 110, height: 48), title: "+ 5 см", cornerRadius: 18, fontSize: 15.5) { [weak self] in
            self?.prefs.playerHeightOffset += 0.05; panel.markDirty()
        }
        drawFloatingPill(panel: panel, id: "ctrl_shot", rect: CGRect(x: 626, y: 396, width: 110, height: 48), title: "📷 Фото", cornerRadius: 18, fontSize: 15) { [weak self] in
            self?.onScreenshot?()
        }

        drawText("Статус: \(arStatus)  •  \(fps) FPS  •  Чёрные 3D-руки", in: CGRect(x: 24, y: 472, width: sz.width - 48, height: 34), size: 15, weight: .medium, color: UIColor(red: 0.68, green: 0.91, blue: 1.0, alpha: 1.0), align: .center)
    }

    // MARK: - Transparent Floating Dock (Cropped Photo Icons + ZERO Background Box)
    private func drawBottomDock(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        _ = ctx
        let specs: [(String, String, CGFloat, () -> Void)] = [
            ("dk_headset", "dock_headset", 44, { [weak self] in
                self?.activeTab = .worlds
                self?.centerLibraryMode = true
                self?.markAllDirty()
            }),
            ("dk_camera", "dock_camera", 118, { [weak self] in self?.onScreenshot?() }),
            ("dk_meta", "dock_meta", 330, { [weak self] in
                self?.centerLibraryMode = false
                self?.showGemini = false
                self?.markAllDirty()
                self?.onRecenter?()
            }),
            ("dk_apps", "dock_apps", 412, { [weak self] in
                guard let self = self else { return }
                self.showGemini = false
                self.centerLibraryMode.toggle()
                self.markAllDirty()
            }),
            ("dk_browser", "dock_browser", 508, { [weak self] in
                self?.launchStoreOrUrl(storeId: "google", fallbackUrl: "https://www.google.com", label: "Браузер")
            }),
            ("dk_bell", "dock_bell", 734, { [weak self] in
                self?.showGemini.toggle()
                self?.markAllDirty()
            }),
            ("dk_sliders", "dock_sliders", 804, { [weak self] in self?.onToggleStereo?() }),
            ("dk_avatar", "dock_avatar", 872, { [weak self] in self?.onToggle6Dof?() })
        ]

        for (id, asset, x, act) in specs {
            let isMain = (asset == "dock_apps")
            let btnSz: CGFloat = isMain ? 66 : 52
            let y: CGFloat = isMain ? 16 : 23
            let r = CGRect(x: x, y: y, width: btnSz, height: btnSz)
            panel.addButton(id, rect: r.insetBy(dx: -6, dy: -6), action: act)

            if panel.hoveredButtonId == id {
                UIColor(white: 1.0, alpha: 0.25).setFill()
                UIBezierPath(ovalIn: r.insetBy(dx: -5, dy: -5)).fill()
            }
            let iconDst = (asset == "dock_headset" || asset == "dock_avatar" || asset == "dock_apps") ? r : r.insetBy(dx: 8, dy: 8)
            drawPngIcon(asset, in: iconDst)
        }

        let clock = timeFormatter.string(from: Date())
        let batStr = batteryPercent >= 0 ? "🔋 \(batteryPercent)%" : "🔋 —"
        drawText("📶  \(clock)   \(batStr)   •   \(fps) FPS", in: CGRect(x: 40, y: 98, width: sz.width - 80, height: 28), size: 13.5, weight: .medium, color: .white, align: .center)
    }

    // MARK: - Compact Game HUD (Transparent)
    private func drawGameHud(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        _ = ctx
        _ = sz
        drawText("▶ \(activeGameTitle)", in: CGRect(x: 24, y: 14, width: 410, height: 34), size: 19, weight: .bold, color: .white, align: .left)
        drawText("Очки: \(score)  •  Комбо: x\(combo)  •  \(fps) FPS", in: CGRect(x: 24, y: 48, width: 410, height: 26), size: 14, weight: .medium, color: UIColor(white: 0.94, alpha: 0.90), align: .left)

        drawFloatingPill(panel: panel, id: "gh_menu", rect: CGRect(x: 452, y: 18, width: 120, height: 42), title: "⌂ Меню", selected: true, solidWhiteSelected: true, cornerRadius: 16, fontSize: 14) { [weak self] in
            self?.onExitGame?()
        }
        drawFloatingPill(panel: panel, id: "gh_reset", rect: CGRect(x: 582, y: 18, width: 116, height: 42), title: "↺ Рестарт", cornerRadius: 16, fontSize: 14) { [weak self] in
            self?.onRestartGame?()
        }
        drawFloatingPill(panel: panel, id: "gh_track", rect: CGRect(x: 452, y: 70, width: 246, height: 40), title: "🎵 Сменить трек / Мир", cornerRadius: 16, fontSize: 13.5) { [weak self] in
            self?.onCycleGameTrack?()
        }
    }

    // MARK: - Virtual Keyboard & Gemini Panel
    private func drawKeyboard(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        _ = ctx
        let bg = UIBezierPath(roundedRect: CGRect(origin: .zero, size: sz).insetBy(dx: 4, dy: 4), cornerRadius: 28)
        UIColor(red: 0.08, green: 0.10, blue: 0.15, alpha: 0.56).setFill(); bg.fill()
        UIColor(white: 1.0, alpha: 0.25).setStroke(); bg.lineWidth = 1.5; bg.stroke()

        drawText("⌨ \(keyboardModeTitle)", in: CGRect(x: 24, y: 14, width: 340, height: 28), size: 15, weight: .semibold, color: .white, align: .left)
        let fieldR = CGRect(x: 24, y: 46, width: 690, height: 44)
        UIColor(white: 1.0, alpha: 0.16).setFill()
        UIBezierPath(roundedRect: fieldR, cornerRadius: 14).fill()
        drawText(keyboardText.isEmpty ? "Введите текст..." : keyboardText + "|", in: fieldR.insetBy(dx: 14, dy: 4), size: 16, weight: .medium, color: keyboardText.isEmpty ? UIColor(white: 1, alpha: 0.5) : .white, align: .left)

        drawFloatingPill(panel: panel, id: "kb_close", rect: CGRect(x: 730, y: 46, width: 146, height: 44), title: "✕ Закрыть", cornerRadius: 14, fontSize: 14) { [weak self] in
            self?.showKeyboard = false
            self?.markAllDirty()
        }

        let rows: [[String]] = keyboardLayout == "RU" ? [
            ["Й", "Ц", "У", "К", "Е", "Н", "Г", "Ш", "Щ", "З", "Х", "⌫"],
            ["Ф", "Ы", "В", "А", "П", "Р", "О", "Л", "Д", "Ж", "Э"],
            ["Я", "Ч", "С", "М", "И", "Т", "Ь", "Б", "Ю", "."],
            ["RU/EN", "ПРОБЕЛ", "ОЧИСТ.", "ГОТОВО"]
        ] : [
            ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P", "⌫"],
            ["A", "S", "D", "F", "G", "H", "J", "K", "L", "/"],
            ["Z", "X", "C", "V", "B", "N", "M", ".", "-", ":"],
            ["RU/EN", "ПРОБЕЛ", "ОЧИСТ.", "ГОТОВО"]
        ]

        var y: CGFloat = 104
        for (rIdx, row) in rows.enumerated() {
            if rIdx < 3 {
                let w: CGFloat = 65, h: CGFloat = 56, gap: CGFloat = 6
                for (cIdx, key) in row.enumerated() {
                    let x: CGFloat = 24 + CGFloat(cIdx) * (w + gap)
                    drawFloatingPill(panel: panel, id: "kb_\(rIdx)_\(cIdx)", rect: CGRect(x: x, y: y, width: w, height: h), title: key, cornerRadius: 12, fontSize: 17) { [weak self] in
                        guard let self = self else { return }
                        if key == "⌫" {
                            if !self.keyboardText.isEmpty { self.keyboardText.removeLast() }
                        } else {
                            self.keyboardText += key.lowercased()
                        }
                        self.keyboardPanel.markDirty()
                    }
                }
                y += h + 8
            } else {
                let specs: [(String, CGFloat)] = [("RU/EN", 120), ("ПРОБЕЛ", 356), ("ОЧИСТ.", 150), ("ГОТОВО", 204)]
                var x: CGFloat = 24
                for (lbl, kw) in specs {
                    let isDone = (lbl == "ГОТОВО")
                    drawFloatingPill(panel: panel, id: "kb_sp_\(lbl)", rect: CGRect(x: x, y: y, width: kw, height: 58), title: lbl, selected: isDone, solidWhiteSelected: isDone, cornerRadius: 14, fontSize: 15) { [weak self] in
                        guard let self = self else { return }
                        switch lbl {
                        case "RU/EN": self.keyboardLayout = (self.keyboardLayout == "RU") ? "EN" : "RU"
                        case "ПРОБЕЛ": self.keyboardText += " "
                        case "ОЧИСТ.": self.keyboardText = ""
                        case "ГОТОВО":
                            let txt = self.keyboardText.trimmingCharacters(in: .whitespacesAndNewlines)
                            self.showKeyboard = false
                            self.onKeyboardSubmit?(txt)
                            self.syncVisibility()
                        default: break
                        }
                        self.keyboardPanel.markDirty()
                    }
                    x += kw + 8
                }
            }
        }
    }

    private func drawGemini(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        _ = ctx
        _ = sz
        drawText("✨ Gemini AI & Помощь PocketVR OS", in: CGRect(x: 28, y: 20, width: 640, height: 34), size: 22, weight: .bold, color: .white, align: .left)
        drawFloatingPill(panel: panel, id: "gem_close", rect: CGRect(x: 780, y: 18, width: 152, height: 40), title: "✕ Назад в меню", selected: true, solidWhiteSelected: true, cornerRadius: 18, fontSize: 13.5) { [weak self] in
            self?.showGemini = false
            self?.markAllDirty()
        }

        let respBox = CGRect(x: 28, y: 74, width: 904, height: 244)
        UIColor(red: 0.08, green: 0.10, blue: 0.15, alpha: 0.44).setFill()
        UIBezierPath(roundedRect: respBox, cornerRadius: 22).fill()
        drawText(geminiResponse, in: respBox.insetBy(dx: 20, dy: 16), size: 17, weight: .regular, color: .white, align: .left)

        let q1 = "Как управлять руками без джойстиков?"
        let q2 = "Как загрузить игры .FTVR?"
        let q3 = "Какие миры и режимы есть в PocketVR?"
        drawFloatingPill(panel: panel, id: "gem_q1", rect: CGRect(x: 28, y: 336, width: 292, height: 64), title: "🖐 Управление руками", cornerRadius: 18, fontSize: 14) { [weak self] in self?.onAskGemini?(q1) }
        drawFloatingPill(panel: panel, id: "gem_q2", rect: CGRect(x: 334, y: 336, width: 292, height: 64), title: "📦 Формат .FTVR", cornerRadius: 18, fontSize: 14) { [weak self] in self?.onAskGemini?(q2) }
        drawFloatingPill(panel: panel, id: "gem_q3", rect: CGRect(x: 640, y: 336, width: 292, height: 64), title: "🌐 Миры и Студия Loft", cornerRadius: 18, fontSize: 14) { [weak self] in self?.onAskGemini?(q3) }

        drawFloatingPill(panel: panel, id: "gem_kbd", rect: CGRect(x: 28, y: 422, width: 444, height: 76), title: "⌨ Написать вопрос Gemini", selected: true, cornerRadius: 20, fontSize: 17) { [weak self] in
            guard let self = self else { return }
            self.keyboardModeTitle = "Вопрос к Gemini AI"
            self.keyboardText = ""
            self.showKeyboard = true
            self.markAllDirty()
        }
        drawFloatingPill(panel: panel, id: "gem_voice", rect: CGRect(x: 488, y: 422, width: 444, height: 76), title: "🎙 Спросить голосом", cornerRadius: 20, fontSize: 17) { [weak self] in
            self?.onStartVoice?()
        }
    }

    private func launchStoreOrUrl(storeId: String?, fallbackUrl: String?, label: String) {
        let items = StoreCatalog.allItems(prefs: prefs)
        if let sid = storeId, let found = items.first(where: { $0.id.caseInsensitiveCompare(sid) == .orderedSame }) {
            onLaunchItem?(found)
            return
        }
        if let url = fallbackUrl, !url.isEmpty, !url.hasPrefix("ACTION:") {
            let item = StoreItemModel(id: "web_\(label)", title: label, category: "WebXR", url: url, iconType: "WEB", description: url)
            onLaunchItem?(item)
        }
    }
}
