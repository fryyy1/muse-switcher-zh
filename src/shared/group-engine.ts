import { AUTO_ROUTE_COOLDOWN_MS, evaluateAccountQuota } from "./quota";
import type {
  ExternalAgentRecord,
  GroupChatRecord,
  GroupSharedSkill,
  MemberKey,
  MemberKind,
  MuseAccountRecord,
} from "./types";

export function memberKeyId(key: MemberKey): string {
  return `${key.kind}:${key.id}`;
}

export function memberKeysEqual(a: MemberKey, b: MemberKey): boolean {
  return a.kind === b.kind && a.id === b.id;
}

export interface EligibleMember {
  key: MemberKey;
  alias: string;
}

function startsWithIgnoreCase(haystack: string, needle: string): number | null {
  if (!needle) return null;
  if (haystack.slice(0, needle.length).toLowerCase() === needle.toLowerCase()) {
    return needle.length;
  }
  return null;
}

function isAsciiAlnum(ch: string | undefined): boolean {
  return Boolean(ch && /^[a-z0-9]$/i.test(ch));
}

/**
 * Parses @all / @全体 / @member mentions from message text.
 */
export function parseAtMentions(
  content: string,
  eligibleMembers: EligibleMember[]
): { mentionAll: boolean; mentionedKeys: MemberKey[]; mentionedChannels: MemberKind[] } {
  const sorted = [...eligibleMembers].sort((a, b) => b.alias.length - a.alias.length);
  const mentionedKeys: MemberKey[] = [];
  const mentionedChannels: MemberKind[] = [];
  let mentionAll = false;

  const channelAliases: Array<[string, MemberKind]> = [
    ["muse", "muse"],
    ["api", "api"],
    ["cli", "cli"],
  ];

  let idx = 0;
  while (idx < content.length) {
    const ch = content[idx];
    if (ch !== "@" && ch !== "＠") {
      idx += 1;
      continue;
    }
    const prev = idx > 0 ? content[idx - 1] : undefined;
    if (isAsciiAlnum(prev)) {
      idx += 1;
      continue;
    }
    const after = content.slice(idx + 1);
    if (
      after.startsWith("全体成员") ||
      after.startsWith("全体") ||
      after.startsWith("所有人") ||
      (startsWithIgnoreCase(after, "all") !== null && !isAsciiAlnum(after[3]))
    ) {
      mentionAll = true;
      idx += 1;
      continue;
    }

    let matchedMember = false;
    for (const item of sorted) {
      const mLen = startsWithIgnoreCase(after, item.alias);
      if (mLen !== null) {
        const lastChar = item.alias[item.alias.length - 1];
        const nextChar = after[mLen];
        if (isAsciiAlnum(lastChar) && isAsciiAlnum(nextChar)) continue;
        if (!mentionedKeys.some((k) => memberKeysEqual(k, item.key))) {
          mentionedKeys.push(item.key);
        }
        idx += 1 + mLen;
        matchedMember = true;
        break;
      }
    }
    if (matchedMember) continue;

    let matchedChannel = false;
    for (const [label, kind] of channelAliases) {
      const mLen = startsWithIgnoreCase(after, label);
      if (mLen !== null && !isAsciiAlnum(after[mLen])) {
        if (!mentionedChannels.includes(kind)) {
          mentionedChannels.push(kind);
        }
        idx += 1 + mLen;
        matchedChannel = true;
        break;
      }
    }
    if (!matchedChannel) idx += 1;
  }

  return { mentionAll, mentionedKeys, mentionedChannels };
}

export function stripRoutingMentions(
  content: string,
  eligibleMembers: EligibleMember[]
): string {
  const aliases = [...eligibleMembers.map((m) => m.alias), "全体成员", "全体", "所有人", "all", "muse", "api", "cli"].sort(
    (a, b) => b.length - a.length
  );

  let out = "";
  let i = 0;
  while (i < content.length) {
    const ch = content[i];
    if ((ch === "@" || ch === "＠") && !(i > 0 && isAsciiAlnum(content[i - 1]))) {
      const after = content.slice(i + 1);
      let matchLen: number | null = null;
      for (const alias of aliases) {
        const len = startsWithIgnoreCase(after, alias);
        if (len !== null) {
          const lastChar = alias[alias.length - 1];
          const nextChar = after[len];
          if (isAsciiAlnum(lastChar) && isAsciiAlnum(nextChar)) continue;
          matchLen = len;
          break;
        }
      }
      if (matchLen !== null) {
        i += 1 + matchLen;
        while (i < content.length && /[ \t、]/.test(content[i])) i += 1;
        continue;
      }
    }
    out += ch;
    i += 1;
  }

  const cleaned = out.replace(/^[\s，,、：:]+/, "").trim();
  return cleaned || content.trim();
}

