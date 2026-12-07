import ScreenLightCore
import SwiftUI

/// Recognition results over the frozen frame (D-18). Text is editable before copying or sharing
/// and identifiers are never autocorrected; codes show their exact payload, and links open only
/// after an explicit confirmation that shows where they lead (ACCEPTANCE R03, R08, R09).
struct RecognitionPanel: View {
    @ObservedObject var tools: ToolController
    let media: MediaStore?
    @Environment(\.safePalette) private var palette
    @State private var editedText = ""
    @State private var pendingLink: URL?

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45).ignoresSafeArea()
                .onTapGesture { if !tools.recognition.isBusy { tools.dismissRecognition() } }
                .accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }
                    .padding(18)
            }
            .bounceOnlyWhenScrollable()
            .scrollIndicators(.hidden)
            .frame(maxWidth: 520, maxHeight: 600)
            .fixedSize(horizontal: false, vertical: true)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(palette.panel)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color(palette.panelBorder), lineWidth: 1))
            .padding(.horizontal, 10).padding(.bottom, 8)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { tools.dismissRecognition() }

            if let url = pendingLink { linkConfirmation(url) }
        }
        .foregroundStyle(Color(palette.text))
        .buttonStyle(.plain)
        .onAppear(perform: syncText)
        .onChange(of: tools.recognition) { _ in syncText() }
    }

    private func syncText() {
        if case let .text(result) = tools.recognition { editedText = result.text }
    }

    @ViewBuilder private var content: some View {
        switch tools.recognition {
        case .idle:
            EmptyView()
        case let .preparing(kind), let .running(kind):
            header(kind == .text ? "Reading text…" : "Looking for codes…")
            Text("Processed on this device only.").font(.caption).foregroundStyle(Color(palette.secondaryText))
            SafeButton(title: "Cancel", systemImage: "xmark", identifier: "recognition.cancel") { tools.dismissRecognition() }
        case let .failed(kind, message):
            header(kind == .text ? "No text read" : "No code read")
            Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("recognition.failure")
            retryButtons(kind)
        case let .text(result):
            textResult(result)
        case let .codes(codes):
            codesResult(codes)
        }
    }

    private func header(_ title: String) -> some View {
        HStack {
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { tools.dismissRecognition() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("recognition.close")
        }
    }

    private func retryButtons(_ kind: RecognitionKind) -> some View {
        HStack(spacing: 8) {
            SafeButton(title: "Try again", systemImage: "arrow.clockwise", identifier: "recognition.retry") {
                tools.dismissRecognition()
                tools.recognize(kind)
            }
            SafeButton(title: "New frame", systemImage: "camera", identifier: "recognition.newFrame") {
                tools.dismissRecognition()
                tools.returnToLive()
            }
        }
    }

    // MARK: Text

    @ViewBuilder private func textResult(_ result: TextRecognitionResult) -> some View {
        header("Recognised text")
        TextEditor(text: $editedText)
            .font(.body.monospaced())
            .scrollContentBackground(.hidden)
            .padding(8)
            .frame(minHeight: 120, maxHeight: 240)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(palette.controlTrack)))
            .accessibilityLabel("Recognised text, editable")
            .accessibilityIdentifier("recognition.text")
        if !result.identifierLines.isEmpty {
            Text("Numbers and codes are shown exactly as read. Check easily confused characters: 0/O, 1/I/l, 5/S, 8/B, 2/Z.")
                .font(.caption).foregroundStyle(Color(palette.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
        }
        if !result.uncertainLines.isEmpty {
            Text("Low confidence").font(.caption.weight(.semibold)).foregroundStyle(Color(palette.secondaryText))
            ForEach(Array(result.uncertainLines.enumerated()), id: \.offset) { _, line in
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.text).font(.callout.monospaced())
                    if !line.alternatives.isEmpty {
                        HStack(spacing: 6) {
                            Text("Could also be:").font(.caption)
                            ForEach(line.alternatives, id: \.self) { alt in
                                Button(alt) { replace(line.text, with: alt) }
                                    .font(.caption.monospaced())
                                    .padding(.horizontal, 8).frame(minHeight: 32)
                                    .background(Capsule().fill(Color(palette.controlTrack)))
                                    .accessibilityHint("Replaces the line in the text")
                            }
                        }
                    }
                }
            }
        }
        HStack(spacing: 8) {
            SafeButton(title: "Copy", systemImage: "doc.on.doc", prominent: true, identifier: "recognition.copy") {
                SystemActions.copy(editedText)
                tools.show("Text copied.")
            }
            SafeButton(title: "Share", systemImage: "square.and.arrow.up", identifier: "recognition.share") {
                SystemActions.share([editedText])
            }
        }
        retryButtons(.text)
    }

    private func replace(_ original: String, with alt: String) {
        if let range = editedText.range(of: original) { editedText.replaceSubrange(range, with: alt) }
    }

    // MARK: Codes

    @ViewBuilder private func codesResult(_ codes: [DecodedCode]) -> some View {
        header(codes.count == 1 ? "Code found" : "\(codes.count) codes found")
        ForEach(codes) { code in codeCard(code, index: code.id, total: codes.count) }
        retryButtons(.codes)
    }

    private func codeCard(_ code: DecodedCode, index: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(total > 1 ? "\(index + 1). \(code.formatLabel)" : code.formatLabel)
                .font(.caption.weight(.semibold)).foregroundStyle(Color(palette.secondaryText))
            Text(code.payload).font(.body.monospaced()).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("code.\(index).payload")
            switch code.content {
            case let .webLink(_, host):
                Text("Link to \(host)").font(.callout.weight(.semibold))
            case let .productNumber(_, upcA, valid):
                if let upcA { Text("UPC-A \(upcA)").font(.callout.monospaced()) }
                if !valid {
                    Text("The check digit doesn't match — this number may have been misread.")
                        .font(.caption).fixedSize(horizontal: false, vertical: true)
                }
            case let .otherScheme(scheme):
                Text("Contains a “\(scheme)” action. It is shown as text and will not be run.")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
            case .text:
                EmptyView()
            }
            HStack(spacing: 8) {
                SafeButton(title: "Copy", systemImage: "doc.on.doc", identifier: "code.\(index).copy") {
                    SystemActions.copy(code.payload)
                    tools.show("Copied.")
                }
                SafeButton(title: "Share", systemImage: "square.and.arrow.up", identifier: "code.\(index).share") {
                    SystemActions.share([code.payload])
                }
                if case let .webLink(url, _) = code.content {
                    SafeButton(title: "Open…", systemImage: "safari", identifier: "code.\(index).open") { pendingLink = url }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(palette.controlTrack)))
    }

    /// Explicit confirmation before leaving the app (R09). Nothing opens automatically.
    private func linkConfirmation(_ url: URL) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea().onTapGesture { pendingLink = nil }
            ToolCard {
                Text("Open this link?").font(.headline).accessibilityAddTraits(.isHeader)
                Text(url.host ?? "").font(.title3.weight(.semibold)).textSelection(.enabled)
                Text(url.absoluteString).font(.callout.monospaced()).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(CodeContent.hostWarnings(for: url), id: \.self) { w in
                    Label(w, systemImage: "exclamationmark.triangle").font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Only open links you trust. This leaves Screen Light.").font(.caption)
                    .foregroundStyle(Color(palette.secondaryText))
                HStack(spacing: 8) {
                    SafeButton(title: "Cancel", identifier: "link.cancel") { pendingLink = nil }
                    SafeButton(title: "Open", systemImage: "safari", prominent: true, identifier: "link.open") {
                        pendingLink = nil
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
        .accessibilityAddTraits(.isModal)
    }
}
