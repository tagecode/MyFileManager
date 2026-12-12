import AppKit
import SwiftUI

/// Toolbar breadcrumb with a double-click / ⌘⇧G editor. Folder names come from
/// `URL.pathComponents`, so spaces, CJK and emoji are never re-split by hand.
struct PathBarView: View {
    @Bindable var model: AppModel
    @State private var editing = false
    @State private var draft = ""
    @State private var focusToken = 0
    @State private var tabCandidates: [String] = []
    @State private var tabIndex = 0
    @State private var applyingCompletion = false
    @State private var copied = false

    var body: some View {
        Group {
            if editing {
                editor
            } else {
                breadcrumb
            }
        }
        .onChange(of: model.pathBarFocusToken) { _, _ in
            beginEditing()
        }
        .onChange(of: draft) { _, _ in
            guard !applyingCompletion else { return }
            tabCandidates = []
            tabIndex = 0
        }
        .onChange(of: model.currentURL) { _, _ in
            if editing { cancel() }
        }
    }

    private var editor: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            PathTextField(
                text: $draft,
                focusToken: focusToken,
                onSubmit: submit,
                onCancel: cancel,
                onComplete: complete
            )
            .frame(maxWidth: .infinity, minHeight: 20)
            Text("Tab completes · Return goes")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize()
        }
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(.tint, lineWidth: 1)
        )
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var breadcrumb: some View {
        HStack(spacing: 1) {
            ForEach(crumbs) { crumb in
                switch crumb {
                case .segment(let segment):
                    Button {
                        model.go(to: segment.url)
                    } label: {
                        Text(segment.title)
                            .lineLimit(1)
                            .font(.system(size: 12))
                            .foregroundStyle(segment.url == model.currentURL ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(segment.url.path)
                    .contextMenu {
                        Button("Open in New Tab") { model.openInNewTab(segment.url) }
                        Button("Copy Path") { copy(segment.url.path) }
                    }
                case .ellipsis(let hidden):
                    Menu {
                        ForEach(hidden, id: \.url) { segment in
                            Button(segment.title) { model.go(to: segment.url) }
                        }
                    } label: {
                        Text("…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(model.currentURL.path)
                }
                if crumb.id != crumbs.last?.id {
                    Image(systemName: "chevron.compact.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            Button {
                copy(model.currentURL.path)
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(copied ? Color.green : .secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(copied ? String(localized: "Copied") : String(localized: "Copy Path"))
        }
        .padding(.horizontal, 8)
        .frame(minWidth: 220, maxWidth: .infinity, minHeight: 24, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { beginEditing() }
        .simultaneousGesture(TapGesture(count: 2).onEnded { beginEditing() })
        .help(model.currentURL.path)
    }

    private var crumbs: [Crumb] {
        var segments: [PathSegment] = []
        let components = model.currentURL.pathComponents
        var running = URL(fileURLWithPath: "/")
        for component in components {
            if component == "/" {
                segments.append(PathSegment(title: String(localized: "Macintosh HD"), url: running))
            } else {
                running.appendPathComponent(component)
                segments.append(PathSegment(title: component, url: running))
            }
        }
        guard segments.count > 5 else { return segments.map(Crumb.segment) }
        let hidden = Array(segments[2..<(segments.count - 2)])
        return [.segment(segments[0]), .segment(segments[1]), .ellipsis(hidden),
                .segment(segments[segments.count - 2]), .segment(segments[segments.count - 1])]
    }

    private func beginEditing() {
        draft = model.currentURL.path
        tabCandidates = []
        tabIndex = 0
        editing = true
        focusToken += 1
    }

    private func submit() {
        if model.navigate(toPath: draft) {
            editing = false
        }
    }

    private func cancel() {
        editing = false
        draft = model.currentURL.path
    }

    private func complete() {
        if tabCandidates.isEmpty {
            tabCandidates = model.completePath(draft)
            tabIndex = 0
        }
        guard !tabCandidates.isEmpty else { return }
        let candidate = tabCandidates[tabIndex % tabCandidates.count]
        tabIndex += 1
        applyingCompletion = true
        draft = candidate
        applyingCompletion = false
    }

    private func copy(_ path: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(path, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
    }
}

private struct PathSegment: Hashable {
    let title: String
    let url: URL
}

private enum Crumb: Identifiable {
    case segment(PathSegment)
    case ellipsis([PathSegment])

    var id: String {
        switch self {
        case .segment(let segment): "s:\(segment.url.path)"
        case .ellipsis(let hidden): "e:\(hidden.first?.url.path ?? "")"
        }
    }
}

private struct PathTextField: NSViewRepresentable {
    @Binding var text: String
    let focusToken: Int
    let onSubmit: () -> Void
    let onCancel: () -> Void
    let onComplete: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.delegate = context.coordinator
        field.placeholderString = String(localized: "Enter a path")
        field.font = .systemFont(ofSize: 12)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .labelColor
        field.lineBreakMode = .byTruncatingMiddle
        field.usesSingleLineMode = true
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async {
                field.window?.makeFirstResponder(field)
                field.selectText(nil)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PathTextField
        var lastFocusToken = -1

        init(parent: PathTextField) { self.parent = parent }

        func controlTextDidBeginEditing(_ notification: Notification) {
            guard let editor = (notification.object as? NSTextField)?.currentEditor() as? NSTextView else { return }
            editor.isContinuousSpellCheckingEnabled = false
            editor.isGrammarCheckingEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isAutomaticTextCompletionEnabled = false
            editor.selectedTextAttributes = [
                .backgroundColor: NSColor.selectedTextBackgroundColor,
                .foregroundColor: NSColor.selectedTextColor,
            ]
        }

        func controlTextDidChange(_ notification: Notification) {
            parent.text = (notification.object as? NSTextField)?.stringValue ?? ""
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertTab(_:)):
                parent.onComplete()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit()
                return true
            default:
                return false
            }
        }
    }
}
