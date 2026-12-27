/**
 * @license MIT
 * Copyright © 2025 程序小袁_2573. All rights reserved.
 * Licensed under MIT (https://opensource.org/licenses/MIT)
 *
 * phi 消息通道：把 JS 适配层的调用转成 iOS 的文件系统操作与系统 UI。
 */

import Foundation
import CoreFoundation
import WebKit
import UIKit
import UniformTypeIdentifiers

final class PhiBridge: NSObject, WKScriptMessageHandler, UIDocumentPickerDelegate {
    weak var webView: WKWebView?

    private let fm = FileManager.default
    private var pickerCallback: (([[String: String]]) -> Void)?

    // ------------------------------------------------------------------
    // 路径
    // ------------------------------------------------------------------

    private var documentsURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var exportsURL: URL {
        documentsURL.appendingPathComponent("exports", isDirectory: true)
    }

    private func resolve(_ path: String) -> URL? {
        let parts = path
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." }
        if parts.contains("..") { return nil }
        var url = documentsURL
        for part in parts { url.appendPathComponent(part) }
        return url
    }

    private func ensureParent(_ url: URL) {
        let parent = url.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try? fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
    }

    private func resourceURL(_ name: String) -> URL? {
        guard let root = Bundle.main.resourceURL else { return nil }
        let parts = name.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").map(String.init).filter { !$0.isEmpty }
        if parts.contains("..") { return nil }
        var url = root
        for part in parts { url.appendPathComponent(part) }
        return url
    }

    // ------------------------------------------------------------------
    // 回复
    // ------------------------------------------------------------------

    private func jsLiteral(_ value: Any?) -> String {
        guard let value = value, !(value is NSNull) else { return "null" }
        if let str = value as? String {
            return quote(str)
        }
        if let num = value as? NSNumber {
            // NSNumber 也承载布尔值，需要按 objCType 区分（'c'/'B' 表示布尔）
            let objCType = String(cString: num.objCType)
            if objCType == "c" || objCType == "B" {
                return num.boolValue ? "true" : "false"
            }
            return num.stringValue
        }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return "null"
    }

