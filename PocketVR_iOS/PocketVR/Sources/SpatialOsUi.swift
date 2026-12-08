import UIKit
import SceneKit

/// Horizon-inspired frosted translucent Spatial UI:
/// - Single centered curved Library panel ("Библиотека") + floating translucent Bottom Dock
/// - Custom PocketVR rounded-square vector icons only (no third-party app/store logos)
/// - Unified tabs: Все, Игры, .FTVR, Миры (incl. Студия Loft), Браузер, Настройки
final class SpatialOsUi {
    let rootNode = SCNNode()

    var centerHubPanel: SpatialPanelNode!
    var bottomDockPanel: SpatialPanelNode!
    var gameHudPanel: SpatialPanelNode!
    var keyboardPanel: SpatialPanelNode!
    var geminiPanel: SpatialPanelNode!

    var allPanels: [SpatialPanelNode] {
        [centerHubPanel, bottomDockPanel, gameHudPanel, keyboardPanel, geminiPanel]
    }

    enum HubTab: Int {
        case all = 0
        case games = 1
        case ftvr = 2
        case worlds = 3
        case browser = 4
        case settings = 5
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
            case .webOnly: return "Браузер"
            }
        }
    }

    enum SortKind: Int, CaseIterable {
        case defaultOrder = 0
        case alphabetical = 1
        case recent = 2

        var title: String {
            switch self {
            case .defaultOrder: return "По умолч."
            case .alphabetical: return "А – Я"
            case .recent: return "Недавние"
            }
        }
    }

    private struct LibraryTile {
        let id: String
        let title: String
        let badge: String
        let kind: String // "game", "web", "ftvr"
        let storeItem: StoreItemModel?
        let ftvrUrl: URL?
        let accentTop: UIColor
        let accentBottom: UIColor
    }

    var activeTab: HubTab = .all
    var filterKind: FilterKind = .all
    var sortKind: SortKind = .defaultOrder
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
        centerHubPanel.markDirty()
    }

    func markAllDirty() {
        allPanels.forEach { $0.markDirty() }
        syncVisibility()
    }

    func syncVisibility() {
        let inMenu = showMainPanels && !showGemini
        centerHubPanel.isHidden = !inMenu
        bottomDockPanel.isHidden = !inMenu && !showGemini
        gameHudPanel.isHidden = showMainPanels
        geminiPanel.isHidden = !showGemini
        keyboardPanel.isHidden = !showKeyboard
    }

    func updateAndRedraw(now: TimeInterval) {
        syncVisibility()
        for p in allPanels where !p.isHidden {
            let period: TimeInterval = (p.panelId == "hub" || p.panelId == "dock" || p.panelId == "gamehud") ? 0.5 : 0
            p.redrawIfNeeded(now: now, periodicSeconds: period)
        }
    }

    private func buildPanels() {
        centerHubPanel = SpatialPanelNode(
            id: "hub", widthMeters: 2.06, heightMeters: 1.12, curveRadius: 2.8, cw: 1220, ch: 660,
            angleDeg: 0, posY: 0.22, arcDist: 1.76, tiltXDeg: -2
        ) { [weak self] p, ctx, sz in self?.drawHorizonLibrary(panel: p, ctx: ctx, sz: sz) }

        bottomDockPanel = SpatialPanelNode(
            id: "dock", widthMeters: 1.38, heightMeters: 0.22, curveRadius: 2.8, cw: 880, ch: 140,
            angleDeg: 0, posY: -0.49, arcDist: 1.62, tiltXDeg: 10
        ) { [weak self] p, ctx, sz in self?.drawBottomDock(panel: p, ctx: ctx, sz: sz) }

        gameHudPanel = SpatialPanelNode(
            id: "gamehud", widthMeters: 1.10, heightMeters: 0.20, curveRadius: 2.5, cw: 720, ch: 130,
            angleDeg: 0, posY: 0.56, arcDist: 1.78, tiltXDeg: 12
        ) { [weak self] p, ctx, sz in self?.drawGameHud(panel: p, ctx: ctx, sz: sz) }

        keyboardPanel = SpatialPanelNode(
            id: "keyboard", widthMeters: 1.46, heightMeters: 0.64, curveRadius: 2.5, cw: 900, ch: 400,
            angleDeg: 0, posY: -0.22, arcDist: 1.50, tiltXDeg: 18
        ) { [weak self] p, ctx, sz in self?.drawKeyboard(panel: p, ctx: ctx, sz: sz) }

        geminiPanel = SpatialPanelNode(
            id: "gemini", widthMeters: 1.62, heightMeters: 0.94, curveRadius: 2.6, cw: 960, ch: 560,
            angleDeg: 0, posY: 0.20, arcDist: 1.72, tiltXDeg: -2
        ) { [weak self] p, ctx, sz in self?.drawGemini(panel: p, ctx: ctx, sz: sz) }

        allPanels.forEach { rootNode.addChildNode($0) }
    }

    // MARK: - Frosted Glass Horizon Theme Helpers
    private func drawFrostedSurface(ctx: CGContext, rect: CGRect, cornerRadius: CGFloat, darkness: CGFloat = 0.56, rimAlpha: CGFloat = 0.24) {
        let clipPath = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)
        ctx.saveGState()
        clipPath.addClip()

        let colors = [
            UIColor(red: 0.16, green: 0.18, blue: 0.23, alpha: darkness + 0.05).cgColor,
            UIColor(red: 0.11, green: 0.13, blue: 0.17, alpha: darkness).cgColor,
            UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: darkness + 0.04).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.55, 1.0]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
        }

        // Subtle soft frost grain sheen at top edge
        let topSheenColors = [
            UIColor(white: 1.0, alpha: 0.14).cgColor,
            UIColor(white: 1.0, alpha: 0.0).cgColor
        ] as CFArray
        if let sheen = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: topSheenColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(sheen, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.22), options: [])
        }
        ctx.restoreGState()

        UIColor(white: 1.0, alpha: rimAlpha).setStroke()
        clipPath.lineWidth = 1.6
        clipPath.stroke()
    }

    private func drawGlassPill(
        panel: SpatialPanelNode,
        ctx: CGContext,
        id: String,
        rect: CGRect,
        title: String,
        subtitle: String? = nil,
        selected: Bool = false,
        solidWhiteSelected: Bool = false,
        cornerRadius: CGFloat = 18,
        fontSize: CGFloat = 15,
        align: NSTextAlignment = .center,
        action: @escaping () -> Void
    ) {
        panel.addButton(id, rect: rect, action: action)
        let hovered = (panel.hoveredButtonId == id)

        let bg: UIColor
        let border: UIColor
        let textCol: UIColor
        if selected && solidWhiteSelected {
            bg = UIColor(white: 1.0, alpha: hovered ? 0.98 : 0.92)
            border = UIColor(white: 1.0, alpha: 1.0)
            textCol = UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0)
        } else if selected {
            bg = UIColor(red: 0.24, green: 0.56, blue: 0.96, alpha: hovered ? 0.42 : 0.30)
            border = UIColor(red: 0.52, green: 0.80, blue: 1.0, alpha: 0.78)
            textCol = .white
        } else if hovered {
            bg = UIColor(white: 1.0, alpha: 0.22)
            border = UIColor(white: 1.0, alpha: 0.58)
            textCol = .white
        } else {
            bg = UIColor(white: 1.0, alpha: 0.09)
            border = UIColor(white: 1.0, alpha: 0.14)
            textCol = UIColor(white: 1.0, alpha: 0.90)
        }

        let path = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)
        bg.setFill(); path.fill()
        border.setStroke(); path.lineWidth = (hovered || selected) ? 1.8 : 1.0; path.stroke()

        let textRect = rect.insetBy(dx: 14, dy: 4)
        if let sub = subtitle, !sub.isEmpty {
            drawText(title, in: CGRect(x: textRect.minX, y: rect.minY + 7, width: textRect.width, height: rect.height * 0.48), size: fontSize, weight: .semibold, color: textCol, align: align)
            let subCol = (selected && solidWhiteSelected) ? UIColor(white: 0.28, alpha: 0.9) : UIColor(white: 0.84, alpha: 0.78)
            drawText(sub, in: CGRect(x: textRect.minX, y: rect.minY + rect.height * 0.50, width: textRect.width, height: rect.height * 0.42), size: max(11, fontSize - 3), weight: .regular, color: subCol, align: align)
        } else {
            drawText(title, in: textRect, size: fontSize, weight: .semibold, color: textCol, align: align)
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
        s.draw(with: CGRect(x: rect.minX, y: yOff, width: rect.width, height: min(rect.height, bound.height + 2)), options: [.usesLineFragmentOrigin], attributes: attrs, context: nil)
    }

    // MARK: - Main Horizon Library Panel
    private func drawHorizonLibrary(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawFrostedSurface(ctx: ctx, rect: CGRect(origin: .zero, size: sz).insetBy(dx: 4, dy: 4), cornerRadius: 34, darkness: 0.58, rimAlpha: 0.24)

        // Centered Title
        drawText("Библиотека", in: CGRect(x: 340, y: 20, width: 540, height: 34), size: 25, weight: .semibold, color: .white, align: .center)

        // Search pill bar directly below title
        let searchR = CGRect(x: 390, y: 62, width: 440, height: 38)
        let queryEmpty = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        drawGlassPill(
            panel: panel, ctx: ctx, id: "lib_search", rect: searchR,
            title: queryEmpty ? "🔍  Поиск в библиотеке..." : "🔍  \(searchQuery)",
            selected: !queryEmpty, cornerRadius: 19, fontSize: 14, align: .left
        ) { [weak self] in
            self?.onOpenSearchKeyboard?()
        }
        if !queryEmpty {
            let clrR = CGRect(x: searchR.maxX - 42, y: searchR.minY + 4, width: 34, height: 30)
            drawGlassPill(panel: panel, ctx: ctx, id: "lib_search_clr", rect: clrR, title: "✕", cornerRadius: 14, fontSize: 13) { [weak self] in
                self?.searchQuery = ""
                self?.page = 0
                self?.centerHubPanel.markDirty()
            }
        }

        // Left Sidebar Navigation Pills (white active pill like Horizon OS)
        let navTabs: [(HubTab, String, String)] = [
            (.all, "⊞", "Все"),
            (.games, "🎮", "Игры"),
            (.ftvr, "📦", ".FTVR"),
            (.worlds, "🌐", "Миры"),
            (.browser, "🌍", "Браузер"),
            (.settings, "⚙", "Настройки")
        ]
        var tabY: CGFloat = 128
        for (idx, tabInfo) in navTabs.enumerated() {
            if idx == 5 {
                // Subtle separator above Settings
                UIColor(white: 1.0, alpha: 0.16).setFill()
                ctx.fill(CGRect(x: 42, y: tabY + 4, width: 196, height: 1.2))
                tabY += 18
            }
            let r = CGRect(x: 36, y: tabY, width: 212, height: 48)
            let isSel = (activeTab == tabInfo.0)
            panel.addButton("tab_\(tabInfo.0.rawValue)", rect: r) { [weak self] in
                self?.activeTab = tabInfo.0
                self?.page = 0
                self?.centerHubPanel.markDirty()
            }
            let hovered = (panel.hoveredButtonId == "tab_\(tabInfo.0.rawValue)")
            if isSel {
                let p = UIBezierPath(roundedRect: r, cornerRadius: 24)
                UIColor(white: 1.0, alpha: hovered ? 0.98 : 0.92).setFill()
                p.fill()
            } else if hovered {
                let p = UIBezierPath(roundedRect: r, cornerRadius: 24)
                UIColor(white: 1.0, alpha: 0.14).setFill()
                p.fill()
            }
            let col = isSel ? UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0) : UIColor(white: 1.0, alpha: 0.86)
            drawText("  \(tabInfo.1)   \(tabInfo.2)", in: r.insetBy(dx: 10, dy: 4), size: 16, weight: isSel ? .semibold : .medium, color: col, align: .left)
            tabY += 56
        }

        // Right Sidebar: Filter + Sort + Quick Actions
        let rx: CGFloat = 986
        let rw: CGFloat = 200
        drawGlassPill(panel: panel, ctx: ctx, id: "lib_filter", rect: CGRect(x: rx, y: 128, width: rw, height: 44), title: "▽ Фильтр: \(filterKind.title)  ▾", cornerRadius: 16, fontSize: 13.5, align: .left) { [weak self] in
            guard let self = self else { return }
            let next = (self.filterKind.rawValue + 1) % FilterKind.allCases.count
            self.filterKind = FilterKind(rawValue: next) ?? .all
            self.page = 0
            self.centerHubPanel.markDirty()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "lib_sort", rect: CGRect(x: rx, y: 182, width: rw, height: 44), title: "⇅ Сорт: \(sortKind.title)  ▾", cornerRadius: 16, fontSize: 13.5, align: .left) { [weak self] in
            guard let self = self else { return }
            let next = (self.sortKind.rawValue + 1) % SortKind.allCases.count
            self.sortKind = SortKind(rawValue: next) ?? .defaultOrder
            self.page = 0
            self.centerHubPanel.markDirty()
        }

        UIColor(white: 1.0, alpha: 0.14).setFill()
        ctx.fill(CGRect(x: rx + 6, y: 242, width: rw - 12, height: 1.2))

        drawGlassPill(panel: panel, ctx: ctx, id: "r_import_ftvr", rect: CGRect(x: rx, y: 256, width: rw, height: 44), title: "+ Импорт .FTVR", selected: true, cornerRadius: 16, fontSize: 14) { [weak self] in
            self?.onImportNvr?()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "r_stereo", rect: CGRect(x: rx, y: 310, width: rw, height: 42), title: prefs.stereoEnabled ? "🥽 Режим: VR SBS" : "📱 Режим: Моно", selected: prefs.stereoEnabled, cornerRadius: 16, fontSize: 13.5) { [weak self] in
            self?.onToggleStereo?()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "r_ar", rect: CGRect(x: rx, y: 360, width: rw, height: 42), title: "📷 AR Фон: \(prefs.arCameraEnabled ? "ВКЛ" : "ВЫКЛ")", selected: prefs.arCameraEnabled, cornerRadius: 16, fontSize: 13.5) { [weak self] in
            self?.onToggleArCamera?()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "r_hands", rect: CGRect(x: rx, y: 410, width: rw, height: 42), title: "🖐 3D Руки: \(prefs.handTrackingEnabled ? "ВКЛ" : "ВЫКЛ")", selected: prefs.handTrackingEnabled, cornerRadius: 16, fontSize: 13.5) { [weak self] in
            self?.onToggleHands?()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "r_recenter", rect: CGRect(x: rx, y: 460, width: rw, height: 42), title: "↺ Центр вида", cornerRadius: 16, fontSize: 13.5) { [weak self] in
            self?.onRecenter?()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "r_help", rect: CGRect(x: rx, y: 512, width: rw, height: 42), title: "❓ Помощь / Gemini", cornerRadius: 16, fontSize: 13.5) { [weak self] in
            self?.showGemini = true
            self?.markAllDirty()
        }

        // Center Content Area (x: 278..958, y: 120..625)
        switch activeTab {
        case .worlds:
            drawWorldsGrid(panel: panel, ctx: ctx)
        case .settings:
            drawSettingsGrid(panel: panel, ctx: ctx)
        case .all, .games, .ftvr, .browser:
            drawAppsAndFtvrGrid(panel: panel, ctx: ctx)
        }
    }

    private func buildFilteredTiles() -> [LibraryTile] {
        var tiles: [LibraryTile] = []

        let items = StoreCatalog.allItems(prefs: prefs)
        for item in items {
            let isWeb = item.url.hasPrefix("http://") || item.url.hasPrefix("https://")
            if activeTab == .games && isWeb { continue }
            if activeTab == .browser && !isWeb { continue }
            if activeTab == .ftvr { continue }

            if activeTab == .all {
                if filterKind == .ftvrOnly { continue }
                if filterKind == .vrGames && isWeb { continue }
                if filterKind == .webOnly && !isWeb { continue }
            }

            let palette = iconPalette(for: item.id, isWeb: isWeb)
            tiles.append(LibraryTile(
                id: "item_\(item.id)",
                title: item.title,
                badge: item.iconType,
                kind: isWeb ? "web" : "game",
                storeItem: item,
                ftvrUrl: nil,
                accentTop: palette.0,
                accentBottom: palette.1
            ))
        }

        // Append .FTVR packages
        if activeTab == .ftvr || (activeTab == .all && (filterKind == .all || filterKind == .ftvrOnly)) {
            for (idx, g) in nvrGames.enumerated() {
                let cTop = idx % 2 == 0
                    ? UIColor(red: 0.14, green: 0.72, blue: 0.96, alpha: 1.0)
                    : UIColor(red: 0.62, green: 0.34, blue: 0.98, alpha: 1.0)
                let cBot = idx % 2 == 0
                    ? UIColor(red: 0.10, green: 0.32, blue: 0.78, alpha: 1.0)
                    : UIColor(red: 0.34, green: 0.16, blue: 0.70, alpha: 1.0)
                tiles.append(LibraryTile(
                    id: "ftvr_\(g.url.lastPathComponent)",
                    title: g.name,
                    badge: "FTVR",
                    kind: "ftvr",
                    storeItem: nil,
                    ftvrUrl: g.url,
                    accentTop: cTop,
                    accentBottom: cBot
                ))
            }
        }

        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            tiles = tiles.filter { $0.title.lowercased().contains(q) || $0.badge.lowercased().contains(q) }
        }

        if sortKind == .alphabetical {
            tiles.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        } else if sortKind == .recent {
            tiles.reverse()
        }
        return tiles
    }

    private func drawAppsAndFtvrGrid(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize = CGSize(width: 1220, height: 660)) {
        _ = sz
        let tiles = buildFilteredTiles()

        // Action pills for Browser / FTVR tabs
        var gridTopY: CGFloat = 128
        if activeTab == .ftvr {
            drawGlassPill(panel: panel, ctx: ctx, id: "ftvr_hdr_imp", rect: CGRect(x: 280, y: 126, width: 326, height: 42), title: "+ Импорт .FTVR игры (Файлы)", selected: true, cornerRadius: 16, fontSize: 14) { [weak self] in
                self?.onImportNvr?()
            }
            drawGlassPill(panel: panel, ctx: ctx, id: "ftvr_hdr_reload", rect: CGRect(x: 622, y: 126, width: 326, height: 42), title: "↻ Обновить список (\(nvrGames.count))", cornerRadius: 16, fontSize: 14) { [weak self] in
                self?.reloadNvrList()
            }
            gridTopY = 182
        } else if activeTab == .browser {
            drawGlassPill(panel: panel, ctx: ctx, id: "web_hdr_add", rect: CGRect(x: 280, y: 126, width: 668, height: 42), title: "+ Добавить свой сайт в VR Браузер", selected: true, cornerRadius: 16, fontSize: 14) { [weak self] in
                self?.onAddSite?()
            }
            gridTopY = 182
        }

        if tiles.isEmpty {
            drawText("Ничего не найдено по запросу.\nНажмите Поиск или Импорт .FTVR.", in: CGRect(x: 300, y: 240, width: 620, height: 120), size: 18, weight: .medium, color: UIColor(white: 1.0, alpha: 0.72), align: .center)
            return
        }

        let perPage = activeTab == .ftvr || activeTab == .browser ? 10 : 15
        let totalPages = max(1, (tiles.count + perPage - 1) / perPage)
        page = max(0, min(page, totalPages - 1))
        let slice = Array(tiles.dropFirst(page * perPage).prefix(perPage))

        let cols = 5
        let iconSize: CGFloat = 104
        let colStep: CGFloat = 136
        let rowStep: CGFloat = 152
        let startX: CGFloat = 294

        for (i, tile) in slice.enumerated() {
            let col = i % cols
            let row = i / cols
            let ix = startX + CGFloat(col) * colStep
            let iy = gridTopY + CGFloat(row) * rowStep
            let hitR = CGRect(x: ix - 10, y: iy - 6, width: iconSize + 20, height: iconSize + 44)
            let iconR = CGRect(x: ix, y: iy, width: iconSize, height: iconSize)

            panel.addButton(tile.id, rect: hitR) { [weak self] in
                if let item = tile.storeItem {
                    self?.onLaunchItem?(item)
                } else if let url = tile.ftvrUrl {
                    self?.onLaunchNvr?(url)
                }
            }
            let hovered = (panel.hoveredButtonId == tile.id)
            drawPocketVrTileIcon(ctx: ctx, rect: iconR, tile: tile, hovered: hovered)

            let labelR = CGRect(x: ix - 12, y: iy + iconSize + 6, width: iconSize + 24, height: 34)
            drawText(tile.title, in: labelR, size: 12.5, weight: hovered ? .semibold : .medium, color: UIColor(white: 1.0, alpha: hovered ? 1.0 : 0.88), align: .center)

            if activeTab == .ftvr, let url = tile.ftvrUrl {
                let delR = CGRect(x: iconR.maxX - 24, y: iconR.minY - 4, width: 26, height: 26)
                drawGlassPill(panel: panel, ctx: ctx, id: "del_\(tile.id)", rect: delR, title: "✕", cornerRadius: 13, fontSize: 12) { [weak self] in
                    self?.onDeleteNvr?(url)
                }
            }
        }

        if totalPages > 1 {
            drawGlassPill(panel: panel, ctx: ctx, id: "pg_prev", rect: CGRect(x: 470, y: 598, width: 88, height: 38), title: "◀", cornerRadius: 19, fontSize: 16) { [weak self] in
                guard let self = self else { return }
                self.page = (self.page - 1 + totalPages) % totalPages
                self.centerHubPanel.markDirty()
            }
            drawText("Стр. \(page + 1) / \(totalPages)", in: CGRect(x: 564, y: 598, width: 100, height: 38), size: 14, weight: .medium, color: UIColor(white: 1.0, alpha: 0.78), align: .center)
            drawGlassPill(panel: panel, ctx: ctx, id: "pg_next", rect: CGRect(x: 670, y: 598, width: 88, height: 38), title: "▶", cornerRadius: 19, fontSize: 16) { [weak self] in
                guard let self = self else { return }
                self.page = (self.page + 1) % totalPages
                self.centerHubPanel.markDirty()
            }
        }
    }

    private func drawWorldsGrid(panel: SpatialPanelNode, ctx: CGContext) {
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
        drawText("Выберите виртуальную среду (активна: \(prefs.envLabel()))", in: CGRect(x: 280, y: 120, width: 660, height: 28), size: 15, weight: .medium, color: UIColor(white: 1.0, alpha: 0.82), align: .left)

        let cardW: CGFloat = 212
        let cardH: CGFloat = 140
        for (i, w) in worlds.enumerated() {
            let col = i % 3
            let row = i / 3
            let x: CGFloat = 282 + CGFloat(col) * 224
            let y: CGFloat = 158 + CGFloat(row) * 154
            let rect = CGRect(x: x, y: y, width: cardW, height: cardH)
            let bid = "world_\(w.0)"
            panel.addButton(bid, rect: rect) { [weak self] in
                self?.onSelectEnvironment?(w.0)
            }
            let active = (prefs.envMode == w.0)
            let hovered = (panel.hoveredButtonId == bid)
            let p = UIBezierPath(roundedRect: rect, cornerRadius: 22)
            ctx.saveGState()
            p.addClip()
            let cols = [w.3.cgColor, w.4.cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
            }
            UIColor.black.withAlphaComponent(0.28).setFill()
            ctx.fill(CGRect(x: rect.minX, y: rect.maxY - 56, width: rect.width, height: 56))
            ctx.restoreGState()

            (active ? UIColor.white : UIColor(white: 1.0, alpha: hovered ? 0.75 : 0.26)).setStroke()
            p.lineWidth = active ? 3.0 : (hovered ? 2.2 : 1.2)
            p.stroke()

            let textColor = (w.0 == 8) ? UIColor(white: 0.14, alpha: 1) : UIColor.white
            if active {
                drawText("✓ Активен", in: CGRect(x: rect.minX + 12, y: rect.minY + 10, width: 100, height: 22), size: 12, weight: .bold, color: textColor, align: .left)
            }
            drawText(w.1, in: CGRect(x: rect.minX + 12, y: rect.maxY - 50, width: rect.width - 24, height: 24), size: 16, weight: .bold, color: .white, align: .left)
            drawText(w.2, in: CGRect(x: rect.minX + 12, y: rect.maxY - 26, width: rect.width - 24, height: 18), size: 12, weight: .medium, color: UIColor(white: 0.90, alpha: 0.85), align: .left)
        }
    }

    private func drawSettingsGrid(panel: SpatialPanelNode, ctx: CGContext) {
        _ = ctx
        let cm = Int(round(prefs.playerHeightOffset * 100))
        let rows: [(String, String, String, Bool, () -> Void)] = [
            ("set_stereo", prefs.stereoEnabled ? "🥽 VR Стерео (2 глаза): ВКЛ" : "📱 Режим Моно (без очков)", "Переключить экран", prefs.stereoEnabled, { [weak self] in self?.onToggleStereo?() }),
            ("set_ar", "📷 Сквозная AR Камера", prefs.arCameraEnabled ? "Включена" : "Выключена", prefs.arCameraEnabled, { [weak self] in self?.onToggleArCamera?() }),
            ("set_hands", "🖐 Трекинг 3D рук (чёрные)", prefs.handTrackingEnabled ? "Включён (Vision)" : "Выключен", prefs.handTrackingEnabled, { [weak self] in self?.onToggleHands?() }),
            ("set_laser", "🎯 Луч наведения рук", prefs.handLaserEnabled ? "Виден в меню" : "Скрыт", prefs.handLaserEnabled, { [weak self] in self?.onToggleHandLaser?() }),
            ("set_gyro", "🧭 Гироскоп (поворот)", prefs.gyroEnabled ? "Активен" : "Выкл", prefs.gyroEnabled, { [weak self] in self?.onToggleGyro?() }),
            ("set_6dof", "🚶 Ходьба 6DoF (ARKit)", prefs.ar6DofEnabled ? "Масштаб комнаты" : "Только углы", prefs.ar6DofEnabled, { [weak self] in self?.onToggle6Dof?() }),
            ("set_opt", "👁 Оптика: \(prefs.opticsLabel())", "IPD: \(prefs.ipdMm) мм", true, { [weak self] in self?.onCycleOptics?() }),
            ("set_roll", "🔄 Поворот картинки: \(prefs.screenRollDeg)°", "Нажмите для сдвига", prefs.screenRollDeg != 0, { [weak self] in self?.onCycleRoll?() }),
            ("set_h_dn", "⬇ Высота: \(cm) см (-10 см)", "Опустить камеру/меню", false, { [weak self] in
                self?.prefs.playerHeightOffset = max(-1.0, (self?.prefs.playerHeightOffset ?? 0) - 0.1)
                self?.centerHubPanel.markDirty()
            }),
            ("set_h_up", "⬆ Высота: \(cm) см (+10 см)", "Поднять камеру/меню", false, { [weak self] in
                self?.prefs.playerHeightOffset = min(1.0, (self?.prefs.playerHeightOffset ?? 0) + 0.1)
                self?.centerHubPanel.markDirty()
            })
        ]

        let w: CGFloat = 322
        let h: CGFloat = 72
        for (idx, item) in rows.enumerated() {
            let col = idx % 2
            let row = idx / 2
            let x: CGFloat = 282 + CGFloat(col) * 338
            let y: CGFloat = 132 + CGFloat(row) * 84
            drawGlassPill(panel: panel, ctx: ctx, id: item.0, rect: CGRect(x: x, y: y, width: w, height: h), title: item.1, subtitle: item.2, selected: item.3, cornerRadius: 20, fontSize: 15, align: .left, action: item.4)
        }

        drawGlassPill(panel: panel, ctx: ctx, id: "set_shot", rect: CGRect(x: 282, y: 556, width: 322, height: 56), title: "📸 Сделать скриншот", cornerRadius: 20, fontSize: 15) { [weak self] in
            self?.onScreenshot?()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "set_gemini", rect: CGRect(x: 620, y: 556, width: 322, height: 56), title: "✨ Справка и Gemini ИИ", selected: true, cornerRadius: 20, fontSize: 15) { [weak self] in
            self?.showGemini = true
            self?.markAllDirty()
        }
    }

    // MARK: - PocketVR Custom Vector App Icons
    private func iconPalette(for id: String, isWeb: Bool) -> (UIColor, UIColor) {
        switch id {
        case "vrgameshub": return (UIColor(red: 0.14, green: 0.30, blue: 0.88, alpha: 1), UIColor(red: 0.72, green: 0.12, blue: 0.44, alpha: 1))
        case "basket100": return (UIColor(red: 0.98, green: 0.56, blue: 0.14, alpha: 1), UIColor(red: 0.82, green: 0.24, blue: 0.08, alpha: 1))
        case "candyhunt": return (UIColor(red: 0.16, green: 0.82, blue: 0.52, alpha: 1), UIColor(red: 0.06, green: 0.48, blue: 0.34, alpha: 1))
        case "archery": return (UIColor(red: 0.96, green: 0.74, blue: 0.18, alpha: 1), UIColor(red: 0.76, green: 0.34, blue: 0.10, alpha: 1))
        case "airhockey": return (UIColor(red: 0.14, green: 0.72, blue: 0.98, alpha: 1), UIColor(red: 0.10, green: 0.34, blue: 0.82, alpha: 1))
        case "gravity": return (UIColor(red: 0.46, green: 0.26, blue: 0.92, alpha: 1), UIColor(red: 0.12, green: 0.10, blue: 0.36, alpha: 1))
        case "fpvdrone": return (UIColor(red: 0.22, green: 0.62, blue: 0.94, alpha: 1), UIColor(red: 0.14, green: 0.24, blue: 0.54, alpha: 1))
        case "horror": return (UIColor(red: 0.56, green: 0.10, blue: 0.18, alpha: 1), UIColor(red: 0.10, green: 0.04, blue: 0.08, alpha: 1))
        case "minecraft": return (UIColor(red: 0.34, green: 0.78, blue: 0.28, alpha: 1), UIColor(red: 0.38, green: 0.24, blue: 0.14, alpha: 1))
        case "handbox": return (UIColor(red: 0.94, green: 0.40, blue: 0.38, alpha: 1), UIColor(red: 0.54, green: 0.20, blue: 0.68, alpha: 1))
        case "handparticle": return (UIColor(red: 0.88, green: 0.26, blue: 0.84, alpha: 1), UIColor(red: 0.18, green: 0.62, blue: 0.94, alpha: 1))
        case "ballshooter": return (UIColor(red: 0.96, green: 0.30, blue: 0.28, alpha: 1), UIColor(red: 0.58, green: 0.12, blue: 0.36, alpha: 1))
        case "youtube": return (UIColor(red: 0.96, green: 0.16, blue: 0.18, alpha: 1), UIColor(red: 0.64, green: 0.04, blue: 0.08, alpha: 1))
        case "google": return (UIColor(red: 0.24, green: 0.56, blue: 0.96, alpha: 1), UIColor(red: 0.18, green: 0.72, blue: 0.48, alpha: 1))
        case "vk": return (UIColor(red: 0.12, green: 0.48, blue: 0.96, alpha: 1), UIColor(red: 0.06, green: 0.28, blue: 0.72, alpha: 1))
        case "telegram": return (UIColor(red: 0.22, green: 0.72, blue: 0.98, alpha: 1), UIColor(red: 0.10, green: 0.46, blue: 0.86, alpha: 1))
        case "vrchat": return (UIColor(red: 0.20, green: 0.80, blue: 0.86, alpha: 1), UIColor(red: 0.26, green: 0.32, blue: 0.86, alpha: 1))
        case "roblox": return (UIColor(red: 0.30, green: 0.34, blue: 0.42, alpha: 1), UIColor(red: 0.12, green: 0.14, blue: 0.18, alpha: 1))
        default:
            return isWeb
                ? (UIColor(red: 0.34, green: 0.54, blue: 0.96, alpha: 1), UIColor(red: 0.22, green: 0.32, blue: 0.76, alpha: 1))
                : (UIColor(red: 0.30, green: 0.72, blue: 0.94, alpha: 1), UIColor(red: 0.22, green: 0.38, blue: 0.82, alpha: 1))
        }
    }

    private func drawPocketVrTileIcon(ctx: CGContext, rect: CGRect, tile: LibraryTile, hovered: Bool) {
        let cr: CGFloat = 24
        let path = UIBezierPath(roundedRect: rect, cornerRadius: cr)
        ctx.saveGState()
        path.addClip()

        let colors = [tile.accentTop.cgColor, tile.accentBottom.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
        }
        // Soft glossy highlight arc at top
        UIColor(white: 1.0, alpha: 0.18).setFill()
        UIBezierPath(ovalIn: CGRect(x: rect.minX - 10, y: rect.minY - 22, width: rect.width + 20, height: 52)).fill()

        let cx = rect.midX
        let cy = rect.midY
        UIColor.white.setStroke()
        UIColor.white.setFill()

        let itemId = tile.storeItem?.id ?? (tile.kind == "ftvr" ? "ftvr" : tile.id)
        switch itemId {
        case "vrgameshub":
            ctx.setLineCap(.round)
            ctx.setLineWidth(6)
            UIColor(red: 0.22, green: 0.90, blue: 1.0, alpha: 1).setStroke()
            ctx.move(to: CGPoint(x: cx - 26, y: cy + 24)); ctx.addLine(to: CGPoint(x: cx + 22, y: cy - 24)); ctx.strokePath()
            UIColor(red: 1.0, green: 0.26, blue: 0.42, alpha: 1).setStroke()
            ctx.move(to: CGPoint(x: cx + 26, y: cy + 24)); ctx.addLine(to: CGPoint(x: cx - 22, y: cy - 24)); ctx.strokePath()
        case "basket100":
            ctx.setLineWidth(2.6)
            UIBezierPath(ovalIn: CGRect(x: cx - 24, y: cy - 24, width: 48, height: 48)).stroke()
            ctx.move(to: CGPoint(x: cx - 24, y: cy)); ctx.addLine(to: CGPoint(x: cx + 24, y: cy))
            ctx.move(to: CGPoint(x: cx, y: cy - 24)); ctx.addLine(to: CGPoint(x: cx, y: cy + 24)); ctx.strokePath()
        case "candyhunt":
            ctx.setLineWidth(3.2)
            let half = UIBezierPath(arcCenter: CGPoint(x: cx, y: cy + 4), radius: 22, startAngle: 0.15, endAngle: .pi - 0.15, clockwise: true)
            UIColor(red: 1.0, green: 0.30, blue: 0.46, alpha: 1).setFill(); half.fill()
            UIColor.white.setStroke(); half.stroke()
            ctx.move(to: CGPoint(x: cx - 26, y: cy - 16)); ctx.addLine(to: CGPoint(x: cx + 28, y: cy - 4)); ctx.strokePath()
        case "archery":
            ctx.setLineWidth(3.0)
            UIBezierPath(ovalIn: CGRect(x: cx - 24, y: cy - 24, width: 48, height: 48)).stroke()
            UIBezierPath(ovalIn: CGRect(x: cx - 12, y: cy - 12, width: 24, height: 24)).stroke()
            UIBezierPath(ovalIn: CGRect(x: cx - 4, y: cy - 4, width: 8, height: 8)).fill()
        case "airhockey":
            ctx.setLineWidth(3.0)
            UIBezierPath(roundedRect: CGRect(x: cx - 28, y: cy - 18, width: 56, height: 36), cornerRadius: 8).stroke()
            UIBezierPath(ovalIn: CGRect(x: cx - 8, y: cy - 8, width: 16, height: 16)).fill()
        case "gravity":
            ctx.setLineWidth(2.4)
            UIBezierPath(ovalIn: CGRect(x: cx - 12, y: cy - 12, width: 24, height: 24)).fill()
            UIBezierPath(ovalIn: CGRect(x: cx - 30, y: cy - 9, width: 60, height: 18)).stroke()
        case "fpvdrone":
            ctx.setLineWidth(3.5)
            ctx.move(to: CGPoint(x: cx - 20, y: cy - 20)); ctx.addLine(to: CGPoint(x: cx + 20, y: cy + 20))
            ctx.move(to: CGPoint(x: cx + 20, y: cy - 20)); ctx.addLine(to: CGPoint(x: cx - 20, y: cy + 20)); ctx.strokePath()
            for dx in [-20, 20] as [CGFloat] {
                for dy in [-20, 20] as [CGFloat] {
                    UIBezierPath(ovalIn: CGRect(x: cx + dx - 8, y: cy + dy - 8, width: 16, height: 16)).stroke()
                }
            }
        case "horror":
            let beam = UIBezierPath()
            beam.move(to: CGPoint(x: cx - 8, y: cy + 10))
            beam.addLine(to: CGPoint(x: cx - 26, y: cy - 24))
            beam.addLine(to: CGPoint(x: cx + 26, y: cy - 24))
            beam.addLine(to: CGPoint(x: cx + 8, y: cy + 10))
            beam.close()
            UIColor(white: 1.0, alpha: 0.72).setFill(); beam.fill()
            UIBezierPath(roundedRect: CGRect(x: cx - 8, y: cy + 8, width: 16, height: 18), cornerRadius: 4).fill()
        case "minecraft":
            ctx.setLineWidth(2.5)
            UIBezierPath(roundedRect: CGRect(x: cx - 20, y: cy - 20, width: 40, height: 40), cornerRadius: 6).stroke()
            UIBezierPath(rect: CGRect(x: cx - 20, y: cy - 20, width: 40, height: 14)).fill()
        case "handbox", "handparticle", "ballshooter":
            ctx.setLineWidth(2.8)
            UIBezierPath(roundedRect: CGRect(x: cx - 18, y: cy - 18, width: 24, height: 24), cornerRadius: 6).fill()
            UIBezierPath(ovalIn: CGRect(x: cx - 2, y: cy - 2, width: 22, height: 22)).stroke()
        case "youtube":
            let tri = UIBezierPath()
            tri.move(to: CGPoint(x: cx - 12, y: cy - 18))
            tri.addLine(to: CGPoint(x: cx + 20, y: cy))
            tri.addLine(to: CGPoint(x: cx - 12, y: cy + 18))
            tri.close()
            tri.fill()
        case "telegram":
            let pl = UIBezierPath()
            pl.move(to: CGPoint(x: cx - 24, y: cy))
            pl.addLine(to: CGPoint(x: cx + 24, y: cy - 18))
            pl.addLine(to: CGPoint(x: cx + 10, y: cy + 20))
            pl.addLine(to: CGPoint(x: cx - 4, y: cy + 8))
            pl.close()
            pl.fill()
        case "ftvr":
            let cart = UIBezierPath(roundedRect: CGRect(x: cx - 26, y: cy - 22, width: 52, height: 44), cornerRadius: 10)
            ctx.setLineWidth(2.5)
            UIColor(white: 1.0, alpha: 0.22).setFill(); cart.fill()
            UIColor.white.setStroke(); cart.stroke()
            drawText("FTVR", in: CGRect(x: cx - 26, y: cy - 12, width: 52, height: 24), size: 15, weight: .black, color: .white, align: .center)
        default:
            drawText(String(tile.badge.prefix(4)), in: rect.insetBy(dx: 8, dy: 8), size: 22, weight: .bold, color: .white, align: .center)
        }

        ctx.restoreGState()
        let borderCol = hovered ? UIColor.white : UIColor(white: 1.0, alpha: 0.22)
        borderCol.setStroke()
        path.lineWidth = hovered ? 3.2 : 1.2
        path.stroke()
    }

    // MARK: - Floating Bottom Dock (Horizon Style + Battery/Time/FPS)
    private func drawBottomDock(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawFrostedSurface(ctx: ctx, rect: CGRect(origin: .zero, size: sz).insetBy(dx: 3, dy: 3), cornerRadius: 34, darkness: 0.60, rimAlpha: 0.24)

        let dockItems: [(String, String, Bool, () -> Void)] = [
            ("dk_world", "🌌", false, { [weak self] in
                self?.activeTab = .worlds
                self?.centerHubPanel.markDirty()
            }),
            ("dk_shot", "📷", false, { [weak self] in self?.onScreenshot?() }),
            ("dk_saber", "⚔", false, { [weak self] in
                if let item = StoreCatalog.builtInItems.first(where: { $0.id == "vrgameshub" }) {
                    self?.onLaunchItem?(item)
                }
            }),
            ("dk_lib", "⊞", true, { [weak self] in
                guard let self = self else { return }
                self.showGemini = false
                self.activeTab = .all
                self.markAllDirty()
                self.onRecenter?()
            }),
            ("dk_ftvr", "📦", false, { [weak self] in
                self?.showGemini = false
                self?.activeTab = .ftvr
                self?.markAllDirty()
            }),
            ("dk_web", "🌍", false, { [weak self] in
                self?.showGemini = false
                self?.activeTab = .browser
                self?.markAllDirty()
            }),
            ("dk_ai", "✨", false, { [weak self] in
                guard let self = self else { return }
                self.showGemini.toggle()
                self.markAllDirty()
            }),
            ("dk_voice", "🎙", false, { [weak self] in self?.onStartVoice?() })
        ]

        let btnSize: CGFloat = 62
        let gap: CGFloat = 24
        let totalW = CGFloat(dockItems.count) * btnSize + CGFloat(dockItems.count - 1) * gap
        let startX = (sz.width - totalW) * 0.5
        let topY: CGFloat = 18

        for (i, item) in dockItems.enumerated() {
            let x = startX + CGFloat(i) * (btnSize + gap)
            let rect = CGRect(x: x, y: topY, width: btnSize, height: btnSize)
            panel.addButton(item.0, rect: rect, action: item.3)
            let hovered = (panel.hoveredButtonId == item.0)
            let cr: CGFloat = item.2 ? btnSize * 0.5 : 18
            let p = UIBezierPath(roundedRect: rect, cornerRadius: cr)
            if item.2 {
                UIColor(white: 1.0, alpha: hovered ? 1.0 : 0.94).setFill(); p.fill()
                drawText(item.1, in: rect, size: 25, weight: .bold, color: UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1), align: .center)
            } else {
                UIColor(white: 1.0, alpha: hovered ? 0.28 : 0.12).setFill(); p.fill()
                UIColor(white: 1.0, alpha: hovered ? 0.85 : 0.18).setStroke(); p.lineWidth = hovered ? 2.0 : 1.0; p.stroke()
                drawText(item.1, in: rect, size: 24, weight: .semibold, color: .white, align: .center)
            }
        }

        // Micro telemetry row (matches reference image bottom status bar)
        let clock = timeFormatter.string(from: Date())
        let batStr = batteryPercent >= 0 ? "🔋 \(batteryPercent)%" : "🔋 —"
        let info = "\(arStatus)   •   \(clock)   •   \(batStr)   •   \(fps) FPS"
        drawText(info, in: CGRect(x: 40, y: 94, width: sz.width - 80, height: 28), size: 13, weight: .medium, color: UIColor(white: 1.0, alpha: 0.78), align: .center)
    }

    // MARK: - Compact Game HUD
    private func drawGameHud(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawFrostedSurface(ctx: ctx, rect: CGRect(origin: .zero, size: sz).insetBy(dx: 3, dy: 3), cornerRadius: 28, darkness: 0.62, rimAlpha: 0.28)
        drawText("▶ \(activeGameTitle)", in: CGRect(x: 24, y: 14, width: 410, height: 34), size: 19, weight: .bold, color: .white, align: .left)
        drawText("Очки: \(score)  •  Комбо: x\(combo)  •  \(fps) FPS", in: CGRect(x: 24, y: 48, width: 410, height: 26), size: 14, weight: .medium, color: UIColor(white: 0.90, alpha: 0.85), align: .left)

        drawGlassPill(panel: panel, ctx: ctx, id: "gh_menu", rect: CGRect(x: 452, y: 18, width: 120, height: 42), title: "⌂ Меню", selected: true, solidWhiteSelected: true, cornerRadius: 16, fontSize: 14) { [weak self] in
            self?.onExitGame?()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "gh_reset", rect: CGRect(x: 582, y: 18, width: 116, height: 42), title: "↺ Рестарт", cornerRadius: 16, fontSize: 14) { [weak self] in
            self?.onRestartGame?()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "gh_track", rect: CGRect(x: 452, y: 70, width: 246, height: 40), title: "🎵 Сменить трек / Мир", cornerRadius: 16, fontSize: 13.5) { [weak self] in
            self?.onCycleGameTrack?()
        }
    }

    // MARK: - Virtual Keyboard (Search, URL, Gemini)
    private func drawKeyboard(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawFrostedSurface(ctx: ctx, rect: CGRect(origin: .zero, size: sz).insetBy(dx: 3, dy: 3), cornerRadius: 30, darkness: 0.72, rimAlpha: 0.28)
        drawText("⌨ \(keyboardModeTitle)", in: CGRect(x: 24, y: 14, width: 340, height: 28), size: 15, weight: .semibold, color: .white, align: .left)

        let fieldR = CGRect(x: 24, y: 46, width: 690, height: 44)
        UIColor(white: 1.0, alpha: 0.14).setFill()
        UIBezierPath(roundedRect: fieldR, cornerRadius: 14).fill()
        drawText(keyboardText.isEmpty ? "Введите текст..." : keyboardText + "|", in: fieldR.insetBy(dx: 14, dy: 4), size: 16, weight: .medium, color: keyboardText.isEmpty ? UIColor(white: 1, alpha: 0.45) : .white, align: .left)

        drawGlassPill(panel: panel, ctx: ctx, id: "kb_close", rect: CGRect(x: 730, y: 46, width: 146, height: 44), title: "✕ Закрыть", cornerRadius: 14, fontSize: 14) { [weak self] in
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
                let w: CGFloat = 65
                let h: CGFloat = 56
                let gap: CGFloat = 6
                let startX: CGFloat = 24
                for (cIdx, key) in row.enumerated() {
                    let x = startX + CGFloat(cIdx) * (w + gap)
                    let r = CGRect(x: x, y: y, width: w, height: h)
                    drawGlassPill(panel: panel, ctx: ctx, id: "kb_\(rIdx)_\(cIdx)", rect: r, title: key, cornerRadius: 12, fontSize: 17) { [weak self] in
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
                    let r = CGRect(x: x, y: y, width: kw, height: 58)
                    let isDone = (lbl == "ГОТОВО")
                    drawGlassPill(panel: panel, ctx: ctx, id: "kb_sp_\(lbl)", rect: r, title: lbl, selected: isDone, solidWhiteSelected: isDone, cornerRadius: 14, fontSize: 15) { [weak self] in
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

    // MARK: - Gemini AI & Quick Guide Panel
    private func drawGemini(panel: SpatialPanelNode, ctx: CGContext, sz: CGSize) {
        drawFrostedSurface(ctx: ctx, rect: CGRect(origin: .zero, size: sz).insetBy(dx: 4, dy: 4), cornerRadius: 34, darkness: 0.64, rimAlpha: 0.28)
        drawText("✨ Gemini AI & Помощь PocketVR OS", in: CGRect(x: 28, y: 20, width: 640, height: 34), size: 22, weight: .bold, color: .white, align: .left)

        drawGlassPill(panel: panel, ctx: ctx, id: "gem_close", rect: CGRect(x: 780, y: 18, width: 152, height: 40), title: "✕ Назад в меню", selected: true, solidWhiteSelected: true, cornerRadius: 18, fontSize: 13.5) { [weak self] in
            self?.showGemini = false
            self?.markAllDirty()
        }

        let respBox = CGRect(x: 28, y: 74, width: 904, height: 244)
        UIColor(white: 1.0, alpha: 0.08).setFill()
        UIBezierPath(roundedRect: respBox, cornerRadius: 22).fill()
        drawText(geminiResponse, in: respBox.insetBy(dx: 20, dy: 16), size: 17, weight: .regular, color: .white, align: .left)

        let q1 = "Как управлять руками без джойстиков?"
        let q2 = "Как загрузить игры .FTVR?"
        let q3 = "Какие миры и режимы есть в PocketVR?"
        drawGlassPill(panel: panel, ctx: ctx, id: "gem_q1", rect: CGRect(x: 28, y: 336, width: 292, height: 64), title: "🖐 Управление руками", cornerRadius: 18, fontSize: 14) { [weak self] in self?.onAskGemini?(q1) }
        drawGlassPill(panel: panel, ctx: ctx, id: "gem_q2", rect: CGRect(x: 334, y: 336, width: 292, height: 64), title: "📦 Формат .FTVR", cornerRadius: 18, fontSize: 14) { [weak self] in self?.onAskGemini?(q2) }
        drawGlassPill(panel: panel, ctx: ctx, id: "gem_q3", rect: CGRect(x: 640, y: 336, width: 292, height: 64), title: "🌐 Миры и Студия Loft", cornerRadius: 18, fontSize: 14) { [weak self] in self?.onAskGemini?(q3) }

        drawGlassPill(panel: panel, ctx: ctx, id: "gem_kbd", rect: CGRect(x: 28, y: 422, width: 444, height: 76), title: "⌨ Написать вопрос Gemini", selected: true, cornerRadius: 20, fontSize: 17) { [weak self] in
            guard let self = self else { return }
            self.keyboardModeTitle = "Вопрос к Gemini AI"
            self.keyboardText = ""
            self.showKeyboard = true
            self.markAllDirty()
        }
        drawGlassPill(panel: panel, ctx: ctx, id: "gem_voice", rect: CGRect(x: 488, y: 422, width: 444, height: 76), title: "🎙 Спросить голосом", cornerRadius: 20, fontSize: 17) { [weak self] in
            self?.onStartVoice?()
        }
    }
}
