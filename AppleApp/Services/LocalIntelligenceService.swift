import Foundation
import NaturalLanguage

#if canImport(FoundationModels)
import FoundationModels
#endif

struct AnalysisTaskDraft: Sendable, Equatable {
    let title: String
    let priority: TaskPriority
    let dueDate: Date?
}

struct AnalysisEventDraft: Sendable, Equatable {
    let title: String
    let startDate: Date
    let endDate: Date
    let location: String?
    let notes: String
}

struct NoteAnalysisResult: Sendable, Equatable {
    let title: String
    let category: NoteCategory
    let summaryBullets: [String]
    let tasks: [AnalysisTaskDraft]
    let events: [AnalysisEventDraft]
    let engineUsed: String
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable(description: "Análise estruturada em português brasileiro de um áudio ou ideia transcrita.")
struct GeneratedNoteAnalysis {
    @Guide(description: "Título curto, objetivo e em português (máximo 6 palavras).")
    var title: String

    @Guide(description: "Categoria única entre: ideia, trabalho, pessoal, reuniao, financas, saude, compras, outro.")
    var category: String

    @Guide(description: "Resumo em 3 a 5 tópicos curtos e claros em português, sem marcadores no início.")
    var summaryBullets: [String]

    @Guide(description: "Lista de tarefas ou ações concretas mencionadas no áudio.")
    var tasks: [GeneratedTaskItem]

    @Guide(description: "Lista de compromissos, reuniões, prazos ou datas mencionadas para o calendário.")
    var events: [GeneratedEventItem]
}

@available(iOS 26.0, *)
@Generable(description: "Tarefa prática extraída de uma transcrição em português.")
struct GeneratedTaskItem {
    @Guide(description: "Descrição objetiva da tarefa começando com verbo no infinitivo.")
    var title: String

    @Guide(description: "Prioridade: alta, media ou baixa.")
    var priority: String

    @Guide(description: "Data limite no formato ISO-8601 (YYYY-MM-DDTHH:mm:ss) ou vazio se não houver data.")
    var dueDateISO: String
}

@available(iOS 26.0, *)
@Generable(description: "Evento ou compromisso com data/hora para o Calendário do iOS.")
struct GeneratedEventItem {
    @Guide(description: "Título curto do compromisso.")
    var title: String

    @Guide(description: "Data e hora de início em formato ISO-8601 (YYYY-MM-DDTHH:mm:ss) resolvida a partir da data atual fornecida.")
    var startDateISO: String

    @Guide(description: "Duração estimada em minutos (ex: 30 ou 60).")
    var durationMinutes: Int

    @Guide(description: "Local mencionado no áudio ou vazio.")
    var location: String

    @Guide(description: "Observação breve sobre o compromisso.")
    var notes: String
}
#endif

struct LocalIntelligenceService: Sendable {
    static var isAppleIntelligenceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    static var activeEngineDisplayName: String {
        isAppleIntelligenceAvailable
            ? "Apple Intelligence (100% Local)"
            : "NLP Local Offline (iOS)"
    }

    func analyze(transcript: String, referenceDate: Date = .now) async -> NoteAnalysisResult {
        let cleanedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTranscript.isEmpty else {
            return NoteAnalysisResult(
                title: "Áudio sem transcrição",
                category: .outro,
                summaryBullets: ["Nenhum texto foi reconhecido neste áudio."],
                tasks: [],
                events: [],
                engineUsed: Self.activeEngineDisplayName
            )
        }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            if let aiResult = try? await analyzeWithFoundationModels(
                transcript: cleanedTranscript,
                referenceDate: referenceDate
            ) {
                return aiResult
            }
        }
        #endif

        return analyzeWithOfflineNLP(transcript: cleanedTranscript, referenceDate: referenceDate)
    }

