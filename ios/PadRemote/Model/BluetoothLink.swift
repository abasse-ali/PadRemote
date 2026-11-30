import CoreBluetooth
import Foundation

/// L'iPhone se présente comme un périphérique Bluetooth Low Energy : le serveur PC le trouve et s'y connecte.
/// iPhone -> PC : notifications sur `Wire.tx`. PC -> iPhone : écritures sur `Wire.rx`.
final class BluetoothLink: NSObject, CBPeripheralManagerDelegate {
    enum Power { case unknown, on, off, unauthorized, unsupported }

    var onPower: ((Power) -> Void)?
    var onSubscribe: ((UUID) -> Void)?
    var onUnsubscribe: ((UUID) -> Void)?
    var onWrite: ((UUID, Data) -> Void)?

    private var manager: CBPeripheralManager!
    private var txCharacteristic: CBMutableCharacteristic?
    private var serviceReady = false
    private var wantsAdvertising = true
    private var centrals: [UUID: CBCentral] = [:]
    private var queues: [UUID: [Data]] = [:]

    override init() {
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: .main, options: nil)
    }

    // MARK: - API

    func setAdvertising(_ on: Bool) {
        wantsAdvertising = on
        refreshAdvertising()
    }

    func isConnected(_ id: UUID) -> Bool { centrals[id] != nil }

    /// Taille maximale d'une notification pour ce PC (dépend de la MTU négociée).
    func maxPayload(_ id: UUID) -> Int { centrals[id]?.maximumUpdateValueLength ?? 20 }

    /// Nombre de messages en attente d'envoi (le lien Bluetooth est saturé si > 0).
    func backlog(_ id: UUID) -> Int { queues[id]?.count ?? 0 }

    func send(_ data: Data, to id: UUID) {
        guard centrals[id] != nil else { return }
        queues[id, default: []].append(data)
        pump()
    }

    // MARK: - Interne

    private func refreshAdvertising() {
        guard manager.state == .poweredOn, serviceReady else { return }
        if wantsAdvertising && !manager.isAdvertising {
            manager.startAdvertising([
                CBAdvertisementDataLocalNameKey: "PadRemote",
                CBAdvertisementDataServiceUUIDsKey: [Wire.service],
            ])
        } else if !wantsAdvertising && manager.isAdvertising {
            manager.stopAdvertising()
        }
    }

    private func setupService() {
        let tx = CBMutableCharacteristic(type: Wire.tx, properties: [.notify], value: nil, permissions: [.readable])
        let rx = CBMutableCharacteristic(type: Wire.rx, properties: [.write, .writeWithoutResponse],
                                         value: nil, permissions: [.writeable])
        let service = CBMutableService(type: Wire.service, primary: true)
        service.characteristics = [tx, rx]
        txCharacteristic = tx
        serviceReady = false
        manager.removeAllServices()
        manager.add(service)
    }

    private func pump() {
        guard let tx = txCharacteristic else { return }
        for (id, central) in centrals {
            while let next = queues[id]?.first {
                guard manager.updateValue(next, for: tx, onSubscribedCentrals: [central]) else {
                    return // file pleine : reprise dans peripheralManagerIsReady
                }
                queues[id]?.removeFirst()
            }
        }
    }

    // MARK: - CBPeripheralManagerDelegate

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            setupService()
            onPower?(.on)
        case .poweredOff, .resetting:
            let gone = Array(centrals.keys)
            centrals.removeAll()
            queues.removeAll()
            serviceReady = false
            gone.forEach { onUnsubscribe?($0) }
            onPower?(.off)
        case .unauthorized:
            onPower?(.unauthorized)
        case .unsupported:
            onPower?(.unsupported)
        default:
            onPower?(.unknown)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard error == nil else { return }
        serviceReady = true
        refreshAdvertising()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        centrals[central.identifier] = central
        peripheral.setDesiredConnectionLatency(.low, for: central)
        onSubscribe?(central.identifier)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        centrals[central.identifier] = nil
        queues[central.identifier] = nil
        onUnsubscribe?(central.identifier)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests where request.characteristic.uuid == Wire.rx {
            if let value = request.value {
                onWrite?(request.central.identifier, value)
            }
        }
        if let first = requests.first {
            peripheral.respond(to: first, withResult: .success)
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        pump()
    }
}
