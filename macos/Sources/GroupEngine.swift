import Foundation

struct EligibleMember {
  var key: MemberKey
  var alias: String
}

struct AccountQuotaEval {
  var depleted: Bool
  var stickyOk: Bool
  var tier: Int
  var effectiveUsedPercent: Int
}

let AUTO_ROUTE_STICKY_MAX_USED_PCT = 85
let AUTO_ROUTE_COOLDOWN_MS: Int64 = 120_000

func evaluateAccountQuota(_ acc: MuseAccountRecord) -> AccountQuotaEval {
  func isDepleted(_ s: String?) -> Bool {
    let v = (s ?? "").lowercased()
    return v.contains("已用尽") || v.contains("耗尽") || v.contains("depleted") || v == "0%" || v == "已使用 100%"
  }
  func isLow(_ s: String?) -> Bool {
    let v = (s ?? "").lowercased()
    return v.contains("偏低") || v.contains("low")
  }
  func isUnlimited(_ s: String?) -> Bool {
    let v = (s ?? "").lowercased()
    return v.contains("无限") || v.contains("unlimited")
  }

  if let d = acc.quotaDetail {
    if isUnlimited(d.planValue) { return AccountQuotaEval(depleted: false, stickyOk: true, tier: 0, effectiveUsedPercent: 0) }
    let planDepleted = (d.planUsedPercent ?? -1) >= 100 || isDepleted(d.planValue)
    let planLow = !planDepleted && ((d.planUsedPercent ?? -1) >= AUTO_ROUTE_STICKY_MAX_USED_PCT || isLow(d.planValue))
    let hasExtra = d.extraLabel != nil || d.extraValue != nil || d.extraUsedPercent != nil
    let extraDepleted = hasExtra && ((d.extraUsedPercent ?? -1) >= 100 || isDepleted(d.extraValue))
    let extraLow = hasExtra && !extraDepleted && ((d.extraUsedPercent ?? -1) >= AUTO_ROUTE_STICKY_MAX_USED_PCT || isLow(d.extraValue))
    if planDepleted {
      if hasExtra && !extraDepleted {
        return AccountQuotaEval(depleted: false, stickyOk: !extraLow, tier: extraLow ? 4 : 2, effectiveUsedPercent: d.extraUsedPercent ?? (extraLow ? 90 : 35))
      }
      return AccountQuotaEval(depleted: true, stickyOk: false, tier: 9, effectiveUsedPercent: 100)
    }
    return AccountQuotaEval(depleted: false, stickyOk: !planLow, tier: planLow ? 4 : 1, effectiveUsedPercent: d.planUsedPercent ?? (planLow ? 90 : 40))
  }
  if isDepleted(acc.quotaText) { return AccountQuotaEval(depleted: true, stickyOk: false, tier: 9, effectiveUsedPercent: 100) }
  if let rem = acc.quotaPercent {
    let used = max(0, min(100, 100 - rem))
    if used >= 100 { return AccountQuotaEval(depleted: true, stickyOk: false, tier: 9, effectiveUsedPercent: 100) }
    let low = used >= AUTO_ROUTE_STICKY_MAX_USED_PCT || isLow(acc.quotaText)
    return AccountQuotaEval(depleted: false, stickyOk: !low, tier: low ? 4 : 2, effectiveUsedPercent: used)
  }
  return AccountQuotaEval(depleted: false, stickyOk: true, tier: 3, effectiveUsedPercent: 50)
}

