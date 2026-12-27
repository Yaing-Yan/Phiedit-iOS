/**
 * @license MIT
 * Copyright © 2025 程序小袁_2573. All rights reserved.
 * Licensed under MIT (https://opensource.org/licenses/MIT)
 *
 * Phiedit-2573 的 iOS 宿主。
 * WKWebView 承载 Web 版编辑器，通过 phi 消息通道提供文件系统原语与系统 UI。
 */

import SwiftUI
import UIKit

@main
struct PhieditApp: App {
    var body: some Scene {
        WindowGroup {
            EditorWebView()
                .ignoresSafeArea()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}
