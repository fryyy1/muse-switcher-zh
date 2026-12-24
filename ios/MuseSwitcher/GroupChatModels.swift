import Foundation

/// Models and pure logic for persistent Group Chats, ported from the
/// desktop fork (macos/Sources/GroupEngine.swift + the group records in
/// macos/Sources/Models.swift, v1.7.3).
///
/// Desktop identifies a member with a `MemberKey` string because a member
/// there can be a Muse account, an external API agent or a CLI agent. On
/// iPhone every member is a Muse account, so the key is simply the
/// account's UUID. Everything else — the mention parser, the routing
/// strip, the prompt sections, the review / A2A / summary templates and
/// their truncation limits — is the desktop logic copied as-is, so a
/// group behaves the same on both. The one deliberate fix is in
/// `stripRoutingMentions` (see there).
///
/// Nothing in this file touches the disk, a web view or the UI:
/// GroupChatStore owns persistence, the engine owns sending.

/// One message's lifecycle. Desktop stores these as strings ("queued",
/// "sending", "streaming", "done", "needs_auth", "error"); iOS keeps the
/// richer set the first group-chat build already shipped, plus `queued`
/// for messages created up front and sent one stage at a time.
enum GroupChatStatus: String, Codable {
    case queued
    case preparing
    case sending
    case waiting
    case done
    case failed
    case needsLogin
    case timedOut
    case cancelled
    case stopped

    var isTerminal: Bool {
        switch self {
        case .queued, .preparing, .sending, .waiting: return false
        case .done, .failed, .needsLogin, .timedOut, .cancelled, .stopped: return true
        }
    }

    var label: String {
        switch self {
        case .queued: return "Queued"
        case .preparing: return "Preparing"
        case .sending: return "Sending"
        case .waiting: return "Waiting for reply"
        case .done: return "Done"
        case .failed: return "Failed"
        case .needsLogin: return "Needs sign-in"
        case .timedOut: return "Timed out"
        case .cancelled: return "Cancelled"
        case .stopped: return "Stopped"
        }
    }
}

/// Desktop's `workflowMode` strings, raw values unchanged.
enum GroupWorkflowMode: String, Codable, CaseIterable {
    case parallel
    case review
    case a2aRelay = "a2a_relay"
    case commander

    var label: String {
        switch self {
        case .parallel: return "Parallel"
        case .review: return "Review"
        case .a2aRelay: return "A2A relay"
        case .commander: return "Commander"
        }
    }
}

/// One account in a group. Desktop keeps roles in a separate
/// `memberRoles` list keyed by member; with UUID members the role just
/// lives on the member. The account's name and color are NOT copied
/// here — they are read live from AccountStore, so a rename shows up
/// everywhere. (Messages do snapshot them; see below.)
struct GroupChatMember: Codable, Equatable, Identifiable {
    var accountID: UUID
    /// Free-text perspective for this group ("skeptical reviewer", …),
    /// injected into the prompt when knowledge is included. Nil or
    /// blank means no role.
    var role: String?

    var id: UUID { accountID }

    init(accountID: UUID, role: String? = nil) {
        self.accountID = accountID
        self.role = role
    }
}

/// A skill snippet shared with the whole group. Desktop's
/// `GroupSharedSkill` minus `globalSkillId` (iOS has no global skill
/// library to link back to).
struct GroupSharedSkill: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var description: String
    var content: String
    var enabled: Bool

    init(
        id: UUID = UUID(),
        name: String = "",
        description: String = "",
        content: String = "",
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.content = content
        self.enabled = enabled
    }
}

/// One line in a group's transcript: the user's prompt or one account's
/// reply. `senderName` and `colorHex` are snapshotted at send time (as
/// desktop snapshots `senderName`), so the transcript still reads
/// sensibly after an account is renamed or deleted. Prompt and reply
/// text only — never cookies or tokens.
struct GroupChatMessage: Codable, Equatable, Identifiable {
    var id: UUID
    var isUser: Bool
    /// The replying account; nil for the user, and nil for a migrated
    /// reply whose account was not recorded.
    var accountID: UUID?
    var senderName: String
    var colorHex: String?
    /// The prompt as typed (mentions included) for the user; the reply
    /// so far for an account. Kept on timeout/failure/cancel — a partial
    /// answer is worth more than a clean error.
    var content: String
    var date: Date
    var status: GroupChatStatus
    /// On a user message: the accounts this round was routed to.
    var targets: [UUID]
    var error: String?
    /// Review pipeline stage ("Draft proposal", …), when there is one.
    var stageLabel: String?
    /// A2A relay depth: 0 for a direct reply, 1+ for handed-off ones.
    var hopDepth: Int?
    /// True when nobody was @mentioned and the router picked the account.
    var autoRouted: Bool
    /// Quote-reply (upstream v1.9.0): snapshot, optional for old stores.
    var quoteMessageID: UUID?
    var quoteSenderName: String?
    var quoteSnippet: String?
    /// Image attachments as data URLs (capped by the composer/engine).
    var attachments: [GroupChatAttachment]?