    // MARK: - Primary: Apple Intelligence On-Device (FoundationModels)

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func analyzeWithFoundationModels(
        transcript: String,
        referenceDate: Date
    ) async throws -> NoteAnalysisResult {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        formatter.timeZone = .current
        let nowString = formatter.string(from: referenceDate)

        let weekdayFormatter = DateFormatter()
        weekdayFormatter.locale = Locale(identifier: "pt_BR")
        weekdayFormatter.dateFormat = "EEEE"
        let weekday = weekdayFormatter.string(from: referenceDate)

        let instructions = """
        Você é o Cérebro Local, um assistente pessoal brasileiro que funciona 100% no iPhone.
        Sua missão é transformar áudios informais do WhatsApp e ideias faladas na rua em notas claras, estruturadas e acionáveis em português do Brasil.
        - Remova vícios de linguagem ("né", "tipo", "então", "aí", "tá").
        - Crie tópicos diretos e úteis.
        - Extraia tarefas concretas apenas quando houver uma ação real a executar.
        - Extraia eventos de calendário quando houver data, dia da semana ou horário mencionado, convertendo datas relativas ("hoje", "amanhã", "sexta") usando a data de referência fornecida.
        """

        let prompt = """
        Data e hora atual de referência: \(nowString) (\(weekday)).
        Transcrição do áudio:
        \"\"\"
        \(transcript)
        \"\"\"
        """

        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: prompt, generating: GeneratedNoteAnalysis.self)
        let generated = response.content

        let category = NoteCategory(rawValue: generated.category.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
            ?? Self.inferCategory(from: transcript)

        let bullets = generated.summaryBullets
            .map { Self.cleanBullet($0) }
            .filter { !$0.isEmpty }

        let tasks: [AnalysisTaskDraft] = generated.tasks.compactMap { item in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let priority = TaskPriority(rawValue: item.priority.lowercased()) ?? .media
            let dueDate = Self.parseISO8601Date(item.dueDateISO)
            return AnalysisTaskDraft(title: title, priority: priority, dueDate: dueDate)
        }

        let events: [AnalysisEventDraft] = generated.events.compactMap { item in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, let start = Self.parseISO8601Date(item.startDateISO) else { return nil }
            let durationMinutes = max(15, min(item.durationMinutes, 480))
            let end = start.addingTimeInterval(TimeInterval(durationMinutes * 60))
            let location = item.location.trimmingCharacters(in: .whitespacesAndNewlines)
            return AnalysisEventDraft(
                title: title,
                startDate: start,
                endDate: end,
                location: location.isEmpty ? nil : location,
                notes: item.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        let fallbackBullets = bullets.isEmpty ? Self.extractSummaryBullets(from: transcript) : bullets
        let safeTitle = generated.title.trimmingCharacters(in: .whitespacesAndNewlines)

        return NoteAnalysisResult(
            title: safeTitle.isEmpty ? Self.generateTitle(from: transcript, bullets: fallbackBullets) : safeTitle,
            category: category,
            summaryBullets: fallbackBullets,
            tasks: tasks,
            events: events,
            engineUsed: "Apple Intelligence (Local)"
        )
    }
    #endif

    // MARK: - Fallback: 100% On-Device Brazilian Portuguese NLP Engine

    func analyzeWithOfflineNLP(transcript: String, referenceDate: Date = .now) -> NoteAnalysisResult {
        let category = Self.inferCategory(from: transcript)
        let bullets = Self.extractSummaryBullets(from: transcript)
        let tasks = Self.extractTasks(from: transcript, referenceDate: referenceDate)
        let events = Self.extractEvents(from: transcript, referenceDate: referenceDate)
        let title = Self.generateTitle(from: transcript, bullets: bullets)

        return NoteAnalysisResult(
            title: title,
            category: category,
            summaryBullets: bullets,
            tasks: tasks,
            events: events,
            engineUsed: "NLP Local Offline"
        )
    }

    // MARK: - Portuguese Heuristics & Date Extraction

    static func splitIntoClauses(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let piece = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty {
                sentences.append(piece)
            }
            return true
        }

        if sentences.count <= 1 {
            // WhatsApp audios often lack punctuation; split on conversational connectors as well.
            let separators = [
                ", e também ", " e também ", "; ", " — ",
                ", aí ", " aí ", ", outra coisa ", " outra coisa ",
                ", além disso ", " além disso ", " e não esquece ", " e lembra "
            ]
            var working = [text]
            for sep in separators {
                working = working.flatMap { segment -> [String] in
                    segment.components(separatedBy: sep)
                }
            }
            sentences = working
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 8 }
        }

        return sentences
    }

