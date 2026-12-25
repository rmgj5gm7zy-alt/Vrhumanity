import UIKit
import Combine
import SceneKit
import GameController
import AVFoundation
import AudioToolbox

@discardableResult
func make(_ g: SCNGeometry, _ color: UIColor, _ at: SIMD3<Float>, in parent: SCNNode) -> SCNNode {
    g.firstMaterial?.diffuse.contents = color
    let n = SCNNode(geometry: g)
    n.simdPosition = at
    parent.addChildNode(n)
    return n
}

let skin = UIColor(red: 0.85, green: 0.65, blue: 0.5, alpha: 1)

final class Hand {
    let side: Float                     // -1 left, 1 right
    let pad = Pad()
    let node = SCNNode()
    let upper: SCNNode
    let fore: SCNNode
    var fingers: [SCNNode] = []
    var held: SCNNode?
    var wasGripping = false
    var zone: Int?
    var last = SIMD3<Float>(0, 0, 0)
    var velocity = SIMD3<Float>(0, 0, 0)

    init(side: Float, body: SCNNode) {
        self.side = side
        upper = make(SCNCylinder(radius: 0.05, height: 1), .systemIndigo, [0, 0, 0], in: body)
        fore = make(SCNCylinder(radius: 0.038, height: 1), skin, [0, 0, 0], in: body)
        body.addChildNode(node)
        make(SCNBox(width: 0.085, height: 0.03, length: 0.095, chamferRadius: 0.012), skin, [0, 0, 0], in: node)
        for i in 0..<5 {
            let thumb = i == 4
            let pivot = SCNNode()
            pivot.simdPosition = thumb ? [-side * 0.045, 0, 0.01] : [-0.031 + Float(i) * 0.0207, 0, -0.047]
            if thumb { pivot.simdEulerAngles.y = side * 0.7 }
            node.addChildNode(pivot)
            let f = make(SCNCapsule(capRadius: 0.0095, height: thumb ? 0.06 : 0.075), skin,
                         [0, 0, -0.032], in: pivot)
            f.simdEulerAngles.x = .pi / 2
            fingers.append(pivot)
        }
    }
}

func span(_ n: SCNNode, _ a: SIMD3<Float>, _ b: SIMD3<Float>) {
    let d = b - a
    let l = simd_length(d)
    guard l > 0.001 else { return }
    n.simdPosition = (a + b) / 2
    n.simdScale = [1, l, 1]
    n.simdOrientation = simd_quatf(from: [0, 1, 0], to: d / l)
}

final class Game: NSObject, ObservableObject {
    @Published var status = ""
    let scene = SCNScene()
    let head = Head()
    let mono = SCNNode(), leftEye = SCNNode(), rightEye = SCNNode()
    private let body = SCNNode(), neck = SCNNode(), sun = SCNNode()
    private var hands: [Hand] = []
    private var items: [SCNNode] = []
    private var holsters: [SCNNode?] = [nil, nil]      // 0 = back, 1 = hip
    private var people: [(node: SCNNode, target: SIMD3<Float>, line: String, pitch: Float)] = []
    private let speech = AVSpeechSynthesizer()
    private var yaw: Float = 0, clock: Float = 1, lastTime: CFTimeInterval = 0
    private var turnReady = true, wasTalking = false

