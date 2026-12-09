import AppKit
import EmberCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var state: EmberState

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeStyle = .short
        return df
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection

            Divider()

            presetsSection

            solarScheduleSection

            Divider()

            manualControlsSection

            Divider()

            footerSection
        }
        .padding(16)
        .frame(width: 296)
    }

    private var headerSection: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: state.isEnabled ? "flame.fill" : "flame")
                    .font(.title3)
                    .foregroundStyle(state.isEnabled ? accentColor : .secondary)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Ember")
                        .font(.headline)
                    Text(statusSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Toggle("", isOn: $state.isEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Presets")
                .font(.caption)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(DisplayPreset.allCases) { preset in
                    presetButton(preset)
                }
            }
        }
    }

    private func presetButton(_ preset: DisplayPreset) -> some View {
        let isSelected = state.isEnabled && state.selectedPreset == preset
        let tint: Color = preset == .pureRed ? .red : .orange

        return Button {
            state.selectPreset(preset)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: preset.symbolName)
                    .font(.subheadline)
                    .foregroundStyle(isSelected ? tint : .secondary)
                    .frame(width: 16)

                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(preset.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? tint.opacity(0.18) : Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? tint.opacity(0.6) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var solarScheduleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Solar Schedule", systemImage: "sun.horizon")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Toggle("", isOn: $state.autoSchedule)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
            }

            HStack(spacing: 10) {
                Label(Self.timeFormatter.string(from: state.solarTimes.sunrise), systemImage: "sunrise")
                Label(Self.timeFormatter.string(from: state.solarTimes.sunset), systemImage: "sunset")
                Spacer()
                Button {
                    state.refreshLocation()
                } label: {
                    Image(systemName: state.usingExactLocation ? "location.fill" : "location")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(state.usingExactLocation ? "Using your location (click to refresh)" : "Using timezone estimate (click to use location)")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            if state.autoSchedule && state.isEnabled {
                Text("Next: \(state.nextTransition.preset.title) at \(Self.timeFormatter.string(from: state.nextTransition.date))")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private var manualControlsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Color Temperature")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(state.pureRed ? "Pure Red" : "\(Int(state.kelvin.rounded()))K")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(state.pureRed ? .red : .primary)
                }

                Slider(
                    value: Binding(
                        get: { state.kelvin },
                        set: { state.updateManualKelvin($0) }
                    ),
                    in: ColorTemperature.minKelvin...ColorTemperature.maxKelvin,
                    step: 50
                )
                .tint(.orange)
                .opacity(state.pureRed ? 0.45 : 1.0)
            }

            HStack {
                Label("Pure Red Mode", systemImage: "flame.fill")
                    .font(.subheadline)
                    .foregroundStyle(state.pureRed ? .red : .primary)
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { state.pureRed },
                        set: { state.updateManualPureRed($0) }
                    )
                )
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .tint(.red)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Zero-PWM Brightness")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int((state.brightness * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                }

                Slider(
                    value: Binding(
                        get: { state.brightness },
                        set: { state.updateManualBrightness($0) }
                    ),
                    in: ColorTemperature.minBrightness...ColorTemperature.maxBrightness,
                    step: 0.01
                )
                .tint(state.pureRed ? .red : .orange)
            }
        }
        .opacity(state.isEnabled ? 1.0 : 0.5)
    }

    private var footerSection: some View {
        HStack {
            Toggle(
                "Launch at Login",
                isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.launchAtLogin = $0 }
                )
            )
            .toggleStyle(.checkbox)
            .font(.caption)

            Spacer()

            Button("Quit") {
                state.shutdown()
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var accentColor: Color {
        state.pureRed ? .red : .orange
    }

    private var statusSubtitle: String {
        guard state.isEnabled else { return "Off — Native display" }
        let mode = state.pureRed ? "Pure Red" : "\(Int(state.kelvin.rounded()))K"
        let pct = Int((state.brightness * 100).rounded())
        return "\(mode) • \(pct)% brightness"
    }
}
