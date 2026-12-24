import SwiftUI
import UIKit
import WebKit

/// Shared pieces of the group chat screens: the hidden-but-mounted web view
/// host, the status pill and the avatar for people who are no longer in the
/// account store. The list, the editor and the thread all draw from here so
/// a status or a missing member never looks like two different things.

// MARK: - Web view host

/// Keeps the participants' web views in the hierarchy at real size, behind
/// the opaque UI. See the GroupChatsView header for why this exists and
/// why the container — never the web views — is what refuses touches.
///
/// Moved here unchanged from the first group chats screen (only the access
/// level changed: the list screen mounts it now, and the container type
/// has to be as visible as the representable that returns it). The rules
/// it enforces still hold wherever it is mounted: full size, not hidden,
/// no alpha or interaction flags touched on the web views themselves, so
/// each page comes back to its account screen exactly as it left it.
struct GroupWebViewHost: UIViewRepresentable {
    let webViews: [WKWebView]

    func makeUIView(context: Context) -> GroupWebViewContainer {
        GroupWebViewContainer()
    }

    func updateUIView(_ container: GroupWebViewContainer, context: Context) {
        container.setWebViews(webViews)
    }

    static func dismantleUIView(_ container: GroupWebViewContainer, coordinator: ()) {
        container.setWebViews([])
    }
}

final class GroupWebViewContainer: UIView {
    private var hosted: [WKWebView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backgroundColor = .systemGroupedBackground
    }

    required init?(coder: NSCoder) {
        fatalError("GroupWebViewContainer is created in code only")
    }

    func setWebViews(_ newValue: [WKWebView]) {
        guard hosted.count != newValue.count
                || !zip(hosted, newValue).allSatisfy({ pair in pair.0 === pair.1 }) else { return }
        for webView in hosted where !newValue.contains(where: { $0 === webView }) {
            if webView.superview === self { webView.removeFromSuperview() }
        }
        hosted = newValue
        for webView in hosted {
            webView.isHidden = false
            if webView.superview !== self { addSubview(webView) }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for webView in hosted where webView.frame != bounds {
            webView.frame = bounds
        }
    }
}

// MARK: - Status pill

/// One message status, same capsule everywhere. Color carries the meaning
/// at a glance: blue while something is actually happening, gray while it
/// is only waiting its turn, green done, orange needs the user (sign in
/// again, or it took too long), red failed, gray cancelled.
///
/// Queued is deliberately NOT blue. With only a few accounts running at
/// once, a queued member is doing nothing yet, and a screen of blue pills
/// would claim otherwise.
struct GroupStatusPill: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let status: GroupChatStatus

    var body: some View {
        Text(L(status.label))
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.13)))
            .fixedSize()
            .accessibilityLabel("\(L("Status")): \(L(status.label))")
    }

    private var color: Color {
        switch status {
        case .queued: return Color(uiColor: .systemGray)
        case .preparing, .sending, .waiting: return .blue
        case .done: return .green
        case .needsLogin, .timedOut: return .orange
        case .failed: return .red
        case .cancelled, .stopped: return .secondary
        }
    }
}

// MARK: - Snapshot avatar

/// Avatar for a sender we only have a snapshot of — the account was
/// deleted, or the group is an archived history entry whose members may
/// not exist any more. Same gradient and initial as `AccountAvatar`, minus
/// the sign-in dot: there is no live session to report on, and a gray dot
/// would pretend we checked.
struct SnapshotAvatar: View {
    let name: String
    let colorHex: String?
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: usableHex),
                            Color(hex: usableHex, brightness: 0.68)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Text(initial)
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// `Color(hex:)` turns anything it cannot parse into black, so a
    /// missing or malformed snapshot color falls back to system gray
    /// instead of a black hole in the feed.
    private var usableHex: String {
        guard let colorHex else { return "#8E8E93" }
        let cleaned = colorHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let isHex = cleaned.count == 6 && cleaned.allSatisfy { $0.isHexDigit }
        return isHex ? colorHex : "#8E8E93"
    }

    private var initial: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }
}

// MARK: - Mermaid lite + rich message text