export interface AutoRouteContext {
  accounts: MuseAccountRecord[];
  externalAgents: ExternalAgentRecord[];
  group: GroupChatRecord;
  busyMemberIds: Set<string>;
  cooldownUntilMs: Map<string, number>;
  videoCooldownUntilMs?: Record<string, number>;
  lastAssignedMs: Map<string, number>;
  stickyChannelAccount: Map<string, MemberKey>;
  nowMs?: number;
}

/**
 * Selects the best available account for a channel (e.g. "muse") by remaining quota,
 * skipping depleted/needs_auth/cooling-down/busy accounts when healthier options exist.
 */
export function selectAutoChannelAccount(
  ctx: AutoRouteContext,
  channel: MemberKind,
  eligibleMembers: EligibleMember[],
  excluded: MemberKey[]
): EligibleMember {
  const now = ctx.nowMs ?? Date.now();
  const channelLabel = channel === "muse" ? "Muse" : channel === "api" ? "OpenAI API" : "Local CLI";
  const candidatesRaw = eligibleMembers.filter(
    (m) => m.key.kind === channel && !excluded.some((ex) => memberKeysEqual(ex, m.key))
  );

  if (candidatesRaw.length === 0) {
    throw new Error(`No members available in the "${channelLabel}" channel`);
  }

  const usable: Array<{
    member: EligibleMember;
    inCooldown: boolean;
    isBusy: boolean;
    tier: number;
    effectiveUsedPercent: number;
    stickyOk: boolean;
    lastAssigned: number;
  }> = [];

  for (const m of candidatesRaw) {
    const latestMsg = [...ctx.group.messages]
      .reverse()
      .find((msg) => msg.role === "assistant" && msg.sender && memberKeysEqual(msg.sender, m.key));
    if (latestMsg?.status === "needs_auth") continue;

    let evalQuota = { depleted: false, stickyOk: true, tier: 3, effectiveUsedPercent: 50 };
    if (m.key.kind === "muse") {
      const acc = ctx.accounts.find((a) => a.id === m.key.id);
      if (!acc || acc.authState === "logged_out") continue;
      evalQuota = evaluateAccountQuota(acc);
    }
    if (evalQuota.depleted) continue;

    const keyStr = memberKeyId(m.key);
    const isBusy =
      ctx.busyMemberIds.has(keyStr) ||
      ctx.group.messages.some(
        (msg) =>
          msg.sender &&
          memberKeysEqual(msg.sender, m.key) &&
          (msg.status === "queued" || msg.status === "sending" || msg.status === "streaming")
      );
    const videoCdUntil = m.key.kind === "muse" ? Number(ctx.videoCooldownUntilMs?.[m.key.id] ?? 0) : 0;
    const inCooldown = (ctx.cooldownUntilMs.get(keyStr) ?? 0) > now || (Number.isFinite(videoCdUntil) && videoCdUntil > now);
    const lastAssigned = ctx.lastAssignedMs.get(keyStr) ?? 0;

    usable.push({
      member: m,
      inCooldown,
      isBusy,
      tier: evalQuota.tier,
      effectiveUsedPercent: evalQuota.effectiveUsedPercent,
      stickyOk: evalQuota.stickyOk,
      lastAssigned,
    });
  }

  if (usable.length === 0) {
    throw new Error(`All accounts in the "${channelLabel}" channel are out of quota or awaiting authorization`);
  }

  const stickyKey = ctx.stickyChannelAccount.get(`${ctx.group.id}:${channel}`);
  if (stickyKey) {
    const sticky = usable.find((c) => memberKeysEqual(c.member.key, stickyKey));
    if (sticky && !sticky.isBusy && !sticky.inCooldown && sticky.stickyOk) {
      return sticky.member;
    }
  }

  usable.sort((a, b) => {
    if (a.inCooldown !== b.inCooldown) return a.inCooldown ? 1 : -1;
    if (a.isBusy !== b.isBusy) return a.isBusy ? 1 : -1;
    if (a.tier !== b.tier) return a.tier - b.tier;
    if (a.effectiveUsedPercent !== b.effectiveUsedPercent) {
      return a.effectiveUsedPercent - b.effectiveUsedPercent;
    }
    return a.lastAssigned - b.lastAssigned;
  });

  return usable[0].member;
}

