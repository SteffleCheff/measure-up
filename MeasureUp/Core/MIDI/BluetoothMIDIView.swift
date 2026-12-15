import CoreAudioKit
import SwiftUI

/// Apple's Bluetooth MIDI pairing screen. Show it in a sheet; paired pianos then appear as MIDI sources.
struct BluetoothMIDIView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: CABTMIDICentralViewController())
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}
