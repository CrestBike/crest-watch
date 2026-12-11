import SwiftUI

@main
struct CrestApp: App {
    @StateObject private var link = AddressLink()
    @AppStorage("desktop") private var address = ""
    @State private var status = ""

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Form {
                    Section("桌面地址") {
                        TextField("http://crest-pc.local:8765", text: $address)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("发送到 Apple Watch") {
                            guard let url = Endpoint.parse(address) else { return }
                            do {
                                try link.send(url)
                                status = "地址已交给系统传送。请在手表连接页选用 iPhone 地址。"
                            } catch { status = error.localizedDescription }
                        }
                        .disabled(!link.active || Endpoint.parse(address) == nil)
                    }
                    Section {
                        Text("在山径桌面端开启局域网共享，将显示的地址发给手表，再在手表输入桌面配对码。")
                        if !status.isEmpty { Text(status) }
                    }
                }
                .navigationTitle("山径 · 手表连接")
            }.tint(Color(red: 0.988, green: 0.298, blue: 0.008))
        }
    }
}