    static func extractSummaryBullets(from transcript: String) -> [String] {
        let clauses = splitIntoClauses(transcript)
        var cleaned: [String] = []
        var seenNormalized: Set<String> = []

        for clause in clauses {
            let bullet = cleanBullet(removeBrazilianFillers(clause))
            guard bullet.count >= 10 else { continue }
            let key = bullet.lowercased()
            if seenNormalized.insert(key).inserted {
                cleaned.append(bullet)
            }
            if cleaned.count >= 5 { break }
        }

        if cleaned.isEmpty {
            let fallback = cleanBullet(removeBrazilianFillers(transcript))
            if !fallback.isEmpty {
                cleaned.append(fallback)
            }
        }
        return cleaned
    }

    static func extractTasks(from transcript: String, referenceDate: Date) -> [AnalysisTaskDraft] {
        let actionTriggers = [
            "preciso ", "precisamos ", "tenho que ", "temos que ", "tem que ",
            "lembrar de ", "lembra de ", "não esquecer de ", "nao esquecer de ",
            "não esquece de ", "nao esquece de ", "comprar ", "pagar ", "enviar ",
            "mandar ", "marcar ", "agendar ", "ligar para ", "ligar pro ", "ligar pra ",
            "fazer ", "revisar ", "confirmar ", "levar ", "passar no ", "passar na ",
            "responder ", "fechar ", "entregar ", "resolver ", "atualizar ", "preparar "
        ]

        let highPriorityTriggers = [
            "urgente", "urgência", "urgencia", "hoje", "agora", "importante",
            "imediato", "prioridade", "sem falta", "não pode atrasar"
        ]

        let clauses = splitIntoClauses(transcript)
        var tasks: [AnalysisTaskDraft] = []
        var seen: Set<String> = []

        for clause in clauses {
            let lower = clause.lowercased()
            guard let matchedTrigger = actionTriggers.first(where: { lower.contains($0) }) else {
                continue
            }

            let extractedPhrase: String
            if let range = lower.range(of: matchedTrigger) {
                let startOffset = lower.distance(from: lower.startIndex, to: range.lowerBound)
                let startIdx = clause.index(clause.startIndex, offsetBy: startOffset)
                extractedPhrase = String(clause[startIdx...])
            } else {
                extractedPhrase = clause
            }

            let cleanedTask = cleanTaskTitle(extractedPhrase)
            guard cleanedTask.count >= 6 else { continue }
            let dedupKey = cleanedTask.lowercased()
            guard seen.insert(dedupKey).inserted else { continue }

            let priority: TaskPriority = highPriorityTriggers.contains(where: { lower.contains($0) })
                ? .alta
                : .media

            let dueDate = extractPortugueseDate(from: clause, referenceDate: referenceDate)

            tasks.append(
                AnalysisTaskDraft(
                    title: cleanedTask,
                    priority: priority,
                    dueDate: dueDate
                )
            )
            if tasks.count >= 6 { break }
        }

        return tasks
    }

