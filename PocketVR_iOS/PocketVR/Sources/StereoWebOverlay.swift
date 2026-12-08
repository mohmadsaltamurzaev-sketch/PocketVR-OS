import UIKit
import WebKit

/// In-VR Stereo SBS Web Browser overlay (`WKWebView` + right-eye synced mirror + top navigation pill)
/// matching Android PocketVR OS `buildStereoAppOverlay` for YouTube, Google, VK, Telegram, VRChat & Roblox.
final class StereoWebOverlay: UIView, WKNavigationDelegate {
    private let webView: WKWebView
    private let rightMirrorImageView = UIImageView()
    private let leftContainer = UIView()
    private let rightContainer = UIView()
    private let toolbar = UIView()
    private let urlLabel = UILabel()
    private let sbsBtn = UIButton(type: .system)

    private var mirrorTimer: Timer?
    private var snapshotInFlight = false
    var stereoSbsEnabled: Bool = true {
        didSet { updateLayoutMode() }
    }
    var onClose: (() -> Void)?

    override init(frame: CGRect) {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        self.webView = WKWebView(frame: .zero, configuration: cfg)
        super.init(frame: frame)

        backgroundColor = .black
        isHidden = true

        leftContainer.clipsToBounds = true
        rightContainer.clipsToBounds = true
        rightMirrorImageView.contentMode = .scaleToFill
        rightContainer.addSubview(rightMirrorImageView)
        leftContainer.addSubview(webView)
        addSubview(leftContainer)
        addSubview(rightContainer)

        webView.navigationDelegate = self
        setupToolbar()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        mirrorTimer?.invalidate()
    }

    private func setupToolbar() {
        toolbar.backgroundColor = UIColor(red: 0.04, green: 0.07, blue: 0.14, alpha: 0.90)
        toolbar.layer.cornerRadius = 14
        addSubview(toolbar)

        let backBtn = makePill("◀ Назад", color: UIColor(white: 1, alpha: 0.16), sel: #selector(goBack))
        let closeBtn = makePill("✕ В меню", color: UIColor(red: 0.72, green: 0.16, blue: 0.22, alpha: 0.90), sel: #selector(closeTapped))
        sbsBtn.setTitle("SBS: ВКЛ", for: .normal)
        sbsBtn.setTitleColor(.white, for: .normal)
        sbsBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        sbsBtn.backgroundColor = UIColor(red: 0.12, green: 0.48, blue: 0.85, alpha: 0.88)
        sbsBtn.layer.cornerRadius = 10
        sbsBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        sbsBtn.addTarget(self, action: #selector(toggleSbs), for: .touchUpInside)

        urlLabel.textColor = UIColor(white: 0.88, alpha: 1)
        urlLabel.font = .systemFont(ofSize: 12, weight: .medium)
        urlLabel.lineBreakMode = .byTruncatingMiddle

        for v in [backBtn, urlLabel, sbsBtn, closeBtn] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            toolbar.addSubview(v)
        }

        NSLayoutConstraint.activate([
            backBtn.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
            backBtn.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            closeBtn.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            closeBtn.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            sbsBtn.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -8),
            sbsBtn.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            urlLabel.leadingAnchor.constraint(equalTo: backBtn.trailingAnchor, constant: 10),
            urlLabel.trailingAnchor.constraint(equalTo: sbsBtn.leadingAnchor, constant: -10),
            urlLabel.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor)
        ])
    }

    private func makePill(_ title: String, color: UIColor, sel: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        b.backgroundColor = color
        b.layer.cornerRadius = 10
        b.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        b.addTarget(self, action: sel, for: .touchUpInside)
        return b
    }

    func open(urlString: String, sbsEnabled: Bool) {
        var raw = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.hasPrefix("http://") && !raw.hasPrefix("https://") {
            if !raw.contains(".") || raw.contains(" ") {
                let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw
                raw = "https://www.google.com/search?q=\(encoded)"
            } else {
                raw = "https://" + raw
            }
        }
        let encodedUrl = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw
        guard let url = URL(string: raw) ?? URL(string: encodedUrl) else { return }
        stereoSbsEnabled = sbsEnabled
        urlLabel.text = url.host ?? raw
        isHidden = false
        webView.load(URLRequest(url: url))
        startMirrorTimer()
    }

    func close() {
        mirrorTimer?.invalidate()
        mirrorTimer = nil
        webView.stopLoading()
        isHidden = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateLayoutMode()
    }

    private func updateLayoutMode() {
        let b = bounds
        toolbar.frame = CGRect(x: 16, y: safeAreaInsets.top + 8, width: max(200, b.width - 32), height: 40)
        let topY = toolbar.frame.maxY + 6
        let h = max(100, b.height - topY)
        sbsBtn.setTitle(stereoSbsEnabled ? "SBS: ВКЛ" : "SBS: ВЫКЛ", for: .normal)
        if stereoSbsEnabled {
            rightContainer.isHidden = false
            leftContainer.frame = CGRect(x: 0, y: topY, width: b.width * 0.5, height: h)
            rightContainer.frame = CGRect(x: b.width * 0.5, y: topY, width: b.width * 0.5, height: h)
        } else {
            rightContainer.isHidden = true
            leftContainer.frame = CGRect(x: 0, y: topY, width: b.width, height: h)
        }
        webView.frame = leftContainer.bounds
        rightMirrorImageView.frame = rightContainer.bounds
    }

    private func startMirrorTimer() {
        mirrorTimer?.invalidate()
        snapshotInFlight = false
        mirrorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
            guard let self = self, !self.isHidden, self.stereoSbsEnabled, !self.snapshotInFlight else { return }
            self.snapshotInFlight = true
            let cfg = WKSnapshotConfiguration()
            cfg.afterScreenUpdates = false
            self.webView.takeSnapshot(with: cfg) { [weak self] img, _ in
                self?.snapshotInFlight = false
                if let img = img {
                    self?.rightMirrorImageView.image = img
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        urlLabel.text = webView.url?.absoluteString ?? urlLabel.text
    }

    @objc private func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    @objc private func toggleSbs() {
        stereoSbsEnabled.toggle()
    }

    @objc private func closeTapped() {
        close()
        onClose?()
    }
}
