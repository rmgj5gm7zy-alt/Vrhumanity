import SwiftUI
import SceneKit

struct Eye: UIViewRepresentable {
    let scene: SCNScene
    let camera: SCNNode

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = scene
        v.pointOfView = camera
        v.rendersContinuously = true
        v.isPlaying = true
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) { v.pointOfView = camera }
}

struct ContentView: View {
    @StateObject private var game = Game()
    @State private var vr = false

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 2) {
                if vr {
                    eye(game.leftEye)
                    eye(game.rightEye)
                } else {
                    eye(game.mono)
                }
            }
            .ignoresSafeArea()

            HStack {
                Button(vr ? "Exit VR" : "VR split") { vr.toggle() }
                Button("Recenter view") { game.head.recenter() }
            }
            .buttonStyle(.borderedProminent)
            .padding()
        }
        .background(Color.black)
        .statusBar(hidden: true)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    }

    func eye(_ camera: SCNNode) -> some View {
        Eye(scene: game.scene, camera: camera)
            .overlay(alignment: .top) {
                Text(game.status).font(.caption).foregroundColor(.white).padding(40)
            }
    }
}