    init(
        id: UUID = UUID(),
        isUser: Bool = false,
        accountID: UUID? = nil,
        senderName: String = "",
        colorHex: String? = nil,
        content: String = "",
        date: Date = Date(),
        status: GroupChatStatus = .done,
        targets: [UUID] = [],
        error: String? = nil,
        stageLabel: String? = nil,
        hopDepth: Int? = nil,
        autoRouted: Bool = false,
        quoteMessageID: UUID? = nil,
        quoteSenderName: String? = nil,
        quoteSnippet: String? = nil,
        attachments: [GroupChatAttachment]? = nil
    ) {
        self.id = id
        self.isUser = isUser
        self.accountID = accountID
        self.senderName = senderName
        self.colorHex = colorHex
        self.content = content
        self.date = date
        self.status = status
        self.targets = targets
        self.error = error
        self.stageLabel = stageLabel
        self.hopDepth = hopDepth
        self.autoRouted = autoRouted
        self.quoteMessageID = quoteMessageID
        self.quoteSenderName = quoteSenderName
        self.quoteSnippet = quoteSnippet
        self.attachments = attachments
    }
}

struct GroupChatAttachment: Codable, Equatable, Identifiable {
    var id: UUID
    var mimeType: String
    var dataUrl: String
    var name: String?
    init(id: UUID = UUID(), mimeType: String = "image/jpeg", dataUrl: String, name: String? = nil) {
        self.id = id; self.mimeType = mimeType; self.dataUrl = dataUrl; self.name = name
    }
}

/// Scenario template (upstream group-templates.ts, EN + Bahasa Indonesia).
struct GroupScenarioTemplate: Identifiable, Equatable {
    let id: String
    let nameEn: String; let nameId: String
    let descEn: String; let descId: String
    let rolesEn: [String]; let rolesId: [String]
    let contextEn: String; let contextId: String
    // Chinese fields last so existing memberwise-init call order still works.
    var nameZh: String = ""
    var descZh: String = ""
    var rolesZh: [String] = []
    var contextZh: String = ""
    func name(_ lang: String) -> String { lang == "zh-Hans" && !nameZh.isEmpty ? nameZh : (lang == "id" ? nameId : nameEn) }
    func desc(_ lang: String) -> String { lang == "zh-Hans" && !descZh.isEmpty ? descZh : (lang == "id" ? descId : descEn) }
    func roles(_ lang: String) -> [String] { lang == "zh-Hans" && !rolesZh.isEmpty ? rolesZh : (lang == "id" ? rolesId : rolesEn) }
    func context(_ lang: String) -> String { lang == "zh-Hans" && !contextZh.isEmpty ? contextZh : (lang == "id" ? contextId : contextEn) }
}