export function buildGroupMemberPrompt(params: {
  group: GroupChatRecord;
  memberKey: MemberKey;
  memberAlias: string;
  eligibleMembers: EligibleMember[];
  rawUserContent: string;
  stageInstruction?: string | null;
  includeKnowledge: boolean;
  hopDepth?: number;
  extraSkills?: GroupSharedSkill[];
}): { systemPrompt: string; userPrompt: string; combinedWebPrompt: string } {
  const {
    group,
    memberKey,
    memberAlias,
    eligibleMembers,
    rawUserContent,
    stageInstruction,
    includeKnowledge,
    hopDepth = 0,
    extraSkills = [],
  } = params;

  const cleanQuestion = stripRoutingMentions(rawUserContent, eligibleMembers);
  const myRole = group.memberRoles.find((r) => memberKeysEqual(r.member, memberKey))?.role.trim() || "";
  const allSkills = [...group.sharedSkills, ...extraSkills].filter((s) => s.enabled && s.content.trim());

  const sysSections: string[] = [];
  if (includeKnowledge) {
    if (myRole) {
      sysSections.push(`Your group chat role: ${myRole} (please answer mainly from this perspective).`);
    }
    if (group.sharedContext.trim()) {
      sysSections.push(`[Shared context]\n${group.sharedContext.trim().slice(0, 3200)}`);
    }
    if (allSkills.length > 0) {
      const lines = allSkills.map((sk) => `- "${sk.name.trim()}": ${sk.content.trim()}`);
      sysSections.push(`[Enabled skills]\n${lines.join("\n").slice(0, 4200)}`);
    }
  }

  if (group.workflowMode === "a2a_relay") {
    const peers = eligibleMembers
      .filter((m) => !memberKeysEqual(m.key, memberKey))
      .map((m) => `@${m.alias}`);
    if (peers.length > 0 && hopDepth < group.maxRelayHops) {
      sysSections.push(
        `[A2A relay rules] You are "${memberAlias}". If you need another member to continue, add to, or verify your answer, mention them at the end of your reply with ${peers.join(" / ")} (${group.maxRelayHops - hopDepth} relay hop(s) remaining); if your conclusion is complete, no mention is needed.`
      );
    }
  }

  const stageClean = (stageInstruction || "").trim();
  if (stageClean) {
    sysSections.push(`[Stage requirements]\n${stageClean}`);
  }

  const systemPrompt = sysSections.join("\n\n");
  const userPrompt = cleanQuestion;

  if (!systemPrompt) {
    return { systemPrompt: "", userPrompt, combinedWebPrompt: userPrompt };
  }

  const combinedWebPrompt = [
    systemPrompt,
    `[Current question]\n${userPrompt}`,
    "(Answer the 'Current question' directly; do not repeat the bracketed headings above)",
  ].join("\n\n");

  return { systemPrompt, userPrompt, combinedWebPrompt };
}

export function buildReviewStageInstruction(
  stage: "draft" | "critique" | "synthesis",
  draftText: string,
  draftAuthor: string,
  critiques: Array<{ author: string; content: string }> = []
): string {
  if (stage === "draft") {
    return "You are responsible for the 'Draft proposal' stage: first provide a clear, actionable first draft or core answer for other members to cross-review.";
  }
  if (stage === "critique") {
    return [
      `You are responsible for the "Cross-review" stage. Here is the draft proposal submitted by "${draftAuthor}":`,
      "---",
      draftText.slice(0, 3500),
      "---",
      "Focus on gaps, edge-case risks, flawed assumptions, or areas for improvement in this draft, and suggest specific improvements.",
    ].join("\n");
  }
  const critiqueSummary = critiques
    .map((c) => `[Review feedback from ${c.author}]\n${c.content.slice(0, 1800)}`)
    .join("\n\n");
  return [
    `You are responsible for the "Final synthesis" stage. Here is the draft proposal by "${draftAuthor}" along with the review feedback:`,
    "--- Draft ---",
    draftText.slice(0, 2500),
    "--- Review feedback ---",
    critiqueSummary.slice(0, 4000),
    "---",
    "Incorporate the reasonable suggestions, fix the issues found, and produce the final conclusion.",
  ].join("\n");
}

