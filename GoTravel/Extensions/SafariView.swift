import SwiftUI
import SafariServices

/// アプリの中で開く Safari。
///
/// 広告の計測リンク（A8 の px.a8.net を通るもの）は、Safari にコンテンツブロッカーを入れている人だと
/// 計測のところで止められて開かない（「リンクが無効」とご報告があった）。最初の読み込みに失敗したら、
/// 計測を通さず行き先のページをそのまま開き直す
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SafariContainerController {
        SafariContainerController(url: url, fallbackURL: AffiliateLink.destination(of: url))
    }

    func updateUIViewController(_ uiViewController: SafariContainerController, context: Context) {}
}

/// Safari の画面を1枚入れておく入れ物。開き直すときに中身だけ入れかえる
final class SafariContainerController: UIViewController, SFSafariViewControllerDelegate {
    private let url: URL
    private var fallbackURL: URL?
    private var current: SFSafariViewController?

    init(url: URL, fallbackURL: URL?) {
        self.url = url
        self.fallbackURL = fallbackURL
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        show(url)
    }

    private func show(_ url: URL) {
        if let current {
            current.willMove(toParent: nil)
            current.view.removeFromSuperview()
            current.removeFromParent()
        }
        let safari = SFSafariViewController(url: url)
        safari.delegate = self
        addChild(safari)
        safari.view.frame = view.bounds
        safari.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(safari.view)
        safari.didMove(toParent: self)
        current = safari
    }

    func safariViewController(_ controller: SFSafariViewController, didCompleteInitialLoad didLoadSuccessfully: Bool) {
        guard !didLoadSuccessfully, let fallbackURL else { return }
        self.fallbackURL = nil
        show(fallbackURL)
    }

    /// 「完了」で閉じる（入れ物ごと閉じないと、空の画面が残る）
    func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
        dismiss(animated: true)
    }
}
