import SwiftUI
import UIKit

/// Une touche de la manette (rond ou rectangle arrondi), éclairée quand elle est enfoncée.
private final class PadKeyView: UIView {
    let tint: UIColor
    private let isRound: Bool
    private let label = UILabel()
    private let icon = UIImageView()

    var pressed = false {
        didSet { if pressed != oldValue { refresh() } }
    }

    init(title: String? = nil, symbol: String? = nil, tint: UIColor, round: Bool, fontSize: CGFloat = 20) {
        self.tint = tint
        self.isRound = round
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.borderWidth = 1.5
        layer.borderColor = tint.withAlphaComponent(0.7).cgColor
        layer.cornerCurve = .continuous
        if let title = title {
            label.text = title
            label.textAlignment = .center
            label.font = .systemFont(ofSize: fontSize, weight: .bold)
            label.textColor = .white
            addSubview(label)
        }
        if let symbol = symbol {
            icon.image = UIImage(systemName: symbol,
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: fontSize, weight: .semibold))
            icon.tintColor = .white
            icon.contentMode = .center
            addSubview(icon)
        }
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) non pris en charge")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
        icon.frame = bounds
        layer.cornerRadius = isRound ? min(bounds.width, bounds.height) / 2 : 12
    }

    private func refresh() {
        backgroundColor = tint.withAlphaComponent(pressed ? 0.85 : 0.18)
        transform = pressed ? CGAffineTransform(scaleX: 0.93, y: 0.93) : .identity
    }
}

/// Manette Xbox tactile multi-touch (orientation paysage).
final class GamepadUIView: UIView {
    var onChange: ((GamepadState) -> Void)?
    /// Contribution du gyroscope au stick droit (x vers la droite, y vers le bas, de -1 à 1).
    var gyroStick = CGPoint.zero {
        didSet { if gyroStick != oldValue { recompute() } }
    }

    private enum Target {
        case button(UInt16)
        case trigger(left: Bool)
        case dpad
        case stick(Int)
    }

    private struct Tracked {
        var target: Target
        var origin: CGPoint
        var point: CGPoint
    }

    private struct Control {
        let view: PadKeyView
        let target: Target
        let face: Bool
    }

    private static let gray = UIColor(white: 0.55, alpha: 1)
    private static let accent = UIColor(red: 0.30, green: 0.49, blue: 1.0, alpha: 1)

    private let lt = PadKeyView(title: "LT", tint: GamepadUIView.gray, round: false, fontSize: 16)
    private let rt = PadKeyView(title: "RT", tint: GamepadUIView.gray, round: false, fontSize: 16)
    private let lb = PadKeyView(title: "LB", tint: GamepadUIView.gray, round: false, fontSize: 15)
    private let rb = PadKeyView(title: "RB", tint: GamepadUIView.gray, round: false, fontSize: 15)
    private let back = PadKeyView(symbol: "rectangle.on.rectangle", tint: GamepadUIView.gray, round: true, fontSize: 15)
    private let guide = PadKeyView(symbol: "xbox.logo", tint: UIColor(red: 0.36, green: 0.76, blue: 0.12, alpha: 1),
                                   round: true, fontSize: 22)
    private let start = PadKeyView(symbol: "line.3.horizontal", tint: GamepadUIView.gray, round: true, fontSize: 15)
    private let l3 = PadKeyView(title: "L3", tint: GamepadUIView.gray, round: true, fontSize: 14)
    private let r3 = PadKeyView(title: "R3", tint: GamepadUIView.gray, round: true, fontSize: 14)
    private let btnA = PadKeyView(title: "A", tint: UIColor(red: 0.36, green: 0.76, blue: 0.12, alpha: 1), round: true, fontSize: 24)
    private let btnB = PadKeyView(title: "B", tint: UIColor(red: 0.90, green: 0.22, blue: 0.21, alpha: 1), round: true, fontSize: 24)
    private let btnX = PadKeyView(title: "X", tint: UIColor(red: 0.12, green: 0.53, blue: 0.90, alpha: 1), round: true, fontSize: 24)
    private let btnY = PadKeyView(title: "Y", tint: UIColor(red: 0.99, green: 0.75, blue: 0.10, alpha: 1), round: true, fontSize: 24)
    private let dpadArms: [PadKeyView] = [
        PadKeyView(symbol: "arrowtriangle.up.fill", tint: GamepadUIView.gray, round: false, fontSize: 14),
        PadKeyView(symbol: "arrowtriangle.down.fill", tint: GamepadUIView.gray, round: false, fontSize: 14),
        PadKeyView(symbol: "arrowtriangle.left.fill", tint: GamepadUIView.gray, round: false, fontSize: 14),
        PadKeyView(symbol: "arrowtriangle.right.fill", tint: GamepadUIView.gray, round: false, fontSize: 14),
    ]
    private let stickBase = [UIView(), UIView()]
    private let stickKnob = [UIView(), UIView()]

