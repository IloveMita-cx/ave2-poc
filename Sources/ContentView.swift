import SwiftUI

struct ContentView: View {
    @StateObject private var probe = Probe()
    @State private var didAuto = false

    private func bg(_ work: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async(execute: work)
    }

    var body: some View {
        VStack {
            Button("Run AVE2 probe") {
                probe.run()
            }
            .padding(.bottom, 4)

            Button("Run VideoToolbox probe") {
                bg { VTProbe.run { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT temporal probe (v3)") {
                bg { VTProbe.runTemporal { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT frameProps probe (v4)") {
                bg { VTProbe.runFrameProps { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT edge probe (v5)") {
                bg { VTProbe.runEdge { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT edge probe v6") {
                bg { VTProbe.runEdge2 { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT layerIDs probe v9") {
                bg { VTProbe.runLayerIDs { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT changeN probe v8") {
                bg { VTProbe.runChangeN { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT temporal frame-prop probe v12") {
                bg { VTProbe.runLayerProp { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT layerID scan v13") {
                bg { VTProbe.runLayerIDScan { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT TemporalID probe v14") {
                bg { VTProbe.runTemporalID { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT SliceQP probe v15") {
                bg { VTProbe.runSliceQP { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT MVHEVC multi-layerIDs v16") {
                bg { VTProbe.runMVHEVCMulti { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT MVHEVC N=1 probe v17") {
                bg { VTProbe.runMVHEVCN1 { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT MVHEVC views v18") {
                bg { VTProbe.runMVHEVCViews { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run VT MultiImage v19") {
                bg { VTProbe.runMultiImage { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            Button("Run Audio MSADPCM cookie v20") {
                bg { AudioProbe.run { line in DispatchQueue.main.async { probe.log(line) } } }
            }
            .padding(.bottom, 4)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(probe.logs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .onAppear {
            if !didAuto {
                didAuto = true
                bg { AudioProbe.run { line in DispatchQueue.main.async { probe.log(line) } } }
            }
        }
    }
}
