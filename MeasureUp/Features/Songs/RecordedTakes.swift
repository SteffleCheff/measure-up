import SwiftUI
import UIKit

/// The saved takes and how the teacher judged them, for the developer inspector.
struct RecordedTakes: View {
    let recorder: TakeRecorder
    /// Nothing until the takes are read.
    @State private var saved: [TakeReport]?
    @State private var offers: [PassageOffer] = []
    /// The take that was newest when the inspector opened. It starts open.
    @State private var newest: Date?
    /// What the tester opened or closed since.
    @State private var expanded: [Date: Bool] = [:]
    @State private var copied: Date?
    @State private var asksToDelete = false

    private var reports: [TakeReport] { saved ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !offers.isEmpty {
                Text("Offers").font(.headline).foregroundStyle(Color.accent)
                    .accessibilityAddTraits(.isHeader)
                ForEach(offers.reversed(), id: \.offered) { offer in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(TakeReport.name(offer.place, in: recorder.score)) · \(offer.place.entry.name)").font(.subheadline.weight(.semibold))
                        Text(offer.history.joined(separator: "\n")).font(.footnote)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("teacher-offer")
                }
            }
            Text("Recorded takes").font(.headline).foregroundStyle(Color.accent)
                .accessibilityAddTraits(.isHeader)
            if saved == nil || recorder.isSaving {
                Text("Reading the takes…").font(.footnote).foregroundStyle(Color.textSecondary)
            } else if reports.isEmpty {
                Text("No recorded takes yet.").font(.footnote).foregroundStyle(Color.textSecondary)
            }
            ForEach(reports) { report in
                DisclosureGroup(isExpanded: Binding(get: { expanded[report.id] ?? (report.id == newest) },
                                                    set: { expanded[report.id] = $0 })) {
                    content(of: report)
                } label: {
                    Text(report.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.textPrimary)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .accessibilityIdentifier("teacher-take")
                }
            }
            if !reports.isEmpty {
                Button(role: .destructive) { asksToDelete = true } label: {
                    Text("Delete recorded takes").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .font(.subheadline)
                .accessibilityIdentifier("teacher-delete")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: recorder.saves) { await load() }
        .alert("Delete all recorded takes?", isPresented: $asksToDelete) {
            Button("Delete", role: .destructive) {
                recorder.deleteTakes()
                Task { await load() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func content(of report: TakeReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let beat = report.beat {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(beat, id: \.self) { Text($0).font(.footnote) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("teacher-beat")
            } else if report.passages.isEmpty {
                Text(report.notJudged ?? "No passage reached.").font(.footnote)
            }
            ForEach(report.passages) { passage in
                VStack(alignment: .leading, spacing: 3) {
                    Text(passage.title).font(.subheadline.weight(.semibold))
                    if let same = passage.sameAs { Text(same).font(.footnote) }
                    Text(passage.attempt.explanation).font(.footnote)
                    Text(passage.decision).font(.footnote)
                    Text(passage.recoveredLine).font(.footnote).foregroundStyle(Color.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            if let outstanding = report.outstanding {
                Text(outstanding).font(.footnote).fixedSize(horizontal: false, vertical: true)
            }
            Button {
                UIPasteboard.general.string = report.copyText
                copied = report.id
                AccessibilityNotification.Announcement("Copied").post()
            } label: {
                Label("Copy take", systemImage: "doc.on.doc").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .font(.subheadline)
            .accessibilityLabel("Copy take from \(report.take.date.formatted(date: .abbreviated, time: .standard))")
            .accessibilityIdentifier("teacher-copy")
            if copied == report.id {
                Text("Copied").font(.footnote).foregroundStyle(Color.textSecondary)
            }
        }
        .foregroundStyle(Color.textPrimary)
        .padding(.bottom, 6)
    }

    private func load() async {
        await recorder.settled()
        let file = recorder.takeFile, offers = recorder.offers()
        let read = await Task.detached { TakeReport.reports(for: file.judgedTakes(), offers: offers, score: file.score) }.value
        guard !Task.isCancelled else { return }
        self.offers = offers
        if saved == nil { newest = read.first?.id }
        saved = read
    }
}