    static func extractEvents(from transcript: String, referenceDate: Date) -> [AnalysisEventDraft] {
        let clauses = splitIntoClauses(transcript)
        var events: [AnalysisEventDraft] = []
        var usedTimestamps: Set<Int> = []

        let eventContextKeywords = [
            "reunião", "reuniao", "call", "almoço", "almoco", "jantar", "café", "cafe",
            "consulta", "médico", "medico", "dentista", "exame", "entrevista", "apresentação",
            "apresentacao", "evento", "encontro", "aula", "academia", "treino", "voo",
            "viagem", "aniversário", "aniversario", "prazo", "entrega", "compromisso",
            "visita", "alinhamento", "marcar", "agendar", "às ", "as "
        ]

        for clause in clauses {
            guard let date = extractPortugueseDate(from: clause, referenceDate: referenceDate) else {
                continue
            }

            let lower = clause.lowercased()
            let hasExplicitTime = lower.range(
                of: #"(às|as)\s*\d{1,2}(:\d{2}|h\d{0,2}|\s*horas)|\bmeio[- ]dia\b|\d{1,2}:\d{2}"#,
                options: .regularExpression
            ) != nil
            let hasEventKeyword = eventContextKeywords.contains(where: { lower.contains($0) })

            guard hasExplicitTime || hasEventKeyword else { continue }

            let bucket = Int(date.timeIntervalSince1970 / 300)
            guard usedTimestamps.insert(bucket).inserted else { continue }

            let title = extractEventTitle(from: clause)
            let location = extractLocation(from: clause)
            let endDate = date.addingTimeInterval(3600)

            events.append(
                AnalysisEventDraft(
                    title: title,
                    startDate: date,
                    endDate: endDate,
                    location: location,
                    notes: cleanBullet(clause)
                )
            )
            if events.count >= 5 { break }
        }

        return events
    }

    static func extractPortugueseDate(from text: String, referenceDate: Date) -> Date? {
        let calendar = Calendar.current
        let lower = text.lowercased()

        // 1. Resolve relative/explicit Brazilian Portuguese day references
        var resolvedDay: Date?

        if lower.contains("depois de amanhã") || lower.contains("depois de amanha") {
            resolvedDay = calendar.date(byAdding: .day, value: 2, to: referenceDate)
        } else if lower.contains("amanhã") || lower.contains("amanha") {
            resolvedDay = calendar.date(byAdding: .day, value: 1, to: referenceDate)
        } else if lower.contains("hoje") {
            resolvedDay = referenceDate
        } else if let weekdayDate = nextWeekdayDate(from: lower, referenceDate: referenceDate, calendar: calendar) {
            resolvedDay = weekdayDate
        } else if let dayOfMonthDate = explicitDayOfMonth(from: lower, referenceDate: referenceDate, calendar: calendar) {
            resolvedDay = dayOfMonthDate
        }

        // 2. Extract explicit Portuguese time ("às 15h", "às 14:30", "10h30", "meio-dia")
        let explicitTime = extractPortugueseTime(from: lower)

        if let day = resolvedDay {
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            if let time = explicitTime {
                comps.hour = time.hour
                comps.minute = time.minute
            } else {
                comps.hour = 9
                comps.minute = 0
            }
            comps.second = 0
            return calendar.date(from: comps)
        }

        // 3. If only an explicit time was mentioned ("às 16h"), schedule for today (or tomorrow if already passed)
        if let time = explicitTime {
            var comps = calendar.dateComponents([.year, .month, .day], from: referenceDate)
            comps.hour = time.hour
            comps.minute = time.minute
            comps.second = 0
            if let candidate = calendar.date(from: comps) {
                if candidate < referenceDate {
                    return calendar.date(byAdding: .day, value: 1, to: candidate)
                }
                return candidate
            }
        }

        // 4. Fallback to Apple's NSDataDetector
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            let range = NSRange(text.startIndex..., in: text)
            if let match = detector.firstMatch(in: text, options: [], range: range),
               let detectedDate = match.date {
                return detectedDate
            }
        }