enum GroupTemplates {
    static let all: [GroupScenarioTemplate] = [
        .init(id: "code_review", nameEn: "Code Review Squad", nameId: "Tim Review Kode",
              descEn: "Lead architect dispatches security & performance reviewers in parallel, then synthesizes fixes.",
              descId: "Arsitek utama membagi tugas ke reviewer keamanan & performa secara paralel, lalu menyusun perbaikan.",
              rolesEn: ["Lead architect (commander: splits the review and synthesizes the fix list)", "Security auditor (auth, injection, SSRF, races, edge cases)", "Performance & reliability expert (leaks, complexity, errors, compatibility)"],
              rolesId: ["Arsitek utama (komandan: membagi review dan menyusun daftar perbaikan)", "Auditor keamanan (auth, injection, SSRF, race, edge case)", "Ahli performa & reliabilitas (leak, kompleksitas, error, kompatibilitas)"],
              contextEn: "Review principles: evidence-based findings only, graded P1/P2/P3, each with location, repro scenario and minimal fix. No vague advice.",
              contextId: "Prinsip review: hanya temuan berbasis bukti kode, level P1/P2/P3, tiap temuan ada lokasi, skenario repro, dan perbaikan minimal. Tanpa saran kosong.",
              nameZh: "代码审查小队",
              descZh: "首席架构师并行派出安全与性能审查员，最后汇总修复方案。",
              rolesZh: ["首席架构师（指挥者：拆分审查任务并汇总修复清单）", "安全审计员（鉴权、注入、SSRF、竞态、边界情况）", "性能与可靠性专家（泄漏、复杂度、错误处理、兼容性）"],
              contextZh: "审查原则：只提有证据的发现，按 P1/P2/P3 分级，每条注明位置、复现场景和最小修复。不说空话。"),
        .init(id: "product_debate", nameEn: "Product Debate Room", nameId: "Ruang Debat Produk",
              descEn: "PM frames goals while engineering & growth challenge scope to converge on a sharp MVP.",
              descId: "PM membingkai tujuan, engineering & growth menantang scope sampai MVP yang tajam.",
              rolesEn: ["Product lead (commander: frames goals, decides tradeoffs, outputs MVP roadmap)", "Tech lead (engineering complexity, maintenance cost, risk)", "Growth & UX expert (retention, conversion, onboarding, shareability)"],
              rolesId: ["Lead produk (komandan: membingkai tujuan, memutuskan tradeoff, output roadmap MVP)", "Lead teknis (kompleksitas engineering, biaya maintenance, risiko)", "Ahli growth & UX (retensi, konversi, onboarding, daya sebar)"],
              contextEn: "Debate principles: attack core assumptions with metrics or counter-examples; prefer the 20% effort that brings 80% value.",
              contextId: "Prinsip debat: serang asumsi inti dengan metrik atau contoh tandingan; utamakan 20% usaha yang memberi 80% nilai.",
              nameZh: "产品辩论室",
              descZh: "产品经理定目标，工程与增长挑战范围，收敛出锋利的 MVP。",
              rolesZh: ["产品负责人（指挥者：定目标、做取舍、输出 MVP 路线图）", "技术负责人（工程复杂度、维护成本、风险）", "增长与体验专家（留存、转化、引导、可传播性）"],
              contextZh: "辩论原则：用指标或反例攻击核心假设；优先用 20% 的投入换 80% 的价值。"),
        .init(id: "paper_reading", nameEn: "Paper Deep-Dive", nameId: "Bedah Paper",
              descEn: "Lead breaks down contributions, critical reviewer probes limitations, engineer evaluates reproduction.",
              descId: "Lead membedah kontribusi, reviewer kritis menguji batasan, engineer menilai reproduksi.",
              rolesEn: ["Academic lead (commander: maps core innovations, synthesizes the report)", "Strict reviewer (baselines, ablations, significance, assumptions)", "ML engineer (compute cost, reproduction path, transfer value)"],
              rolesId: ["Lead akademik (komandan: memetakan inovasi inti, menyusun laporan)", "Reviewer ketat (baseline, ablasi, signifikansi, asumsi)", "Engineer ML (biaya komputasi, jalur reproduksi, nilai transfer)"],
              contextEn: "Separate what the paper claims from what experiments prove; express key formulas/flows as structured points or Mermaid.",
              contextId: "Pisahkan klaim paper dari yang benar-benar dibuktikan eksperimen; rumus/alur kunci dalam poin terstruktur atau Mermaid.",
              nameZh: "论文精读",
              descZh: "负责人拆解贡献，严格审查员挑局限，工程师评估复现。",
              rolesZh: ["学术负责人（指挥者：梳理核心创新，汇总报告）", "严格审查员（基线、消融、显著性、假设）", "机器学习工程师（算力成本、复现路径、迁移价值）"],
              contextZh: "区分论文的主张与实验真正证明了什么；关键公式和流程用结构化要点或 Mermaid 呈现。"),
        .init(id: "content_studio", nameEn: "Global Content Studio", nameId: "Studio Konten Global",
              descEn: "Editor picks angle, technical writer & social copywriter draft in parallel, editor polishes.",
              descId: "Editor memilih sudut, penulis teknis & copywriter sosial menulis paralel, editor memoles.",
              rolesEn: ["Content editor (commander: audience, hook, final draft)", "Technical writer (hard differentiators, measured data, comparisons)", "Social copywriter (first-line hook, short rhythm, bilingual spread)"],
              rolesId: ["Editor konten (komandan: audiens, hook, draft final)", "Penulis teknis (pembeda keras, data terukur, perbandingan)", "Copywriter sosial (hook baris pertama, ritme pendek, sebaran dwibahasa)"],
              contextEn: "Writing principles: no AI-template flavour, few empty adjectives, concrete numbers and real pain points, natural restrained tone.",
              contextId: "Prinsip menulis: tanpa rasa template AI, sedikit kata sifat kosong, angka konkret dan pain point nyata, nada natural dan hemat.",
              nameZh: "全球内容工作室",
              descZh: "编辑定角度，技术写手与社交文案并行起草，编辑润色。",
              rolesZh: ["内容编辑（指挥者：受众、钩子、终稿）", "技术写手（硬核差异点、实测数据、对比）", "社交文案（首行钩子、短节奏、双语传播）"],
              contextZh: "写作原则：不要 AI 模板味，少用空洞形容词，用具体数字和真实痛点，语气自然克制。"),
    ]
}


/// Desktop `GroupThreadBinding`: the dedicated muse.ai thread one
/// member of one group talks in, so group rounds never land in (or
/// read replies out of) whatever chat the user left open.
struct GroupThreadBinding: Codable, Equatable {
    /// Desktop MemberKey.keyId form, "muse:<account-uuid>".
    var member: String
    var threadUrl: String
    var updatedAtMs: Int64
}