    override init() {
        super.init()
        buildWorld()
        buildPlayer()
        head.start()
        CADisplayLink(target: self, selector: #selector(tick)).add(to: .main, forMode: .common)
    }

    private func buildPlayer() {
        scene.rootNode.addChildNode(body)
        neck.simdPosition = [0, 1.6, 0]
        body.addChildNode(neck)
        for (eye, x) in [(mono, Float(0)), (leftEye, -0.0315), (rightEye, 0.0315)] {
            let c = SCNCamera()
            c.fieldOfView = 80
            c.zNear = 0.03
            eye.camera = c
            eye.simdPosition = [x, 0, 0]
            neck.addChildNode(eye)
        }
        make(SCNBox(width: 0.36, height: 0.55, length: 0.18, chamferRadius: 0.08),
             .systemIndigo, [0, 1.1, 0.08], in: body)
        hands = [Hand(side: -1, body: body), Hand(side: 1, body: body)]
    }

    private func buildWorld() {
        let root = scene.rootNode
        let floor = SCNFloor()
        floor.reflectivity = 0
        make(floor, .darkGray, [0, 0, 0], in: root).physicsBody = .static()

        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.castsShadow = true
        root.addChildNode(sun)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 300
        root.addChildNode(fill)

        let colors: [UIColor] = [.systemBrown, .systemTeal, .systemOrange, .systemGray]
        for i in -4...4 {
            for z: Float in [-14, 10] {
                let h = Float.random(in: 3...9)
                make(SCNBox(width: 3.4, height: CGFloat(h), length: 3, chamferRadius: 0),
                     colors.randomElement()!, [Float(i) * 4, h / 2, z], in: root).physicsBody = .static()
            }
        }

        make(SCNBox(width: 1.2, height: 0.06, length: 0.5, chamferRadius: 0.01),
             .brown, [0, 0.82, -0.55], in: root).physicsBody = .static()
        make(SCNCylinder(radius: 0.08, height: 0.8), .brown, [0, 0.4, -0.55], in: root)

        for (i, c) in [UIColor.systemRed, .systemGreen, .systemYellow].enumerated() {
            addItem(SCNBox(width: 0.09, height: 0.09, length: 0.09, chamferRadius: 0.01),
                    c, [-0.35 + Float(i) * 0.16, 0.93, -0.5])
        }
        addItem(SCNSphere(radius: 0.06), .systemPink, [0.2, 0.93, -0.5])

        // Holster gear: a baton on the back, a working flashlight on the hip.
        let baton = addItem(SCNBox(width: 0.04, height: 0.04, length: 0.5, chamferRadius: 0.015),
                            .black, [0, 0, 0])
        let torch = addItem(SCNBox(width: 0.05, height: 0.05, length: 0.18, chamferRadius: 0.02),
                            .systemYellow, [0, 0, 0])
        let beam = SCNLight()
        beam.type = .spot
        beam.intensity = 1500
        beam.spotOuterAngle = 40
        torch.light = beam
        baton.removeFromParentNode()
        torch.removeFromParentNode()
        holsters = [baton, torch]

        let lines = ["Fresh bread today. Come by the shop.", "I'm late for work. Again.",
                     "Night comes fast around here.", "Try reaching behind your back."]
        for (i, line) in lines.enumerated() {
            let p = SCNNode()
            p.simdPosition = randomSpot()
            root.addChildNode(p)
            make(SCNCapsule(capRadius: 0.22, height: 1.45), colors[i], [0, 0.72, 0], in: p)
            make(SCNSphere(radius: 0.16), skin, [0, 1.62, 0], in: p)
            for x: Float in [-0.055, 0.055] {
                make(SCNSphere(radius: 0.022), .black, [x, 1.66, 0.147], in: p)
            }
            people.append((p, randomSpot(), line, [1.3, 0.8, 1.1, 0.95][i]))
        }
    }

    @discardableResult
    private func addItem(_ g: SCNGeometry, _ color: UIColor, _ at: SIMD3<Float>) -> SCNNode {
        let n = make(g, color, at, in: scene.rootNode)
        n.physicsBody = .dynamic()
        items.append(n)
        return n
    }

    private func randomSpot() -> SIMD3<Float> {
        [Float.random(in: -7...7), 0, Float.random(in: -10 ... -2)]
    }
  
    @objc private func tick(_ link: CADisplayLink) {
        let dt = Float(lastTime == 0 ? 1.0 / 60 : min(link.timestamp - lastTime, 0.05))
        lastTime = link.timestamp
        connectPads()

        neck.simdOrientation = head.orientation()
        move(dt)
        body.simdEulerAngles.y = yaw
        for h in hands { update(h, dt) }
        updatePeople(dt)

        clock += dt * 0.05
        let day = max(0.08, sin(clock))
        sun.light?.intensity = CGFloat(1000 * day)
        sun.simdEulerAngles = [-max(0.2, sin(clock)) * 1.3, 0.5, 0]
        scene.background.contents = UIColor(red: CGFloat(0.45 * day), green: CGFloat(0.65 * day),
                                            blue: CGFloat(0.9 * day + 0.08), alpha: 1)

        let text = hands.map { h -> String in
            let name = h.side < 0 ? "Left" : "Right"
            guard let c = h.pad.controller else { return "\(name): press \(h.side < 0 ? "L1" : "R1")" }
            let battery = c.battery.map { " \(Int($0.batteryLevel * 100))%" } ?? ""
            return "\(name): \(h.pad.hasMotion ? "motion OK" : "NO motion")\(battery)"
        }.joined(separator: "   ")
        if text != status { status = text }
    }

    // L1 claims a controller as the left hand, R1 as the right.
    private func connectPads() {
        let all = GCController.controllers()
        for h in hands {
            if let c = h.pad.controller, !all.contains(c) { h.pad.controller = nil }
        }
        for c in all where !hands.contains(where: { $0.pad.controller === c }) {
            guard let g = c.extendedGamepad else { continue }
            if g.leftShoulder.isPressed && hands[0].pad.controller == nil { hands[0].pad.attach(c) }
            else if g.rightShoulder.isPressed && hands[1].pad.controller == nil { hands[1].pad.attach(c) }
        }
    }

    private func move(_ dt: Float) {
        if let g = hands[0].pad.gp {
            var f = simd_quatf(angle: yaw, axis: [0, 1, 0]).act(neck.simdOrientation.act([0, 0, -1]))
            f.y = 0
            if simd_length(f) > 0.01 {
                f = simd_normalize(f)
                let r = SIMD3<Float>(-f.z, 0, f.x)
                let x = g.leftThumbstick.xAxis.value, y = g.leftThumbstick.yAxis.value
                if abs(x) + abs(y) > 0.15 { body.simdPosition += (f * y + r * x) * 1.6 * dt }
            }
        }
        if let x = hands[1].pad.gp?.rightThumbstick.xAxis.value {
            if abs(x) > 0.7 && turnReady {            // comfort snap turn
                yaw -= x > 0 ? .pi / 6 : -.pi / 6
                turnReady = false
            } else if abs(x) < 0.3 {
                turnReady = true
            }
        }
    }

    private func update(_ h: Hand, _ dt: Float) {
        h.pad.update(dt: dt)
        let g = h.pad.gp
        let stick = h.side < 0 ? g?.leftThumbstickButton : g?.rightThumbstickButton
        if stick?.isPressed == true {
            h.pad.calibrate()
            if h.side > 0 { head.recenter() }
        }

        // Estimated position: an arm model driven by controller orientation.
        let shoulder = SIMD3<Float>(0.2 * h.side, 1.38, 0)
        let dir = h.pad.q.act(SIMD3<Float>(0, 0, -1))
        let p = shoulder + dir * 0.55
        h.node.simdPosition = p
        h.node.simdOrientation = h.pad.q
        var bend = SIMD3<Float>(h.side * 0.5, -1, 0.3)
        bend -= dir * simd_dot(bend, dir)
        if simd_length(bend) < 0.001 { bend = [h.side, 0, 0] }
        let elbow = shoulder + dir * 0.275 + simd_normalize(bend) * 0.12
        span(h.upper, shoulder, elbow)
        span(h.fore, elbow, p)

        let trigger = (h.side < 0 ? g?.leftTrigger.value : g?.rightTrigger.value) ?? 0
        let pointing = (h.side < 0 ? g?.leftShoulder.isPressed : g?.rightShoulder.isPressed) ?? false
        let index = h.side > 0 ? 0 : 3
        for (i, f) in h.fingers.enumerated() {
            var curl = max(trigger, h.held == nil ? 0.1 : 0.7)
            if pointing { curl = i == index ? 0 : 1 }
            if i == 4 { f.simdEulerAngles = [-curl * 0.5, h.side * (0.7 - curl * 0.5), 0] }
            else { f.simdEulerAngles.x = -curl * 1.5 }
        }

        let world = h.node.simdWorldPosition
        h.velocity = h.velocity * 0.6 + (world - h.last) / dt * 0.4
        h.last = world

        var zone: Int?
        if p.z > 0.08 && p.y > 1.2 { zone = 0 }
        else if p.y < 0.95 && p.z > -0.2 { zone = 1 }
        if zone != h.zone && zone != nil { AudioServicesPlaySystemSound(1104) }
        h.zone = zone

        let gripping = trigger > (h.wasGripping ? 0.3 : 0.6)
        if gripping != h.wasGripping { grip(h, gripping) }
        h.wasGripping = gripping

        if let item = h.held {
            item.simdWorldOrientation = h.node.simdWorldOrientation
            item.simdWorldPosition = world + item.simdWorldOrientation.act([0, -0.035, -0.04])
        }
    }

    private func grip(_ h: Hand, _ down: Bool) {
        if down {
            var item: SCNNode?
            if let z = h.zone, let stored = holsters[z] {
                holsters[z] = nil
                scene.rootNode.addChildNode(stored)
                item = stored
            } else {
                let at = h.node.simdWorldPosition
                item = items
                    .filter { $0.parent != nil && simd_distance($0.presentation.simdWorldPosition, at) < 0.25 }
                    .min { simd_distance($0.presentation.simdWorldPosition, at)
                         < simd_distance($1.presentation.simdWorldPosition, at) }
            }
            guard let found = item else { return }
            for other in hands where other.held === found { other.held = nil }   // hand-to-hand pass
            found.physicsBody?.type = .kinematic
            h.held = found
        } else if let item = h.held {
            h.held = nil
            if let z = h.zone, holsters[z] == nil {
                holsters[z] = item
                item.removeFromParentNode()
            } else if let b = item.physicsBody {
                b.type = .dynamic
                b.resetTransform()
                b.velocity = SCNVector3(h.velocity)
            }
        }
    }

    private func updatePeople(_ dt: Float) {
        let talking = hands[1].pad.gp?.buttonA.isPressed ?? false
        var spoke = false
        for i in people.indices {
            let n = people[i].node
            let toPlayer = body.simdPosition - n.simdPosition
            var d = people[i].target - n.simdPosition
            if simd_length(toPlayer) < 2.2 {
                d = toPlayer
                if talking && !wasTalking && !spoke {
                    let u = AVSpeechUtterance(string: people[i].line)
                    u.pitchMultiplier = people[i].pitch
                    speech.speak(u)
                    spoke = true
                }
            } else if simd_length(d) < 0.2 {
                people[i].target = randomSpot()
            } else {
                n.simdPosition += simd_normalize(d) * 0.6 * dt
            }
            n.simdEulerAngles.y = atan2(d.x, d.z)
        }
        wasTalking = talking
    }
}
    @objc private func tick(_ link: CADisplayLink) {
        let dt = Float(lastTime == 0 ? 1.0 / 60 : min(link.timestamp - lastTime, 0.05))
        lastTime = link.timestamp
        connectPads()

        neck.simdOrientation = head.orientation()
        move(dt)
        body.simdEulerAngles.y = yaw
        for h in hands { update(h, dt) }
        updatePeople(dt)

        clock += dt * 0.05
        let day = max(0.08, sin(clock))
        sun.light?.intensity = CGFloat(1000 * day)
        sun.simdEulerAngles = [-max(0.2, sin(clock)) * 1.3, 0.5, 0]
        scene.background.contents = UIColor(red: CGFloat(0.45 * day), green: CGFloat(0.65 * day),
                                            blue: CGFloat(0.9 * day + 0.08), alpha: 1)

        let text = hands.map { h -> String in
            let name = h.side < 0 ? "Left" : "Right"
            guard let c = h.pad.controller else { return "\(name): press \(h.side < 0 ? "L1" : "R1")" }
            let battery = c.battery.map { " \(Int($0.batteryLevel * 100))%" } ?? ""
            return "\(name): \(h.pad.hasMotion ? "motion OK" : "NO motion")\(battery)"
        }.joined(separator: "   ")
        if text != status { status = text }
    }