    private var controls: [Control] = []
    private var tracked: [ObjectIdentifier: Tracked] = [:]
    private var lastState = GamepadState()
    private var dpadCenter = CGPoint.zero
    private var dpadArm: CGFloat = 44
    private var stickHome = [CGPoint.zero, CGPoint.zero]
    private var stickRadius: CGFloat = 56
    private let feedback = UIImpactFeedbackGenerator(style: .light)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        for i in 0..<2 {
            stickBase[i].isUserInteractionEnabled = false
            stickBase[i].backgroundColor = UIColor.white.withAlphaComponent(0.05)
            stickBase[i].layer.borderWidth = 2
            stickBase[i].layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
            stickKnob[i].isUserInteractionEnabled = false
            stickKnob[i].layer.borderWidth = 1.5
            stickKnob[i].layer.borderColor = UIColor.white.withAlphaComponent(0.4).cgColor
            addSubview(stickBase[i])
            addSubview(stickKnob[i])
        }
        controls = [
            Control(view: lt, target: .trigger(left: true), face: false),
            Control(view: rt, target: .trigger(left: false), face: false),
            Control(view: lb, target: .button(PadButton.lb), face: false),
            Control(view: rb, target: .button(PadButton.rb), face: false),
            Control(view: back, target: .button(PadButton.back), face: false),
            Control(view: guide, target: .button(PadButton.guide), face: false),
            Control(view: start, target: .button(PadButton.start), face: false),
            Control(view: l3, target: .button(PadButton.l3), face: false),
            Control(view: r3, target: .button(PadButton.r3), face: false),
            Control(view: btnA, target: .button(PadButton.a), face: true),
            Control(view: btnB, target: .button(PadButton.b), face: true),
            Control(view: btnX, target: .button(PadButton.x), face: true),
            Control(view: btnY, target: .button(PadButton.y), face: true),
        ]
        dpadArms.forEach { addSubview($0) }
        controls.forEach { addSubview($0.view) }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) non pris en charge")
    }

    // Plusieurs doigts en même temps : on désactive les gestes système d'iOS à 3 doigts
    // (annuler, copier/coller) qui pouvaient interrompre la manette.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }
    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { _ = becomeFirstResponder() }
    }

    // MARK: - Disposition

    private func place(_ v: UIView, _ center: CGPoint, _ w: CGFloat, _ h: CGFloat) {
        v.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        v.center = center
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = bounds.inset(by: safeAreaInsets).insetBy(dx: 10, dy: 8)
        guard area.width > 200, area.height > 150 else { return }
        let w = area.width
        let h = area.height
        func pt(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
            CGPoint(x: area.minX + fx * w, y: area.minY + fy * h)
        }

        // Gâchettes et bumpers dans les coins supérieurs
        let sw = min(124, w * 0.17)
        let sh: CGFloat = 42
        place(lt, CGPoint(x: area.minX + sw / 2, y: area.minY + sh / 2), sw, sh)
        place(rt, CGPoint(x: area.maxX - sw / 2, y: area.minY + sh / 2), sw, sh)
        place(lb, CGPoint(x: area.minX + sw / 2, y: area.minY + sh + 8 + (sh - 6) / 2), sw, sh - 6)
        place(rb, CGPoint(x: area.maxX - sw / 2, y: area.minY + sh + 8 + (sh - 6) / 2), sw, sh - 6)

        // View / Xbox / Menu au centre, L3 / R3 en bas
        let mid = pt(0.5, 0.40)
        place(back, CGPoint(x: mid.x - 62, y: mid.y), 46, 46)
        place(guide, mid, 54, 54)
        place(start, CGPoint(x: mid.x + 62, y: mid.y), 46, 46)
        let low = pt(0.5, 0.93)
        place(l3, CGPoint(x: low.x - 40, y: low.y), 50, 40)
        place(r3, CGPoint(x: low.x + 40, y: low.y), 50, 40)

        // A B X Y
        let face = pt(0.85, 0.52)
        let off = min(58, h * 0.17)
        let size = min(60, h * 0.17)
        place(btnY, CGPoint(x: face.x, y: face.y - off), size, size)
        place(btnA, CGPoint(x: face.x, y: face.y + off), size, size)
        place(btnX, CGPoint(x: face.x - off, y: face.y), size, size)
        place(btnB, CGPoint(x: face.x + off, y: face.y), size, size)

        // Croix directionnelle
        dpadCenter = pt(0.33, 0.70)
        dpadArm = min(44, h * 0.13)
        let reach = dpadArm * 1.15
        let long = dpadArm * 1.25
        place(dpadArms[0], CGPoint(x: dpadCenter.x, y: dpadCenter.y - reach), dpadArm, long)
        place(dpadArms[1], CGPoint(x: dpadCenter.x, y: dpadCenter.y + reach), dpadArm, long)
        place(dpadArms[2], CGPoint(x: dpadCenter.x - reach, y: dpadCenter.y), long, dpadArm)
        place(dpadArms[3], CGPoint(x: dpadCenter.x + reach, y: dpadCenter.y), long, dpadArm)

        // Sticks (position de repos ; ils apparaissent sous le pouce quand on touche)
        stickRadius = min(60, h * 0.18)
        stickHome = [pt(0.14, 0.58), pt(0.62, 0.70)]
        for i in 0..<2 {
            stickBase[i].bounds = CGRect(x: 0, y: 0, width: stickRadius * 2, height: stickRadius * 2)
            stickBase[i].layer.cornerRadius = stickRadius
            let k = stickRadius * 0.9
            stickKnob[i].bounds = CGRect(x: 0, y: 0, width: k, height: k)
            stickKnob[i].layer.cornerRadius = k / 2
        }
        recompute()
    }

    // MARK: - Toucher

    private func hitRect(_ v: UIView, inflate: CGFloat) -> CGRect {
        CGRect(x: v.center.x - v.bounds.width / 2, y: v.center.y - v.bounds.height / 2,
               width: v.bounds.width, height: v.bounds.height).insetBy(dx: -inflate, dy: -inflate)
    }

    private func isFace(_ mask: UInt16) -> Bool {
        mask & (PadButton.a | PadButton.b | PadButton.x | PadButton.y) != 0
    }

    private func faceButton(at p: CGPoint) -> UInt16? {
        for c in controls where c.face && hitRect(c.view, inflate: 6).contains(p) {
            if case let .button(mask) = c.target { return mask }
        }
        return nil
    }

    private func target(at p: CGPoint) -> Target? {
        for c in controls where hitRect(c.view, inflate: c.face ? 6 : 10).contains(p) {
            return c.target
        }
        if hypot(p.x - dpadCenter.x, p.y - dpadCenter.y) <= dpadArm * 1.9 {
            return .dpad
        }
        let index = p.x < bounds.midX ? 0 : 1
        let busy = tracked.values.contains { tracked in
            if case let .stick(i) = tracked.target { return i == index }
            return false
        }
        return busy ? nil : .stick(index)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let p = t.location(in: self)
            guard let target = target(at: p) else { continue }
            tracked[ObjectIdentifier(t)] = Tracked(target: target, origin: p, point: p)
        }
        recompute()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let key = ObjectIdentifier(t)
            guard var tr = tracked[key] else { continue }
            let p = t.location(in: self)
            tr.point = p
            switch tr.target {
            case .stick:
                // Au-delà du rayon, la base suit le pouce (pas besoin de revenir au centre)
                let dx = p.x - tr.origin.x
                let dy = p.y - tr.origin.y
                let d = hypot(dx, dy)
                if d > stickRadius {
                    tr.origin = CGPoint(x: p.x - dx / d * stickRadius, y: p.y - dy / d * stickRadius)
                }
            case let .button(mask) where isFace(mask):
                // Glisser d'un bouton A/B/X/Y à l'autre
                if let other = faceButton(at: p), other != mask { tr.target = .button(other) }
            default:
                break
            }
            tracked[key] = tr
        }
        recompute()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        release(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        release(touches)
    }

    private func release(_ touches: Set<UITouch>) {
        for t in touches {
            tracked.removeValue(forKey: ObjectIdentifier(t))
        }
        recompute()
    }

    // MARK: - État

    private func dpadMask(_ p: CGPoint) -> UInt16 {
        let dx = p.x - dpadCenter.x
        let dy = p.y - dpadCenter.y
        guard hypot(dx, dy) > dpadArm * 0.3 else { return 0 }
        var angle = atan2(-dy, dx) // 0 = droite, π/2 = haut
        if angle < 0 { angle += 2 * .pi }
        let sector = Int((angle + .pi / 8) / (.pi / 4)) % 8
        switch sector {
        case 0: return PadButton.right
        case 1: return PadButton.right | PadButton.up
        case 2: return PadButton.up
        case 3: return PadButton.up | PadButton.left
        case 4: return PadButton.left
        case 5: return PadButton.left | PadButton.down
        case 6: return PadButton.down
        default: return PadButton.down | PadButton.right
        }
    }

    /// Zone morte radiale + limite au cercle unité.
    private func shaped(_ v: CGPoint) -> CGPoint {
        let len = hypot(v.x, v.y)
        if len < 0.08 { return .zero }
        if len > 1 { return CGPoint(x: v.x / len, y: v.y / len) }
        return v
    }

    private func axis(_ v: CGFloat) -> Int16 {
        Int16((max(-1, min(1, v)) * 32767).rounded())
    }

    private func recompute() {
        var s = GamepadState()
        var sticks = [CGPoint.zero, CGPoint.zero]
        var origins: [CGPoint?] = [nil, nil]
        for tr in tracked.values {
            switch tr.target {
            case let .button(mask):
                s.buttons |= mask
            case let .trigger(left):
                if left { s.lt = 255 } else { s.rt = 255 }
            case .dpad:
                s.buttons |= dpadMask(tr.point)
            case let .stick(i):
                sticks[i] = shaped(CGPoint(x: (tr.point.x - tr.origin.x) / stickRadius,
                                           y: (tr.point.y - tr.origin.y) / stickRadius))
                origins[i] = tr.origin
            }
        }
        let right = CGPoint(x: sticks[1].x + gyroStick.x, y: sticks[1].y + gyroStick.y)
        s.lx = axis(sticks[0].x)
        s.ly = axis(-sticks[0].y) // XInput : vers le haut = positif
        s.rx = axis(right.x)
        s.ry = axis(-right.y)

        updateVisuals(s, sticks: sticks, origins: origins)
        let newlyPressed = (s.buttons & ~lastState.buttons) != 0
            || (s.lt > 0 && lastState.lt == 0) || (s.rt > 0 && lastState.rt == 0)
        if newlyPressed && Haptics.enabled { feedback.impactOccurred(intensity: 0.6) }
        if s != lastState {
            lastState = s
            onChange?(s)
        }
    }

    private func updateVisuals(_ s: GamepadState, sticks: [CGPoint], origins: [CGPoint?]) {
        UIView.performWithoutAnimation {
            for c in controls {
                switch c.target {
                case let .button(mask): c.view.pressed = s.buttons & mask != 0
                case let .trigger(left): c.view.pressed = left ? s.lt > 0 : s.rt > 0
                default: break
                }
            }
            let dirs = [PadButton.up, PadButton.down, PadButton.left, PadButton.right]
            for (i, arm) in dpadArms.enumerated() {
                arm.pressed = s.buttons & dirs[i] != 0
            }
            for i in 0..<2 {
                let active = origins[i] != nil
                let center = origins[i] ?? stickHome[i]
                stickBase[i].center = center
                stickBase[i].alpha = active ? 1 : 0.5
                let v = active ? sticks[i] : .zero
                stickKnob[i].center = CGPoint(x: center.x + v.x * stickRadius, y: center.y + v.y * stickRadius)
                stickKnob[i].backgroundColor = (active ? GamepadUIView.accent : GamepadUIView.gray).withAlphaComponent(active ? 0.9 : 0.35)
            }
        }
    }
}

struct GamepadView: UIViewRepresentable {
    let gyro: GyroAim
    var onChange: (GamepadState) -> Void

    func makeUIView(context: Context) -> GamepadUIView {
        let v = GamepadUIView()
        v.onChange = onChange
        gyro.onUpdate = { [weak v] stick in v?.gyroStick = stick }
        return v
    }

    func updateUIView(_ v: GamepadUIView, context: Context) {
        v.onChange = onChange
    }
}
