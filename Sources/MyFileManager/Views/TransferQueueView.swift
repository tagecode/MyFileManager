import SwiftUI
import MyFileManagerKit

struct TransferQueueView: View {
    @Bindable var center: TransferCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Transfer Queue")
                    .font(.headline)
                Spacer()
                if center.hasRetryableJobs {
                    Button("Retry Failed") { center.retryFailed() }
                        .accessibilityIdentifier("retryFailedTransfers")
                }
                if center.isPaused {
                    Button("Resume") { center.resume() }
                        .accessibilityIdentifier("resumeTransfers")
                } else {
                    Button("Pause") { center.pause() }
                        .accessibilityIdentifier("pauseTransfers")
                        .disabled(!center.isBusy)
                }
            }

            if center.jobs.isEmpty {
                ContentUnavailableView(
                    "No Transfers",
                    systemImage: "arrow.left.arrow.right",
                    description: Text("Copies started between panes appear here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(center.jobs) { job in
                            TransferJobRow(
                                job: job,
                                cancel: { center.cancel(job.id) },
                                retry: { center.retry(job.id) }
                            )
                            Divider()
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 560, height: 380)
    }
}

private struct TransferJobRow: View {
    let job: TransferJob
    let cancel: () -> Void
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(job.source.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if canRetry {
                    Button("Retry", action: retry)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("retryTransfer")
                        .accessibilityLabel("Retry")
                }
                if !isFinished {
                    Button("Cancel", action: cancel)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("cancelTransfer")
                        .accessibilityLabel("Cancel")
                }
            }
            ProgressView(value: job.progress.fraction)
                .progressViewStyle(.linear)
            HStack {
                Image(systemName: "arrow.right")
                    .font(.caption2)
                Text(job.destinationDirectory.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(detail)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }

    private var canRetry: Bool {
        switch job.state {
        case .failed, .cancelled: return true
        default: return false
        }
    }

    private var isFinished: Bool {
        switch job.state {
        case .completed, .cancelled: return true
        case .failed: return true
        case .queued, .running, .paused: return false
        }
    }

    private var status: String {
        switch job.state {
        case .queued: return String(localized: "Queued")
        case .running: return String(localized: "Copying…")
        case .paused: return String(localized: "Paused")
        case .completed: return String(localized: "Done")
        case .failed(let message): return message
        case .cancelled: return String(localized: "Cancelled")
        }
    }

    private var detail: String {
        let done = ByteCountFormatter.string(fromByteCount: job.progress.bytesCopied, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: job.progress.totalBytes, countStyle: .file)
        var parts = ["\(done) / \(total)"]
        if job.state == .running, job.progress.bytesPerSecond > 0 {
            parts.append(String(format: "%.1f MB/s", job.progress.bytesPerSecond / 1_000_000))
            if let remaining = job.progress.estimatedRemaining, remaining > 0, remaining < 86_400 {
                parts.append(String(localized: "~\(Int(remaining.rounded())) s left"))
            }
        }
        return parts.joined(separator: " · ")
    }
}