    // L1 claims a controller as the left hand, R1 as the right.
    private func connectPads() {
        let all = GCController.controllers()
        for h in hands {
            if let c = h.pad.controller, !all.contains(c) { h.pad.controller = nil }
        }
        for c in all where !hands.contains(where: { $0.pad.controller === c }) {
            guard let g = c.extendedGamepad else { continue }
            if g.leftShoulder.isPressed && hands[0].pad.controller == nil { hands[0].pad.attach(c) }
            else if g.rightShoulder.isPressed && hands[1].pad.controller == nil { hands[1].pad.attach(c) }
        }
    }

    private func move(_ dt: Float) {
        if let g = hands[0].pad.gp {
            var f = simd_quatf(angle: yaw, axis: [0, 1, 0]).act(neck.simdOrientation.act([0, 0, -1]))
            f.y = 0
            if simd_length(f) > 0.01 {
                f = simd_normalize(f)
                let r = SIMD3<Float>(-f.z, 0, f.x)
                let x = g.leftThumbstick.xAxis.value, y = g.leftThumbstick.yAxis.value
                if abs(x) + abs(y) > 0.15 { body.simdPosition += (f * y + r * x) * 1.6 * dt }
            }
        }
        if let x = hands[1].pad.gp?.rightThumbstick.xAxis.value {
            if abs(x) > 0.7 && turnReady {            // comfort snap turn
                yaw -= x > 0 ? .pi / 6 : -.pi / 6
                turnReady = false
            } else if abs(x) < 0.3 {
                turnReady = true
            }
        }
    }

