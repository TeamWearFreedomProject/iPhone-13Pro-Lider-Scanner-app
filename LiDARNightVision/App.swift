import SwiftUI
import ARKit
import SceneKit
import AVFoundation
import Photos
import UIKit

@main
struct NightVisionApp: App {
    var body: some Scene { WindowGroup { ScannerView().preferredColorScheme(.dark) } }
}

@MainActor final class ScanState: ObservableObject {
    @Published var info = "LiDAR starting..."
    @Published var count = 0
    @Published var mode = 0 // 0 hybrid, 1 solid, 2 wireframe
    @Published var stride = 3
    @Published var maxDistance: Float = 5
    @Published var recording = false
    @Published var frozen = false
    @Published var shareURL: URL?
    weak var scanner: ScannerController?
}

struct ScannerView: View {
    @StateObject private var state = ScanState()
    @State private var showShare = false
    @State private var showSettings = false
    private let neon = Color(red: 0.16, green: 0.72, blue: 1.0)

    var body: some View {
        GeometryReader { screen in
            ZStack {
                Color.black.ignoresSafeArea()
                ScannerRepresentable(state: state)
                    .ignoresSafeArea()
                LinearGradient(colors: [.black.opacity(0.82), .clear, .black.opacity(0.25)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)

                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(neon)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("LiDAR NIGHT VISION")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .tracking(1)
                            Text(state.info)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.65))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button { showSettings.toggle() } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(12)
                                .background(.white.opacity(0.11), in: Circle())
                        }
                        .tint(.white)
                    }
                    .padding(.horizontal, 18).padding(.top, 12)

                    HStack(spacing: 9) {
                        Circle().fill(state.frozen ? .orange : neon).frame(width: 7, height: 7)
                        Text(state.frozen ? "FROZEN" : "LIVE MESH")
                        Spacer()
                        Text("\(state.count.formatted()) FACES")
                    }
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(neon)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(.black.opacity(0.7), in: Capsule())
                    .overlay(Capsule().stroke(neon.opacity(0.35)))
                    .padding(.horizontal, 18).padding(.top, 12)

                    Spacer(minLength: 12)

                    HStack {
                        Label("3D RECONSTRUCTION", systemImage: "cube.transparent")
                        Spacer()
                        Button(state.frozen ? "▶ Resume" : "⏸ Freeze") {
                            state.frozen.toggle()
                        }
                    }
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(neon)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 10)

                    VStack(spacing: 13) {
                        Picker("Visual Mode", selection: $state.mode) {
                            Text("HYBRID").tag(0)
                            Text("SOLID").tag(1)
                            Text("WIRES").tag(2)
                        }
                        .pickerStyle(.segmented)

                        HStack(spacing: 12) {
                            Image(systemName: "circle.grid.cross")
                            Text("POINT DENSITY")
                            Spacer()
                            Picker("Point Density", selection: $state.stride) {
                                Text("High").tag(2)
                                Text("Medium").tag(3)
                                Text("Low").tag(5)
                            }
                            .tint(neon)
                            .labelsHidden()
                        }
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))

                        HStack {
                            Image(systemName: "ruler")
                            Text("MAX DISTANCE")
                            Spacer()
                            Text(String(format: "%.1f m", state.maxDistance))
                                .foregroundStyle(neon)
                        }
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        Slider(value: $state.maxDistance, in: 1.5...8).tint(neon)

                        HStack(spacing: 10) {
                            action("PHOTO", "camera.fill") { state.scanner?.photo() }
                            action(state.recording ? "STOP" : "RECORD",
                                   state.recording ? "stop.circle.fill" : "record.circle",
                                   primary: true) {
                                if state.recording { state.scanner?.stopVideo() }
                                else { state.scanner?.startVideo() }
                            }
                            action("PLY", "cube.transparent.fill") { state.scanner?.savePLY() }
                        }
                    }
                    .padding(16)
                    .foregroundStyle(.white)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24).stroke(neon.opacity(0.30)))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                Form {
                    Section("Display") {
                        Picker("Rendering", selection: $state.mode) {
                            Text("Hybrid (faces + edges)").tag(0)
                            Text("Solid low-poly").tag(1)
                            Text("Wireframe only").tag(2)
                        }
                        Picker("Point density", selection: $state.stride) {
                            Text("High").tag(2)
                            Text("Medium").tag(3)
                            Text("Low").tag(5)
                        }
                        Slider(value: $state.maxDistance, in: 1.5...8)
                    }
                    Section("Capture") {
                        Text("Photos: Apple Photos")
                        Text("Video: MP4 shared when recording stops")
                        Text("Mesh: accumulated ARKit geometry as PLY")
                    }
                    Section("About") {
                        Text("LiDAR Night Vision — experimental build")
                        Text("LiDAR mesh visualizes measured distance, not temperature.")
                    }
                }
                .navigationTitle("Scanner Settings")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showSettings = false }
                    }
                }
            }.preferredColorScheme(.dark)
        }
        .onChange(of: state.shareURL) { showShare = $0 != nil }
        .sheet(isPresented: $showShare) {
            if let url = state.shareURL { ShareView(url: url) }
        }
    }

    private func action(_ title: String, _ symbol: String, primary: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 24))
                Text(title).font(.system(size: 10, weight: .bold, design: .monospaced))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 65)
            .background(primary ? neon.opacity(0.23) : Color.black.opacity(0.50),
                        in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15)
                     .stroke(primary ? neon : neon.opacity(0.30)))
        }
        .buttonStyle(.plain)
    }
}

