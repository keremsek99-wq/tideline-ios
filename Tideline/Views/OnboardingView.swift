import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var store: ProfileStore
    let onStart: () -> Void
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                WaveMark()
                Text("ABOVE WATER").font(Theme.mono(12, weight: .medium)).tracking(3.2).foregroundStyle(Theme.bone)
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)

            TerrainView(island: store.sampleIsland, level: 38, loop: true, showLabels: false)
                .padding(.top, 8)
                .accessibilityLabel("An island of work tasks with the water rising and falling around it.")

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Circle().fill(Theme.tide).frame(width: 6, height: 6)
                    Kicker("The intelligence tide · live", color: Theme.tide)
                }
                .rise(shown, delay: 0.1)

                (Text("The water\nis ") + Text("rising.").font(Theme.serif(52, italic: true)).foregroundColor(Theme.tide))
                    .font(Theme.serif(52))
                    .foregroundStyle(Theme.bone)
                    .accessibilityAddTraits(.isHeader)
                    .rise(shown, delay: 0.25)

                Text("Every few months, AI can finish longer work on its own. Above Water turns your week into an island and shows which tasks are already underwater, and where your high ground is.")
                    .font(Theme.sans(15))
                    .foregroundStyle(Theme.mist)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .rise(shown, delay: 0.4)
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)

            Spacer(minLength: 16)

            VStack(spacing: 12) {
                Button(action: onStart) {
                    HStack(spacing: 10) {
                        Text("Find my waterline")
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("start")

                Text("Free scan · about 90 seconds · no account")
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .rise(shown, delay: 0.55)
        }
        .abyssBackground()
        .onAppear { shown = true }
    }
}
