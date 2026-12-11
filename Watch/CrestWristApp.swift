import SwiftUI

@main
struct CrestWristApp: App {
    @StateObject private var ride = RideStore()
    @StateObject private var link = AddressLink()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            WristPages(ride: ride, link: link)
                .tint(Color(rgb: 0xfc4c02))
                .onChange(of: phase, initial: true) { _, value in
                    ride.foreground(value == .active)
                }
        }
    }
}

extension Color {
    init(rgb: Int) {
        self.init(red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

private struct WristPages: View {
    @ObservedObject var ride: RideStore
    @ObservedObject var link: AddressLink
    @State private var page = 0
    @State private var address = ""
    @State private var code = ""

    var body: some View {
        TabView(selection: $page) {
            PowerDial(ride: ride, visible: page == 0).tag(0)
            ScrollView {
                VStack(spacing: 7) {
                    Text("课表控制").font(.headline)
                    Text(ride.status).font(.caption2)
                    let paused = ride.workout?.state == "paused"
                    let erg = ride.workout?.mode == "erg"
                    Button(paused ? "继续课表" : "暂停课表") {
                        ride.send(Command(action: paused ? "resume" : "pause"))
                    }.disabled(!erg || !(paused || ride.workout?.state == "running"))
                    Button("跳过当前间歇") { ride.send(Command(action: "skip")) }
                        .disabled(ride.workout?.structured != true)
                    Text("强度  \(ride.workout?.biasPct.map { "\($0)%" } ?? "—")").font(.caption)
                    HStack {
                        biasButton(-5)
                        biasButton(5)
                    }.disabled(ride.workout?.structured != true)
                    if !ride.notice.isEmpty { Text(ride.notice).font(.caption2) }
                }.disabled(!ride.online || ride.sending)
            }.tag(1)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("桌面连接").font(.headline)
                    Text(ride.status).font(.caption)
                    TextField("桌面 HTTP 地址", text: $address)
                    if !link.suggestion.isEmpty {
                        Button("使用 iPhone 地址") { address = link.suggestion }
                    }
                    SecureField("四位配对码", text: $code)
                    Button(code.isEmpty ? "连接" : "配对并连接") {
                        if ride.configure(address: address, code: code) {
                            code = ""
                            page = 0
                        }
                    }.buttonStyle(.borderedProminent)
                    Text(ride.notice.isEmpty ? "已配对可留空配对码。" : ride.notice)
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }.tag(2)
        }
        .tabViewStyle(.page(indexDisplayMode: .automatic))
        .onAppear {
            address = ride.address
            if address.isEmpty { page = 2 }
        }
        .onChange(of: page) { _, next in if next != 0 { ride.cancelTurns() } }
    }

    private func biasButton(_ delta: Int) -> some View {
        Button(delta > 0 ? "+5%" : "−5%") { ride.send(Command(action: "bias", delta_pct: delta)) }
            .disabled(delta > 0 ? (ride.workout?.biasPct ?? 150) >= 150 : (ride.workout?.biasPct ?? 50) <= 50)
    }
}

private struct PowerDial: View {
    @ObservedObject var ride: RideStore
    let visible: Bool
    @State private var position = 0.0
    @FocusState private var focused: Bool

    private var watts: Double? { ride.live?.powerFresh == true ? ride.live?.power : nil }
    private var zone: Int? { Zones.index(watts: watts, ftp: ride.ftp) }

    var body: some View {
        GeometryReader { size in
            VStack(spacing: 2) {
                HStack {
                    Text(ride.workout?.stageName ?? ride.status).lineLimit(1)
                    Spacer(minLength: 3)
                    if let left = ride.workout?.remaining {
                        Text(String(format: "%d:%02d", left / 60, left % 60))
                    }
                }.font(.caption2).foregroundStyle(.secondary)
                ZStack {
                    ForEach(Zones.colors.indices, id: \.self) { i in
                        Circle().trim(from: Double(i) / 7 + 0.008, to: Double(i + 1) / 7 - 0.008)
                            .stroke(Color(rgb: Zones.colors[i]).opacity(zone == i ? 1 : 0.45),
                                    style: StrokeStyle(lineWidth: zone == i ? 6 : 3, lineCap: .butt))
                            .rotationEffect(.degrees(-90))
                    }
                    VStack(spacing: 0) {
                        Text(watts.map { String(Int($0.rounded())) } ?? "—")
                            .font(.system(size: min(44, size.size.height * 0.27), weight: .bold))
                            .minimumScaleFactor(0.65).lineLimit(1)
                        Text(zone.map { "W · Z\($0 + 1)" } ?? "W").font(.caption2)
                    }.padding(8)
                }
                .aspectRatio(1, contentMode: .fit)
                .accessibilityElement(children: .combine).accessibilityLabel("实时功率")
                HStack(spacing: 3) {
                    Text("ERG")
                    Text((ride.workout?.freeERG == true ? ride.preview : ride.workout?.riderTarget ?? ride.workout?.target)
                        .map { "\($0) W" } ?? "—")
                }.font(.caption.bold())
                HStack {
                    metric("heart", value: ride.live?.heartFresh == true ? ride.live?.heartRate : nil, unit: "bpm")
                    Spacer(minLength: 4)
                    metric("arrow.triangle.2.circlepath", value: ride.live?.cadence, unit: "rpm")
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 10)
            .frame(width: size.size.width, height: size.size.height)
            .monospacedDigit()
        }
        .focusable(visible && ride.crownEnabled)
        .focused($focused)
        .digitalCrownRotation(Binding(get: { position }, set: { newValue in
            let steps = Int(newValue.rounded()) - Int(position.rounded())
            position = newValue
            if visible { ride.turn(steps) }
        }), from: -100000, through: 100000, by: 1, sensitivity: .low,
           isContinuous: false, isHapticFeedbackEnabled: false)
        .onChange(of: visible && ride.crownEnabled, initial: true) { _, enabled in focused = enabled }
    }

    private func metric(_ icon: String, value: Double?, unit: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: icon).foregroundStyle(.secondary)
            Text(value.map { String(Int($0.rounded())) } ?? "—")
            Text(unit).foregroundStyle(.secondary)
        }.font(.caption2)
    }
}