struct ShareView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ScannerRepresentable: UIViewControllerRepresentable {
    let state: ScanState
    func makeUIViewController(context: Context) -> ScannerController {
        let vc = ScannerController()
        vc.state = state
        state.scanner = vc
        return vc
    }
    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

final class ScannerController: UIViewController, ARSessionDelegate {
    var state: ScanState!
    let sceneView = SCNView()
    let meshRoot = SCNNode()
    let cameraNode = SCNNode()
    let session = ARSession()
    private var meshAnchors: [UUID: ARMeshAnchor] = [:]
    private var meshNodes: [UUID: SCNNode] = [:]
    private var lastMode = -1
    private var lastDensity = -1
    private var lastMaxDistance: Float = -1
    private var lastRender = CACurrentMediaTime()
    private var cameraPosition = SIMD3<Float>(0,0,0)
    private var writer: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var videoURL: URL?
    private var videoClock: CADisplayLink?
    private var videoFrame = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        sceneView.frame = view.bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.backgroundColor = .black
        sceneView.autoenablesDefaultLighting = true
        sceneView.allowsCameraControl = false
        sceneView.isPlaying = true
        sceneView.scene = SCNScene()
        sceneView.scene?.rootNode.addChildNode(meshRoot)
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.02
        cameraNode.camera?.zFar = 30
        sceneView.scene?.rootNode.addChildNode(cameraNode)
        sceneView.pointOfView = cameraNode
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 420
        ambient.color = UIColor(red: 0.48, green: 0.70, blue: 1, alpha: 1)
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        sceneView.scene?.rootNode.addChildNode(ambientNode)
        view.addSubview(sceneView)
        session.delegate = self
        guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) else {
            state.info = "Scene reconstruction unsupported on this device"
            return
        }
        let config = ARWorldTrackingConfiguration()
        config.sceneReconstruction = ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
            ? .meshWithClassification : .mesh
        config.environmentTexturing = .none
        session.run(config, options: [.resetTracking, .removeExistingAnchors])
        state.info = "Walk around slowly to build 3D surfaces"
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        session.pause()
        if state.recording { stopVideo() }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.cameraNode.simdTransform = frame.camera.transform
            let t = frame.camera.transform.columns.3
            self.cameraPosition = SIMD3(t.x,t.y,t.z)
            if self.state.frozen { return }
            let now = CACurrentMediaTime()
            if now - self.lastRender > 0.6 &&
                (self.state.mode != self.lastMode ||
                 self.state.stride != self.lastDensity ||
                 abs(self.state.maxDistance-self.lastMaxDistance) > 0.01) {
                self.lastMode = self.state.mode
                self.lastDensity = self.state.stride
                self.lastMaxDistance = self.state.maxDistance
                self.rebuildAllMeshes()
                self.lastRender = now
            }
        }
    }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        accept(anchors)
    }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        accept(anchors)
    }
    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        let ids = anchors.compactMap { ($0 as? ARMeshAnchor)?.identifier }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            for id in ids {
                self.meshAnchors.removeValue(forKey: id)
                self.meshNodes.removeValue(forKey: id)?.removeFromParentNode()
            }
            self.updateCounts()
        }
    }
    private func accept(_ anchors: [ARAnchor]) {
        let mesh = anchors.compactMap { $0 as? ARMeshAnchor }
        guard !mesh.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.state.frozen else { return }
            for anchor in mesh {
                self.meshAnchors[anchor.identifier] = anchor
                self.buildMesh(anchor)
            }
            self.updateCounts()
        }
    }

    private func rebuildAllMeshes() {
        for anchor in meshAnchors.values { buildMesh(anchor) }
        updateCounts()
    }
    private func updateCounts() {
        let count = meshAnchors.values.reduce(0) { $0 + $1.geometry.faces.count }
        state.count = count
        state.info = "\(meshAnchors.count) mesh chunks • \(count) faces"
    }
    private func buildMesh(_ anchor: ARMeshAnchor) {
        let geometry = anchor.geometry
        let source = geometry.vertices
        guard source.count > 0, geometry.faces.count > 0 else { return }
        var vertices = [SIMD3<Float>]()
        vertices.reserveCapacity(source.count)
        for i in 0..<source.count {
            let address = source.buffer.contents()
                .advanced(by: source.offset + i * source.stride)
            var v = SIMD3<Float>(repeating: 0)
            memcpy(&v, address, 3 * MemoryLayout<Float>.size)
            vertices.append(v)
        }

        let faceInfo = geometry.faces
        let n = faceInfo.indexCountPerPrimitive
        guard n == 3 else { return }
        let faceBase = faceInfo.buffer.contents()
        func indexAt(_ i: Int) -> Int {
            let p = faceBase.advanced(by: i * faceInfo.bytesPerIndex)
            if faceInfo.bytesPerIndex == 2 {
                var val: UInt16 = 0
                memcpy(&val,p,2)
                return Int(val)
            } else {
                var val: UInt32 = 0
                memcpy(&val,p,4)
                return Int(val)
            }
        }

        let densityStep = state.stride == 2 ? 1 : state.stride == 3 ? 2 : 4
        var flatVertices = [SIMD3<Float>]()
        var flatNormals = [SIMD3<Float>]()
        var faceIndices = [UInt32]()
        var edgeIndices = [UInt32]()
        flatVertices.reserveCapacity(geometry.faces.count / densityStep * 3)
        flatNormals.reserveCapacity(geometry.faces.count / densityStep * 3)
        for fi in Swift.stride(from: 0, to: faceInfo.count, by: densityStep) {
            let a = indexAt(fi * 3), b = indexAt(fi * 3 + 1), c = indexAt(fi * 3 + 2)
            guard a < vertices.count, b < vertices.count, c < vertices.count else { continue }
            let pa=vertices[a], pb=vertices[b], pc=vertices[c]
            // Reject degenerate or unnaturally long triangles.
            let ab=simd_length(pb-pa), bc=simd_length(pc-pb), ca=simd_length(pa-pc)
            guard min(ab,bc,ca) > 0.0001 && max(ab,bc,ca) < 0.65 else { continue }
            let normal = simd_normalize(simd_cross(pb-pa,pc-pa))
            let base = UInt32(flatVertices.count)
            flatVertices.append(contentsOf: [pa,pb,pc])
            flatNormals.append(contentsOf: [normal,normal,normal])
            faceIndices.append(contentsOf: [base,base+1,base+2])
            edgeIndices.append(contentsOf: [base,base+1,base+1,base+2,base+2,base])
        }

        if flatVertices.isEmpty { return }
        let vertexData = flatVertices.withUnsafeBytes { Data($0) }
        let normalData = flatNormals.withUnsafeBytes { Data($0) }
        let vertexSource = SCNGeometrySource(
            data:vertexData, semantic:.vertex, vectorCount:flatVertices.count,
            usesFloatComponents:true, componentsPerVector:3, bytesPerComponent:4,
            dataOffset:0, dataStride:MemoryLayout<SIMD3<Float>>.stride)
        let normalSource = SCNGeometrySource(
            data:normalData, semantic:.normal, vectorCount:flatNormals.count,
            usesFloatComponents:true, componentsPerVector:3, bytesPerComponent:4,
            dataOffset:0, dataStride:MemoryLayout<SIMD3<Float>>.stride)
        let node = meshNodes[anchor.identifier] ?? SCNNode()
        node.simdTransform = anchor.transform
        node.childNodes.forEach { $0.removeFromParentNode() }
        let center = anchor.transform.columns.3
        let distance = simd_distance(SIMD3(center.x,center.y,center.z),cameraPosition)
        node.isHidden = distance > state.maxDistance + 2

        if state.mode != 2 {
            let faceElement = SCNGeometryElement(indices:faceIndices, primitiveType:.triangles)
            let solid = SCNGeometry(sources:[vertexSource,normalSource],elements:[faceElement])
            let material = SCNMaterial()
            material.lightingModel = .lambert
            material.diffuse.contents = UIColor(red:0.025,green:0.31,blue:0.72,alpha:1)
            material.specular.contents = UIColor(red:0.28,green:0.65,blue:1,alpha:1)
            material.emission.contents = UIColor(red:0.005,green:0.055,blue:0.17,alpha:1)
            material.isDoubleSided = true
            material.roughness.contents = 0.8
            solid.materials = [material]
            let surfaceNode = SCNNode(geometry:solid)
            node.addChildNode(surfaceNode)
        }
        if state.mode != 1 {
            let wireElement = SCNGeometryElement(indices:edgeIndices, primitiveType:.line)
            let wire = SCNGeometry(sources:[vertexSource],elements:[wireElement])
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = UIColor(red:0.23,green:0.82,blue:1,alpha:1)
            material.emission.contents = UIColor(red:0.12,green:0.53,blue:1,alpha:1)
            material.isDoubleSided = true
            material.readsFromDepthBuffer = state.mode == 0
            material.writesToDepthBuffer = false
            wire.materials = [material]
            let edgeNode = SCNNode(geometry:wire)
            // Slight scale prevents most surface/edge z-fighting.
            edgeNode.scale = SCNVector3(1.001,1.001,1.001)
            node.addChildNode(edgeNode)
        }
        if meshNodes[anchor.identifier] == nil {
            meshRoot.addChildNode(node)
            meshNodes[anchor.identifier] = node
        }
    }
    func photo() {
        let shot = sceneView.snapshot()
        UIImageWriteToSavedPhotosAlbum(shot, self, #selector(photoSaved(_:didFinishSavingWithError:contextInfo:)), nil)
    }
    @objc private func photoSaved(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeMutableRawPointer?) {
        state.info = error == nil ? "Photo saved" : "Photo error: \(error!.localizedDescription)"
    }
    func savePLY() {
        guard !meshAnchors.isEmpty else { state.info = "No mesh yet: move around slowly"; return }
        // Export world-space reconstructed mesh vertices as PLY point cloud.
        var output = [SIMD3<Float>]()
        for anchor in meshAnchors.values {
            let src=anchor.geometry.vertices
            for i in 0..<src.count {
                let ptr=src.buffer.contents().advanced(by:src.offset+i*src.stride)
                var v=SIMD3<Float>(repeating:0)
                memcpy(&v,ptr,3*MemoryLayout<Float>.size)
                let p=anchor.transform*SIMD4<Float>(v.x,v.y,v.z,1)
                output.append(SIMD3(p.x,p.y,p.z))
            }
        }
        var text="ply\nformat ascii 1.0\nelement vertex \(output.count)\nproperty float x\nproperty float y\nproperty float z\nend_header\n"
        for v in output { text += "\(v.x) \(v.y) \(v.z)\n" }
        let url=FileManager.default.temporaryDirectory
            .appendingPathComponent("LiDAR-Mesh-\(Int(Date().timeIntervalSince1970)).ply")
        do { try text.write(to:url,atomically:true,encoding:.utf8); state.shareURL=url }
        catch { state.info="PLY error: \(error.localizedDescription)" }
    }
    func startVideo() {
        guard !state.recording else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LiDAR-\(Int(Date().timeIntervalSince1970)).mp4")
        do {
            let w = 720, h = 1280
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: w, AVVideoHeightKey: h,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000]
            ])
            input.expectsMediaDataInRealTime = true
            let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                    kCVPixelBufferWidthKey as String: w,
                    kCVPixelBufferHeightKey as String: h,
                    kCVPixelBufferIOSurfacePropertiesKey as String: [:]
                ])
            guard writer.canAdd(input) else { state.info = "Cannot add video track"; return }
            writer.add(input)
            guard writer.startWriting() else { state.info = "Video start failed"; return }
            writer.startSession(atSourceTime: .zero)
            self.writer = writer
            writerInput = input
            adaptor = adapter
            videoURL = url
            videoFrame = 0
            videoStart = CACurrentMediaTime()
            state.recording = true
            videoClock = CADisplayLink(target: self, selector: #selector(recordTick))
            videoClock?.preferredFramesPerSecond = 10
            videoClock?.add(to: .main, forMode: .common)
        } catch { state.info = "Video error: \(error.localizedDescription)" }
    }
    @objc private func recordTick() {
        guard let input = writerInput, input.isReadyForMoreMediaData,
              let pool = adaptor?.pixelBufferPool else { return }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let pixel = buffer else { return }
        let image = sceneView.snapshot()
        CVPixelBufferLockBaseAddress(pixel, [])
        defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: 720, height: 1280,
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel),
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue),
              let cgImage = image.cgImage else { return }
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 720, height: 1280))
        let aspect = CGFloat(cgImage.width) / CGFloat(cgImage.height)
        let drawW = min(720.0, 1280.0 * aspect)
        let drawH = drawW / aspect
        ctx.draw(cgImage, in: CGRect(x: (720 - drawW)/2, y: (1280 - drawH)/2, width: drawW, height: drawH))
        adaptor?.append(pixel, withPresentationTime: CMTime(value: CMTimeValue(videoFrame), timescale: 10))
        videoFrame += 1
    }
    func stopVideo() {
        guard state.recording else { return }
        videoClock?.invalidate()
        videoClock = nil
        state.recording = false
        writerInput?.markAsFinished()
        let url = videoURL
        let currentWriter = writer
        writer = nil
        writerInput = nil
        adaptor = nil
        currentWriter?.finishWriting { [weak self] in
            guard let self = self, let url = url else { return }
            DispatchQueue.main.async {
                if currentWriter?.status == .completed { self.state.shareURL = url; self.state.info = "Video ready to share" }
                else { self.state.info = "Video export failed" }
            }
        }
    }
}