import SwiftUI

@main
struct CrestWristApp: App {
    @StateObject private var ride = RideStore()
    @StateObject private var link = AddressLink()
    @StateObject private var watchHR = WatchHeartRate()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            WristPages(ride: ride, link: link, watchHR: watchHR)
                .tint(Color(rgb: 0xfc4c02))
                .onAppear {
                    watchHR.onSample = { [weak ride] bpm in
                        ride?.pushWatchHeartRate(bpm)
                    }
                }
                .onChange(of: phase, initial: true) { _, value in
                    ride.foreground(value == .active || watchHR.active)
                }
                .onChange(of: watchHR.active) { _, running in
                    if running { ride.foreground(true) }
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
    @ObservedObject var watchHR: WatchHeartRate
    @State private var page = 0
    @State private var catalogTab = 0
    @State private var address = ""
    @State private var code = ""

    var body: some View {
        TabView(selection: $page) {
            PowerDial(ride: ride, watchHR: watchHR, visible: page == 0).tag(0)

            ScrollView {
                VStack(spacing: 7) {
                    Text("训练控制").font(.headline)
                    Text(ride.status).font(.caption2).foregroundStyle(.secondary)
                    Button {
                        watchHR.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: watchHR.active ? "heart.fill" : "heart")
                                .foregroundStyle(watchHR.active ? .red : .primary)
                            Text(watchHR.active
                                 ? "手表心率 \(watchHR.bpm.map { "\($0)" } ?? "--") bpm"
                                 : "开启手表心率直推")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(watchHR.active ? Color(rgb: 0x2a9a7f) : Color(rgb: 0xfc4c02))

                    let paused = ride.workout?.state == "paused"
                    let erg = ride.workout?.mode == "erg"
                    Button(paused ? "继续课表" : "暂停课表") {
                        ride.send(Command(action: paused ? "resume" : "pause"))
                    }.disabled(!ride.online || ride.sending || !erg || !(paused || ride.workout?.state == "running"))
                    Button("跳过当前间歇") { ride.send(Command(action: "skip")) }
                        .disabled(!ride.online || ride.sending || ride.workout?.structured != true)
                    Text("强度  \(ride.workout?.biasPct.map { "\($0)%" } ?? "—")").font(.caption)
                    HStack {
                        biasButton(-5)
                        biasButton(5)
                    }.disabled(!ride.online || ride.sending || ride.workout?.structured != true)
                    if !ride.notice.isEmpty { Text(ride.notice).font(.caption2) }
                }
            }.tag(1)

            CatalogPage(ride: ride, tab: $catalogTab).tag(2)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("桌面连接").font(.headline)
                    Text(ride.status).font(.caption).foregroundStyle(.secondary)
                    TextField(Endpoint.defaultAddress, text: $address)
                    if !link.suggestion.isEmpty {
                        Button(link.suggestedCode.isEmpty ? "使用 iPhone 地址" : "一键使用 iPhone 扫码配对") {
                            address = link.suggestion
                            if !link.suggestedCode.isEmpty {
                                code = link.suggestedCode
                                if ride.configure(address: address, code: code) {
                                    code = ""
                                    page = 0
                                }
                            }
                        }
                    }
                    SecureField("四位配对码", text: $code)
                    Button(code.isEmpty ? "连接" : "配对并连接") {
                        if ride.configure(address: address, code: code) {
                            code = ""
                            page = 0
                        }
                    }.buttonStyle(.borderedProminent)
                    Text(ride.notice.isEmpty ? "默认 \(Endpoint.defaultAddress)，已配对可留空配对码。" : ride.notice)
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }.tag(3)
        }
        .tabViewStyle(.page(indexDisplayMode: .automatic))
        .onAppear {
            address = ride.address
            if address.isEmpty { page = 3 }
        }
        .onChange(of: page) { _, next in
            if next != 0 { ride.cancelTurns() }
            if next == 2 && ride.online { ride.refreshCatalog() }
        }
    }

