import FACore
import SwiftUI

/// The note editor that opens under a highlight.
struct InspectorView: View {
    @ObservedObject var model: AppModel
    @FocusState private var noteFocused: Bool

    var body: some View {
        if let h = model.selected {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(swatch(h.highlightColor))
                        .frame(width: 9, height: 9)
                    Text(model.label(h.page))
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let sec = model.sectionTitle(h.page) {
                        Text("· \(sec)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Done") { model.select(nil) }
                        .keyboardShortcut(.cancelAction)
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                if !h.text.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(swatch(h.highlightColor))
                            .frame(width: 3)
                        Text(h.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                TextEditor(text: $model.noteDraft)
                    .focused($noteFocused)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(noteFocused ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.14), lineWidth: 1)
                    )
                    .frame(minHeight: 74, maxHeight: 150)
                    .overlay(alignment: .topLeading) {
                        if model.noteDraft.isEmpty {
                            Text("Add a note… Use #tags to group highlights.")
                                .font(.callout)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: noteFocused) {
                        model.noteFocused = noteFocused
                        if !noteFocused { model.flushNote() }
                    }
                    .onChange(of: model.noteFocusTick) { noteFocused = true }

                HStack(spacing: 6) {
                    let tags = Tags.parse(model.noteDraft)
                    if !tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(tags, id: \.self) { t in
                                    Text("#\(t)")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.13), in: Capsule())
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    Button("Save Note") { model.flushNote() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.noteDraft == h.note)
                }
            }
            .padding(14)
        }
    }
}
