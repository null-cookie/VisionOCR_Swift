import Foundation
import CoreLocation
import AVFoundation
import Combine

final class BackgroundKeeper: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var locationStatus = "Off"
    @Published private(set) var audioStatus = "Off"
    private let manager = CLLocationManager()
    private var player: AVAudioPlayer?
    private var wantsLocation = false
    private var wantsAudio = false
    private var audioSessionActive = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        NotificationCenter.default.addObserver(self, selector: #selector(audioInterrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func configure(location: Bool, audio: Bool) {
        if wantsLocation != location {
            wantsLocation = location
            if location { updateLocation(requestPermission: true) }
            else {
                manager.stopUpdatingLocation()
                manager.allowsBackgroundLocationUpdates = false
                locationStatus = "Off"
            }
        }
        if wantsAudio != audio {
            wantsAudio = audio
            if audio { startAudio() } else { stopAudio() }
        }
    }

    private func updateLocation(requestPermission: Bool) {
        guard wantsLocation else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            locationStatus = "Permission required"
            if requestPermission { manager.requestAlwaysAuthorization() }
        case .authorizedAlways, .authorizedWhenInUse:
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
            locationStatus = manager.authorizationStatus == .authorizedAlways ? "Running (Always)" : "Running (While Using)"
        case .denied, .restricted:
            locationStatus = "Permission denied / restricted"
        @unknown default: locationStatus = "Unknown permission"
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        updateLocation(requestPermission: false)
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Coordinates are intentionally not stored or transmitted.
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if wantsLocation { locationStatus = error.localizedDescription }
    }

    private func silentWAV() -> Data {
        var data = Data()
        func ascii(_ s: String) { data.append(contentsOf: s.utf8) }
        func u16(_ n: UInt16) { var v = n.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        func u32(_ n: UInt32) { var v = n.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        let bytes: UInt32 = 16000
        ascii("RIFF"); u32(36 + bytes); ascii("WAVEfmt "); u32(16)
        u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16)
        ascii("data"); u32(bytes); data.append(Data(count: Int(bytes)))
        return data
    }

    private func startAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            audioSessionActive = true
            let p = try AVAudioPlayer(data: silentWAV())
            p.numberOfLoops = -1
            p.prepareToPlay()
            guard p.play() else { throw NSError(domain: "SilentAudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "Playback failed"]) }
            player = p
            audioStatus = "Playing silence"
        } catch {
            stopAudio()
            audioStatus = error.localizedDescription
        }
    }

    private func stopAudio() {
        player?.stop(); player = nil
        if audioSessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            audioSessionActive = false
        }
        audioStatus = "Off"
    }

    @objc private func audioInterrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.wantsAudio else { return }
            if type == .began { self.audioStatus = "Interrupted" }
            else { self.startAudio() }
        }
    }
}