/// One persistent group: members, shared knowledge, workflow settings,
/// dedicated per-member thread bindings and the whole transcript.
struct GroupChatGroup: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var members: [GroupChatMember]
    /// Free-text context injected into every member's prompt, and where
    /// round summaries land. Capped at 8000 characters by the store.
    var sharedContext: String
    var skills: [GroupSharedSkill]
    var workflowMode: GroupWorkflowMode
    /// A2A hand-off ceiling, clamped to 1-3 by the store (desktop does
    /// the same); desktop's default is 2.
    var maxRelayHops: Int
    /// Dedicated thread per member (upstream 2995c73 routing). Empty
    /// until a member's first turn adopts/creates its thread.
    var threadBindings: [GroupThreadBinding] = []
    var messages: [GroupChatMessage]
    var createdAt: Date
    /// The one read-only group migrated from the first build's flat
    /// session history. False for every group the user creates.
    var isArchive: Bool

    init(
        id: UUID = UUID(),
        name: String = "",
        members: [GroupChatMember] = [],
        sharedContext: String = "",
        skills: [GroupSharedSkill] = [],
        workflowMode: GroupWorkflowMode = .parallel,
        maxRelayHops: Int = 2,
        threadBindings: [GroupThreadBinding] = [],
        messages: [GroupChatMessage] = [],
        createdAt: Date = Date(),
        isArchive: Bool = false
    ) {
        self.id = id
        self.name = name
        self.members = members
        self.sharedContext = sharedContext
        self.skills = skills
        self.workflowMode = workflowMode
        self.maxRelayHops = maxRelayHops
        self.threadBindings = threadBindings
        self.messages = messages
        self.createdAt = createdAt
        self.isArchive = isArchive
    }

    enum CodingKeys: String, CodingKey {
        case id, name, members, sharedContext, skills, workflowMode
        case maxRelayHops, threadBindings, messages, createdAt, isArchive
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        members = try c.decode([GroupChatMember].self, forKey: .members)
        sharedContext = try c.decode(String.self, forKey: .sharedContext)
        skills = try c.decode([GroupSharedSkill].self, forKey: .skills)
        workflowMode = try c.decode(GroupWorkflowMode.self, forKey: .workflowMode)
        maxRelayHops = try c.decode(Int.self, forKey: .maxRelayHops)
        threadBindings = (try? c.decodeIfPresent(
            [GroupThreadBinding].self, forKey: .threadBindings)) ?? []
        messages = try c.decode([GroupChatMessage].self, forKey: .messages)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        isArchive = try c.decode(Bool.self, forKey: .isArchive)
    }
}

/// What `parseMentions` found. `memberIDs` is in order of first
/// appearance, deduplicated; `channels` holds any of "muse" / "api" /
/// "cli" that were mentioned (desktop routes those to its external
/// agents — iOS has none, but the parse stays identical so the tokens
/// are still recognised and stripped the same way).
struct GroupMentionParse {
    var mentionAll: Bool
    var memberIDs: [UUID]
    var channels: [String]

    init(mentionAll: Bool = false, memberIDs: [UUID] = [], channels: [String] = []) {
        self.mentionAll = mentionAll
        self.memberIDs = memberIDs
        self.channels = channels
    }
}

/// The desktop GroupEngine, as pure functions.
enum GroupChatLogic {

    // MARK: - @mentions

    /// Desktop `parseAtMentions`, MemberKey swapped for UUID.
    ///
    /// A mention starts with `@` or the full-width `＠`, and only counts
    /// when the character before it is not an ASCII letter or digit —
    /// that is what keeps `a@all.com` an email address instead of a
    /// broadcast. `@全体成员` / `@全体` / `@所有人` / `@all` (any case, and
    /// `all` only when not followed by an ASCII letter or digit, so
    /// `@alloy` is just a word) mean everyone. Members match by exact
    /// name, case-insensitively, longest name first — so names with
    /// spaces work, and `@Gregory` never resolves to Greg. There is
    /// deliberately no boundary check AFTER a member name (desktop has
    /// none): `@Greg!` and `@Greg,look` both reach Greg. Channel tokens
    /// are tried only after members, so an account actually named
    /// "muse" wins over the channel. Unknown mentions are ignored here
    /// and left in the text.
    static func parseMentions(_ text: String, members: [(id: UUID, name: String)]) -> GroupMentionParse {
        // Empty names are dropped: every string has the empty prefix,
        // so one blank account name would swallow every mention.
        // Desktop never has to care (its aliases are never blank).
        let sorted = members.filter { !$0.name.isEmpty }.sorted { $0.name.count > $1.name.count }
        var memberIDs: [UUID] = []
        var channels: [String] = []
        var mentionAll = false
        let chars = Array(text)
        var i = 0

        func isAlnum(_ c: Character?) -> Bool {
            guard let c else { return false }
            return c.isASCII && (c.isLetter || c.isNumber)
        }

        while i < chars.count {
            let ch = chars[i]
            if ch != "@" && ch != "＠" { i += 1; continue }
            if i > 0 && isAlnum(chars[i - 1]) { i += 1; continue }
            let after = String(chars.dropFirst(i + 1))
            let lowerAfter = after.lowercased()
            if after.hasPrefix("全体成员") || after.hasPrefix("全体") || after.hasPrefix("所有人") ||
                (lowerAfter.hasPrefix("all") && !isAlnum(after.dropFirst(3).first)) {
                mentionAll = true
                i += 1
                continue
            }
            var matched = false
            for member in sorted {
                if lowerAfter.hasPrefix(member.name.lowercased()) {
                    if !memberIDs.contains(member.id) { memberIDs.append(member.id) }
                    i += 1 + member.name.count
                    matched = true
                    break
                }
            }
            if matched { continue }
            for channel in ["muse", "api", "cli"] {
                if lowerAfter.hasPrefix(channel) && !isAlnum(after.dropFirst(channel.count).first) {
                    if !channels.contains(channel) { channels.append(channel) }
                    i += 1 + channel.count
                    matched = true
                    break
                }
            }
            if !matched { i += 1 }
        }
        return GroupMentionParse(mentionAll: mentionAll, memberIDs: memberIDs, channels: channels)
    }

