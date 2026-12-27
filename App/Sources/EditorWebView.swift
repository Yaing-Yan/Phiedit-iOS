/**
 * @license MIT
 * Copyright © 2025 程序小袁_2573. All rights reserved.
 * Licensed under MIT (https://opensource.org/licenses/MIT)
 */

import SwiftUI
import WebKit

struct EditorWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()

        // 编辑器需要在页面内直接播放音乐与打击音效
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let controller = WKUserContentController()
        let bridge = PhiBridge()
        controller.add(bridge, name: "phi")
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        bridge.webView = webView

        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.bounces = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false

        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }

        guard let resourceRoot = Bundle.main.resourceURL else {
            return webView
        }
        let index = resourceRoot.appendingPathComponent("web/index.html")
        webView.loadFileURL(index, allowingReadAccessTo: resourceRoot)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
