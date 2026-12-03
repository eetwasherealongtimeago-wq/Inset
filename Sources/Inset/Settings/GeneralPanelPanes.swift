import AppKit
import InsetCore
import SwiftUI

struct GeneralPane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t

    var body: some View {
        let g = $settings.config.general
        SettingsPage(category: .general) {
            SettingsSection(title: "Startup", footer: "Restoring reopens your tabs and terminal sessions in their last folders. Programs that were running in a terminal can't continue after Inset quits.") {
                ToggleRow(label: "Launch at Login", help: Lifecycle.launchAtLoginStatus == "Off" || Lifecycle.launchAtLoginStatus == "On" ? nil : Lifecycle.launchAtLoginStatus,
                          isOn: g.launchAtLogin)
                RowDivider()
                ToggleRow(label: "Restore Previous Session", isOn: g.restoreSessions)
                RowDivider()
                PickerRow(label: "Open To", selection: g.startSection, options: StartSection.allCases, title: \.title)
            }
            SettingsSection(title: "Visibility", footer: "Inset stays reachable with its shortcut even with both icons hidden. If no shortcut is set, the menu bar icon comes back automatically.") {
                ToggleRow(label: "Menu Bar Icon", isOn: g.showMenuBarIcon)
                RowDivider()
                ToggleRow(label: "Dock Icon", isOn: g.showDockIcon)
                RowDivider()
                ToggleRow(label: "Keep Running in Background", help: "Closing windows never quits Inset.", isOn: g.runInBackground)
            }
            SettingsSection(title: "Quitting", footer: "Quit saves your session and ends terminal sessions normally. Force Quit ends Inset and its own shells immediately; other apps are not affected.") {
                ToggleRow(label: "Confirm Before Quitting", help: "When a terminal program or download is running.", isOn: g.confirmQuitWithActiveWork)
                RowDivider()
                SettingRow(label: "Quit Inset") {
                    HStack(spacing: 8) {
                        Button("Quit") { NSApp.terminate(nil) }.controlSize(.small)
                        Button("Force Quit") { (NSApp.delegate as? AppDelegate)?.forceQuit() }.controlSize(.small)
                    }
                }
            }
        }
    }
}

