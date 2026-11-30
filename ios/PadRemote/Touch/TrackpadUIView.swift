import SwiftUI
import UIKit

/// Pavé tactile multi-touch.
/// 1 doigt : déplacer · toucher : clic · toucher puis glisser : glisser-déposer
/// 2 doigts : défiler · toucher : clic droit · pincer : zoom
/// 3 doigts : toucher : clic milieu · glisser ↑ ↓ ← → : vue des tâches / bureau / app précédente
final class TrackpadUIView: UIView {
    weak var client: RemoteClient? { didSet { scroller.client = client } }
    var settings: AppSettings? { didSet { scroller.settings = settings } }
    var onFirstTouch: (() -> Void)?
    /// Air Mouse : tant qu'un doigt est posé, les mouvements de l'iPhone déplacent le curseur.
    var air: AirMouse?

    private struct Finger {
        var p: CGPoint
        var t: TimeInterval
        let start: CGPoint
    }

    private enum Mode { case none, scroll, pinch }

    private let scroller = ScrollEngine()
    private var fingers: [ObjectIdentifier: Finger] = [:]
    private var maxFingers = 0
    private var t0: CFTimeInterval = 0
    private var moved = false
    private var travel: CGFloat = 0
    private var mode: Mode = .none
    private var dragging = false
    private var longPressDragging = false
    private var candidate = false
    private var lastTap: CFTimeInterval = 0
    private var center0 = CGPoint.zero
    private var spread0: CGFloat = 0
    private var acc = CGPoint.zero // déplacement net du centre des doigts avant de choisir défilement/zoom
    private var accSpread: CGFloat = 0
    private var maxDisplacement: CGFloat = 0 // plus grand déplacement d'un doigt depuis sa pose
    private var emitted = false // un défilement, un zoom ou un balayage a déjà été envoyé
    private var swipe = CGPoint.zero
    private var swipeFired = false
    private var zoomAcc: CGFloat = 0
    private var longPress: DispatchWorkItem?
    private var dots: [CAShapeLayer] = []
    private var touchedOnce = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    // Désactive les gestes système d'iOS à 3 doigts (annuler, copier/coller…) qui interrompaient
    // les gestes du pavé : la vue devient « premier répondeur » quand on la touche.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }
    override var canBecomeFirstResponder: Bool { true }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) non pris en charge")
    }

    // MARK: - Géométrie

    private func centroid() -> CGPoint {
        guard !fingers.isEmpty else { return .zero }
        var x: CGFloat = 0
        var y: CGFloat = 0
        for f in fingers.values {
            x += f.p.x
            y += f.p.y
        }
        let n = CGFloat(fingers.count)
        return CGPoint(x: x / n, y: y / n)
    }

    private func spread() -> CGFloat {
        let list = Array(fingers.values)
        guard list.count >= 2 else { return 0 }
        return hypot(list[0].p.x - list[1].p.x, list[0].p.y - list[1].p.y)
    }

    private func resetReferences() {
        center0 = centroid()
        spread0 = spread()
    }

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        scroller.stopInertia()
        if !touchedOnce {
            touchedOnce = true
            onFirstTouch?()
        }
        let now = CACurrentMediaTime()
        if fingers.isEmpty {
            t0 = now
            maxFingers = 0
            moved = false
            travel = 0
            mode = .none
            dragging = false
            longPressDragging = false
            swipe = .zero
            swipeFired = false
            zoomAcc = 0
            acc = .zero
            accSpread = 0
            maxDisplacement = 0
            emitted = false
            candidate = (settings?.tapToClick ?? true) && now - lastTap < 0.3
            scroller.begin()
            if settings?.airMouse == true { air?.engaged = true }
            // Hors saisie directe, le pavé devient premier répondeur : iOS n'y lance plus ses gestes à 3 doigts.
            if client?.liveKeyboard != true && !isFirstResponder { _ = becomeFirstResponder() }
        }
        for t in touches {
            let p = t.location(in: self)
            fingers[ObjectIdentifier(t)] = Finger(p: p, t: t.timestamp, start: p)
        }
        if fingers.count > 1 {
            mode = .none // un doigt de plus : on redécide (défilement, zoom…)
            acc = .zero
            accSpread = 0
        }
        maxFingers = max(maxFingers, fingers.count)
        resetReferences()
        longPress?.cancel()
        if fingers.count == 1, maxFingers == 1, settings?.longPressDrag == true, !candidate {
            let item = DispatchWorkItem { [weak self] in
                guard let self = self, self.fingers.count == 1, self.maxFingers == 1, !self.moved else { return }
                self.longPressDragging = true
                self.startDrag()
            }
            longPress = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.48, execute: item)
        }
        updateDots()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        var dt: TimeInterval = 0.016
        var hit = false
        for t in touches {
            let key = ObjectIdentifier(t)
            guard var f = fingers[key] else { continue }
            let p = t.location(in: self)
            dx += p.x - f.p.x
            dy += p.y - f.p.y
            dt = t.timestamp - f.t
            f.p = p
            f.t = t.timestamp
            fingers[key] = f
            maxDisplacement = max(maxDisplacement, hypot(p.x - f.start.x, p.y - f.start.y))
            hit = true
        }
        guard hit else { return }
        switch fingers.count {
        case 1:
            // Doigt restant après un geste à plusieurs doigts : ignoré.
            if maxFingers == 1 {
                travel += hypot(dx, dy)
                if !moved && travel > 9 {
                    moved = true
                    longPress?.cancel()
                }
                if candidate && moved && !dragging {
                    dragging = true
                    startDrag()
                }
                moveCursor(dx: dx, dy: dy, dt: dt)
            }
        case 2:
            twoFingers()
        default:
            threeFingers()
        }
        updateDots()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: true)
    }

    private func finish(_ touches: Set<UITouch>, cancelled: Bool) {
        for t in touches {
            fingers.removeValue(forKey: ObjectIdentifier(t))
        }
        if !fingers.isEmpty {
            resetReferences()
            updateDots()
            return
        }
        longPress?.cancel()
        let now = CACurrentMediaTime()
        let airMoved = (air?.engaged == true) && (air?.travel ?? 0) > 0.05
        air?.engaged = false
        // Toucher : à un doigt, aucun glissement ; à plusieurs doigts, on tolère le petit glissement
        // naturel quand on pose ou lève les doigts (22 points), tant que rien n'a défilé ni zoomé.
        let isTap: Bool
        if maxFingers == 1 {
            isTap = !moved && now - t0 < 0.28
        } else {
            isTap = !emitted && maxDisplacement < 22 && now - t0 < 0.45
        }
        if dragging || longPressDragging {
            client?.buttonUp("l")
            lastTap = 0
        } else if !cancelled, settings?.tapToClick ?? true, isTap, !airMoved {
            let button = maxFingers == 1 ? "l" : (maxFingers == 2 ? "r" : "m")
            client?.click(button)
            Haptics.click()
            lastTap = maxFingers == 1 ? now : 0
        } else if mode == .scroll {
            scroller.end()
        }
        dragging = false
        longPressDragging = false
        setDragHighlight(false)
        updateDots()
    }

    // MARK: - Gestes

    private func moveCursor(dx: CGFloat, dy: CGFloat, dt: TimeInterval) {
        guard let s = settings else { return }
        let speed = Double(hypot(dx, dy)) / max(dt * 1000, 4) // points par ms
        let gain = s.sens * (1 + s.accel * min(speed, 2.5) * 1.3)
        client?.move(Double(dx) * gain, Double(dy) * gain)
    }

    private func twoFingers() {
        let c = centroid()
        let d = spread()
        let dcx = c.x - center0.x
        let dcy = c.y - center0.y
        let dd = d - spread0
        center0 = c
        spread0 = d
        if mode == .none {
            // Déplacement NET du centre (les tremblements s'annulent) et écartement des doigts
            acc.x += dcx
            acc.y += dcy
            accSpread += dd
            let net = hypot(acc.x, acc.y)
            let ad = abs(accSpread)
            if ad > 30 && ad > net * 1.6 {
                mode = .pinch // l'écartement domine nettement : zoom
                moved = true
                zoomAcc = accSpread
            } else if net > 10 {
                mode = .scroll // sinon dès 10 points : défilement, sans perdre le début du geste
                moved = true
                scroller.begin()
                scroller.scroll(dx: Double(acc.x), dy: Double(acc.y))
                emitted = true
            }
            return
        }
        if mode == .scroll {
            scroller.scroll(dx: Double(dcx), dy: Double(dcy))
            emitted = true
        } else {
            zoomAcc += dd
            var steps = 0
            while zoomAcc >= 42 { steps += 1; zoomAcc -= 42 }
            while zoomAcc <= -42 { steps -= 1; zoomAcc += 42 }
            if steps != 0 {
                client?.zoom(steps)
                emitted = true
            }
        }
    }

    private func threeFingers() {
        let c = centroid()
        swipe.x += c.x - center0.x
        swipe.y += c.y - center0.y
        center0 = c
        guard !swipeFired, hypot(swipe.x, swipe.y) >= 55 else { return }
        swipeFired = true
        emitted = true
        moved = true
        Haptics.tap()
        if abs(swipe.y) > abs(swipe.x) {
            if swipe.y < 0 {
                client?.key("tab", mods: ["win"]) // vers le haut : vue des tâches
            } else {
                client?.key("d", mods: ["win"]) // vers le bas : bureau
            }
        } else {
            client?.key("tab", mods: ["alt"]) // côté : application précédente
        }
    }

    private func startDrag() {
        client?.buttonDown("l")
        Haptics.tap()
        setDragHighlight(true)
    }

    // MARK: - Affichage

    private func setDragHighlight(_ on: Bool) {
        backgroundColor = on ? UIColor(Theme.accent).withAlphaComponent(0.10) : .clear
    }

    private func updateDots() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var i = 0
        for f in fingers.values {
            if i >= dots.count {
                let l = CAShapeLayer()
                l.path = UIBezierPath(ovalIn: CGRect(x: -30, y: -30, width: 60, height: 60)).cgPath
                l.fillColor = UIColor(red: 0.47, green: 0.59, blue: 1, alpha: 0.22).cgColor
                l.strokeColor = UIColor(red: 0.59, green: 0.69, blue: 1, alpha: 0.55).cgColor
                l.lineWidth = 1.5
                layer.addSublayer(l)
                dots.append(l)
            }
            dots[i].isHidden = false
            dots[i].position = f.p
            i += 1
        }
        while i < dots.count {
            dots[i].isHidden = true
            i += 1
        }
        CATransaction.commit()
    }
}

struct TrackpadView: UIViewRepresentable {
    let client: RemoteClient
    let settings: AppSettings
    var air: AirMouse? = nil
    var onFirstTouch: () -> Void = {}

    func makeUIView(context: Context) -> TrackpadUIView {
        let v = TrackpadUIView()
        v.client = client
        v.settings = settings
        v.air = air
        v.onFirstTouch = onFirstTouch
        return v
    }

    func updateUIView(_ v: TrackpadUIView, context: Context) {
        v.client = client
        v.settings = settings
        v.air = air
    }
}