    private func update(_ h: Hand, _ dt: Float) {
        h.pad.update(dt: dt)
        let g = h.pad.gp
        let stick = h.side < 0 ? g?.leftThumbstickButton : g?.rightThumbstickButton
        if stick?.isPressed == true {
            h.pad.calibrate()
            if h.side > 0 { head.recenter() }
        }

        // Estimated position: an arm model driven by controller orientation.
        let shoulder = SIMD3<Float>(0.2 * h.side, 1.38, 0)
        let dir = h.pad.q.act(SIMD3<Float>(0, 0, -1))
        let p = shoulder + dir * 0.55
        h.node.simdPosition = p
        h.node.simdOrientation = h.pad.q
        var bend = SIMD3<Float>(h.side * 0.5, -1, 0.3)
        bend -= dir * simd_dot(bend, dir)
        if simd_length(bend) < 0.001 { bend = [h.side, 0, 0] }
        let elbow = shoulder + dir * 0.275 + simd_normalize(bend) * 0.12
        span(h.upper, shoulder, elbow)
        span(h.fore, elbow, p)

        let trigger = (h.side < 0 ? g?.leftTrigger.value : g?.rightTrigger.value) ?? 0
        let pointing = (h.side < 0 ? g?.leftShoulder.isPressed : g?.rightShoulder.isPressed) ?? false
        let index = h.side > 0 ? 0 : 3
        for (i, f) in h.fingers.enumerated() {
            var curl = max(trigger, h.held == nil ? 0.1 : 0.7)
            if pointing { curl = i == index ? 0 : 1 }
            if i == 4 { f.simdEulerAngles = [-curl * 0.5, h.side * (0.7 - curl * 0.5), 0] }
            else { f.simdEulerAngles.x = -curl * 1.5 }
        }

        let world = h.node.simdWorldPosition
        h.velocity = h.velocity * 0.6 + (world - h.last) / dt * 0.4
        h.last = world

        var zone: Int?
        if p.z > 0.08 && p.y > 1.2 { zone = 0 }
        else if p.y < 0.95 && p.z > -0.2 { zone = 1 }
        if zone != h.zone && zone != nil { AudioServicesPlaySystemSound(1104) }
        h.zone = zone

        let gripping = trigger > (h.wasGripping ? 0.3 : 0.6)
        if gripping != h.wasGripping { grip(h, gripping) }
        h.wasGripping = gripping

        if let item = h.held {
            item.simdWorldOrientation = h.node.simdWorldOrientation
            item.simdWorldPosition = world + item.simdWorldOrientation.act([0, -0.035, -0.04])
        }
    }

