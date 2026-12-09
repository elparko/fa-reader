import AppKit
import FACore
import SwiftUI

struct NotesPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    Text(model.notesTitle)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if model.notesURL?.pathExtension.lowercased() == "md",
                       !model.notesTitle.lowercased().hasSuffix(".md") {
                        Text(".md")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 4)
                Picker("Mode", selection: $model.notesMode) {
                    Image(systemName: "eye").help("Preview").tag(MarkyView.Mode.preview.rawValue)
                    Image(systemName: "rectangle.split.2x1").help("Edit and preview").tag(MarkyView.Mode.split.rawValue)
                    Image(systemName: "pencil").help("Edit").tag(MarkyView.Mode.editor.rawValue)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                Button { model.revealNotes() } label: {
                    Image(systemName: "folder")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show this file in Finder")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            MarkyHost(view: model.marky)

            if let last = model.lastSync, model.syncedDevices > 0 {
                Divider()
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text("Synced · \(model.syncedDevices) other device\(model.syncedDevices == 1 ? "" : "s") · \(last.formatted(date: .omitted, time: .shortened))")
                        .lineLimit(1)
                    Spacer()
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(nsColor: .windowBackgroundColor))
            }
        }
    }
}

struct MarkyHost: NSViewRepresentable {
    let view: MarkyView

    func makeNSView(context: Context) -> MarkyView { view }
    func updateNSView(_ nsView: MarkyView, context: Context) {}
}
