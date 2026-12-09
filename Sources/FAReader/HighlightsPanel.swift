import AppKit
import FACore
import SwiftUI

/// Filters, grouping and order of the highlights list in the sidebar.
@MainActor
final class HighlightBrowser: ObservableObject {
    @Published var colors: Set<HighlightColor> = []
    @Published var sectionID: Int?
    @Published var from = ""
    @Published var to = ""
    @Published var text = ""
    @Published var tag: String?
    @Published var withNotes = false
    @Published var selectedID: String?
    @Published var grouping = HighlightGrouping(rawValue: UserDefaults.standard.integer(forKey: "listGrouping")) ?? .section {
        didSet { save(grouping.rawValue, "listGrouping") }
    }
    @Published var order = HighlightOrder(rawValue: UserDefaults.standard.integer(forKey: "listOrder")) ?? .book {
        didSet { save(order.rawValue, "listOrder") }
    }
    @Published var showContext = UserDefaults.standard.object(forKey: "listContext") as? Bool ?? true {
        didSet { save(showContext, "listContext") }
    }

    private func save(_ value: Any, _ key: String) {
        if !AppModel.shared.isTestRun { UserDefaults.standard.set(value, forKey: key) }
    }

    var isFiltered: Bool {
        !colors.isEmpty || sectionID != nil || !from.isEmpty || !to.isEmpty || !text.isEmpty || tag != nil || withNotes
    }

    func reset() {
        colors = []
        sectionID = nil
        from = ""
        to = ""
        text = ""
        tag = nil
        withNotes = false
    }
}

extension AppModel {
    /// A section's pages; a top-level section with subsections covers all of them.
    func pages(ofSection id: Int) -> ClosedRange<Int>? {
        guard let s = sections.first(where: { $0.id == id }) else { return nil }
        if s.parent == nil, let last = sections.last(where: { $0.parent == s.title }) { return s.start...max(s.end, last.end) }
        return s.pages
    }

    var browserFilter: HighlightFilter {
        var range = browser.sectionID.flatMap(pages(ofSection:))
        let from = pageIndex(for: browser.from), to = pageIndex(for: browser.to)
        if from != nil || to != nil {
            let lo = from ?? 0, hi = to ?? max(0, pageCount - 1)
            let typed = min(lo, hi)...max(lo, hi)
            if let r = range {
                let a = max(r.lowerBound, typed.lowerBound), b = min(r.upperBound, typed.upperBound)
                range = a <= b ? a...b : -1 ... -1
            } else {
                range = typed
            }
        }
        return HighlightFilter(colors: browser.colors, pages: range, tag: browser.tag, text: browser.text, withNotes: browser.withNotes)
    }

    var browserGroups: [HighlightGroup] {
        HighlightList.groups(HighlightList.filter(allHighlights, browserFilter), by: browser.grouping, order: browser.order,
                             sections: sections, pageLabel: { [unowned self] in label($0) })
    }

    func showHighlightList() {
        if !isTestRun {
            let shown = UserDefaults.standard.bool(forKey: "sidebarShown")
            if shown, sidebarMode == .highlights {
                UserDefaults.standard.set(false, forKey: "sidebarShown")
                return
            }
            UserDefaults.standard.set(true, forKey: "sidebarShown")
        }
        sidebarMode = .highlights
    }

    func setColor(_ id: String, _ color: HighlightColor) {
        guard let store else { return }
        commit { confirmed in try store.setColor([id], color, confirmed: confirmed) }
    }

    func copyMarkdown(_ groups: [HighlightGroup]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(HighlightList.markdown(groups, pageLabel: { [unowned self] in label($0) }), forType: .string)
    }

    func sectionTitle(_ page: Int) -> String? { Sections.section(for: page, in: sections)?.title }
}

