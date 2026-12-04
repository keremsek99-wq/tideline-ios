import SwiftUI

struct ScanView: View {
    @EnvironmentObject private var store: ProfileStore
    let onBack: () -> Void
    let onDone: () -> Void

    @State private var role = ""
    @State private var week = ""
    @State private var scanning = false
    @State private var errorMessage: String?
    @State private var showAtlas = false
    @FocusState private var focus: Field?

    enum Field { case role, week }

    private var canScan: Bool {
        role.trimmingCharacters(in: .whitespaces).count >= 2 && week.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .foregroundStyle(Theme.bone)
                    .accessibilityLabel("Back")
                    Capsule().fill(Theme.line).frame(height: 3)
                        .overlay(alignment: .leading) { Capsule().fill(Theme.tide).frame(width: 60, height: 3) }
                    Text("1 / 2").font(Theme.mono(11)).foregroundStyle(Theme.faint)
                }
                .padding(.horizontal, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            (Text("What fills your ") + Text("week?").font(Theme.serif(36, italic: true)).foregroundColor(Theme.tide))
                                .font(Theme.serif(36))
                                .foregroundStyle(Theme.bone)
                                .accessibilityAddTraits(.isHeader)
                            Text("Talk or type. We split it into tasks and match each one to real occupational task data.")
                                .font(Theme.sans(14)).foregroundStyle(Theme.mist)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Kicker("Your role")
                            TextField("", text: $role, prompt: Text("e.g. Product Marketing Manager").foregroundColor(Theme.faint))
                                .textInputAutocapitalization(.words)
                                .submitLabel(.next)
                                .focused($focus, equals: .role)
                                .onSubmit { focus = .week }
                                .font(Theme.sans(16))
                                .padding(.horizontal, 14)
                                .frame(height: 48)
                                .background(field(focus == .role))
                                .accessibilityLabel("Your role")
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Kicker("A normal week")
                                Spacer()
                                Button("Use an example") {
                                    role = store.sample.role
                                    week = Self.exampleWeek
                                }
                                .font(Theme.mono(11))
                                .foregroundStyle(Theme.tide)
                            }
                            ZStack(alignment: .topLeading) {
                                if week.isEmpty {
                                    Text("What do you spend your hours on? Meetings, reports, calls, building things… Rough hours help.")
                                        .font(Theme.sans(14)).foregroundStyle(Theme.faint)
                                        .padding(.horizontal, 18).padding(.vertical, 14)
                                        .allowsHitTesting(false)
                                }
                                TextEditor(text: $week)
                                    .focused($focus, equals: .week)
                                    .font(Theme.sans(14))
                                    .scrollContentBackground(.hidden)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .accessibilityLabel("Describe a normal week")
                            }
                            .frame(height: 150)
                            .background(field(focus == .week))
                            Text("Dictation works here too. Your text is used only to build your island.")
                                .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                        }

                        if let errorMessage {
                            Text(errorMessage).font(Theme.sans(14)).foregroundStyle(Theme.shore)
                        }
                        if !AppConfig.backendConfigured {
                            Text("Demo build: the scanner isn't live yet, so you'll see a sample island.")
                                .font(Theme.mono(11)).foregroundStyle(Theme.signalSoft)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)

                Button {
                    Task { await run() }
                } label: {
                    HStack(spacing: 10) {
                        Text("Measure my waterline")
                        Image(systemName: "water.waves")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canScan || scanning)
                .opacity(canScan ? 1 : 0.45)
                .padding(.horizontal, 24)
                .padding(.bottom, 4)
                .accessibilityIdentifier("measure")

                Button("Or start from a typical week for your job") { showAtlas = true }
                    .font(Theme.sans(14, weight: .medium))
                    .foregroundStyle(Theme.tide)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .padding(.bottom, 8)
            }
            .abyssBackground()

            if scanning {
                ScanningOverlay().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: scanning)
        .sheet(isPresented: $showAtlas) {
            AtlasScreen {
                showAtlas = false
                onDone()
            }
        }
    }

    private func field(_ focused: Bool) -> some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Theme.trench)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(focused ? Theme.tide : Theme.line, lineWidth: 1))
    }

    private func run() async {
        focus = nil
        errorMessage = nil
        scanning = true
        defer { scanning = false }
        let cleanRole = role.trimmingCharacters(in: .whitespacesAndNewlines)
        if AppConfig.backendConfigured {
            do {
                let result = try await Backend.shared.scan(role: cleanRole, week: week)
                store.update(tide: result.tide)
                store.set(WorkProfile(role: result.role, socCode: result.socCode, tasks: result.tasks, scannedAt: .now))
                onDone()
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            var demo = store.sample
            demo.role = cleanRole.isEmpty ? demo.role : cleanRole
            demo.scannedAt = .now
            store.set(demo)
            onDone()
        }
    }

    static let exampleWeek = "I run launches for our B2B product. Mondays I pull the metrics report (about 5 h), then draft launch copy (6 h), update sales decks (3 h) and keep tabs on competitors (4 h). The rest: positioning work (6 h), pricing calls with finance (4 h), customer interviews (5 h) and a lot of exec alignment (7 h)."
}

/// A scanning beam sweeps over the steps while the backend works.
private struct ScanningOverlay: View {
    private let steps = [
        "Reading your week",
        "Matching 19,265 O*NET task statements",
        "Measuring each task against the frontier",
        "Raising the island",
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let current = Int(t / 0.85) % steps.count
            VStack(alignment: .leading, spacing: 14) {
                Kicker("Scanning", color: Theme.tide)
                ForEach(steps.indices, id: \.self) { i in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(i == current ? Theme.tide : Theme.lineStrong)
                            .frame(width: 7, height: 7)
                        Text(steps[i])
                            .font(Theme.sans(16, weight: i == current ? .semibold : .regular))
                            .foregroundStyle(i == current ? Theme.bone : Theme.muted)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22).fill(Theme.trench))
            .overlay(alignment: .top) {
                GeometryReader { geo in
                    let y = (sin(t * 2.2) + 1) / 2 * geo.size.height
                    Rectangle()
                        .fill(Theme.tide)
                        .frame(height: 2)
                        .shadow(color: Theme.tide.opacity(0.8), radius: 8)
                        .offset(y: y)
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.abyss.opacity(0.88).ignoresSafeArea())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Scanning your week")
    }
}