func parseAtMentions(_ content: String, eligible: [EligibleMember]) -> (mentionAll: Bool, keys: [MemberKey], channels: [String]) {
  let sorted = eligible.sorted { $0.alias.count > $1.alias.count }
  var keys: [MemberKey] = []
  var channels: [String] = []
  var mentionAll = false
  let chars = Array(content)
  var i = 0

  func isAlnum(_ c: Character?) -> Bool {
    guard let c else { return false }
    return c.isASCII && (c.isLetter || c.isNumber)
  }

  while i < chars.count {
    let ch = chars[i]
    if ch != "@" && ch != "＠" { i += 1; continue }
    if i > 0 && isAlnum(chars[i - 1]) { i += 1; continue }
    let after = String(chars[(i + 1)...])
    let lowerAfter = after.lowercased()
    if after.hasPrefix("全体成员") || after.hasPrefix("全体") || after.hasPrefix("所有人") ||
      (lowerAfter.hasPrefix("all") && !isAlnum(after.dropFirst(3).first)) {
      mentionAll = true
      i += 1
      continue
    }
    var matched = false
    for m in sorted {
      if lowerAfter.hasPrefix(m.alias.lowercased()) {
        if !keys.contains(m.key) { keys.append(m.key) }
        i += 1 + m.alias.count
        matched = true
        break
      }
    }
    if matched { continue }
    for chKind in ["muse", "api", "cli"] {
      if lowerAfter.hasPrefix(chKind) && !isAlnum(after.dropFirst(chKind.count).first) {
        if !channels.contains(chKind) { channels.append(chKind) }
        i += 1 + chKind.count
        matched = true
        break
      }
    }
    if !matched { i += 1 }
  }
  return (mentionAll, keys, channels)
}