struct HighlightsPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var browser: HighlightBrowser
    @State private var showOptions = false

    var body: some View {
        let groups = model.browserGroups
        let shown = groups.reduce(0) { $0 + $1.highlights.count }
        VStack(spacing: 0) {
            controls(groups: groups, shown: shown)
            Divider()
            if model.allHighlights.isEmpty {
                empty("No highlights yet", "Select text and pick a color in the bar that pops up.")
            } else if groups.isEmpty {
                VStack(spacing: 10) {
                    empty("No highlights match", "Try widening the section, page range, or color filters.")
                    Button("Clear Filters") { browser.reset() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list(groups)
            }
        }
    }

    private func empty(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: "highlighter")
                .font(.title2)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 2)
            Text(title).font(.headline).foregroundStyle(.secondary)
            if !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Controls

    private func controls(groups: [HighlightGroup], shown: Int) -> some View {
        let counts = HighlightList.counts(model.allHighlights)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Filter highlights and notes…", text: $browser.text)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if !browser.text.isEmpty {
                    Button { browser.text = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.11)))

            HStack(spacing: 5) {
                ForEach(HighlightColor.highlightColors, id: \.self) { c in
                    colorChip(c, count: counts[c] ?? 0)
                }
                Spacer(minLength: 2)
                optionsButton(groups)
            }

            HStack(spacing: 6) {
                sectionMenu
                HStack(spacing: 3) {
                    Text("p.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    TextField("from", text: $browser.from)
                        .textFieldStyle(.plain)
                        .font(.caption.monospacedDigit())
                        .frame(width: 36)
                        .multilineTextAlignment(.center)
                        .help("First page: a book page (346) or a PDF page (pdf 367)")
                    Text("–").font(.caption2).foregroundStyle(.tertiary)
                    TextField("to", text: $browser.to)
                        .textFieldStyle(.plain)
                        .font(.caption.monospacedDigit())
                        .frame(width: 36)
                        .multilineTextAlignment(.center)
                        .help("Last page: a book page (346) or a PDF page (pdf 367)")
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.10)))
            }

            HStack(spacing: 6) {
                Text(browser.isFiltered ? "\(shown) of \(model.allHighlights.count) highlights" : "\(shown) highlight\(shown == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let tag = browser.tag {
                    Button { browser.tag = nil } label: {
                        HStack(spacing: 3) {
                            Text("#\(tag)")
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                if browser.withNotes {
                    Text("Notes only")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if browser.isFiltered {
                    Button("Clear") { browser.reset() }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
    }

    private func colorChip(_ c: HighlightColor, count: Int) -> some View {
        let on = browser.colors.contains(c)
        return Button {
            withAnimation(.easeOut(duration: 0.12)) {
                if on { browser.colors.remove(c) } else { browser.colors.insert(c) }
            }
        } label: {
            HStack(spacing: 4) {
                Circle().fill(swatch(c)).frame(width: 9, height: 9)
                Text("\(count)").font(.caption2.weight(.semibold).monospacedDigit())
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(on ? swatch(c).opacity(0.28) : Color(nsColor: .controlBackgroundColor), in: Capsule())
            .overlay(Capsule().strokeBorder(on ? swatch(c) : Color.primary.opacity(0.10), lineWidth: on ? 1.5 : 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(on ? "Showing \(c.name). Click to stop filtering by it." : "Show only \(c.name) (combine colors by clicking more)")
    }

    private var sectionMenu: some View {
        SectionMenu(model: model, browser: browser, page: model.pageState)
    }

    private func optionsButton(_ groups: [HighlightGroup]) -> some View {
        Button {
            showOptions.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 10.5, weight: .semibold))
                Text("Group")
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.10)))
        }
        .buttonStyle(.plain)
        .help("Group, sort, tag filter, page images, copy, tidy")
        .popover(isPresented: $showOptions, arrowEdge: .bottom) {
            HighlightOptionsPopover(model: model, browser: browser, groups: groups, dismiss: { showOptions = false })
        }
    }

    // MARK: List

    private func list(_ groups: [HighlightGroup]) -> some View {
        ScrollViewReader { proxy in
            List(selection: $browser.selectedID) {
                ForEach(groups) { g in
                    if g.title.isEmpty {
                        rows(g)
                    } else {
                        Section {
                            rows(g)
                        } header: {
                            HStack(spacing: 5) {
                                if let c = g.color { Circle().fill(swatch(c)).frame(width: 8, height: 8) }
                                Text(g.title)
                                    .font(.caption2.weight(.semibold))
                                    .textCase(.uppercase)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(g.highlights.count)")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 2)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .onChange(of: browser.selectedID) { _, id in
                guard let id, id != model.selectedID, let h = model.allHighlights.first(where: { $0.id == id }) else { return }
                model.goToHighlight(id: id, page: h.page)
            }
            .onChange(of: model.selectedID) { _, id in
                guard let id, browser.selectedID != id else { return }
                browser.selectedID = id
                withAnimation { proxy.scrollTo(id) }
            }
        }
    }

    private func rows(_ g: HighlightGroup) -> some View {
        ForEach(g.highlights) { h in
            HighlightRow(model: model, highlight: h, isSelected: browser.selectedID == h.id,
                         showContext: browser.showContext,
                         showSection: browser.grouping != .section)
                .tag(h.id)
                .id(h.id)
                .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                .listRowSeparator(.hidden)
                .contextMenu { menu(h) }
        }
    }

    @ViewBuilder
    private func menu(_ h: Highlight) -> some View {
        ForEach(HighlightColor.highlightColors, id: \.self) { c in
            Button("Make \(c.name.capitalized)") { model.setColor(h.id, c) }
                .disabled(h.highlightColor == c)
        }
        Divider()
        Button("Edit Note") {
            model.goToHighlight(id: h.id, page: h.page)
            model.focusNote()
        }
        Button("Copy Text") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(h.text, forType: .string)
        }
        Divider()
        Button("Delete Highlight", role: .destructive) { model.delete(h.id) }
    }
}

private struct HighlightOptionsPopover: View {
    @ObservedObject var model: AppModel
    @ObservedObject var browser: HighlightBrowser
    let groups: [HighlightGroup]
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Group Highlights By")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Picker("Group by", selection: $browser.grouping) {
                    ForEach(HighlightGrouping.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Sort Order")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Picker("Sort", selection: $browser.order) {
                    ForEach(HighlightOrder.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            VStack(spacing: 8) {
                Toggle("Show PDF Page Crops", isOn: $browser.showContext)
                Toggle("Only Highlights with Notes", isOn: $browser.withNotes)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            if !model.tags.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Filter by Tag")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(model.tags, id: \.self) { t in
                                let on = browser.tag == t
                                Button {
                                    browser.tag = on ? nil : t
                                } label: {
                                    Text("#\(t)")
                                        .font(.caption2.weight(on ? .semibold : .medium))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(on ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06), in: Capsule())
                                        .foregroundStyle(on ? Color.accentColor : Color.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Button {
                    model.copyMarkdown(groups)
                    dismiss()
                } label: {
                    Label("Copy Filtered List as Markdown", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)

                Button {
                    dismiss()
                    model.tidyHighlights()
                } label: {
                    Label("Tidy Overlapping Highlights…", systemImage: "sparkles")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            .font(.callout)
        }
        .padding(14)
        .frame(width: 290)
    }
}

private struct HighlightRow: View {
    let model: AppModel
    let highlight: Highlight
    let isSelected: Bool
    let showContext: Bool
    let showSection: Bool
    @State private var hovering = false

    var body: some View {
        let h = highlight
        HStack(alignment: .top, spacing: 0) {
            RoundedRectangle(cornerRadius: 2)
                .fill(swatch(h.highlightColor))
                .frame(width: 3.5)
                .padding(.vertical, 8)

            VStack(alignment: .leading, spacing: 6) {
                Text(h.highlightColor == .noteOnly && h.text.isEmpty ? "Note" : h.text)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineLimit(5)

                if !h.note.isEmpty {
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: "note.text")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                            .padding(.top, 2)
                        Text(h.note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }

                if showContext, h.highlightColor != .noteOnly, !h.rects.isEmpty {
                    HighlightCrop(model: model, highlight: h)
                }

                HStack(spacing: 4) {
                    Text(model.label(h.page))
                        .monospacedDigit()
                    if showSection, let title = model.sectionTitle(h.page) {
                        Text("·")
                        Text(title).lineLimit(1).truncationMode(.tail)
                    }
                    Text("·")
                    Text(Date(timeIntervalSince1970: h.created), format: .dateTime.month(.abbreviated).day())
                    Spacer(minLength: 4)
                    if hovering || isSelected {
                        HStack(spacing: 8) {
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(h.text, forType: .string)
                            }
                            .buttonStyle(.plain)
                            Button("Note") {
                                model.goToHighlight(id: h.id, page: h.page)
                                model.focusNote()
                            }
                            .buttonStyle(.plain)
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }
            .padding(.leading, 9)
            .padding(.trailing, 10)
            .padding(.vertical, 9)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
        )
        .onHover { hovering = $0 }
    }
}

/// The part of the page around a highlight.
struct HighlightCrop: View {
    let model: AppModel
    let highlight: Highlight
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(.quaternary).frame(height: 44)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
        .task(id: "\(highlight.id)|\(highlight.color)|\(highlight.rects.hashValue)") {
            let rects = highlight.rects.map { CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h) }
            image = await model.thumbnailer?.crop(page: highlight.page, rects: rects, color: highlight.highlightColor.rgb, width: 280)
        }
    }
}

private struct SectionMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject var browser: HighlightBrowser
    @ObservedObject var page: PageState

    var body: some View {
        let current = page.section
        let title = browser.sectionID.flatMap { id in model.sections.first { $0.id == id }?.title } ?? "Whole book"
        return Menu {
            Button("Whole book") { browser.sectionID = nil }
            if let current {
                Button("This section: \(current.title)") { browser.sectionID = current.id }
            }
            Divider()
            ForEach(model.sections.filter { $0.parent == nil }) { top in
                let children = model.sections.filter { $0.parent == top.title }
                if children.isEmpty {
                    Button(top.title) { browser.sectionID = top.id }
                } else {
                    Menu(top.title) {
                        Button("All of \(top.title)") { browser.sectionID = top.id }
                        Divider()
                        ForEach(children) { child in
                            Button(child.title) { browser.sectionID = child.id }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 2)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.10)))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(maxWidth: .infinity)
        .help("Show highlights from one section")
    }
}
