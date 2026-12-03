import AppKit
import InsetCore
import SwiftUI
import UniformTypeIdentifiers

extension StepCategory {
    var color: Color {
        switch self {
        case .browser: return Color(red: 0.24, green: 0.6, blue: 0.88)
        case .terminal: return Color(red: 0.2, green: 0.74, blue: 0.58)
        case .inset: return Color(red: 0.94, green: 0.46, blue: 0.1)
        case .system: return Color(red: 0.55, green: 0.5, blue: 0.95)
        case .flow: return Color(red: 0.88, green: 0.64, blue: 0.18)
        }
    }
}

/// Settings → Actions: make your own shortcuts that do several things in a row.
struct ActionsPane: View {
    @EnvironmentObject var settings: SettingsStore
    @ObservedObject private var runner = WorkflowRunner.shared
    @Environment(\.tokens) private var t
    @State private var editing: UUID?
    @State private var message: String?

    private var workflows: [Workflow] { settings.config.actions.workflows }

    var body: some View {
        SettingsPage(category: .actions) {
            if let id = editing, let index = workflows.firstIndex(where: { $0.id == id }) {
                editorScreen(id: id, index: index).transition(.opacity)
            } else {
                listScreen.transition(.opacity)
            }
        }
        .onAppear {
            // CI screenshots: the "blocks" demo opens the first action's editor.
            if editing == nil, ProcessInfo.processInfo.environment["INSET_DEMO_SCROLL"] != nil {
                editing = workflows.first?.id
            }
        }
    }

    // MARK: Screens

    @ViewBuilder private var listScreen: some View {
        Text("An action is a list of steps that run one after another — open websites, run terminal commands, switch theme and more. Give it a shortcut, or run it from the command palette (⇧⌘P) or the menu bar.")
            .font(t.small).foregroundStyle(t.textSecondary).fixedSize(horizontal: false, vertical: true)

        SettingsSection(title: "Your Actions", footer: "Click an action to open its editor.") {
            if workflows.isEmpty {
                Text("No actions yet. Start from a template below.").font(t.small).foregroundStyle(t.textTertiary).padding(12)
            }
            ForEach(workflows) { w in
                ActionRow(workflow: w, running: runner.running?.id == w.id,
                          onOpen: { open(w.id) }, onRun: { runner.run(id: w.id) })
            }
            RowDivider()
            HStack(spacing: 8) {
                Menu {
                    ForEach(Workflow.templates, id: \.0) { item in
                        Button(item.0) { add(item.1) }
                    }
                } label: { Label("New Action", systemImage: "plus") }
                    .fixedSize()
                Button("Import…") { importActions() }
                Button("Export All…") { export(workflows) }.disabled(workflows.isEmpty)
                Spacer()
                if runner.running != nil {
                    Button("Stop Running") { runner.stop() }
                }
            }
            .controlSize(.small)
            .padding(10)
        }
        if let message { Text(message).font(t.caption).foregroundStyle(t.textTertiary) }
    }

    @ViewBuilder private func editorScreen(id: UUID, index: Int) -> some View {
        EditorBackBar(title: "All Actions") { goBack() }
        ActionEditor(workflow: workflowBinding(index), onDelete: {
            settings.config.actions.workflows.removeAll { $0.id == id }
            goBack()
        }, onExport: { export([workflows[index]]) })
        if let message { Text(message).font(t.caption).foregroundStyle(t.textTertiary) }
    }

    private func open(_ id: UUID) { withAnimation(t.gentle) { editing = id } }
    private func goBack() { withAnimation(t.gentle) { editing = nil } }

    private func workflowBinding(_ index: Int) -> Binding<Workflow> {
        Binding(
            get: { settings.config.actions.workflows.indices.contains(index) ? settings.config.actions.workflows[index] : Workflow() },
            set: { v in if settings.config.actions.workflows.indices.contains(index) { settings.config.actions.workflows[index] = v } }
        )
    }