export function buildCommanderStageInstruction(
  stage: "dispatch" | "execute" | "synthesize",
  commanderAlias: string,
  peers: Array<{ alias: string; role: string }>,
  planText = "",
  workerAlias = "",
  workerRole = "",
  workerResults: Array<{ author: string; content: string }> = []
): string {
  if (stage === "dispatch") {
    const roster = peers
      .map((p, idx) => `${idx + 1}. @${p.alias}${p.role ? ` (role: ${p.role})` : ""}`)
      .join("\n");
    return [
      `You are the Commander (${commanderAlias}) for this round. Break the task down and dispatch it to these expert members:`,
      roster,
      "Produce a clear task breakdown and assignment plan: for each member (@name), state the sub-task goal, scope boundaries, and deliverables. Keep it concise and actionable.",
    ].join("\n");
  }
  if (stage === "execute") {
    return [
      `You are executing the expert sub-task assigned by Commander "${commanderAlias}" (you are "${workerAlias}"${workerRole ? `, role: ${workerRole}` : ""}).`,
      "--- Commander assignment plan ---",
      planText.slice(0, 3200),
      "---",
      "Focus on your assigned sub-task and your area of expertise. Give solid, verifiable results or analysis; do not repeat other members' parts.",
    ].join("\n");
  }
  const resultsText = workerResults
    .map((r) => `[${r.author} deliverable]\n${r.content.slice(0, 2000)}`)
    .join("\n\n");
  return [
    `You are the Commander (${commanderAlias}); this is the synthesis and decision stage.`,
    "--- Your earlier assignment plan ---",
    planText.slice(0, 1600),
    "--- Expert deliverables ---",
    resultsText.slice(0, 4800),
    "---",
    "Integrate all expert deliverables, resolve disagreements, fill the gaps, and produce the final actionable conclusion and action list.",
  ].join("\n");
}

export function buildDiscussionRoundInstruction(
  roundIndex: number,
  totalRounds: number,
  memberAlias: string,
  prevRoundReplies: Array<{ author: string; content: string }>
): string {
  const prevSummary = prevRoundReplies
    .map((r) => `【${r.author}】\n${r.content.slice(0, 1500)}`)
    .join("\n\n");
  const isFinal = roundIndex >= totalRounds;
  return [
    `Multi-round discussion, round ${roundIndex}/${totalRounds} (you are "${memberAlias}"). Here are the members' views from the previous round:`,
    "---",
    prevSummary.slice(0, 4200),
    "---",
    isFinal
      ? "This is the final round: converge on the points of disagreement and give your revised final position and practical recommendations (no pleasantries)."
      : "Respond directly to the other members: say what you agree or disagree with, add key missing points, and push the discussion toward an actionable conclusion.",
  ].join("\n");
}

export function summarizeLatestRoundForContext(group: GroupChatRecord): string | null {
  let lastUserIdx = -1;
  for (let i = group.messages.length - 1; i >= 0; i -= 1) {
    if (group.messages[i].role === "user") {
      lastUserIdx = i;
      break;
    }
  }
  if (lastUserIdx < 0) return null;
  const userMsg = group.messages[lastUserIdx];
  const replies = group.messages
    .slice(lastUserIdx + 1)
    .filter((m) => m.role === "assistant" && m.status === "done" && m.content.trim());
  if (replies.length === 0) return null;

  const topic = userMsg.content.replace(/\s+/g, " ").trim().slice(0, 42);
  const lines = [`[Summary of this round's conclusions · ${topic}]`];
  for (const rep of replies) {
    const snippet = rep.content.replace(/\s+/g, " ").trim().slice(0, 320);
    const stageTag = rep.stageLabel ? `(${rep.stageLabel})` : "";
    lines.push(`- ${rep.senderName}${stageTag}: ${snippet}`);
  }
  return lines.join("\n");
}

export { AUTO_ROUTE_COOLDOWN_MS };