    private func biasButton(_ delta: Int) -> some View {
        Button(delta > 0 ? "+5%" : "−5%") { ride.send(Command(action: "bias", delta_pct: delta)) }
            .disabled(delta > 0 ? (ride.workout?.biasPct ?? 150) >= 150 : (ride.workout?.biasPct ?? 50) <= 50)
    }
}

private struct CatalogPage: View {
    @ObservedObject var ride: RideStore
    @Binding var tab: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("课表与路线").font(.headline)
                    Spacer()
                    Button {
                        ride.refreshCatalog()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                    .disabled(!ride.online || ride.catalogLoading)
                }
                HStack(spacing: 4) {
                    tabButton("课表", index: 0)
                    tabButton("路线", index: 1)
                }
                if !ride.online {
                    Text("请先连接桌面端 Crest。").font(.caption2).foregroundStyle(.secondary)
                } else if ride.workout?.busy == true {
                    Text("训练进行中，结束后可切换。").font(.caption2).foregroundStyle(.orange)
                }
                if !ride.catalogNotice.isEmpty {
                    Text(ride.catalogNotice).font(.caption2).foregroundStyle(.red)
                }
                if tab == 0 {
                    if ride.workoutsList.isEmpty {
                        Text(ride.catalogLoading ? "加载中..." : "暂无课表").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        ForEach(ride.workoutsList) { item in
                            Button {
                                ride.selectWorkout(item.id)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name).font(.caption).lineLimit(1)
                                        Text(item.duration > 0 ? "\(max(1, item.duration / 60)) 分钟" : "自由 ERG")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    if item.id == ride.activeWorkoutId {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(rgb: 0xfc4c02))
                                    }
                                }
                            }
                            .disabled(!ride.online || ride.workout?.busy == true)
                        }
                    }
                } else {
                    if ride.routesList.isEmpty {
                        Text(ride.catalogLoading ? "加载中..." : "暂无路线").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        ForEach(ride.routesList) { route in
                            Button {
                                ride.selectRoute(route.id)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(route.name).font(.caption).lineLimit(1)
                                        Text(String(format: "%.1f km · ↑%.0f m", route.distanceKm, route.climbM))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    if route.id == ride.activeRouteId {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(rgb: 0xfc4c02))
                                    }
                                }
                            }
                            .disabled(!ride.online || ride.workout?.busy == true)
                        }
                    }
                }
            }
        }
    }

    private func tabButton(_ title: String, index: Int) -> some View {
        Button(title) { tab = index }
            .font(.caption2.bold())
            .buttonStyle(.borderedProminent)
            .tint(tab == index ? Color(rgb: 0xfc4c02) : .gray.opacity(0.35))
    }
}

private struct PowerDial: View {
    @ObservedObject var ride: RideStore
    @ObservedObject var watchHR: WatchHeartRate
    let visible: Bool
    @State private var position = 0.0
    @FocusState private var focused: Bool

    private var watts: Double? { ride.live?.powerFresh == true ? ride.live?.power : nil }
    private var zone: Int? { Zones.index(watts: watts, ftp: ride.ftp) }
    private var displayHR: Double? {
        if ride.live?.heartFresh == true, let hr = ride.live?.heartRate { return hr }
        if let local = watchHR.bpm { return Double(local) }
        return nil
    }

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
                    metric(watchHR.active ? "heart.fill" : "heart",
                           tint: watchHR.active ? .red : .secondary,
                           value: displayHR, unit: "bpm")
                    Spacer(minLength: 4)
                    metric("arrow.triangle.2.circlepath", tint: .secondary, value: ride.live?.cadence, unit: "rpm")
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

    private func metric(_ icon: String, tint: Color, value: Double?, unit: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(value.map { String(Int($0.rounded())) } ?? "—")
            Text(unit).foregroundStyle(.secondary)
        }.font(.caption2)
    }
}