    private func add(_ template: Workflow) {
        var w = template
        w.id = UUID()
        w.steps = w.steps.map(WorkflowTree.reidentified)
        settings.config.actions.workflows.append(w)
        open(w.id)
    }

    private func export(_ list: [Workflow]) {
        guard let data = try? ConfigCoder.encode(WorkflowBundle(workflows: list)) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = list.count == 1 ? "\(list[0].name).inset-actions.json" : "Inset Actions.json"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url)
            message = "Exported \(list.count) action\(list.count == 1 ? "" : "s")."
        }
    }

    private func importActions() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url),
              let bundle = try? JSONDecoder().decode(WorkflowBundle.self, from: data) else {
            message = "That file doesn't contain Inset actions."
            return
        }
        var added = 0
        for var w in bundle.workflows {
            w.id = UUID()
            w.needsReview = true      // shown and confirmed before its first run
            w.shortcut = nil          // never take over keys silently
            settings.config.actions.workflows.append(w)
            added += 1
        }
        message = "Imported \(added) action\(added == 1 ? "" : "s"). Each one asks you to confirm before it first runs; give them shortcuts here."
    }
}

private struct ActionRow: View {
    let workflow: Workflow
    let running: Bool
    let onOpen: () -> Void
    let onRun: () -> Void
    @Environment(\.tokens) private var t
    @State private var hovering = false

    private var subtitle: String {
        var parts = ["\(workflow.allSteps.count) step\(workflow.allSteps.count == 1 ? "" : "s")"]
        if workflow.runsQuietly { parts.append("background") }
        if workflow.needsReview { parts.append("imported") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: workflow.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(workflow.color.color))
            VStack(alignment: .leading, spacing: 1) {
                Text(workflow.name).font(t.ui(12.5, .medium)).foregroundStyle(t.text)
                Text(subtitle).font(t.caption).foregroundStyle(t.textTertiary)
            }
            Spacer()
            if let s = workflow.shortcut {
                Text(s.display).font(t.ui(11).monospacedDigit()).foregroundStyle(t.textSecondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(t.fillSubtle))
            }
            Button(action: onRun) {
                Image(systemName: running ? "hourglass" : "play.fill").font(.system(size: 10))
            }
            .buttonStyle(.borderless)
            .help("Run Now")
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(t.textTertiary)
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? t.fillHover : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { hovering = $0 }
        .padding(.horizontal, 6)
    }
}

/// Header settings plus the block list for one action.
private struct ActionEditor: View {
    @Binding var workflow: Workflow
    let onDelete: () -> Void
    let onExport: () -> Void
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t
    @State private var showPalette = false
    @State private var confirmDelete = false

    private static let symbols = ["bolt", "star", "sun.max", "moon", "terminal", "globe", "magnifyingglass", "doc.on.clipboard",
                                  "hammer", "wrench.and.screwdriver", "paintpalette", "photo", "folder", "app.badge",
                                  "play.circle", "music.note", "bookmark", "flag", "heart", "cloud", "cup.and.saucer", "briefcase"]