    /// Desktop `stripRoutingMentions`: removes every known routing token
    /// (member names, the everyone-words, the channels — longest first,
    /// case-insensitive) plus any spaces, tabs or `、` right after it,
    /// then trims separator punctuation off both ends. If nothing is
    /// left ("@all" on its own), the original text comes back trimmed
    /// rather than sending an empty prompt.
    ///
    /// One fix over desktop: desktop strips with no boundary check at
    /// all, so "mail a@all.com" loses its "@all" and arrives as
    /// "mail a.com". Here a token only strips when the character before
    /// the `@` is not an ASCII letter or digit — the same rule the
    /// parser already uses, so what was not parsed as a mention is not
    /// eaten either. Everything else is desktop's, quirks included:
    /// there is still no boundary after the token, so "@alloy" (not a
    /// mention) strips to "oy", exactly as on the Mac.
    static func stripRoutingMentions(_ text: String, memberNames: [String]) -> String {
        let aliases = (memberNames.filter { !$0.isEmpty } + ["全体成员", "全体", "所有人", "all", "muse", "api", "cli"])
            .sorted { $0.count > $1.count }
        let chars = Array(text)
        var out = ""
        var i = 0

        func isAlnum(_ c: Character) -> Bool {
            c.isASCII && (c.isLetter || c.isNumber)
        }

        while i < chars.count {
            let ch = chars[i]
            if (ch == "@" || ch == "＠") && !(i > 0 && isAlnum(chars[i - 1])) {
                let after = String(chars.dropFirst(i + 1))
                let lowerAfter = after.lowercased()
                if let hit = aliases.first(where: { lowerAfter.hasPrefix($0.lowercased()) }) {
                    i += 1 + hit.count
                    while i < chars.count && (chars[i] == " " || chars[i] == "\t" || chars[i] == "、") { i += 1 }
                    continue
                }
            }
            out.append(ch)
            i += 1
        }
        let cleaned = out.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r，,、：:"))
        return cleaned.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
    }

    // MARK: - Prompt building

