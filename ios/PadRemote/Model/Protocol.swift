import CoreBluetooth
import Foundation

/// Protocole Bluetooth partagé avec le serveur PC (server/padremote.py).
enum Wire {
    static let service = CBUUID(string: "7A1E0001-5D2C-4B8F-9E3A-2C9F0B6D1A01")
    static let tx = CBUUID(string: "7A1E0002-5D2C-4B8F-9E3A-2C9F0B6D1A01") // iPhone -> PC (notifications)
    static let rx = CBUUID(string: "7A1E0003-5D2C-4B8F-9E3A-2C9F0B6D1A01") // PC -> iPhone (écritures)

    // iPhone -> PC : [type][données]
    static let move: UInt8 = 0x01
    static let scroll: UInt8 = 0x02
    static let click: UInt8 = 0x03
    static let buttonDown: UInt8 = 0x04
    static let buttonUp: UInt8 = 0x05
    static let zoom: UInt8 = 0x06
    static let key: UInt8 = 0x07
    static let keyDown: UInt8 = 0x08
    static let keyUp: UInt8 = 0x09
    static let text: UInt8 = 0x0A
    static let power: UInt8 = 0x0B
    static let url: UInt8 = 0x0C
    static let unlock: UInt8 = 0x0D // code de l'écran de verrouillage (le PC gère le rythme)
    static let pad: UInt8 = 0x10
    static let padOn: UInt8 = 0x11
    static let padOff: UInt8 = 0x12
    static let authPin: UInt8 = 0x20
    static let authToken: UInt8 = 0x21
    static let ping: UInt8 = 0x30

    // PC -> iPhone : [type][drapeaux (bit0 = suite)][données]
    static let hello: UInt8 = 0x81
    static let authOK: UInt8 = 0x82
    static let authFail: UInt8 = 0x83
    static let rumble: UInt8 = 0x84
    static let info: UInt8 = 0x85
    static let pong: UInt8 = 0x86
    static let pcInfo: UInt8 = 0x87
    static let heartbeat: UInt8 = 0x88 // toutes les 2 s : le PC vérifie que l'app répond
    static let lockState: UInt8 = 0x89 // [1] session Windows verrouillée / [0] déverrouillée
    static let unlockResult: UInt8 = 0x8A // [1] déverrouillage réussi / [0] échec

    static func buttonCode(_ b: String) -> UInt8 {
        switch b {
        case "r": return 1
        case "m": return 2
        default: return 0
        }
    }

    static func modMask(_ mods: [String]) -> UInt8 {
        var mask: UInt8 = 0
        for m in mods {
            switch m {
            case "ctrl": mask |= 1
            case "alt": mask |= 2
            case "shift": mask |= 4
            case "win": mask |= 8
            default: break
            }
        }
        return mask
    }
}

extension Data {
    mutating func appendLE(_ v: Int16) {
        let u = UInt16(bitPattern: v)
        append(UInt8(truncatingIfNeeded: u))
        append(UInt8(truncatingIfNeeded: u >> 8))
    }

    mutating func appendLE(_ v: UInt16) {
        append(UInt8(truncatingIfNeeded: v))
        append(UInt8(truncatingIfNeeded: v >> 8))
    }

    mutating func appendLE(_ v: UInt64) {
        for i in 0..<8 {
            append(UInt8(truncatingIfNeeded: v >> (8 * UInt64(i))))
        }
    }

    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }

    init?(hex: String) {
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            guard let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex),
                  let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}

/// Boutons Xbox 360 (valeurs XInput).
enum PadButton {
    static let up: UInt16 = 0x0001
    static let down: UInt16 = 0x0002
    static let left: UInt16 = 0x0004
    static let right: UInt16 = 0x0008
    static let start: UInt16 = 0x0010
    static let back: UInt16 = 0x0020
    static let l3: UInt16 = 0x0040
    static let r3: UInt16 = 0x0080
    static let lb: UInt16 = 0x0100
    static let rb: UInt16 = 0x0200
    static let guide: UInt16 = 0x0400
    static let a: UInt16 = 0x1000
    static let b: UInt16 = 0x2000
    static let x: UInt16 = 0x4000
    static let y: UInt16 = 0x8000
}

/// État complet de la manette, envoyé au PC à chaque changement.
struct GamepadState: Equatable {
    var buttons: UInt16 = 0
    var lt: UInt8 = 0
    var rt: UInt8 = 0
    var lx: Int16 = 0
    var ly: Int16 = 0
    var rx: Int16 = 0
    var ry: Int16 = 0

    func encoded() -> Data {
        var d = Data([Wire.pad])
        d.appendLE(buttons)
        d.append(lt)
        d.append(rt)
        d.appendLE(lx)
        d.appendLE(ly)
        d.appendLE(rx)
        d.appendLE(ry)
        return d
    }
}