    var body: some View {
        let conflicts = settings.config.actions.conflicts(for: workflow, shortcuts: settings.config.shortcuts)
        SettingsSection(title: "Action") {
            TextRow(label: "Name", text: $workflow.name)
            RowDivider()
            SettingRow(label: "Icon") {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(Self.symbols, id: \.self) { s in
                            Button { workflow.symbol = s } label: { Label(s, systemImage: s) }
                        }
                    } label: { Image(systemName: workflow.symbol) }
                        .fixedSize()
                    ColorPicker("", selection: Binding(get: { workflow.color.color }, set: { workflow.color = NSColor($0).rgba }),
                                supportsOpacity: false).labelsHidden()
                }
            }
            RowDivider()
            SettingRow(label: "Shortcut", help: conflicts.isEmpty ? (HotKeyCenter.shared.workflowFailures.contains(workflow.id)
                        ? "macOS didn't accept this shortcut — another app may be using it." : nil)
                       : "Also used by \(conflicts.joined(separator: ", ")). This action takes priority inside Inset.") {
                HStack(spacing: 6) {
                    ComboRecorder(combo: $workflow.shortcut, global: workflow.global)
                    if workflow.shortcut != nil {
                        Button { workflow.shortcut = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless).help("Remove Shortcut")
                    }
                }
            }
            ToggleRow(label: "Shortcut Works in Any App", help: "Off: only while Inset is focused.", isOn: $workflow.global)
            RowDivider()
            ToggleRow(label: "Show in Command Palette", isOn: $workflow.showInPalette)
            ToggleRow(label: "Show in Menu Bar Menu", isOn: $workflow.showInMenuBar)
            RowDivider()
            ToggleRow(label: "Run in Background",
                      help: "Runs without opening or focusing the panel — commands run and tabs open quietly, leaving whatever you’re looking at untouched.",
                      isOn: Binding(get: { workflow.runsQuietly }, set: { workflow.quiet = $0 ? true : nil }))
            RowDivider()
            HStack(spacing: 8) {
                Button { WorkflowRunner.shared.run(workflow) } label: { Label("Run Now", systemImage: "play.fill") }
                Button("Duplicate") {
                    var copy = workflow
                    copy.id = UUID()
                    copy.name += " Copy"
                    copy.shortcut = nil
                    copy.steps = copy.steps.map(WorkflowTree.reidentified)
                    settings.config.actions.workflows.append(copy)
                }
                Button("Export…", action: onExport)
                Spacer()
                Button("Delete…", role: .destructive) { confirmDelete = true }
            }
            .controlSize(.small)
            .padding(10)
        }
        .confirmationDialog("Delete “\(workflow.name)”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive, action: onDelete)
        }

        Color.clear.frame(height: 0).id("demo-anchor")
        SettingsSection(title: "Steps", footer: "Steps run from top to bottom. Drag a step by its number to reorder it. In any text you can use "
                        + WorkflowTemplate.variables.map(\.0).joined(separator: " ")
                        + " — in commands they are quoted automatically.") {
            if workflow.steps.isEmpty {
                Text("No steps yet. Click Add Step to choose what happens first.")
                    .font(t.small).foregroundStyle(t.textTertiary).padding(12)
            }
            BlockList(steps: workflow.steps, root: $workflow.steps, numbered: true)
                .padding(8)
            HStack {
                Button { showPalette = true } label: { Label("Add Step", systemImage: "plus.circle.fill") }
                    .controlSize(.regular)
                    .popover(isPresented: $showPalette, arrowEdge: .bottom) {
                        BlockPalette { kind in
                            workflow.steps.append(WorkflowStep(kind: kind))
                            showPalette = false
                        }
                    }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }
}

/// Records a key combination into a binding (for user actions).
struct ComboRecorder: View {
    @Binding var combo: KeyCombo?
    var global: Bool
    @Environment(\.tokens) private var t
    @State private var recording = false
    @State private var monitor: Any?
    @State private var warning: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Button { recording ? stop() : start() } label: {
                Text(recording ? "Type shortcut…" : (combo?.display ?? "None"))
                    .font(t.ui(12, .medium))
                    .foregroundStyle(recording ? t.accent : (combo == nil ? t.textTertiary : t.text))
                    .frame(minWidth: 96).padding(.horizontal, 8).frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(recording ? t.accent.opacity(0.12) : t.fillSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(recording ? t.accent : t.hairline, lineWidth: recording ? 1.2 : 0.5))
            }
            .buttonStyle(.plain)
            if let warning {
                Text(warning).font(t.caption).foregroundStyle(t.danger).frame(maxWidth: 240, alignment: .trailing)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        warning = nil
        ShortcutRecorderState.isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let c = KeyCombo(event: event)
            if c.keyCode == KeyCode.escape && c.modifiers.isEmpty {
                stop()
            } else if (c.keyCode == KeyCode.delete || c.keyCode == KeyCode.forwardDelete) && c.modifiers.isEmpty {
                combo = nil
                stop()
            } else if c.modifiers.intersection([.command, .option, .control]).isEmpty && !KeyCode.functionKeys.contains(c.keyCode) {
                warning = "Use at least one of ⌘ ⌥ ⌃ so normal typing isn't affected."
            } else {
                combo = c
                warning = ShortcutSettings.warning(for: c, scope: global ? .global : .general)
                stop()
            }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        ShortcutRecorderState.isRecording = false
    }
}

