import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var probe = Probe()
    @State private var didAuto = false

    private func bg(_ work: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async(execute: work)
    }

    var body: some View {
        VStack {
            HStack(spacing: 8) {
                Button("Run Audio EAC3 5.1 fuzz v29") {
                    bg { AudioProbe.run51Fuzz { line in DispatchQueue.main.async { probe.log(line) } } }
                }
                .padding(.bottom, 4)

                Button("Copy log") {
                    UIPasteboard.general.string = probe.logs.joined(separator: "\n")
                }
                .padding(.bottom, 4)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(probe.logs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .onAppear {
            if !didAuto {
                didAuto = true
                bg { AudioProbe.run51Fuzz { line in DispatchQueue.main.async { probe.log(line) } } }
            }
        }
    }
}



