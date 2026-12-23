import AppKit
import SwiftUI

struct PrivacyScanView: View {
    @ObservedObject var monitor: PrivacyMonitor
    @State private var filter: PrivacyFilter = .attention

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            actionBar

            if let report = monitor.report {
                summaryGrid(report)

                if !report.permissionsReadable {
                    fullDiskAccessNotice
                }

                filterPicker

                let attentionOnly = filter == .attention
                let visible = PrivacyCategory.allCases.filter {
                    !report.findings(in: $0, attentionOnly: attentionOnly).isEmpty
                }

                if visible.isEmpty {
                    PrivacyNotice(
                        icon: "checkmark.circle.fill", tint: .green,
                        title: "Nothing to review",
                        detail: "The scan found nothing that needs a look. Switch to All to see everything it checked."
                    )
                } else {
                    ForEach(visible) { category in
                        PrivacyGroup(
                            category: category,
                            findings: report.findings(in: category, attentionOnly: attentionOnly)
                        )
                    }
                }

                Text("The scan only reads, and nothing it finds leaves this Mac. It shows what has access and what changed; it cannot judge what an app does with that access.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if monitor.isScanning {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 32)
            }
        }
        .onAppear {
            if monitor.report == nil {
                monitor.scan()
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Privacy Scan")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Text(updatedText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if monitor.isScanning {
                ProgressView()
                    .controlSize(.small)
                    .padding(.trailing, 2)
            }

            Button {
                monitor.scan()
            } label: {
                Label("Scan Again", systemImage: "arrow.clockwise")
            }
            .disabled(monitor.isScanning)
            .help("Check permissions, background items, and AI tool settings again")
        }
    }

    private func summaryGrid(_ report: PrivacyReport) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
            PrivacySummaryCard(severity: .warning, count: report.count(.warning))
            PrivacySummaryCard(severity: .review, count: report.count(.review))
            PrivacySummaryCard(severity: .info, count: report.count(.info))
        }
    }

    private var fullDiskAccessNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.fill")
                .foregroundStyle(.orange)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text("App permissions are hidden from Disko")
                    .font(.system(size: 13, weight: .semibold))
                Text("macOS only shows which apps hold the camera, screen recording, and similar permissions to an app with Full Disk Access. Turn it on for Disko, then scan again. Everything else below was checked.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.08))
        )
    }

    private var filterPicker: some View {
        Picker("Finding Filter", selection: $filter) {
            ForEach(PrivacyFilter.allCases) { item in
                Label(item.rawValue, systemImage: item.icon)
                    .tag(item)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var updatedText: String {
        if monitor.isScanning { return "Scanning..." }
        guard let scannedAt = monitor.report?.scannedAt else { return "Not scanned yet" }
        return "Scanned \(scannedAt.formatted(date: .omitted, time: .standard))"
    }
}

private enum PrivacyFilter: String, CaseIterable, Identifiable {
    case attention = "To Review"
    case all = "All"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .attention: return "exclamationmark.circle"
        case .all:       return "square.grid.2x2"
        }
    }
}

private extension PrivacySeverity {
    var icon: String {
        switch self {
        case .info:    return "checkmark.circle.fill"
        case .review:  return "eye.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .info:    return .secondary
        case .review:  return .orange
        case .warning: return .red
        }
    }
}

private struct PrivacySummaryCard: View {
    let severity: PrivacySeverity
    let count: Int

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: severity.icon)
                .foregroundStyle(severity.tint)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(severity.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(count)")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }

            Spacer(minLength: 0)
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.separator.opacity(0.35), lineWidth: 1)
        )
    }
}

private struct PrivacyGroup: View {
    let category: PrivacyCategory
    let findings: [PrivacyFinding]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: category.symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(category.rawValue)
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(findings.count)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            VStack(spacing: 6) {
                ForEach(findings) { finding in
                    PrivacyFindingRow(finding: finding)
                }
            }
        }
    }
}

private struct PrivacyFindingRow: View {
    let finding: PrivacyFinding

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: finding.severity.icon)
                .foregroundStyle(finding.severity.tint)
                .frame(width: 22)
                .help(finding.severity.label)

            VStack(alignment: .leading, spacing: 2) {
                Text(finding.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(2)
                Text(finding.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 8)

            if let path = finding.path {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Show in Finder")
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.separator.opacity(0.35), lineWidth: 1)
        )
    }
}

private struct PrivacyNotice: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}
