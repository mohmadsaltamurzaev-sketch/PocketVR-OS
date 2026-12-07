import UIKit
import AVFoundation

/// Plays bundled `pocketvr_loading.mp4` on launch cleanly, fading into the VR OS controller.
final class SplashViewController: UIViewController {
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var finished = false

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.02, green: 0.035, blue: 0.082, alpha: 1.0)

        let title = UILabel()
        title.text = "POCKETVR OS"
        title.font = .boldSystemFont(ofSize: 28)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)
        NSLayoutConstraint.activate([
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        if let url = Bundle.main.url(forResource: "pocketvr_loading", withExtension: "mp4") {
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.isMuted = false
            let layer = AVPlayerLayer(player: p)
            layer.frame = view.bounds
            layer.videoGravity = .resizeAspect
            view.layer.addSublayer(layer)
            self.player = p
            self.playerLayer = layer

            NotificationCenter.default.addObserver(
                self, selector: #selector(finishSplash),
                name: .AVPlayerItemDidPlayToEndTime, object: item
            )
            p.play()
        }

        let skipBtn = UIButton(type: .system)
        skipBtn.setTitle("Пропустить  ▶", for: .normal)
        skipBtn.setTitleColor(UIColor(red: 0.4, green: 0.88, blue: 1.0, alpha: 1), for: .normal)
        skipBtn.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        skipBtn.layer.cornerRadius = 14
        skipBtn.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        skipBtn.translatesAutoresizingMaskIntoConstraints = false
        skipBtn.addTarget(self, action: #selector(finishSplash), for: .touchUpInside)
        view.addSubview(skipBtn)
        NSLayoutConstraint.activate([
            skipBtn.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            skipBtn.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
        ])

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in
            self?.finishSplash()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer?.frame = view.bounds
    }

    @objc private func finishSplash() {
        guard !finished else { return }
        finished = true
        player?.pause()
        NotificationCenter.default.removeObserver(self)

        let vrVc = VrMainViewController()
        vrVc.modalTransitionStyle = .crossDissolve
        vrVc.modalPresentationStyle = .fullScreen
        if let win = view.window {
            UIView.transition(with: win, duration: 0.35, options: .transitionCrossDissolve) {
                win.rootViewController = vrVc
            }
        } else {
            present(vrVc, animated: true)
        }
    }
}
