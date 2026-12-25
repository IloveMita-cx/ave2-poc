import SwiftUI

struct ContentView: View {
    @StateObject private var probe = Probe()
    @State private var didAuto = false

    private func bg(_ work: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async(execute: work)
    }

    var body: some View {
        VStack {
            Button("Run Audio MSADPCM cookie v21") {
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

