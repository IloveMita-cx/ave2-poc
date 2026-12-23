import SwiftUI

struct ContentView: View {
    @StateObject private var probe = Probe()

    var body: some View {
        VStack {
            Button("Run AVE2 probe") {
                probe.run()
            }
            .padding()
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
