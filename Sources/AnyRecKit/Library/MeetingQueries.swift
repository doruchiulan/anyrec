import Foundation

extension MeetingReader {
    public func list(filter: MeetingFilter = .init(), offset: Int = 0, limit: Int = 25) throws -> MeetingPage<MeetingDetails> {
        try validatePage(offset: offset, limit: limit)
        var matches: [MeetingDetails] = []
        var skipped = 0
        for directory in try directories() {
            try Task.checkCancellation()
            let meeting = try snapshot(directory.lastPathComponent).details
            guard filter.matches(meeting) else { continue }
            if skipped < offset { skipped += 1; continue }
            if matches.count == limit { return MeetingPage(items: matches, nextOffset: offset + matches.count) }
            matches.append(meeting)
        }
        return MeetingPage(items: matches, nextOffset: nil)
    }

    public func meeting(_ id: String) throws -> MeetingDetails { try snapshot(id).details }

    public func participants(_ id: String) throws -> MeetingParticipants { try snapshot(id).participants }

    public func summary(_ id: String) throws -> MeetingSummary {
        let data = try snapshot(id)
        let names = data.voices?.names ?? [:]
        var result = MeetingSummary(meetingID: id, generation: data.generation, summary: data.summary?.named(names),
                                    markdown: data.summaryMarkdown, warnings: data.warnings)
        if let summary = data.summary, let transcript = data.transcript {
            switch summary.staleness(of: transcript, names: names) {
            case .current: break
            case .transcriptChanged: result.stale = "transcriptChanged"
            case .nameChanged: result.stale = "nameChanged"
            }
        }
        return result
    }

    public func transcript(
        _ id: String, offset: Int = 0, limit: Int = 100, start: Double? = nil, end: Double? = nil
    ) throws -> MeetingTranscript {
        try validatePage(offset: offset, limit: limit, maximum: 200)
        guard start.map({ $0.isFinite && $0 >= 0 }) ?? true, end.map({ $0.isFinite && $0 >= 0 }) ?? true,
              start == nil || end == nil || start! < end! else {
            throw MeetingReadError.invalid("Use nonnegative seconds with start less than end.")
        }
        let data = try snapshot(id)
        guard let transcript = data.transcript else {
            throw MeetingReadError.unavailable("No readable transcript is available for this meeting.")
        }
        let filtered = transcript.utterances.enumerated().filter { _, line in
            (start.map { line.end > $0 } ?? true) && (end.map { line.start < $0 } ?? true)
        }
        let lines = filtered.dropFirst(offset).prefix(limit).map { index, line in
            MeetingTranscript.Line(index: index, start: line.start, end: line.end,
                                   speaker: line.speaker.label, speakerName: data.name(for: line.speaker), text: line.text)
        }
        let next = offset < filtered.count && lines.count < filtered.count - offset ? offset + lines.count : nil
        return MeetingTranscript(meetingID: id, generation: data.generation, engine: transcript.engine,
            language: transcript.language, notes: transcript.notes, lines: lines, nextOffset: next, warnings: data.warnings)
    }

    public func search(
        _ query: String, scope: String = "all", filter: MeetingFilter = .init(),
        offset: Int = 0, limit: Int = 25
    ) throws -> MeetingPage<MeetingSearchHit> {
        try validatePage(offset: offset, limit: limit)
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 500,
              ["all", "title", "transcript", "participants", "summary"].contains(scope) else {
            throw MeetingReadError.invalid("Supply a query of 1–500 characters and a supported search scope.")
        }
        var hits: [MeetingSearchHit] = []
        var warnings: [String] = []
        var remaining = offset
        let locale = Locale(identifier: "en_US_POSIX")
        for directory in try directories() {
            try Task.checkCancellation()
            let data = try snapshot(directory.lastPathComponent)
            warnings += data.warnings.map { "\(directory.lastPathComponent): \($0)" }
            let meeting = data.details
            guard filter.matches(meeting) else { continue }

            func collect(_ field: String, _ text: String, lineIndex: Int? = nil) -> MeetingPage<MeetingSearchHit>? {
                guard let match = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive],
                                             locale: locale) else { return nil }
                if remaining > 0 { remaining -= 1; return nil }
                if hits.count == limit {
                    return MeetingPage(items: hits, nextOffset: offset + hits.count, warnings: warnings)
                }
                let line = lineIndex.flatMap { data.transcript?.utterances[$0] }
                hits.append(MeetingSearchHit(meetingID: meeting.id, title: meeting.title, field: field,
                    excerpt: excerpt(text, at: match.lowerBound), start: line?.start, end: line?.end,
                    speaker: line.map { data.name(for: $0.speaker) ?? $0.speaker.label }, lineIndex: lineIndex))
                return nil
            }

            if scope == "all" || scope == "title", let page = collect("title", meeting.title) { return page }
            if scope == "all" || scope == "participants",
               let page = collect("participants", meeting.participantNames.joined(separator: ", ")) { return page }
            if scope == "all" || scope == "summary" {
                let text = data.summary?.named(data.voices?.names ?? [:]).markdown ?? data.summaryMarkdown
                if let text, let page = collect("summary", text) { return page }
            }
            if scope == "all" || scope == "transcript" {
                for (index, line) in (data.transcript?.utterances ?? []).enumerated() {
                    if let page = collect("transcript", line.text, lineIndex: index) { return page }
                }
            }
        }
        return MeetingPage(items: hits, nextOffset: nil, warnings: warnings)
    }

    private func excerpt(_ text: String, at match: String.Index) -> String {
        let start = text.index(match, offsetBy: -100, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(start, offsetBy: 400, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + String(text[start..<end]) + (end < text.endIndex ? "…" : "")
    }

    private func validatePage(offset: Int, limit: Int, maximum: Int = 100) throws {
        guard offset >= 0, (1...maximum).contains(limit) else {
            throw MeetingReadError.invalid("offset must be nonnegative; limit must be between 1 and \(maximum).")
        }
    }
}

extension MeetingSnapshot {
    func name(for speaker: Speaker) -> String? {
        switch speaker {
        case .voice(let letter): voices?.names[letter]
        case .named(let name): name
        default: nil
        }
    }
}