    private func grip(_ h: Hand, _ down: Bool) {
        if down {
            var item: SCNNode?
            if let z = h.zone, let stored = holsters[z] {
                holsters[z] = nil
                scene.rootNode.addChildNode(stored)
                item = stored
            } else {
                let at = h.node.simdWorldPosition
                item = items
                    .filter { $0.parent != nil && simd_distance($0.presentation.simdWorldPosition, at) < 0.25 }
                    .min { simd_distance($0.presentation.simdWorldPosition, at)
                         < simd_distance($1.presentation.simdWorldPosition, at) }
            }
            guard let found = item else { return }
            for other in hands where other.held === found { other.held = nil }   // hand-to-hand pass
            found.physicsBody?.type = .kinematic
            h.held = found
        } else if let item = h.held {
            h.held = nil
            if let z = h.zone, holsters[z] == nil {
                holsters[z] = item
                item.removeFromParentNode()
            } else if let b = item.physicsBody {
                b.type = .dynamic
                b.resetTransform()
                b.velocity = SCNVector3(h.velocity)
            }
        }
    }

    private func updatePeople(_ dt: Float) {
        let talking = hands[1].pad.gp?.buttonA.isPressed ?? false
        var spoke = false
        for i in people.indices {
            let n = people[i].node
            let toPlayer = body.simdPosition - n.simdPosition
            var d = people[i].target - n.simdPosition
            if simd_length(toPlayer) < 2.2 {
                d = toPlayer
                if talking && !wasTalking && !spoke {
                    let u = AVSpeechUtterance(string: people[i].line)
                    u.pitchMultiplier = people[i].pitch
                    speech.speak(u)
                    spoke = true
                }
            } else if simd_length(d) < 0.2 {
                people[i].target = randomSpot()
            } else {
                n.simdPosition += simd_normalize(d) * 0.6 * dt
            }
            n.simdEulerAngles.y = atan2(d.x, d.z)
        }
        wasTalking = talking
    }
}
