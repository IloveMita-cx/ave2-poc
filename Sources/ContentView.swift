import SwiftUI

struct ContentView: View {
    @StateObject private var probe = Probe()

    var body: some View {
        VStack {
            Button("Run AVE2 probe") {
                probe.run()
            }
            .padding(.bottom, 4)

            Button("Run VideoToolbox probe") {
                VTProbe.run { line in probe.log(line) }
            }
            .padding(.bottom, 4)

            Button("Run VT temporal probe (v3)") {
                VTProbe.runTemporal { line in probe.log(line) }
            }
            .padding(.bottom, 4)

            Button("Run VT frameProps probe (v4)") {
                VTProbe.runFrameProps { line in probe.log(line) }
            }
            .padding(.bottom, 4)

            Button("Run VT edge probe (v5)") {
                VTProbe.runEdge { line in probe.log(line) }
            }
            .padding(.bottom, 8)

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
    }
}