    /// The combined web prompt from desktop `buildGroupMemberPrompt`.
    /// Desktop strips the mentions itself; here `question` must already
    /// be the stripped text (the engine parses and strips once per
    /// round, not once per member), and it is used exactly as passed.
    ///
    /// Sections in desktop's order: role, `[Shared context]` (3200
    /// characters), `[Enabled skills]` (4200 for all of them together),
    /// the A2A rules, `[Stage requirements]`. Role, context and skills
    /// only go in when `includeKnowledge` — desktop sends them on a
    /// member's first turn in a thread and skips them after, so a long
    /// group chat does not re-pay for the same context every round.
    /// With no sections at all the question comes back bare, which is
    /// what a plain parallel group sends.
    static func buildPrompt(
        question: String,
        role: String?,
        sharedContext: String,
        skills: [GroupSharedSkill],
        includeKnowledge: Bool,
        stageInstruction: String?,
        a2aInstruction: String?
    ) -> String {
        let myRole = role?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let enabledSkills = skills.filter { $0.enabled && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        var sys: [String] = []
        if includeKnowledge {
            if !myRole.isEmpty { sys.append("Your group chat role: \(myRole) (please answer mainly from this perspective).") }
            let ctx = sharedContext.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ctx.isEmpty { sys.append("[Shared context]\n\(ctx.prefix(3200))") }
            if !enabledSkills.isEmpty {
                let lines = enabledSkills.map { "- \"\($0.name)\": \($0.content)" }.joined(separator: "\n")
                sys.append("[Enabled skills]\n\(lines.prefix(4200))")
            }
        }
        if let a2a = a2aInstruction?.trimmingCharacters(in: .whitespacesAndNewlines), !a2a.isEmpty {
            sys.append(a2a)
        }
        if let stage = stageInstruction?.trimmingCharacters(in: .whitespacesAndNewlines), !stage.isEmpty {
            sys.append("[Stage requirements]\n\(stage)")
        }
        let sysPrompt = sys.joined(separator: "\n\n")
        if sysPrompt.isEmpty { return question }
        return [sysPrompt, "[Current question]\n\(question)", "(Please answer the \"Current question\" directly; do not repeat the bracketed headings above.)"]
            .joined(separator: "\n\n")
    }

    // MARK: - Review stages (desktop buildReviewStageInstruction)

    static func reviewDraftInstruction() -> String {
        "You are responsible for the \"Draft proposal\" stage: please first provide a clear, actionable first draft or core answer for later cross-review by other members."
    }

    static func reviewCritiqueInstruction(draftAuthor: String, draft: String) -> String {
        "You are responsible for the \"Cross-review\" stage. Here is the draft proposal submitted by \"\(draftAuthor)\":\n---\n\(draft.prefix(3500))\n---\nPlease focus on gaps, edge-case risks, or areas for improvement, and suggest concrete improvements."
    }

    static func reviewSynthesisInstruction(draftAuthor: String, draft: String, critiques: [(author: String, text: String)]) -> String {
        let summary = critiques.map { "[Review feedback from \($0.author)]\n\($0.text.prefix(1800))" }.joined(separator: "\n\n")
        return "You are responsible for the \"Final draft\" stage. Here is the draft by \"\(draftAuthor)\" and the review feedback:\n--- Draft ---\n\(draft.prefix(2500))\n--- Review feedback ---\n\(summary.prefix(4000))\n---\nPlease incorporate the reasonable suggestions and produce the final version."
    }

    // MARK: - A2A relay

    /// Desktop's `[A2A relay rules]` section. `peers` are the other
    /// members' plain names (the `@` is added here; a name that already
    /// carries one is left alone), and `hopsRemaining` is what desktop
    /// prints as `maxRelayHops - hopDepth`. Callers only ask for this
    /// when the mode is A2A, hops remain and there is somebody to hand
    /// off to — with no peers this returns an empty string, which
    /// `buildPrompt` then skips.
    static func a2aRules(alias: String, peers: [String], hopsRemaining: Int) -> String {
        let mentions = peers
            .filter { !$0.isEmpty }
            .map { $0.hasPrefix("@") || $0.hasPrefix("＠") ? $0 : "@\($0)" }
        guard !mentions.isEmpty else { return "" }
        return "[A2A relay rules] You are \"\(alias)\". If you need another member to add to or verify your answer, name them at the end of your reply with \(mentions.joined(separator: " / ")) to hand off (\(hopsRemaining) hops remaining)."
    }

    // MARK: - Commander + multi-round (upstream v1.9.0, EN wording)

    static func commanderDispatchInstruction(commander: String, peers: [(alias: String, role: String)]) -> String {
        let roster = peers.enumerated().map { idx, p in
            "\(idx + 1). @\(p.alias)" + (p.role.isEmpty ? "" : " (role: \(p.role))")
        }.joined(separator: "\n")
        return [
            "You are this round's commander (\(commander)). Break the task down and assign it to these specialist members:",
            roster,
            "Output a clear breakdown and assignment plan: for each member @name, the sub-task goal, scope boundary and deliverable. Concise and executable.",
        ].joined(separator: "\n")
    }

    static func commanderExecuteInstruction(commander: String, plan: String, worker: String, workerRole: String) -> String {
        [
            "You are executing the specialist sub-task the commander \"\(commander)\" assigned you (you are \"\(worker)\"" + (workerRole.isEmpty ? "" : ", role: \(workerRole)") + ").",
            "--- Commander assignment plan ---",
            String(plan.prefix(3200)),
            "---",
            "Focus on your assigned sub-task and perspective. Give solid, verifiable results or analysis; do not repeat other members' parts.",
        ].joined(separator: "\n")
    }

    static func commanderSynthesizeInstruction(commander: String, plan: String, results: [(author: String, text: String)]) -> String {
        let body = results.map { "[\($0.author) deliverable]\n\($0.text.prefix(2000))" }.joined(separator: "\n\n")
        return [
            "You are the commander \"\(commander)\", now in the synthesis stage.",
            "--- Your assignment plan ---",
            String(plan.prefix(1600)),
            "--- Specialist deliverables ---",
            String(body.prefix(4800)),
            "---",
            "Integrate all deliverables, resolve disagreements, fill the seams, and output the final executable conclusion and action list.",
        ].joined(separator: "\n")
    }

    static func discussionRoundInstruction(round: Int, total: Int, member: String, previous: [(author: String, text: String)]) -> String {
        let summary = previous.map { "[\($0.author)]\n\($0.text.prefix(1500))" }.joined(separator: "\n\n")
        let tail = round >= total
            ? "This is the final round: converge on the disagreements and give your revised final position and landing advice (no pleasantries)."
            : "Respond directly to the other members: what you agree with, what you challenge, key omissions, and push toward an executable conclusion."
        return [
            "Multi-round discussion round \(round)/\(total) (you are \"\(member)\"). Previous round views:",
            "---",
            String(summary.prefix(4200)),
            "---",
            tail,
        ].joined(separator: "\n")
    }

    /// Redact emails / API keys / bearer tokens before share export
    /// (upstream redactSensitiveText).
    static func redactSensitiveText(_ raw: String) -> String {
        var out = raw
        let patterns: [(String, String)] = [
            (#"\b([A-Za-z0-9._%+-])[A-Za-z0-9._%+-]*@([A-Za-z0-9.-]+\.[A-Za-z]{2,})\b"#, "$1***@$2"),
            (#"\b(sk-(?:proj-|or-v1-|ant-)?|AIza|ghp_|gho_|xox[baprs]-)[A-Za-z0-9_-]{12,}\b"#, "$1••••••••"),
            (#"(Bearer\s+)[A-Za-z0-9._-]{16,}"#, "$1••••••••"),
        ]
        for (pattern, template) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                out = regex.stringByReplacingMatches(
                    in: out, range: NSRange(out.startIndex..., in: out), withTemplate: template)
            }
        }
        return out
    }

    // MARK: - Round summary

    /// Desktop `summarizeLatestRound`: the last user prompt (42
    /// characters of it, whitespace collapsed) and one line per finished
    /// reply after it (320 characters each), ready to append to the
    /// group's shared context. Nil when there is no user message yet or
    /// nobody has actually answered the last one — a round of failures
    /// is not worth remembering.
    static func summarizeLatestRound(messages: [GroupChatMessage]) -> String? {
        guard let lastUserIdx = messages.lastIndex(where: { $0.isUser }) else { return nil }
        let userMsg = messages[lastUserIdx]
        let replies = messages.dropFirst(lastUserIdx + 1).filter {
            !$0.isUser && $0.status == .done && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !replies.isEmpty else { return nil }
        let topic = userMsg.content.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).prefix(42)
        var lines = ["[Round summary · \(topic)]"]
        for reply in replies {
            let snip = reply.content.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).prefix(320)
            let stage = reply.stageLabel.map { "(\($0))" } ?? ""
            lines.append("- \(reply.senderName)\(stage): \(snip)")
        }
        return lines.joined(separator: "\n")
    }
}

/// Desktop `GroupThreadHelper` (upstream 2995c73), verbatim: pure
/// URL/binding decisions for dedicated-thread routing.
enum GroupThreadHelper {
  static func isMuseHost(_ host: String) -> Bool {
    let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
      .trimmingCharacters(in: CharacterSet(charactersIn: "."))
      .lowercased()
    return h == "muse.ai" || h.hasSuffix(".muse.ai")
  }

