import SwiftUI

@main
struct CrestApp: App {
    @StateObject private var link = AddressLink()
    @AppStorage("desktop") private var address = Endpoint.defaultAddress
    @State private var code = ""
    @State private var status = ""
    @State private var showingScanner = false

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Form {
                    Section("快捷扫码配对") {
                        Button {
                            showingScanner = true
                        } label: {
                            Label("扫描桌面端局域网二维码", systemImage: "qrcode.viewfinder")
                        }
                    }
                    Section("桌面地址与配对码") {
                        TextField(Endpoint.defaultAddress, text: $address)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("四位配对码（可选）", text: $code)
                            .keyboardType(.numberPad)
                        Button("发送到 Apple Watch") {
                            sendToWatch()
                        }
                        .disabled(!link.active || Endpoint.parse(address) == nil)
                    }
                    Section {
                        Text("默认地址为 \(Endpoint.defaultAddress)。在山径桌面端开启「局域网共享」后，直接扫码即可把地址与配对码一并传给手表。")
                        if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
                    }
                }
                .navigationTitle("山径 · 手表连接")
                .sheet(isPresented: $showingScanner) {
                    QRScannerSheet { raw in
                        guard let parsed = Endpoint.parsePairing(raw) else {
                            status = "未识别为山径局域网二维码，请核对后重试。"
                            return
                        }
                        address = parsed.origin.absoluteString
                        code = parsed.code ?? ""
                        sendToWatch()
                    }
                }
            }.tint(Color(red: 0.988, green: 0.298, blue: 0.008))
        }
    }

    private func sendToWatch() {
        guard let url = Endpoint.parse(address) else { return }
        do {
            try link.send(url, code: code.isEmpty ? nil : code)
            status = code.isEmpty
                ? "地址已交给系统传送。请在手表连接页点「使用 iPhone 信息」。"
                : "地址与配对码 \(code) 已传给手表，请在手表连接页一键配对。"
        } catch {
            status = error.localizedDescription
        }
    }
}