// MARK: - Blocks

/// A vertical list of blocks (top level, or inside a Repeat / If block).
private struct BlockList: View {
    let steps: [WorkflowStep]
    @Binding var root: [WorkflowStep]
    var numbered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                BlockView(step: step, number: numbered ? i + 1 : nil, previousIsContainer: i > 0 && steps[i - 1].kind.isContainer,
                          root: $root)
                    .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
                        providers.first?.loadObject(ofClass: NSString.self) { obj, _ in
                            guard let s = obj as? String, let id = UUID(uuidString: s) else { return }
                            Task { @MainActor in WorkflowTree.move(id, before: step.id, in: &root) }
                        }
                        return true
                    }
            }
        }
    }
}

private struct BlockView: View {
    let step: WorkflowStep
    let number: Int?
    let previousIsContainer: Bool
    @Binding var root: [WorkflowStep]
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t
    @State private var addInside: Bool = false
    @State private var addOtherwise: Bool = false

    private var color: Color { step.kind.category.color }

    /// A binding to one field of this step, wherever it is in the tree.
    private func field<T>(_ kp: WritableKeyPath<WorkflowStep, T>) -> Binding<T> {
        let id = step.id
        let fallback = step[keyPath: kp]
        return Binding(
            get: { WorkflowTree.find(id, in: root)?[keyPath: kp] ?? fallback },
            set: { v in WorkflowTree.update(id, in: &root) { $0[keyPath: kp] = v } }
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle().fill(color).frame(width: 4)
            VStack(alignment: .leading, spacing: 8) {
                header
                fields
                if step.kind == .repeatSteps {
                    lane(title: "Do these steps:", children: step.children, otherwise: false)
                } else if step.kind == .ifCondition {
                    lane(title: "Then:", children: step.children, otherwise: false)
                    lane(title: "Otherwise:", children: step.otherwise, otherwise: true)
                }
            }
            .padding(10)
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(t.isDark ? 0.12 : 0.08)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(color.opacity(0.35), lineWidth: 0.75))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .opacity(step.enabled ? 1 : 0.5)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Group {
                if let number {
                    Text("\(number)").font(t.ui(11, .bold).monospacedDigit())
                } else {
                    Image(systemName: "line.3.horizontal").font(.system(size: 9))
                }
            }
            .foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background(Circle().fill(color))
            .onDrag { NSItemProvider(object: step.id.uuidString as NSString) }
            .help("Drag to reorder")
            Image(systemName: step.kind.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            Text(step.kind.title).font(t.ui(12.5, .semibold)).foregroundStyle(t.text)
            if !step.enabled { Text("Off").font(t.caption).foregroundStyle(t.textTertiary) }
            Spacer()
            Menu {
                Button(step.enabled ? "Turn Off" : "Turn On") { field(\.enabled).wrappedValue.toggle() }
                Button("Duplicate") { WorkflowTree.duplicate(step.id, in: &root) }
                Divider()
                Button("Move Up") { WorkflowTree.move(step.id, by: -1, in: &root) }
                Button("Move Down") { WorkflowTree.move(step.id, by: 1, in: &root) }
                if WorkflowTree.parentID(of: step.id, in: root) != nil {
                    Button("Move Out of Block") { WorkflowTree.moveOut(step.id, in: &root) }
                }
                if previousIsContainer {
                    Button("Put Inside Block Above") { WorkflowTree.moveIntoPrevious(step.id, in: &root) }
                }
                Divider()
                Button("Delete", role: .destructive) { WorkflowTree.remove(step.id, in: &root) }
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(t.textSecondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private func lane(title: String, children: [WorkflowStep], otherwise: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(t.ui(11, .medium)).foregroundStyle(t.textSecondary)
            HStack(alignment: .top, spacing: 8) {
                Rectangle().fill(color.opacity(0.5)).frame(width: 2)
                VStack(alignment: .leading, spacing: 6) {
                    BlockList(steps: children, root: $root)
                    Button {
                        if otherwise { addOtherwise = true } else { addInside = true }
                    } label: {
                        Label(children.isEmpty ? "Add a step here" : "Add step", systemImage: "plus").font(t.ui(11))
                    }
                    .buttonStyle(.borderless)
                    .popover(isPresented: otherwise ? $addOtherwise : $addInside, arrowEdge: .bottom) {
                        BlockPalette { kind in
                            let new = WorkflowStep(kind: kind)
                            WorkflowTree.update(step.id, in: &root) { s in
                                if otherwise { s.otherwise.append(new) } else { s.children.append(new) }
                            }
                            addInside = false
                            addOtherwise = false
                        }
                    }
                }
            }
        }
    }

    // MARK: Fields

    @ViewBuilder private var fields: some View {
        switch step.kind {
        case .openWebsite:
            labeled("Address") { textField("example.com or {clipboard}", field(\.text)) }
            labeled("Open in") { picker(field(\.option), OpenTarget.allCases.map { ($0.rawValue, $0.title) }) }
        case .searchWeb:
            labeled("Search for") { textField("words to search", field(\.text)) }
            labeled("Using") {
                picker(field(\.choice), [("", "Default engine")] + settings.config.browser.engines.map { ($0.id, $0.name) })
            }
            labeled("Open in") { picker(field(\.option), OpenTarget.allCases.map { ($0.rawValue, $0.title) }) }
        case .runCommand:
            labeled("Command") { textField("e.g. git pull", field(\.text), mono: true) }
            labeled("Run in") { picker(field(\.option), SessionTarget.allCases.map { ($0.rawValue, $0.title) }) }
            labeled("") {
                Toggle("Wait until it finishes before the next step", isOn: field(\.flag)).controlSize(.small)
            }
            if step.flag {
                labeled("Give up after") { number(field(\.number), unit: "seconds (0 = 10 minutes)", range: 0...86_400) }
            }
        case .typeText:
            labeled("Text") { textField("text to type", field(\.text), mono: true) }
            labeled("Into") { picker(field(\.option), SessionTarget.allCases.map { ($0.rawValue, $0.title) }) }
            labeled("") { Toggle("Press Return afterwards", isOn: field(\.flag)).controlSize(.small) }
        case .newTerminalSession:
            labeled("Folder") {
                HStack {
                    textField("optional, e.g. ~/Projects", field(\.text))
                    Button("Choose…") { chooseFile(directories: true) }.controlSize(.small)
                }
            }
        case .setAppearance:
            labeled("Appearance") { picker(field(\.option), AppearanceMode.allCases.map { ($0.rawValue, $0.title) }) }
        case .applyPreset:
            labeled("Preset") { picker(field(\.choice), [("", "Choose…")] + settings.config.appearance.allPresets.map { ($0.id, $0.name) }) }
        case .applyBackground:
            labeled("Background") {
                picker(field(\.choice), [("", "Theme background")] + settings.config.appearance.savedBackgrounds.map { ($0.id, $0.name) })
            }
        case .openApp:
            labeled("App") {
                HStack {
                    textField("e.g. Notes", field(\.text))
                    Button("Choose…") { chooseApp() }.controlSize(.small)
                }
            }
        case .openFile:
            labeled("File or folder") {
                HStack {
                    textField("~/Documents/notes.txt", field(\.text))
                    Button("Choose…") { chooseFile(directories: false) }.controlSize(.small)
                }
            }
        case .copyText:
            labeled("Text") { textField("text to copy", field(\.text)) }
        case .showMessage:
            labeled("Message") { textField("message", field(\.text)) }
        case .autoType:
            labeled("Text") { textField("text to type into the frontmost app", field(\.text)) }
            caption("Uses the speed and rhythm from Macros & Typing. Add a Wait step first if you need time to click somewhere.")
        case .playMacro:
            labeled("Macro") {
                picker(field(\.choice), [("", "Choose…")] + settings.config.macros.macros.map { ($0.id.uuidString, $0.name) })
            }
        case .wait:
            labeled("Wait for") { number(field(\.number), unit: "seconds", range: 0...3600) }
        case .askInput:
            labeled("Question") { textField("What should I search for?", field(\.text)) }
            caption("The answer is available as {input} in later steps.")
        case .repeatSteps:
            labeled("Times") { number(field(\.number), unit: "times (max 100)", range: 1...100) }
        case .ifCondition:
            labeled("When") {
                HStack {
                    picker(field(\.option), ConditionKind.allCases.map { ($0.rawValue, $0.title) })
                    Toggle("is NOT true", isOn: field(\.flag)).controlSize(.small)
                }
            }
            if step.condition.needsText {
                labeled("Text") { textField("leave empty for “anything”", field(\.text)) }
            }
        case .runAction:
            labeled("Action") {
                picker(field(\.choice), [("", "Choose…")] + settings.config.actions.workflows.map { ($0.id.uuidString, $0.name) })
            }
        default:
            caption(step.kind.help)
        }
    }

    private func labeled<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(label).font(t.ui(11.5)).foregroundStyle(t.textSecondary).frame(width: 92, alignment: .trailing)
            content()
        }
    }

    private func caption(_ s: String) -> some View {
        Text(s).font(t.caption).foregroundStyle(t.textTertiary).padding(.leading, 100)
    }

    private func textField(_ placeholder: String, _ binding: Binding<String>, mono: Bool = false) -> some View {
        TextField(placeholder, text: binding, axis: .vertical)
            .lineLimit(1...4)
            .textFieldStyle(.roundedBorder)
            .font(mono ? .system(size: 12, design: .monospaced) : t.ui(12))
            .controlSize(.small)
    }

    private func picker(_ binding: Binding<String>, _ options: [(String, String)]) -> some View {
        Picker("", selection: binding) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .controlSize(.small)
        .fixedSize()
    }

    private func number(_ binding: Binding<Double>, unit: String, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 6) {
            TextField("", value: Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = min(max($0, range.lowerBound), range.upperBound) }),
                      format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder).controlSize(.small).frame(width: 64).multilineTextAlignment(.trailing)
            Stepper("", value: binding, in: range).labelsHidden().controlSize(.small)
            Text(unit).font(t.caption).foregroundStyle(t.textTertiary)
        }
    }

    private func chooseFile(directories: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = !directories
        if panel.runModal() == .OK, let url = panel.url {
            field(\.text).wrappedValue = url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        if panel.runModal() == .OK, let url = panel.url {
            field(\.text).wrappedValue = url.deletingPathExtension().lastPathComponent
        }
    }
}

/// The block picker: every kind of step, grouped and colour-coded, with a one-line explanation.
private struct BlockPalette: View {
    let onPick: (StepKind) -> Void
    @Environment(\.tokens) private var t
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SearchBox(placeholder: "Find a step", text: $query)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(StepCategory.allCases) { cat in
                        let kinds = StepKind.kinds(in: cat).filter {
                            query.isEmpty || $0.title.lowercased().contains(query.lowercased()) || $0.help.lowercased().contains(query.lowercased())
                        }
                        if !kinds.isEmpty {
                            Text(cat.title.uppercased()).font(t.ui(10, .semibold)).foregroundStyle(cat.color)
                            ForEach(kinds) { kind in
                                Button { onPick(kind) } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: kind.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                                            .frame(width: 26, height: 26)
                                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(cat.color))
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(kind.title).font(t.ui(12.5, .medium)).foregroundStyle(t.text)
                                            Text(kind.help).font(t.caption).foregroundStyle(t.textTertiary).lineLimit(2)
                                        }
                                        Spacer()
                                    }
                                    .padding(4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 380, height: 440)
    }
}
