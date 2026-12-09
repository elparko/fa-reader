import FACore
import PDFKit
import SwiftUI

func swatch(_ c: HighlightColor) -> Color {
    let (r, g, b) = c.rgb
    return Color(red: r, green: g, blue: b)
}

struct SidebarView: View {
    static let searchPlaceholder = "Search book, highlights, notes"
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            modeSwitcher
            Divider()
            if model.isSearching {
                SearchResultsView(model: model, pagesOnly: model.pagesOnly)
            } else if model.sidebarMode == .pages {
                GeometryReader { geo in
                    PageThumbnails(pdfView: model.pdfView, width: geo.size.width)
                }
            } else if model.sidebarMode == .highlights {
                HighlightsPanel(model: model, browser: model.browser)
            } else {
                ChaptersSidebarView(model: model, page: model.pageState)
            }
            if model.sidebarMode == .chapters {
                Divider()
                footer
            }
        }
    }

    private var modeSwitcher: some View {
        HStack(spacing: 3) {
            modeButton(.chapters, icon: "list.bullet", title: "Chapters", help: "Chapters and outline")
            modeButton(.pages, icon: "rectangle.grid.1x2", title: "Pages", help: "Page thumbnails")
            modeButton(.highlights, icon: "highlighter", title: "Highlights",
                       badge: model.allHighlights.isEmpty ? nil : model.allHighlights.count,
                       help: "Highlights (⇧⌘H)")
        }
        .padding(3)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func modeButton(_ mode: SidebarMode, icon: String, title: String, badge: Int? = nil, help: String) -> some View {
        let active = model.sidebarMode == mode
        return Button {
            withAnimation(.easeOut(duration: 0.14)) { model.sidebarMode = mode }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                if !model.pagesOnly {
                    Text(title)
                        .font(.caption.weight(active ? .semibold : .medium))
                        .lineLimit(1)
                }
                if let badge, !model.pagesOnly {
                    Text("\(badge)")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(active ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.08), in: Capsule())
                        .foregroundStyle(active ? Color.accentColor : Color.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .padding(.horizontal, 4)
            .background(
                Group {
                    if active {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                    }
                }
            )
            .foregroundStyle(active ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let last = model.lastSync, model.syncedDevices > 0 {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text("Synced from \(model.syncedDevices) other device\(model.syncedDevices == 1 ? "" : "s") · \(last.formatted(date: .omitted, time: .shortened))")
                        .lineLimit(1)
                }
            }
            if let (done, total) = model.indexProgress, total > 0 {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Indexing book text")
                        Spacer()
                        Text("\(done)/\(total)").monospacedDigit()
                    }
                    ProgressView(value: Double(done), total: Double(total))
                        .controlSize(.small)
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct ChaptersSidebarView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var page: PageState
    @State private var collapsedParents: Set<String> = []

    private var parentsWithChildren: Set<String> {
        Set(model.sections.compactMap(\.parent))
    }

    private var visibleSections: [FACore.Section] {
        model.sections.filter { sec in
            guard let parent = sec.parent else { return true }
            return !collapsedParents.contains(parent)
        }
    }

    var body: some View {
        let parents = parentsWithChildren
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.right.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Go to page (346, or pdf 12)", text: $model.goToText)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .onSubmit { model.goToEntered() }
                if !model.goToText.isEmpty {
                    Button { model.goToText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.10)))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            List(visibleSections) { s in
                let isCurrent = page.section?.id == s.id
                let count = model.sectionHighlightCounts[s.id] ?? 0
                let hasChildren = s.parent == nil && parents.contains(s.title)
                let isCollapsed = collapsedParents.contains(s.title)

                HStack(spacing: 6) {
                    if hasChildren {
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                if isCollapsed { collapsedParents.remove(s.title) } else { collapsedParents.insert(s.title) }
                            }
                        } label: {
                            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 14, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else if s.parent != nil {
                        Spacer().frame(width: 16)
                    } else {
                        Spacer().frame(width: 14)
                    }

                    Button { model.goTo(page: s.start) } label: {
                        HStack(spacing: 6) {
                            Text(s.title)
                                .font(s.parent == nil ? .callout.weight(.semibold) : .callout)
                                .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(isCurrent ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.07), in: Capsule())
                                    .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                            }
                            Text(model.printed(s.start) ?? "\(s.start + 1)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(minWidth: 24, alignment: .trailing)
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                        .background(isCurrent ? Color.accentColor.opacity(0.11) : Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 8))
            }
            .listStyle(.sidebar)
        }
    }
}

struct SearchResultsView: View {
    @ObservedObject var model: AppModel
    let pagesOnly: Bool
    var onClose: (() -> Void)?

    private var shownResults: [SearchResult] {
        model.filteredResults
    }

    private func count(for kind: ResultKind) -> Int {
        model.results.reduce(0) { $0 + ($1.kind == kind ? 1 : 0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !pagesOnly {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        if model.searchMs != nil {
                            Text(shownResults.isEmpty ? "No results" : "\(shownResults.count) \(shownResults.count == 1 ? "result" : "results")")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let onClose {
                            Button(action: onClose) { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .help("Hide results (⌘G still steps through them)")
                        }
                    }

                    if !model.results.isEmpty {
                        kindChips
                    }

                    filters
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                Divider()
            }
            ScrollViewReader { proxy in
                List(shownResults, selection: $model.selectedResultID) { r in
                    row(r)
                        .tag(r.id)
                        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                        .listRowSeparator(.hidden)
                }
                .listStyle(.sidebar)
                .onChange(of: model.selectedResultID) { _, id in
                    guard let id else { return }
                    model.openSelectedResult()
                    proxy.scrollTo(id)
                }
            }
        }
    }

    private var kindChips: some View {
        let total = model.results.count
        let bookCount = count(for: .book)
        let hlCount = count(for: .highlight)
        let noteCount = count(for: .note)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                kindPill(nil, title: "All", count: total)
                if bookCount > 0 { kindPill(.book, title: "Book", count: bookCount) }
                if hlCount > 0 { kindPill(.highlight, title: "Highlights", count: hlCount) }
                if noteCount > 0 { kindPill(.note, title: "Notes", count: noteCount) }
            }
        }
    }

    private func kindPill(_ kind: ResultKind?, title: String, count: Int) -> some View {
        let on = model.resultKindFilter == kind
        return Button {
            withAnimation(.easeOut(duration: 0.12)) { model.resultKindFilter = kind }
        } label: {
            Text("\(title) (\(count))")
                .font(.caption2.weight(on ? .semibold : .medium).monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(on ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.055), in: Capsule())
                .overlay(Capsule().strokeBorder(on ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 1))
                .foregroundStyle(on ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func row(_ r: SearchResult) -> some View {
        if pagesOnly {
            ResultThumbnail(model: model, result: r, width: nil)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
                .help("\(model.label(r.page)): \(r.snippet.replacingOccurrences(of: Searcher.matchStart, with: "").replacingOccurrences(of: Searcher.matchEnd, with: ""))")
        } else if r.kind == .page {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 34, height: 34)
                    Image(systemName: "arrow.right.doc.on.clipboard")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("Go to \(model.label(r.page))")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        if let sec = model.sectionTitle(r.page) {
                            Text("· \(sec)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(r.snippet)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.accentColor.opacity(0.24)))
        } else {
            HStack(alignment: .top, spacing: 9) {
                ResultThumbnail(model: model, result: r, width: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if let c = r.color {
                            Circle().fill(swatch(c)).frame(width: 8, height: 8)
                        } else {
                            Image(systemName: icon(r.kind))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(kindLabel(r.kind))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("· \(model.label(r.page))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if let sec = model.sectionTitle(r.page) {
                            Text("· \(sec)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    Text(model.styled(r.snippet))
                        .font(.caption)
                        .lineLimit(4)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        }
    }

    private var filters: some View {
        HStack(spacing: 4) {
            Picker("Color", selection: $model.colorFilter) {
                Text("Any color").tag(HighlightColor?.none)
                ForEach(HighlightColor.highlightColors, id: \.self) { c in
                    Text(c.name.capitalized).tag(HighlightColor?.some(c))
                }
            }
            Picker("Section", selection: $model.sectionFilter) {
                Text("Any section").tag(Int?.none)
                ForEach(model.sections) { s in
                    Text(s.title).tag(Int?.some(s.id))
                }
            }
            Picker("Tag", selection: $model.tagFilter) {
                Text("Any tag").tag(String?.none)
                ForEach(model.tags, id: \.self) { t in
                    Text("#\(t)").tag(String?.some(t))
                }
            }
        }
        .labelsHidden()
        .controlSize(.small)
    }

    private func icon(_ kind: ResultKind) -> String {
        switch kind {
        case .page: "arrow.right.circle"
        case .book: "book"
        case .highlight: "highlighter"
        case .note: "note.text"
        }
    }

    private func kindLabel(_ kind: ResultKind) -> String {
        switch kind {
        case .page: "Page"
        case .book: "Book"
        case .highlight: "Highlight"
        case .note: "Note"
        }
    }
}

struct ResultThumbnail: View {
    @ObservedObject var model: AppModel
    let result: SearchResult
    let width: CGFloat?
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(.quaternary).aspectRatio(0.78, contentMode: .fit)
            }
        }
        .frame(width: width)
        .overlay(Rectangle().stroke(.separator, lineWidth: 0.5))
        .task(id: "\(result.id)|\(model.query)") {
            let terms = PageMatches.terms(model.query)
            image = await model.thumbnailer?.thumbnail(page: result.page, marks: model.marks(for: result), terms: terms)
        }
    }
}

struct PageThumbnails: NSViewRepresentable {
    let pdfView: PDFView
    let width: CGFloat

    func makeNSView(context: Context) -> PDFThumbnailView {
        let view = PDFThumbnailView()
        view.pdfView = pdfView
        view.maximumNumberOfColumns = 1
        view.backgroundColor = .clear
        view.thumbnailSize = CGSize(width: 110, height: 142)
        return view
    }

    func updateNSView(_ view: PDFThumbnailView, context: Context) {
        let width = max(60, self.width - 30)
        let size = CGSize(width: width, height: width * 1.3)
        if abs(view.thumbnailSize.width - size.width) > 4 { view.thumbnailSize = size }
    }
}