func stripRoutingMentions(_ content: String, eligible: [EligibleMember]) -> String {
  let aliases = (eligible.map(\.alias) + ["全体成员", "全体", "所有人", "all", "muse", "api", "cli"]).sorted { $0.count > $1.count }
  let chars = Array(content)
  var out = ""
  var i = 0
  while i < chars.count {
    let ch = chars[i]
    if ch == "@" || ch == "＠" {
      let after = String(chars[(i + 1)...])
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
  return cleaned.isEmpty ? content.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
}

func buildGroupMemberPrompt(
  group: GroupChatRecord,
  memberKey: MemberKey,
  memberAlias: String,
  eligible: [EligibleMember],
  rawUserContent: String,
  stageInstruction: String?,
  includeKnowledge: Bool,
  hopDepth: Int = 0
) -> (systemPrompt: String, userPrompt: String, combinedWebPrompt: String) {
  let cleanQ = stripRoutingMentions(rawUserContent, eligible: eligible)
  let myRole = group.memberRoles.first(where: { $0.member == memberKey })?.role.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  let enabledSkills = group.sharedSkills.filter { $0.enabled && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var sys: [String] = []
  if includeKnowledge {
    if !myRole.isEmpty { sys.append("Your group chat role: \(myRole) (please answer mainly from this perspective).") }
    let ctx = group.sharedContext.trimmingCharacters(in: .whitespacesAndNewlines)
    if !ctx.isEmpty { sys.append("[Shared context]\n\(ctx.prefix(3200))") }
    if !enabledSkills.isEmpty {
      let lines = enabledSkills.map { "- \"\($0.name)\": \($0.content)" }.joined(separator: "\n")
      sys.append("[Enabled skills]\n\(lines.prefix(4200))")
    }
  }
  if group.workflowMode == "a2a_relay" && hopDepth < group.maxRelayHops {
    let peers = eligible.filter { $0.key != memberKey }.map { "@\($0.alias)" }
    if !peers.isEmpty {
      sys.append("[A2A relay rules] You are \"\(memberAlias)\". If you need another member to add to or verify your answer, name them at the end of your reply with \(peers.joined(separator: " / ")) to hand off (\(group.maxRelayHops - hopDepth) hops remaining).")
    }
  }
  if let st = stageInstruction?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
    sys.append("[Stage requirements]\n\(st)")
  }
  let sysPrompt = sys.joined(separator: "\n\n")
  if sysPrompt.isEmpty { return ("", cleanQ, cleanQ) }
  let combined = [sysPrompt, "[Current question]\n\(cleanQ)", "(Please answer the \"Current question\" directly; do not repeat the bracketed headings above.)"].joined(separator: "\n\n")
  return (sysPrompt, cleanQ, combined)
}

func buildReviewStageInstruction(stage: String, draftText: String, draftAuthor: String, critiques: [(String, String)] = []) -> String {
  if stage == "draft" {
    return "You are responsible for the \"Draft proposal\" stage: please first provide a clear, actionable first draft or core answer for later cross-review by other members."
  }
  if stage == "critique" {
    return "You are responsible for the \"Cross-review\" stage. Here is the draft proposal submitted by \"\(draftAuthor)\":\n---\n\(draftText.prefix(3500))\n---\nPlease focus on gaps, edge-case risks, or areas for improvement, and suggest concrete improvements."
  }
  let summary = critiques.map { "[Review feedback from \($0.0)]\n\($0.1.prefix(1800))" }.joined(separator: "\n\n")
  return "You are responsible for the \"Final draft\" stage. Here is the draft by \"\(draftAuthor)\" and the review feedback:\n--- Draft ---\n\(draftText.prefix(2500))\n--- Review feedback ---\n\(summary.prefix(4000))\n---\nPlease incorporate the reasonable suggestions and produce the final version."
}

func buildCommanderStageInstruction(
  stage: String,
  commanderAlias: String,
  peers: [(alias: String, role: String)],
  planText: String = "",
  workerAlias: String = "",
  workerRole: String = "",
  workerResults: [(String, String)] = []
) -> String {
  if stage == "dispatch" {
    let roster = peers.enumerated().map { idx, p in
      let roleStr = p.role.isEmpty ? "" : " (role: \(p.role))"
      return "\(idx + 1). @\(p.alias)\(roleStr)"
    }.joined(separator: "\n")
    return [
      "You are the Commander (\(commanderAlias)) for this round. Break the task down and dispatch it to these expert members:",
      roster,
      "Produce a clear task breakdown and assignment plan: for each member (@name), state the sub-task goal, scope boundaries, and deliverables. Keep it concise and actionable.",
    ].joined(separator: "\n")
  }
  if stage == "execute" {
    let roleSuffix = workerRole.isEmpty ? "" : ", role: \(workerRole)"
    return [
      "You are executing the expert sub-task assigned by Commander \"\(commanderAlias)\" (you are \"\(workerAlias)\"\(roleSuffix)).",
      "--- Commander assignment plan ---",
      String(planText.prefix(3200)),
      "---",
      "Focus on your assigned sub-task and your area of expertise. Give solid, verifiable results or analysis; do not repeat other members' parts.",
    ].joined(separator: "\n")
  }
  let resultsText = workerResults.map { "[\($0.0) deliverable]\n\($0.1.prefix(2000))" }.joined(separator: "\n\n")
  return [
    "You are the Commander (\(commanderAlias)); this is the synthesis and decision stage.",
    "--- Your earlier assignment plan ---",
    String(planText.prefix(1600)),
    "--- Expert deliverables ---",
    String(resultsText.prefix(4800)),
    "---",
    "Integrate all expert deliverables, resolve disagreements, fill the gaps, and produce the final actionable conclusion and action list.",
  ].joined(separator: "\n")
}

func buildDiscussionRoundInstruction(
  roundIndex: Int,
  totalRounds: Int,
  memberAlias: String,
  prevRoundReplies: [(String, String)]
) -> String {
  let prevSummary = prevRoundReplies.map { "【\($0.0)】\n\($0.1.prefix(1500))" }.joined(separator: "\n\n")
  let isFinal = roundIndex >= totalRounds
  let tail = isFinal
    ? "This is the final round: converge on the points of disagreement and give your revised final position and practical recommendations (no pleasantries)."
    : "Respond directly to the other members: say what you agree or disagree with, add key missing points, and push the discussion toward an actionable conclusion."
  return [
    "Multi-round discussion, round \(roundIndex)/\(totalRounds) (you are \"\(memberAlias)\"). Here are the members' views from the previous round:",
    "---",
    String(prevSummary.prefix(4200)),
    "---",
    tail,
  ].joined(separator: "\n")
}

func summarizeLatestRound(_ group: GroupChatRecord) -> String? {
  guard let lastUserIdx = group.messages.lastIndex(where: { $0.role == "user" }) else { return nil }
  let userMsg = group.messages[lastUserIdx]
  let replies = group.messages[(lastUserIdx + 1)...].filter { $0.role == "assistant" && $0.status == "done" && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  guard !replies.isEmpty else { return nil }
  let topic = userMsg.content.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).prefix(42)
  var lines = ["[Round summary · \(topic)]"]
  for r in replies {
    let snip = r.content.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).prefix(320)
    let st = r.stageLabel.map { "(\($0))" } ?? ""
    lines.append("- \(r.senderName)\(st): \(snip)")
  }
  return lines.joined(separator: "\n")
}
