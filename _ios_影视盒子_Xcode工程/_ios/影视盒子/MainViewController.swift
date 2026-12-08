import UIKit
import WebKit

/// 影视盒子主控制器：WKWebView 壳，加载云端网页。
/// 网页侧已内置品牌替换、投屏按钮（iOS 自动隐藏）、全屏铺满、刘海适配（ltv-ios.js）。
/// 这里只负责原生层：铺满状态栏、视频内联播放、旋转、下拉刷新、返回。
class MainViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {

    /// 云端地址（分享链接不变，带 sharecode 走网关鉴权；Cookie 由 WKWebView 自动持久化）
    private let appURL = "https://libretv-mobile-66000.app.workbuddy.host/?sharecode=YZA2RC5ZBL"
    private var webView: WKWebView!
    private var refreshControl: UIRefreshControl!
    private var backButton: UIButton!
    private var didInitialLoad = false

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true          // 视频在页面内播放，不强制系统全屏
        config.mediaTypesRequiringUserActionForPlayback = []  // 允许自动播放（HLS 起播更顺）
        config.allowsAirPlayForMediaPlayback = true      // iPhone 系统 AirPlay 投屏
        config.suppressesIncrementalRendering = false
        config.preferences.javaScriptEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.allowsContentJavaScript = true
        }

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.backgroundColor = UIColor(red: 0.043, green: 0.063, blue: 0.102, alpha: 1.0)
        webView.isOpaque = false
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.contentInsetAdjustmentBehavior = .never          // 内容延伸到刘海/状态栏下
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = true
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.043, green: 0.063, blue: 0.102, alpha: 1.0)

        // 下拉刷新
        refreshControl = UIRefreshControl()
        refreshControl.tintColor = UIColor(white: 1.0, alpha: 0.7)
        refreshControl.addTarget(self, action: #selector(doReload), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        // 悬浮返回键：仅当网页有历史时出现（iOS 全屏看剧时也能返回）
        backButton = UIButton(type: .system)
        let img = UIImage(systemName: "chevron.left")
        backButton.setImage(img, for: .normal)
        backButton.tintColor = .white
        backButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        backButton.layer.cornerRadius = 18
        backButton.layer.borderWidth = 1
        backButton.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.addTarget(self, action: #selector(goBack), for: .touchUpInside)
        view.addSubview(backButton)
        NSLayoutConstraint.activate([
            backButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            backButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            backButton.widthAnchor.constraint(equalToConstant: 36),
            backButton.heightAnchor.constraint(equalToConstant: 36)
        ])
        backButton.isHidden = true

        loadApp()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { false }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }
    override var shouldAutorotate: Bool { true }

    private func loadApp() {
        guard let url = URL(string: appURL) else { return }
        webView.load(URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30))
    }

    @objc private func doReload() {
        webView.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.refreshControl?.endRefreshing()
        }
    }

    @objc private func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    // 视频全屏时（网页 fixed 铺满），临时隐藏返回键，避免遮挡控制条
    private func applyFullscreenChrome() {
        webView.evaluateJavaScript("!!window.__LTV_FS_ON__") { [weak self] result, _ in
            let on = (result as? Bool) ?? false
            self?.backButton.isHidden = on || !(self?.webView.canGoBack ?? false)
        }
    }

    // MARK: - WKNavigationDelegate
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl?.endRefreshing()
        backButton.isHidden = !webView.canGoBack
        // 网页注入层在 load 后异步初始化，稍后再判一次全屏状态
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.applyFullscreenChrome()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        refreshControl?.endRefreshing()
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        refreshControl?.endRefreshing()
        // 冷启动偶发网络抖动：延迟重试一次
        if !didInitialLoad {
            didInitialLoad = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.loadApp()
            }
        }
    }

    // ATS 已放开，允许任意导航；外部链接（如 GitHub）在当前 WebView 打开
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(.allow)
    }

    // target="_blank" / window.open：用当前 WebView 加载，避免白屏
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    // MARK: - WKUIDelegate
    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: "影视盒子", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: "影视盒子", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }
}
