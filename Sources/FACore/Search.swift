import Foundation

public enum ResultKind: String, CaseIterable {
    case page, note, highlight, book
}

public enum PageQuery: Equatable {
    case printedOrPDF(String)
    case pdf(Int)
}

public struct SearchFilter: Equatable {
    public var color: HighlightColor?
    public var pages: ClosedRange<Int>?
    public var tag: String?

    public init(color: HighlightColor? = nil, pages: ClosedRange<Int>? = nil, tag: String? = nil) {
        self.color = color
        self.pages = pages
        self.tag = tag
    }

    public var isEmpty: Bool { color == nil && pages == nil && tag == nil }
}

public struct SearchResult: Identifiable, Equatable {
    public var id: String
    public var kind: ResultKind
    public var page: Int
    public var highlightID: String?
    public var color: HighlightColor?
    public var snippet: String
}

public final class Searcher {
    public static let matchStart = "\u{E000}"
    public static let matchEnd = "\u{E001}"

    private let db: Database

    public init(databasePath: String) throws {
        db = try Database(path: databasePath)
    }

    public init(database: Database) {
        db = database
    }

    static func tokens(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        for ch in text {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    public static func ftsQuery(_ text: String) -> String? {
        let tokens = tokens(text)
        guard !tokens.isEmpty else { return nil }
        return tokens.map { "\"\($0)\"*" }.joined(separator: " ")
    }

    public static func phraseQuery(_ text: String) -> String? {
        let tokens = tokens(text)
        guard tokens.count > 1 else { return nil }
        return "\"\(tokens.joined(separator: " "))\"*"
    }

    public static func parsePageQuery(_ text: String) -> PageQuery? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("pdf") {
            let rest = lower.dropFirst(3).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".:#")))
            if let n = Int(rest), n >= 1 { return .pdf(n - 1) }
            return nil
        }
        for prefix in ["page", "pg", "p"] {
            if lower.hasPrefix(prefix) {
                let after = lower.dropFirst(prefix.count)
                if let first = after.first, first.isLetter { continue }
                let rest = after.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".:#")))
                if !rest.isEmpty, rest.count <= 5, rest.allSatisfy({ $0.isASCII && $0.isNumber }), Int(rest) != nil {
                    return .printedOrPDF(rest)
                }
            }
        }
        if trimmed.count <= 5, trimmed.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(trimmed), n >= 1 {
            return .printedOrPDF(trimmed)
        }
        return nil
    }

    public static func backMatterPages(in sections: [Section]) -> Set<Int> {
        let keywords = ["index", "glossary", "abbreviations", "table of contents", "contents",
                        "list of figures", "list of tables", "acknowledgments", "contributors", "credits"]
        var pages = Set<Int>()
        for s in sections {
            let title = s.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isBackMatter = keywords.contains { kw in
                title == kw || title.hasPrefix("\(kw) ") || title.hasSuffix(" \(kw)") || title.contains(": \(kw)")
            }
            if isBackMatter {
                for p in s.pages { pages.insert(p) }
            }
        }
        return pages
    }

    static func looksLikeIndexOrGlossary(snippet: String, firstLine: String?) -> Bool {
        if let first = firstLine?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if first == "index" || first == "glossary" || first == "abbreviations" || first == "table of contents"
                || first.hasPrefix("index ") || first.hasSuffix(" index")
                || first.hasPrefix("glossary ") || first.hasSuffix(" glossary") {
                return true
            }
        }
        let clean = snippet.replacingOccurrences(of: matchStart, with: "").replacingOccurrences(of: matchEnd, with: "")
        // Index/glossary snippets have repeated comma-separated page numbers (e.g. "123, 456, 789" or "123–125, 410")
        var commaNumbers = 0
        var numberTokens = 0
        var totalTokens = 0
        let parts = clean.split(whereSeparator: { $0.isWhitespace })
        for part in parts {
            totalTokens += 1
            let stripped = part.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:()[]"))
            if !stripped.isEmpty, stripped.allSatisfy({ $0.isNumber || $0 == "-" || $0 == "–" || $0 == "—" }),
               stripped.contains(where: \.isNumber) {
                numberTokens += 1
                if part.hasSuffix(",") || part.hasSuffix(";") { commaNumbers += 1 }
            }
        }
        if commaNumbers >= 3 { return true }
        if totalTokens >= 6, numberTokens * 2 >= totalTokens, commaNumbers >= 2 { return true }
        return false
    }

    public func search(_ text: String, filter: SearchFilter = SearchFilter(), demotedPages: Set<Int> = [], limit: Int = 60) throws -> [SearchResult] {
        let pageHits = (filter.color == nil && filter.tag == nil) ? try pageResults(for: text, pages: filter.pages) : []
        let pageHitIndices = Set(pageHits.map(\.page))
        guard let query = Searcher.ftsQuery(text) else {
            return pageHits + (filter.isEmpty ? [] : try listHighlights(filter: filter, limit: limit))
        }
        let anyTerm = query.split(separator: " ").joined(separator: " OR ")
        let raw: [SearchResult]
        if let phrase = Searcher.phraseQuery(text) {
            let exact = try search(match: phrase, noteMatch: phrase, filter: filter, demotedPages: demotedPages, limit: limit)
            let seen = Set(exact.map { $0.highlightID ?? $0.id })
            let partial = try search(match: query, noteMatch: anyTerm, filter: filter, demotedPages: demotedPages, limit: limit)
            raw = exact + partial.filter { !seen.contains($0.highlightID ?? $0.id) }
        } else {
            raw = try search(match: query, noteMatch: anyTerm, filter: filter, demotedPages: demotedPages, limit: limit)
        }
        guard !pageHits.isEmpty else { return raw }
        return pageHits + raw.filter { !($0.kind == .book && pageHitIndices.contains($0.page)) }
    }

    private func pageResults(for text: String, pages: ClosedRange<Int>?) throws -> [SearchResult] {
        guard let pq = Searcher.parsePageQuery(text) else { return [] }
        var hits: [SearchResult] = []
        var seen = Set<Int>()
        func addPage(_ index: Int, labelPrefix: String) throws {
            guard !seen.contains(index) else { return }
            if let pages, !pages.contains(index) { return }
            let rows = try db.query("SELECT page, printed, text FROM book_pages WHERE page = ? LIMIT 1", index)
            guard let row = rows.first else { return }
            seen.insert(index)
            let body = row.string("text")
            let preview = body
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .prefix(3)
                .joined(separator: " · ")
            let snippet = preview.isEmpty ? labelPrefix : String(preview.prefix(140))
            hits.append(SearchResult(id: "page:\(index)", kind: .page, page: index, highlightID: nil, color: nil, snippet: snippet))
        }
        switch pq {
        case .pdf(let index):
            try addPage(index, labelPrefix: "PDF page \(index + 1)")
        case .printedOrPDF(let num):
            let printedRows = try db.query("SELECT page FROM book_pages WHERE printed = ? ORDER BY page LIMIT 1", num)
            if let row = printedRows.first {
                try addPage(row.int("page"), labelPrefix: "Page \(num)")
            } else if let n = Int(num), n >= 1 {
                try addPage(n - 1, labelPrefix: "PDF page \(n)")
            }
        }
        return hits
    }

    private func search(match: String, noteMatch: String, filter: SearchFilter, demotedPages: Set<Int>, limit: Int) throws -> [SearchResult] {
        let noteIDs = Set(try highlightRows(match: "{note tags} : (\(noteMatch))", filter: filter, limit: -1).map(\.id))
        let all = try highlightRows(match: match, filter: filter, limit: -1)
        let notes = all.filter { noteIDs.contains($0.id) }.prefix(limit)
        var results = notes.map { result($0, kind: .note) }
        results += all.filter { !noteIDs.contains($0.id) }.prefix(limit).map { result($0, kind: .highlight) }
        if filter.color == nil, filter.tag == nil {
            results += try bookRows(match: match, pages: filter.pages, demotedPages: demotedPages, limit: limit)
        }
        return results
    }

    private struct HighlightRow {
        var id: String
        var page: Int
        var color: Int
        var snippet: String
    }

    private func result(_ row: HighlightRow, kind: ResultKind) -> SearchResult {
        SearchResult(id: "\(kind.rawValue):\(row.id)", kind: kind, page: row.page, highlightID: row.id,
                     color: HighlightColor(rawValue: row.color), snippet: row.snippet)
    }

    private func filterClause(_ filter: SearchFilter) -> (sql: String, args: [Any?]) {
        var sql = ""
        var args: [Any?] = []
        if let color = filter.color {
            sql += " AND h.color = ?"
            args.append(color.rawValue)
        }
        if let pages = filter.pages {
            sql += " AND h.page BETWEEN ? AND ?"
            args += [pages.lowerBound, pages.upperBound]
        }
        if let tag = filter.tag {
            sql += " AND EXISTS (SELECT 1 FROM tags t WHERE t.hid = h.id AND t.tag = ?)"
            args.append(tag.lowercased())
        }
        return (sql, args)
    }

    private func highlightRows(match: String, filter: SearchFilter, limit: Int) throws -> [HighlightRow] {
        let clause = filterClause(filter)
        let args: [Any?] = [Searcher.matchStart, Searcher.matchEnd, match] + clause.args + [limit]
        let rows = try db.query("""
            SELECT h.id, h.page, h.color, snippet(hl_fts, -1, ?, ?, '…', 14) AS snip
            FROM hl_fts JOIN highlights h ON h.rid = hl_fts.rowid
            WHERE hl_fts MATCH ?\(clause.sql)
            ORDER BY hl_fts.rank LIMIT ?
            """, arguments: args)
        return rows.map { HighlightRow(id: $0.string("id"), page: $0.int("page"), color: $0.int("color"), snippet: $0.string("snip")) }
    }

    private func listHighlights(filter: SearchFilter, limit: Int) throws -> [SearchResult] {
        let clause = filterClause(filter)
        let rows = try db.query("""
            SELECT h.id, h.page, h.color, h.text, h.note FROM highlights h
            WHERE 1=1\(clause.sql) ORDER BY h.page, h.created LIMIT ?
            """, arguments: clause.args + [limit])
        return rows.map { row in
            let note = row.string("note")
            let kind: ResultKind = note.isEmpty ? .highlight : .note
            return SearchResult(id: "\(kind.rawValue):\(row.string("id"))", kind: kind, page: row.int("page"),
                                highlightID: row.string("id"), color: HighlightColor(rawValue: row.int("color")),
                                snippet: note.isEmpty ? row.string("text") : note)
        }
    }

    private func bookRows(match: String, pages: ClosedRange<Int>?, demotedPages: Set<Int>, limit: Int) throws -> [SearchResult] {
        var sql = """
            SELECT book_fts.rowid AS page, snippet(book_fts, 0, ?, ?, '…', 12) AS snip, substr(p.text, 1, 80) AS head
            FROM book_fts LEFT JOIN book_pages p ON p.page = book_fts.rowid
            WHERE book_fts MATCH ?
            """
        var args: [Any?] = [Searcher.matchStart, Searcher.matchEnd, match]
        if let pages {
            sql += " AND book_fts.rowid BETWEEN ? AND ?"
            args += [pages.lowerBound, pages.upperBound]
        }
        sql += " ORDER BY book_fts.rank LIMIT ?"
        args.append(limit)
        let rows = try db.query(sql, arguments: args)
        var primary: [SearchResult] = []
        var demoted: [SearchResult] = []
        primary.reserveCapacity(rows.count)
        for row in rows {
            let page = row.int("page")
            let snip = row.string("snip")
            let head = row.optionalString("head")
            let firstLine = head?.split(whereSeparator: \.isNewline).first.map(String.init)
            let item = SearchResult(id: "book:\(page)", kind: .book, page: page, highlightID: nil, color: nil, snippet: snip)
            if demotedPages.contains(page) || Searcher.looksLikeIndexOrGlossary(snippet: snip, firstLine: firstLine) {
                demoted.append(item)
            } else {
                primary.append(item)
            }
        }
        return primary + demoted
    }
}