        return nil
    }

    private static func nextWeekdayDate(
        from lower: String,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
        let weekdays: [(keywords: [String], weekday: Int)] = [
            (["domingo"], 1),
            (["segunda-feira", "segunda"], 2),
            (["terça-feira", "terca-feira", "terça", "terca"], 3),
            (["quarta-feira", "quarta"], 4),
            (["quinta-feira", "quinta"], 5),
            (["sexta-feira", "sexta"], 6),
            (["sábado", "sabado"], 7)
        ]

        for entry in weekdays {
            if entry.keywords.contains(where: { lower.contains($0) }) {
                let currentWeekday = calendar.component(.weekday, from: referenceDate)
                var daysAhead = entry.weekday - currentWeekday
                if daysAhead <= 0 {
                    daysAhead += 7
                }
                return calendar.date(byAdding: .day, value: daysAhead, to: referenceDate)
            }
        }
        return nil
    }

    private static func explicitDayOfMonth(
        from lower: String,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
        // Matches "dia 15", "dia 15/01", "15/01"
        let pattern = #"(?:dia\s+)?(\d{1,2})(?:/(\d{1,2}))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(lower.startIndex..., in: lower)
        let matches = regex.matches(in: lower, range: range)

        for match in matches {
            guard let fullRange = Range(match.range, in: lower) else { continue }
            let token = String(lower[fullRange])
            // Require either "dia " prefix or "/month" so standalone numbers aren't misread as dates
            guard token.hasPrefix("dia") || token.contains("/") else { continue }
            guard let dayRange = Range(match.range(at: 1), in: lower),
                  let day = Int(lower[dayRange]), (1...31).contains(day) else { continue }

            var comps = calendar.dateComponents([.year, .month], from: referenceDate)
            if match.range(at: 2).location != NSNotFound,
               let monthRange = Range(match.range(at: 2), in: lower),
               let month = Int(lower[monthRange]), (1...12).contains(month) {
                comps.month = month
            }
            comps.day = day
            if let candidate = calendar.date(from: comps) {
                if candidate < calendar.startOfDay(for: referenceDate) && match.range(at: 2).location == NSNotFound {
                    return calendar.date(byAdding: .month, value: 1, to: candidate)
                }
                return candidate
            }
        }
        return nil
    }

    private static func extractPortugueseTime(from lower: String) -> (hour: Int, minute: Int)? {
        if lower.contains("meio-dia") || lower.contains("meio dia") {
            return (12, 0)
        }

        let patterns = [
            #"(?:às|as)\s*(\d{1,2})[:h](\d{2})"#,
            #"(?:às|as)\s*(\d{1,2})\s*(?:h|horas?)\b"#,
            #"\b(\d{1,2})h(\d{2})\b"#,
            #"\b(\d{1,2}):(\d{2})\b"#,
            #"(?:às|as)\s*(\d{1,2})\b"#
        ]

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(lower.startIndex..., in: lower)
            if let match = regex.firstMatch(in: lower, range: range),
               let hourRange = Range(match.range(at: 1), in: lower),
               var hour = Int(lower[hourRange]), (0...23).contains(hour) {
                var minute = 0
                if match.numberOfRanges > 2,
                   match.range(at: 2).location != NSNotFound,
                   let minRange = Range(match.range(at: 2), in: lower),
                   let parsedMin = Int(lower[minRange]), (0...59).contains(parsedMin) {
                    minute = parsedMin
                }
                if (lower.contains("da tarde") || lower.contains("da noite")) && hour >= 1 && hour <= 11 {
                    hour += 12
                }
                return (hour, minute)
            }
        }
        return nil
    }

    static func inferCategory(from transcript: String) -> NoteCategory {
        let lower = transcript.lowercased()
        let scores: [(NoteCategory, [String])] = [
            (.reuniao, ["reunião", "reuniao", "call", "alinhamento", "cliente", "sprint", "apresentação", "equipe"]),
            (.financas, ["boleto", "pix", "pagar", "fatura", "banco", "orçamento", "orcamento", "nota fiscal", "conta", "reais", "dinheiro"]),
            (.saude, ["médico", "medico", "dentista", "exame", "remédio", "remedio", "consulta", "farmácia", "treino", "academia"]),
            (.compras, ["comprar", "mercado", "supermercado", "feira", "lista de compras", "shopping", "encomenda"]),
            (.trabalho, ["projeto", "proposta", "relatório", "relatorio", "deploy", "contrato", "prazo", "chefe", "escritório"]),
            (.ideia, ["ideia", "pensei em", "app", "produto", "conteúdo", "vídeo", "podcast", "criar", "lançar", "startup"]),
            (.pessoal, ["família", "familia", "casa", "mãe", "pai", "filho", "jantar", "viagem", "fim de semana", "aniversário"])
        ]

        var bestCategory: NoteCategory = .ideia
        var bestScore = 0
        for (cat, keywords) in scores {
            let score = keywords.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }
            if score > bestScore {
                bestScore = score
                bestCategory = cat
            }
        }
        return bestCategory
    }

    private static func generateTitle(from transcript: String, bullets: [String]) -> String {
        let source = bullets.first ?? transcript
        let words = source
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s-]"#, with: "", options: .regularExpression)
            .split(separator: " ")
            .prefix(6)
            .map(String.init)
        let candidate = words.joined(separator: " ")
        return candidate.isEmpty ? "Nota de Voz" : candidate
    }

    private static func removeBrazilianFillers(_ text: String) -> String {
        var result = text
        let leadingFillers = [
            "oi, ", "olá, ", "ola, ", "e aí, ", "fala, ", "então, ", "entao, ",
            "olha só, ", "cara, ", "mano, ", "bom dia, ", "boa tarde, ", "boa noite, ",
            "tipo assim, ", "tipo, ", "beleza, ", "tá, "
        ]
        var changed = true
        while changed {
            changed = false
            let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            for filler in leadingFillers {
                if lower.hasPrefix(filler) {
                    result = String(trimmed.dropFirst(filler.count))
                    changed = true
                    break
                }
            }
        }
        result = result.replacingOccurrences(of: #"\b(né|tipo assim|ééé|hãã)\b,?\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        result = result.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanBullet(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("-") || s.hasPrefix("•") || s.hasPrefix("*") {
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let first = s.first else { return "" }
        return first.uppercased() + s.dropFirst()
    }

    private static func cleanTaskTitle(_ raw: String) -> String {
        var s = removeBrazilianFillers(raw)
        let prefixes = [
            "preciso ", "precisamos ", "tenho que ", "temos que ", "tem que ",
            "lembrar de ", "lembra de ", "não esquecer de ", "nao esquecer de ",
            "não esquece de ", "nao esquece de "
        ]
        let lower = s.lowercased()
        for prefix in prefixes where lower.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count))
            break
        }
        s = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        if s.count > 95 {
            s = String(s.prefix(92)) + "..."
        }
        guard let first = s.first else { return "" }
        return first.uppercased() + s.dropFirst()
    }

    private static func extractEventTitle(from clause: String) -> String {
        let cleaned = removeBrazilianFillers(clause)
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let words = trimmed.split(separator: " ").prefix(8).map(String.init)
        let candidate = words.joined(separator: " ")
        guard let first = candidate.first else { return "Compromisso" }
        return first.uppercased() + candidate.dropFirst()
    }

    private static func extractLocation(from clause: String) -> String? {
        let pattern = #"\b(?:no|na|em)\s+([A-ZÁÀÂÃÉÊÍÓÔÕÚÇ][\p{L}\p{N}\s]{2,32})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(clause.startIndex..., in: clause)
        guard let match = regex.firstMatch(in: clause, range: range),
              let locRange = Range(match.range(at: 1), in: clause) else { return nil }
        return String(clause[locRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseISO8601Date(_ value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let isoWithFraction = ISO8601DateFormatter()
        isoWithFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoWithFraction.date(from: trimmed) { return d }

        let isoStandard = ISO8601DateFormatter()
        isoStandard.formatOptions = [.withInternetDateTime]
        if let d = isoStandard.date(from: trimmed) { return d }

        let localFormatter = DateFormatter()
        localFormatter.locale = Locale(identifier: "en_US_POSIX")
        localFormatter.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            localFormatter.dateFormat = format
            if let d = localFormatter.date(from: trimmed) { return d }
        }
        return nil
    }
}