  static func isPlaceholderThreadId(_ id: String) -> Bool {
    let norm = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return ["new", "new-chat", "new_chat", "create", "draft", "undefined", "null"].contains(norm)
  }

  static func normalizeGroupThreadUrl(_ raw: String, patterns: [String]) -> String? {
    guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
          url.scheme?.lowercased() == "https",
          let hostRaw = url.host else { return nil }
    let host = hostRaw.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
    guard isMuseHost(host) else { return nil }
    let path = url.path.hasSuffix("/") ? String(url.path.dropLast()) : url.path
    guard !path.isEmpty else { return nil }
    let matches = patterns.contains { rawPat in
      let pat = rawPat.trimmingCharacters(in: .whitespacesAndNewlines)
      if pat.isEmpty { return false }
      if pat.hasPrefix("/") {
        if pat.hasSuffix("/") {
          return path.hasPrefix(pat) && path.count > pat.count
        } else {
          return path.hasPrefix(pat + "/") && path.count > pat.count + 1
        }
      } else if pat.contains("=") {
        return (url.query ?? "").split(separator: "&").contains { pair in
          pair.hasPrefix(pat) && pair.count > pat.count
        }
      } else {
        return path.contains(pat)
      }
    }
    guard matches else { return nil }
    let segs = path.split(separator: "/").map(String.init)
    if segs.count >= 2 {
      let decoded = segs[1].removingPercentEncoding ?? segs[1]
      if isPlaceholderThreadId(decoded) { return nil }
    }
    return "https://\(host)\(path)"
  }

  static func threadIdFromUrl(_ raw: String) -> String? {
    guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
          url.scheme?.lowercased() == "https",
          let hostRaw = url.host else { return nil }
    let host = hostRaw.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
    guard isMuseHost(host) else { return nil }
    let segs = url.path.split(separator: "/").map(String.init)
    guard segs.count >= 2, ["c", "chat", "thread", "s"].contains(segs[0]) else { return nil }
    let id = segs[1].removingPercentEncoding ?? segs[1]
    if id.isEmpty || isPlaceholderThreadId(id) { return nil }
    return id
  }

  static func normalizeMusePageUrl(_ raw: String) -> String? {
    guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
          url.scheme?.lowercased() == "https",
          let hostRaw = url.host else { return nil }
    let host = hostRaw.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
    guard isMuseHost(host) else { return nil }
    let path = url.path.isEmpty ? "/" : url.path
    return "https://\(host)\(path)"
  }