/// Splits reply text into plain and ```mermaid segments. The diagram is
/// rendered natively (node boxes + labelled edges) — no web view, no
/// remote script — with the source one tap away (upstream mermaid-lite
/// behaviour, mobile form).
struct GroupRichText: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                if segment.isMermaid {
                    MermaidLiteView(source: segment.text)
                } else if !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(segment.text)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    private var segments: [(isMermaid: Bool, text: String)] {
        var result: [(Bool, String)] = []
        var rest = text[...]
        while let open = rest.range(of: "```mermaid") {
            let before = String(rest[..<open.lowerBound])
            if !before.isEmpty { result.append((false, before)) }
            let afterOpen = rest[open.upperBound...]
            if let close = afterOpen.range(of: "```") {
                result.append((true, String(afterOpen[..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)))
                rest = afterOpen[close.upperBound...]
            } else {
                result.append((true, String(afterOpen).trimmingCharacters(in: .whitespacesAndNewlines)))
                rest = rest[rest.endIndex...]
            }
        }
        if !rest.isEmpty { result.append((false, String(rest))) }
        return result.isEmpty ? [(false, text)] : result
    }
}

struct MermaidLiteView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let source: String
    @State private var showSource = false
    @State private var copied = false

    private var edges: [(from: String, label: String?, to: String)] {
        var labels: [String: String] = [:]
        var found: [(String, String?, String)] = []
        func clean(_ raw: String) -> String {
            let value = raw.trimmingCharacters(in: .whitespaces)
            // Node definition A[Label] / A(Label) / A{Label}
            if let open = value.firstIndex(where: { "([{".contains($0) }),
               let close = value.lastIndex(where: { ")]}".contains($0) }), open < close {
                let id = String(value[..<open]).trimmingCharacters(in: .whitespaces)
                let label = String(value[value.index(after: open)..<close])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                if !id.isEmpty, !label.isEmpty { labels[id] = label }
                return id.isEmpty ? label : id
            }
            return value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ;"))
        }
        for rawLine in source.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("%%") || line.hasPrefix("graph")
                || line.hasPrefix("flowchart") || line.hasPrefix("sequenceDiagram")
                || line.hasPrefix("classDiagram") || line.hasPrefix("stateDiagram") { continue }
            // A -->|label| B   /   A --> B   /   A -- label --> B
            var working = line
            var edgeLabel: String? = nil
            if let pipe = working.range(of: "-->|"), let pipeEnd = working.range(of: "|", range: pipe.upperBound..<working.endIndex) {
                edgeLabel = String(working[pipe.upperBound..<pipeEnd.lowerBound])
                working = String(working[..<pipe.lowerBound]) + "-->" + String(working[pipeEnd.upperBound...])
            }
            let parts = working.components(separatedBy: "-->")
            if parts.count == 2 {
                let from = clean(parts[0])
                let to = clean(parts[1])
                if !from.isEmpty, !to.isEmpty { found.append((from, edgeLabel, to)) }
            } else if parts.count == 1 {
                _ = clean(line)
            }
        }
        return found.map { (labels[$0.0] ?? $0.0, $0.1, labels[$0.2] ?? $0.2) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L("Diagram"), systemImage: "flowchart")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.accentColor)
                Spacer()
                Button(showSource ? L("Diagram") : L("Source")) { showSource.toggle() }
                    .font(.caption.weight(.semibold))
                Button {
                    UIPasteboard.general.string = source
                    copied = true
                } label: {
                    Label(copied ? L("Copied") : L("Copy"), systemImage: "doc.on.doc")
                        .font(.caption.weight(.semibold))
                }
            }
            if showSource || edges.isEmpty {
                Text(source)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(Array(edges.enumerated()), id: \.offset) { _, edge in
                    HStack(alignment: .center, spacing: 8) {
                        nodeBox(edge.from)
                        VStack(spacing: 1) {
                            if let label = edge.label, !label.isEmpty {
                                Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Image(systemName: "arrow.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                        }
                        nodeBox(edge.to)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor.opacity(0.18), lineWidth: 1))
    }

    private func nodeBox(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemGroupedBackground)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.1), lineWidth: 1))
    }
}
