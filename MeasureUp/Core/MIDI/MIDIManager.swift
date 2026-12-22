import AVFAudio
import CoreMIDI
import Foundation
import Observation

/// Optional extra input: connects to every MIDI source (USB, network, Bluetooth) and feeds `NoteInput`.
@Observable
final class MIDIManager {
    struct Source: Identifiable, Hashable {
        let id: MIDIUniqueID
        let name: String
    }

    private(set) var sources: [Source] = []
    private(set) var isAvailable = false

    var isConnected: Bool { !sources.isEmpty }

    @ObservationIgnored private let input: NoteInput
    @ObservationIgnored private var client = MIDIClientRef()
    @ObservationIgnored private var port = MIDIPortRef()

    init(input: NoteInput) {
        self.input = input
    }

    func start() {
        guard !isAvailable else { return }
        let started = Self.createClientAndPort(
            onSetupChange: { [weak self] in self?.connectAllSources() },
            onMessage: { [weak self] status, note, velocity, time in
                self?.handle(status: status, note: note, velocity: velocity, time: time)
            }
        )
        guard let started else { return }
        (client, port) = started
        isAvailable = true
        connectAllSources()
    }

    func connectAllSources() {
        var connected: [Source] = []
        // iOS always offers its network MIDI session as a source ("Network Session 1"). It is no piano, so it is
        // left out: it neither shows in Settings nor counts as a connected piano.
        let networkSession = MIDINetworkSession.default().sourceEndpoint()
        for index in 0..<MIDIGetNumberOfSources() {
            let endpoint = MIDIGetSource(index)
            guard endpoint != networkSession else { continue }
            guard MIDIPortConnectSource(port, endpoint, nil) == noErr else { continue }
            var uniqueID: MIDIUniqueID = 0
            var name: Unmanaged<CFString>?
            MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &uniqueID)
            MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name)
            connected.append(Source(id: uniqueID, name: (name?.takeRetainedValue() as String?) ?? "MIDI device"))
        }
        sources = connected
        if connected.isEmpty { input.releaseAll() }
    }

    private func handle(status: UInt8, note: UInt8, velocity: UInt8, time: Date) {
        switch status & 0xF0 {
        case 0x90 where velocity > 0: input.noteOn(Int(note), velocity: Int(velocity), source: .midi, at: time)
        case 0x80, 0x90: input.noteOff(Int(note), source: .midi, at: time)
        // Control change 64 is the sustain pedal: 64 and above is down.
        case 0xB0 where note == 64: input.pedal(position: Int(velocity), at: time)
        default: break
        }
    }

    /// CoreMIDI calls back on its own threads. Callbacks hop to the main queue in order.
    private nonisolated static func createClientAndPort(
        onSetupChange: @escaping @MainActor () -> Void,
        onMessage: @escaping @MainActor (UInt8, UInt8, UInt8, Date) -> Void
    ) -> (MIDIClientRef, MIDIPortRef)? {
        var client = MIDIClientRef()
        let clientStatus = MIDIClientCreateWithBlock("MeasureUp" as CFString, &client) { notification in
            guard notification.pointee.messageID == .msgSetupChanged else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { onSetupChange() } }
        }
        guard clientStatus == noErr else { return nil }

        var port = MIDIPortRef()
        let portStatus = MIDIInputPortCreateWithProtocol(client, "MeasureUp Input" as CFString, ._1_0, &port) { eventList, _ in
            var messages: [(UInt8, UInt8, UInt8, Date)] = []
            for packet in eventList.unsafeSequence() {
                let time = date(of: packet.pointee.timeStamp)
                let words = MIDIEventPacket.WordCollection(packet)
                for word in words where word >> 28 == 0x2 {
                    messages.append((UInt8((word >> 16) & 0xFF), UInt8((word >> 8) & 0x7F), UInt8(word & 0x7F), time))
                }
            }
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { messages.forEach { onMessage($0.0, $0.1, $0.2, $0.3) } }
            }
        }
        guard portStatus == noErr else { return nil }
        return (client, port)
    }

    /// A MIDI time stamp is host time (`mach_absolute_time()` ticks) and 0 means "now".
    /// Converted on CoreMIDI's thread, so the hop to the main queue adds no delay.
    nonisolated static func date(of timeStamp: MIDITimeStamp, now: Date = .now,
                                 hostNow: UInt64 = mach_absolute_time()) -> Date {
        guard timeStamp != 0, timeStamp < hostNow else { return now }
        return now.addingTimeInterval(-AVAudioTime.seconds(forHostTime: hostNow - timeStamp))
    }
}