    private func quote(_ str: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [str]),
           let text = String(data: data, encoding: .utf8),
           text.count >= 2 {
            // text 形如 ["..."]，取中间部分即为 JSON 字符串字面量
            return String(text.dropFirst().dropLast())
        }
        return "\"\""
    }

    private func evaluate(_ js: String) {
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func reply(_ id: String, _ payload: Any?) {
        evaluate("window.__phiResolve(\(quote(id)), true, \(jsLiteral(payload)), null)")
    }

    private func reject(_ id: String, _ message: String) {
        evaluate("window.__phiResolve(\(quote(id)), false, null, \(quote(message)))")
    }

    // ------------------------------------------------------------------
    // 消息入口
    // ------------------------------------------------------------------

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "phi",
              let body = message.body as? [String: Any],
              let id = body["id"] as? String,
              let method = body["method"] as? String else { return }
        let args = body["args"] as? [Any] ?? []

        func arg(_ i: Int) -> String { (args.indices.contains(i) ? args[i] as? String : nil) ?? "" }

        do {
            switch method {
            case "readText":
                let url = resolve(arg(0))
                guard let url = url, fm.fileExists(atPath: url.path) else { reply(id, nil); return }
                reply(id, try String(contentsOf: url, encoding: .utf8))

            case "writeText":
                guard let url = resolve(arg(0)) else { reject(id, "非法路径"); return }
                ensureParent(url)
                try arg(1).write(to: url, atomically: true, encoding: .utf8)
                reply(id, nil)

            case "readBinary":
                let url = resolve(arg(0))
                guard let url = url, fm.fileExists(atPath: url.path) else { reply(id, nil); return }
                let data = try Data(contentsOf: url)
                reply(id, data.base64EncodedString())

            case "writeBinary":
                guard let url = resolve(arg(0)) else { reject(id, "非法路径"); return }
                ensureParent(url)
                guard let data = Data(base64Encoded: arg(1)) else { reject(id, "base64 解码失败"); return }
                try data.write(to: url)
                reply(id, nil)

            case "exists":
                let url = resolve(arg(0))
                reply(id, url.map { fm.fileExists(atPath: $0.path) } ?? false)

            case "list":
                guard let url = resolve(arg(0)) else { reject(id, "非法路径"); return }
                let recursive = (args.indices.contains(1) ? args[1] as? Bool : false) ?? false
                reply(id, listFiles(url, recursive: recursive))

            case "mkdir":
                guard let url = resolve(arg(0)) else { reject(id, "非法路径"); return }
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
                reply(id, nil)

            case "remove":
                guard let url = resolve(arg(0)) else { reject(id, "非法路径"); return }
                if fm.fileExists(atPath: url.path) {
                    try fm.removeItem(at: url)
                }
                reply(id, nil)

            case "move":
                guard let from = resolve(arg(0)), let to = resolve(arg(1)) else { reject(id, "非法路径"); return }
                ensureParent(to)
                if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
                try fm.moveItem(at: from, to: to)
                reply(id, nil)

            case "copy":
                guard let from = resolve(arg(0)), let to = resolve(arg(1)) else { reject(id, "非法路径"); return }
                ensureParent(to)
                if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
                try fm.copyItem(at: from, to: to)
                reply(id, nil)

            case "size":
                guard let url = resolve(arg(0)) else { reject(id, "非法路径"); return }
                reply(id, folderSize(url))

            case "readResourceText":
                guard let url = resourceURL(arg(0)), fm.fileExists(atPath: url.path) else { reply(id, nil); return }
                reply(id, try String(contentsOf: url, encoding: .utf8))

            case "readResourceBinary":
                guard let url = resourceURL(arg(0)), fm.fileExists(atPath: url.path) else { reply(id, nil); return }
                reply(id, try Data(contentsOf: url).base64EncodedString())

            case "pickFiles":
                let kind = arg(0)
                let multiple = (args.indices.contains(1) ? args[1] as? Bool : false) ?? false
                pickFiles(id: id, kind: kind, multiple: multiple)

            case "writeExport":
                let name = arg(0)
                let safeName = name.replacingOccurrences(of: "/", with: "_")
                try fm.createDirectory(at: exportsURL, withIntermediateDirectories: true)
                let url = exportsURL.appendingPathComponent(safeName)
                guard let data = Data(base64Encoded: arg(1)) else { reject(id, "base64 解码失败"); return }
                try data.write(to: url)
                reply(id, url.path)

            case "presentExports":
                let names = (args.indices.contains(0) ? args[0] as? [String] : nil) ?? []
                presentExports(names)
                reply(id, nil)

            case "openUrl":
                if let url = URL(string: arg(0)) {
                    UIApplication.shared.open(url)
                }
                reply(id, nil)

            case "noop":
                reply(id, nil)

            default:
                reject(id, "未知的原生方法：\(method)")
            }
        }
        catch {
            reject(id, error.localizedDescription)
        }
    }

    // ------------------------------------------------------------------
    // 文件系统
    // ------------------------------------------------------------------

    private func listFiles(_ dir: URL, recursive: Bool) -> [String] {
        let base = dir.standardizedFileURL.path
        var result: [String] = []

        if recursive {
            if let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: []) {
                while let item = enumerator.nextObject() as? URL {
                    let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    if isDir { continue }
                    let full = item.standardizedFileURL.path
                    if full.hasPrefix(base + "/") {
                        result.append(String(full.dropFirst(base.count + 1)))
                    }
                }
            }
        }
        else {
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) {
                for item in items { result.append(item.lastPathComponent) }
            }
        }
        return result
    }

    private func folderSize(_ url: URL) -> Int {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.intValue ?? 0
        }
        var total = 0
        if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: []) {
            while let item = enumerator.nextObject() as? URL {
                let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                if values?.isRegularFile == true {
                    total += values?.fileSize ?? 0
                }
            }
        }
        return total
    }

    // ------------------------------------------------------------------
    // 系统 UI
    // ------------------------------------------------------------------

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
            ?? scenes.flatMap { $0.windows }.first
        guard var vc = window?.rootViewController else { return nil }
        while let presented = vc.presentedViewController { vc = presented }
        return vc
    }

    private func pickFiles(id: String, kind: String, multiple: Bool) {
        var types: [UTType] = []
        switch kind {
        case "audio": types = [.audio]
        case "image": types = [.image]
        case "chart": types = [.zip, .json, UTType(filenameExtension: "pez") ?? .data, UTType(filenameExtension: "pec") ?? .data]
        default: types = [.item]
        }

        guard let host = topViewController() else { reject(id, "无法打开文件选择器"); return }

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = multiple
        picker.delegate = self
        pickerCallback = { [weak self] results in
            self?.reply(id, results)
        }
        host.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        var results: [[String: String]] = []
        for url in urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            results.append([
                "name": url.lastPathComponent,
                "data": data.base64EncodedString()
            ])
        }
        let callback = pickerCallback
        pickerCallback = nil
        callback?(results)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let callback = pickerCallback
        pickerCallback = nil
        callback?([])
    }

    private func presentExports(_ names: [String]) {
        var urls: [URL] = []
        for name in names {
            let safe = name.replacingOccurrences(of: "/", with: "_")
            let url = exportsURL.appendingPathComponent(safe)
            if fm.fileExists(atPath: url.path) { urls.append(url) }
        }
        guard !urls.isEmpty, let host = topViewController() else { return }

        let sheet = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = host.view
            popover.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        host.present(sheet, animated: true)
    }
}