  static func boundThreadUrlMismatch(currentUrl: String, boundThreadUrl: String?) -> Bool {
    guard let bound = boundThreadUrl, !bound.isEmpty else { return false }
    if let boundId = threadIdFromUrl(bound) {
      return threadIdFromUrl(currentUrl) != boundId
    }
    guard let boundNorm = normalizeMusePageUrl(bound) else { return false }
    guard let curNorm = normalizeMusePageUrl(currentUrl) else { return true }
    let trim: (String) -> String = { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
    return trim(curNorm) != trim(boundNorm)
  }

  static func captureThreadUrl(wvUrl: String, jsLocationHref: String?, anchored: Bool, patterns: [String]) -> String? {
    let wvThread = normalizeGroupThreadUrl(wvUrl, patterns: patterns)
    let jsThread = jsLocationHref.flatMap { normalizeGroupThreadUrl($0, patterns: patterns) }
    return anchored ? (jsThread ?? wvThread) : (wvThread ?? jsThread)
  }

  static func probeThreadUrl(probe: [String: Any], patterns: [String]) -> String? {
    if let url = probe["url"] as? String, let norm = normalizeGroupThreadUrl(url, patterns: patterns) {
      return norm
    }
    guard let pathname = probe["pathname"] as? String, pathname.hasPrefix("/") else { return nil }
    return normalizeGroupThreadUrl("https://muse.ai\(pathname)", patterns: patterns)
  }

  static func canAdoptCurrentEmptyThread(probe: [String: Any], patterns: [String]) -> String? {
    let hasComposer = (probe["hasComposer"] as? Bool) ?? false
    let composerEmpty = (probe["composerEmpty"] as? Bool) ?? false
    let loggedOut = (probe["loggedOut"] as? Bool) ?? false
    let pageError = (probe["pageError"] as? Bool) ?? false
    guard hasComposer, composerEmpty, !loggedOut, !pageError else { return nil }
    guard let formalUrl = probeThreadUrl(probe: probe, patterns: patterns) else { return nil }
    let msgCount = (probe["messageNodeCount"] as? Int) ?? 0
    guard msgCount == 0 else { return nil }
    let msgListLen = (probe["messageListTextLength"] as? Int) ?? -1
    let mainLen = (probe["mainTextLength"] as? Int) ?? -1
    let measured = msgListLen >= 0 ? msgListLen : mainLen
    guard measured >= 0, measured <= 160 else { return nil }
    return formalUrl
  }

  static func urlMismatchBlocked(
    managerUrlMismatch: Bool,
    managerUrlMatch: Bool,
    jsUrlMismatch: Bool,
    jsUrlMatch: Bool,
    anchorTrusted: Bool,
    boundThreadId: String?,
    currentThreadId: String?,
    staleBoundRecovery: Bool
  ) -> Bool {
    if let bound = boundThreadId, !bound.isEmpty,
       let cur = currentThreadId, !cur.isEmpty,
       bound != cur, !staleBoundRecovery {
      return true
    }
    return !anchorTrusted && !managerUrlMatch && !jsUrlMatch && (managerUrlMismatch || jsUrlMismatch)
  }

  static func staleBoundRecovery(
    expectedNewThread: Bool,
    boundThreadId: String?,
    currentThreadId: String?,
    anchorConfirmed: Bool,
    anchorEvidence: String?,
    boundLockedOrSampled: Bool
  ) -> Bool {
    guard !boundLockedOrSampled, expectedNewThread, anchorConfirmed else { return false }
    guard anchorEvidence == "user_turn" || anchorEvidence == "end_marker" else { return false }
    guard let bound = boundThreadId, let cur = currentThreadId,
          !cur.isEmpty, !isPlaceholderThreadId(cur), bound != cur else { return false }
    return true
  }

  static func mismatchPreservedDone(mismatchMs: Int, candidateLen: Int) -> Bool {
    guard candidateLen > 0 else { return false }
    return mismatchMs >= (candidateLen < 80 ? 45_000 : 30_000)
  }

  static func mismatchAction(
    isForeground: Bool,
    mismatchMs: Int,
    returnAttempts: Int,
    navigateRecoveryDone: Bool,
    hasCandidate: Bool
  ) -> String {
    if hasCandidate { return "preserve_candidate" }
    if isForeground {
      return mismatchMs >= 120_000 ? "error_foreground" : "wait_foreground"
    }
    if navigateRecoveryDone {
      return mismatchMs >= 180_000 ? "error_background" : "wait_background"
    }
    if returnAttempts >= 4 && mismatchMs >= 45_000 { return "navigate_recover" }
    if mismatchMs >= 3_000 && returnAttempts < 6 { return "return" }
    return "wait_background"
  }

  static func stalledRetryAction(
    strongDelivery: Bool,
    anchorConfirmed: Bool,
    strongGenerating: Bool,
    stillUnsent: Bool?,
    composerHasPrompt: Bool?,
    candidateLength: Int,
    sendRetries: Int,
    expectedNewThread: Bool,
    newThreadCreated: Bool,
    statusSending: Bool
  ) -> String {
    if candidateLength > 0 || strongDelivery { return "wait_generating" }
    let newThreadMissing = expectedNewThread && !newThreadCreated
    if statusSending && (newThreadMissing || !anchorConfirmed) {
      return sendRetries >= 3 ? "error_still_unsent" : "retry_send"
    }
    if anchorConfirmed && !newThreadMissing { return "wait_generating" }
    if stillUnsent == true {
      return sendRetries >= 3 ? "error_still_unsent" : "retry_send"
    }
    if strongGenerating || stillUnsent == false || composerHasPrompt == false {
      return "wait_generating"
    }
    return sendRetries >= 3 ? "error_still_unsent" : "retry_send"
  }

  static func sendingStallAction(
    strongDelivery: Bool,
    statusSending: Bool,
    sendingStatusMs: Int,
    candidateLength: Int,
    assistantTurnPresent: Bool,
    networkActive: Bool,
    reconcileDone: Bool
  ) -> String {
    if !strongDelivery || !statusSending || sendingStatusMs < 45_000 || candidateLength > 0 || assistantTurnPresent || networkActive {
      return "wait_generating"
    }
    return reconcileDone ? "error_sending_stall" : "reconcile_reload"
  }
}
