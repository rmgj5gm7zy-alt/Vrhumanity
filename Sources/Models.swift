import UIKit
import SceneKit

private func limb(_ name: String, _ at: SIMD3<Float>, _ r: CGFloat, _ len: CGFloat,
                  _ c: UIColor, in p: SCNNode) -> SCNNode {
    let joint = SCNNode()
    joint.name = name
    joint.simdPosition = at
    p.addChildNode(joint)
    make(SCNCapsule(capRadius: r, height: len), c, [0, -Float(len) / 2, 0], in: joint)
    return joint
}

func makePerson(_ shirt: UIColor, _ hair: UIColor) -> SCNNode {
    let p = SCNNode()
    let pants = UIColor(red: 0.12, green: 0.14, blue: 0.22, alpha: 1)
    for (x, n) in [(Float(-0.11), "a"), (Float(0.11), "b")] {
        let leg = limb("leg" + n, [x, 0.92, 0], 0.085, 0.9, pants, in: p)
        make(SCNBox(width: 0.14, height: 0.08, length: 0.26, chamferRadius: 0.03), .black, [0, -0.88, 0.05], in: leg)
        let arm = limb("arm" + n, [x * 2.6, 1.45, 0], 0.055, 0.62, shirt, in: p)
        make(SCNSphere(radius: 0.05), skin, [0, -0.64, 0], in: arm)
        make(SCNSphere(radius: 0.022), .white, [x * 0.5, 1.72, 0.13], in: p)
        make(SCNSphere(radius: 0.011), .black, [x * 0.5, 1.72, 0.15], in: p)
    }
    make(SCNBox(width: 0.44, height: 0.6, length: 0.24, chamferRadius: 0.11), shirt, [0, 1.2, 0], in: p)
    make(SCNCylinder(radius: 0.05, height: 0.12), skin, [0, 1.53, 0], in: p)
    make(SCNSphere(radius: 0.145), skin, [0, 1.7, 0], in: p)
    make(SCNSphere(radius: 0.15), hair, [0, 1.75, -0.035], in: p)
    make(SCNSphere(radius: 0.022), skin, [0, 1.69, 0.145], in: p)
    make(SCNBox(width: 0.07, height: 0.012, length: 0.01, chamferRadius: 0.004), .brown, [0, 1.64, 0.14], in: p)
    p.simdScale = [0.93, 0.93, 0.93]
    return p
}

func swing(_ p: SCNNode, _ a: Float) {
    for (name, s) in [("lega", Float(1)), ("legb", Float(-1)), ("arma", Float(-1)), ("armb", Float(1))] {
        p.childNode(withName: name, recursively: false)?.simdEulerAngles.x = a * s
    }
}

private func facade(_ wall: UIColor, _ pane: UIColor) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: 128, height: 256)).image { c in
        wall.setFill()
        c.fill(CGRect(x: 0, y: 0, width: 128, height: 256))
        pane.setFill()
        for x in 0..<4 {
            for y in 0..<8 where (x * 3 + y) % 5 != 0 {
                c.fill(CGRect(x: 8 + x * 31, y: 10 + y * 31, width: 19, height: 20))
            }
        }
    }
}

func makeBuilding(_ h: Float, _ color: UIColor, at: SIMD3<Float>, in root: SCNNode) {
    let box = SCNBox(width: 3.4, height: CGFloat(h), length: 3, chamferRadius: 0.04)
    let n = make(box, color, at, in: root)
    box.firstMaterial?.diffuse.contents = facade(color, UIColor(red: 0.2, green: 0.3, blue: 0.45, alpha: 1))
    box.firstMaterial?.emission.contents = facade(.black, UIColor(red: 0.4, green: 0.3, blue: 0.1, alpha: 1))
    n.physicsBody = .static()
    make(SCNBox(width: 3.6, height: 0.2, length: 3.2, chamferRadius: 0.03), .darkGray, [0, h / 2, 0], in: n)
}

private func makeCar(_ color: UIColor, z: Float, from: Float, in root: SCNNode) -> SCNNode {
    let car = SCNNode()
    make(SCNBox(width: 1.8, height: 0.35, length: 0.85, chamferRadius: 0.15), color, [0, 0.38, 0], in: car)
    make(SCNBox(width: 0.95, height: 0.32, length: 0.78, chamferRadius: 0.14), .cyan, [-0.1, 0.68, 0], in: car)
    for x: Float in [-0.58, 0.58] {
        for side: Float in [-0.43, 0.43] {
            make(SCNCylinder(radius: 0.2, height: 0.12), .black, [x, 0.2, side], in: car).simdEulerAngles.x = .pi / 2
        }
    }
    car.simdPosition = [from, 0, z]
    root.addChildNode(car)
    car.runAction(.repeatForever(.sequence([
        .move(to: SCNVector3(18, 0, z), duration: TimeInterval((18 - from) / 3)),
        .move(to: SCNVector3(-18, 0, z), duration: 0),
        .move(to: SCNVector3(from, 0, z), duration: TimeInterval((from + 18) / 3))
    ])))
    return car
}

// Road, street lamps, trees and two moving cars.
func addScenery(in root: SCNNode) -> [SCNNode] {
    make(SCNBox(width: 36, height: 0.01, length: 2.4, chamferRadius: 0), .black, [0, 0.006, -11.3], in: root)
    for i in -8...8 {
        make(SCNBox(width: 0.9, height: 0.012, length: 0.08, chamferRadius: 0), .yellow, [Float(i) * 2, 0.01, -11.3], in: root)
    }
    for x: Float in [-12, -6, 6, 12] {
        make(SCNCylinder(radius: 0.05, height: 3), .darkGray, [x, 1.5, -10.1], in: root)
        let bulb = make(SCNSphere(radius: 0.16), .white, [x, 3.05, -10.1], in: root)
        bulb.geometry?.firstMaterial?.emission.contents = UIColor.orange
    }
    let trees: [SIMD2<Float>] = [[-9, -4], [9, -4], [-9, 3], [9, 3], [-3, 6], [3, 6]]
    for t in trees {
        make(SCNCylinder(radius: 0.14, height: 1.6), .brown, [t.x, 0.8, t.y], in: root)
        make(SCNSphere(radius: 0.75), .systemGreen, [t.x, 1.9, t.y], in: root)
        make(SCNSphere(radius: 0.5), .systemGreen, [t.x, 2.6, t.y], in: root)
    }
    return [makeCar(.systemRed, z: -10.8, from: -14, in: root),
            makeCar(.systemBlue, z: -11.8, from: 4, in: root)]
}
