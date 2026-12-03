import AppKit
import InsetCore
import SwiftUI

/// A titled group of settings rows on a soft card.
struct SettingsSection<Content: View>: View {
    @Environment(\.tokens) private var t
    let title: String
    var footer: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(t.ui(11.5, .semibold))
                .foregroundStyle(t.textSecondary)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                content()
            }
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.fillSubtle))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.5))
            if let footer {
                Text(footer).font(t.caption).foregroundStyle(t.textTertiary).padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Label on the left, control on the right.
struct SettingRow<Control: View>: View {
    @Environment(\.tokens) private var t
    let label: String
    var help: String? = nil
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(t.ui(12.5)).foregroundStyle(t.text)
                if let help {
                    Text(help).font(t.caption).foregroundStyle(t.textTertiary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minHeight: 34)
    }
}

struct ToggleRow: View {
    let label: String
    var help: String? = nil
    @Binding var isOn: Bool
    var body: some View {
        SettingRow(label: label, help: help) {
            Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
    }
}

struct SliderRow: View {
    @Environment(\.tokens) private var t
    let label: String
    var help: String? = nil
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double? = nil
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }

    var body: some View {
        SettingRow(label: label, help: help) {
            HStack(spacing: 8) {
                Group {
                    if let step {
                        Slider(value: $value, in: range, step: step)
                    } else {
                        Slider(value: $value, in: range)
                    }
                }
                .controlSize(.small)
                .frame(width: 170)
                Text(format(value))
                    .font(t.ui(11).monospacedDigit())
                    .foregroundStyle(t.textSecondary)
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }
}

struct PickerRow<T: Hashable & Identifiable>: View {
    let label: String
    var help: String? = nil
    @Binding var selection: T
    let options: [T]
    let title: (T) -> String
    var segmented = false

    var body: some View {
        SettingRow(label: label, help: help) {
            Picker("", selection: $selection) {
                ForEach(options) { Text(title($0)).tag($0) }
            }
            .labelsHidden()
            .if(segmented) { $0.pickerStyle(.segmented) }
            .if(!segmented) { $0.pickerStyle(.menu) }
            .controlSize(.small)
            .fixedSize()
        }
    }
}

struct ColorRow: View {
    let label: String
    var help: String? = nil
    @Binding var color: RGBA
    var supportsOpacity = false

    var body: some View {
        SettingRow(label: label, help: help) {
            ColorPicker("", selection: Binding(
                get: { color.color },
                set: { newValue in color = NSColor(newValue).rgba }
            ), supportsOpacity: supportsOpacity)
            .labelsHidden()
        }
    }
}

struct NumberRow: View {
    @Environment(\.tokens) private var t
    let label: String
    var help: String? = nil
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double = 1
    var unit = ""

    var body: some View {
        SettingRow(label: label, help: help) {
            HStack(spacing: 6) {
                TextField("", value: Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) }),
                          format: .number.precision(.fractionLength(0...2)))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                Stepper("", value: $value, in: range, step: step).labelsHidden().controlSize(.small)
                if !unit.isEmpty { Text(unit).font(t.caption).foregroundStyle(t.textTertiary) }
            }
        }
    }
}

struct TextRow: View {
    let label: String
    var help: String? = nil
    var placeholder = ""
    @Binding var text: String
    var width: CGFloat = 220

    var body: some View {
        SettingRow(label: label, help: help) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: width)
        }
    }
}

struct RowDivider: View {
    @Environment(\.tokens) private var t
    var body: some View { Rectangle().fill(t.hairline).frame(height: 0.5).padding(.leading, 12) }
}

/// A back button that returns from an item's editor screen to its list.
struct EditorBackBar: View {
    @Environment(\.tokens) private var t
    let title: String
    let onBack: () -> Void

    var body: some View {
        Button(action: onBack) {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                Text(title).font(t.ui(13, .medium))
            }
            .foregroundStyle(t.accent)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Collapsible "Advanced" block inside a section.
struct AdvancedGroup<Content: View>: View {
    @Environment(\.tokens) private var t
    var title = "Advanced"
    @ViewBuilder var content: () -> Content
    @State private var open = false

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(t.gentle) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(title).font(t.ui(12))
                    Spacer()
                }
                .foregroundStyle(t.textSecondary)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                content()
                    .transition(.opacity)
            }
        }
    }
}

/// Page scaffold: title, reset button and scrolling content.
struct SettingsPage<Content: View>: View {
    @Environment(\.tokens) private var t
    @EnvironmentObject var settings: SettingsStore
    let category: InsetConfiguration.Category
    @ViewBuilder var content: () -> Content
    @State private var confirmReset = false

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(category.title).font(t.ui(20, .semibold)).foregroundStyle(t.text)
                    Spacer()
                    Button("Reset \(category.title)…") { confirmReset = true }
                        .controlSize(.small)
                }
                if let notice = settings.lastNotice {
                    NoticeBar(text: notice, onClose: { settings.lastNotice = nil })
                }
                content()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            // CI screenshots: INSET_DEMO_SCROLL=1 scrolls to the page's "demo-anchor".
            if ProcessInfo.processInfo.environment["INSET_DEMO_SCROLL"] != nil {
                runLater(0.6) { proxy.scrollTo("demo-anchor", anchor: .top) }
            }
        }
        }
        .confirmationDialog("Reset \(category.title) settings to their defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { settings.reset(category) }
        }
    }
}

/// Opacity helper for percentage displays.
func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
func secs(_ v: Double) -> String { String(format: "%.2fs", v) }
func pts(_ v: Double) -> String { "\(Int(v.rounded())) pt" }
func times(_ v: Double) -> String { String(format: "%.2f×", v) }
