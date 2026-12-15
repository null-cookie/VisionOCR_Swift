import SwiftUI
import UIKit
import Network
import Darwin

@main struct VisionOCRApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

func wifiIP() -> String? {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return nil }
    defer { freeifaddrs(list) }
    var p = list
    while let item = p {
        let a = item.pointee
        if String(cString: a.ifa_name) == "en0", let addr = a.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { return String(cString: host) }
        }
        p = a.ifa_next
    }
    return nil
}

struct ContentView: View {
    @AppStorage("port") private var port = "53721"
    @StateObject private var server = OCRServer()
    @StateObject private var keeper = BackgroundKeeper()
    @AppStorage("backgroundLocation") private var backgroundLocation = false
    @AppStorage("backgroundSilentAudio") private var backgroundSilentAudio = false
    private func syncBackground() {
        keeper.configure(location: server.ready && backgroundLocation, audio: server.ready && backgroundSilentAudio)
    }
    @Environment(\.scenePhase) private var phase
    var valid: Bool { Int(port).map { (10000...65535).contains($0) } ?? false }
    var body: some View {
        ScrollView { VStack(spacing: 16) {
            Text("Vision OCR").font(.largeTitle.bold())
            Text(server.status).foregroundStyle(server.ready ? .green : .secondary)
            VStack(spacing: 4) {
                Text("REQUEST COUNT").font(.caption).foregroundStyle(.secondary)
                Text("\(server.count)").font(.system(size: 84, weight: .bold, design: .rounded)).monospacedDigit()
            }
            TextField("Port", text: $port).keyboardType(.numberPad).textFieldStyle(.roundedBorder).disabled(server.active)
            if server.ready {
                Text(server.url).font(.callout.monospaced()).textSelection(.enabled)
                Button("Copy URL") { UIPasteboard.general.string = server.url }.disabled(server.url.isEmpty)
            }
            Button(server.active ? "Stop" : "Start") {
                if server.active { server.stop() }
                else if let n = UInt16(port), valid { server.start(n) }
            }.buttonStyle(.borderedProminent).tint(server.active ? .red : .blue).disabled(!server.active && !valid)
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Location service", isOn: $backgroundLocation)
                Text(keeper.locationStatus).font(.caption).foregroundStyle(.secondary)
                Toggle("Silent audio", isOn: $backgroundSilentAudio)
                Text(keeper.audioStatus).font(.caption).foregroundStyle(.secondary)
            }
            Text("Background execution is not guaranteed by iOS.").font(.footnote).foregroundStyle(.secondary)
            Text("v1.0.2").font(.caption2).foregroundStyle(.secondary)
        }.padding(24) }
        .onChange(of: server.ready) { _ in syncBackground() }
        .onChange(of: backgroundLocation) { _ in syncBackground() }
        .onChange(of: backgroundSilentAudio) { _ in syncBackground() }
        .onChange(of: phase) { value in
            if value == .active { server.refreshURL() }
        }
    }
}