struct PanelPane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t

    var body: some View {
        let p = $settings.config.panel
        let toggle = settings.config.shortcuts.combo(for: .toggleInset)
        SettingsPage(category: .panel) {
            SettingsSection(title: "Activation") {
                SettingRow(label: "Show/Hide Shortcut", help: model.hotKeyProblem) {
                    HStack(spacing: 8) {
                        ShortcutRecorder(action: .toggleInset)
                        if toggle == nil { Text("Off").font(t.caption).foregroundStyle(t.textTertiary) }
                    }
                }
                RowDivider()
                ToggleRow(label: "Screen Edge Activation", help: "Rest the pointer against a screen edge to show Inset.",
                          isOn: p.edgeActivation.enabled)
                if settings.config.panel.edgeActivation.enabled {
                    RowDivider()
                    PickerRow(label: "Activation Edge", selection: p.edgeActivation.edge,
                              options: [.left, .right, .top, .bottom], title: \.title, segmented: true)
                    RowDivider()
                    SliderRow(label: "Hover Duration", value: p.edgeActivation.dwell, range: 0.05...1.5, format: secs)
                    AdvancedGroup {
                        SliderRow(label: "Activation Area", help: "Portion of the edge that reacts, centred.",
                                  value: p.edgeActivation.activationLength, range: 0.1...1, format: pct)
                        SliderRow(label: "Sensitivity", help: "Distance from the edge that counts.",
                                  value: p.edgeActivation.sensitivity, range: 0.5...12, format: pts)
                        PickerRow(label: "Target Display", selection: p.edgeActivation.display,
                                  options: DisplayTarget.allCases, title: \.title)
                        SliderRow(label: "Cooldown", help: "Ignore the edge for this long after hiding.",
                                  value: p.edgeActivation.cooldown, range: 0...3, format: secs)
                    }
                }
            }
            SettingsSection(title: "When Inset Loses Focus") {
                PickerRow(label: "Behavior", selection: p.unfocused, options: UnfocusedBehavior.allCases, title: \.title, segmented: true)
                if settings.config.panel.unfocused != .stayExpanded {
                    RowDivider()
                    SliderRow(label: "Delay", value: p.unfocusedDelay, range: 0...5, format: secs)
                }
                if settings.config.panel.unfocused == .dim {
                    RowDivider()
                    SliderRow(label: "Faded Opacity", value: p.dimOpacity, range: 0.15...0.95, format: pct)
                }
                RowDivider()
                ToggleRow(label: "Escape Hides Inset", isOn: p.escapeHides)
            }
            SettingsSection(title: "Position") {
                PickerRow(label: "Dock Edge", selection: p.dock, options: DockEdge.allCases, title: \.title, segmented: true)
                RowDivider()
                ToggleRow(label: "Always on Top", isOn: p.alwaysOnTop)
                RowDivider()
                ToggleRow(label: "Snap to Screen Edges", help: "Dropping a dragged panel against an edge docks it there.", isOn: p.snapToEdges)
                AdvancedGroup {
                    ToggleRow(label: "Show on All Spaces", isOn: p.allSpaces)
                    ToggleRow(label: "Show Over Full-Screen Apps", isOn: p.overFullScreen)
                    PickerRow(label: "Display", selection: p.display, options: [.pointer, .main], title: \.title)
                    SliderRow(label: "Margin", value: p.margin, range: 0...40, format: pts)
                }
            }
            SettingsSection(title: "Size", footer: "Drag the panel's edges to resize it; the size is remembered.") {
                SliderRow(label: "Width", value: p.width, range: 320...1400, format: pts)
                RowDivider()
                SliderRow(label: "Height", value: p.heightFraction, range: 0.3...1, format: pct)
                RowDivider()
                ToggleRow(label: "Separate Terminal Size", help: "Remember a different size while the terminal is shown.",
                          isOn: p.separateSectionSizes)
                AdvancedGroup {
                    SliderRow(label: "Top/Bottom Width", value: p.horizontalWidthFraction, range: 0.3...1, format: pct)
                    SliderRow(label: "Top/Bottom Height", value: p.horizontalHeight, range: 240...1000, format: pts)
                    NumberRow(label: "Minimum Width", value: p.minWidth, range: 280...1000, step: 10, unit: "pt")
                    NumberRow(label: "Minimum Height", value: p.minHeight, range: 240...1000, step: 10, unit: "pt")
                    NumberRow(label: "Maximum Width", help: "0 = screen width", value: p.maxWidth, range: 0...4000, step: 10, unit: "pt")
                    NumberRow(label: "Maximum Height", help: "0 = screen height", value: p.maxHeight, range: 0...3000, step: 10, unit: "pt")
                }
            }
            SettingsSection(title: "Collapsed Panel", footer: "Collapse with \(settings.config.shortcuts.combo(for: .collapsePanel)?.display ?? "the panel menu"). Click the indicator to expand; drag it to move it.") {
                PickerRow(label: "Style", selection: p.collapsed.style, options: CollapsedStyle.allCases, title: \.title, segmented: true)
                RowDivider()
                PickerRow(label: "Edge", selection: p.collapsed.edge, options: DockEdge.allCases, title: \.title)
                RowDivider()
                SliderRow(label: "Position Along Edge", value: p.collapsed.position, range: 0...1, format: pct)
                RowDivider()
                SliderRow(label: "Opacity", value: p.collapsed.opacity, range: 0.2...1, format: pct)
                AdvancedGroup {
                    SliderRow(label: "Length", value: p.collapsed.length, range: 32...240, format: pts)
                    SliderRow(label: "Thickness", value: p.collapsed.thickness, range: 6...24, format: pts)
                    ToggleRow(label: "Status Indicator", help: "A dot for new terminal output or active downloads.", isOn: p.collapsed.showStatus)
                    ToggleRow(label: "Expand on Hover", isOn: p.collapsed.expandOnHover)
                    SliderRow(label: "Hover Delay", value: p.collapsed.hoverDelay, range: 0...2, format: secs)
                }
            }
            SettingsSection(title: "Animation", footer: "macOS Reduce Motion is respected (Performance → Motion).") {
                ToggleRow(label: "Animations", isOn: p.animations)
                RowDivider()
                PickerRow(label: "Show and Hide", help: "How the panel appears. Expanding from the collapsed pill always grows out of it.",
                          selection: p.showAnimation, options: PanelAnimationStyle.allCases, title: \.title, segmented: true)
                RowDivider()
                SliderRow(label: "Duration", value: p.animationDuration, range: 0.1...0.8, format: secs)
            }
        }
    }
}
