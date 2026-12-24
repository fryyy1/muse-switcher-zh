export type MemberKind = "muse" | "api" | "cli";
export type AuthState = "unknown" | "authenticated" | "logged_out";
export type ThemeMode = "system" | "light" | "dark";
export type LanguageMode = "auto" | "zh-CN" | "en-US" | "id-ID";
export type AppSection = "dashboard" | "accounts" | "groups" | "skills_plugins" | "usage" | "sync" | "settings";

export interface ScheduledTaskItem {
  id: string;
  accountId: string;
  accountAlias: string;
  title: string;
  schedule: string;
  status: string;
  nextRun?: string | null;
  source?: string | null;
}

export interface SharedCapabilityItem {
  id: string;
  kind: "skill" | "mcp";
  name: string;
  description: string;
  content?: string;
  mcpUrl?: string;
  mcpTransport?: string;
  mcpCommand?: string;
  sourceAccountId: string;
  sourceAccountAlias: string;
  syncedAccountIds: string[];
  updatedAtMs: number;
}

export interface MemberKey {
  kind: MemberKind;
  id: string;
}

export interface QuotaDetail {
  planLabel: string;
  planValue: string;
  planSubtext: string | null;
  planUsedPercent: number | null;
  extraLabel: string | null;
  extraValue: string | null;
  extraSubtext: string | null;
  extraUsedPercent: number | null;
}

export interface MuseAccountRecord {
  id: string;
  alias: string;
  email: string | null;
  displayName: string | null;
  note: string;
  createdAtMs: number;
  autoAlias: boolean;
  proxyUrl: string | null;
  timezone: string | null;
  avatarUrl: string | null;
  quotaText: string | null;
  quotaPercent: number | null;
  quotaDetail: QuotaDetail | null;
  authState: AuthState;
  cookieExpiresAtMs: number | null;
  cookieSessionOnly: boolean;
  lastSyncedAtMs: number | null;
  pinned?: boolean;
  tags?: string[];
  /** Per-account auto-approve opt-in, default off. Local only.
   * Boolean mirror of autoApproveMode; legacy ON means "filtered". */
  autoApprove?: boolean;
  autoApproveMode?: "off" | "filtered" | "full";
  /** macOS only: WKWebsiteDataStore identifier when rotated away from
   * the account id by a proxy change. Absent = the account id. */
  dataStoreId?: string | null;
}

export interface AutoApproveLogEntry {
  id: string;
  accountId: string;
  alias: string;
  atMs: number;
  label: string;
  /** Which mode clicked ("filtered" | "full"); absent in old entries. */
  mode?: string;
}

export interface QuickPromptRecord {
  id: string;
  label: string;
  content: string;
}

export interface AccountPageError {
  accountId: string;
  message: string;
}

export interface AccountBotState {
  accountId: string;
  status: "idle" | "working" | "needs_auth";
  autoApproveCount?: number;
}

/** Live per-account proxy state (card + sub-bar badge). `label` is
 * scheme://host:port, never credentials. */
export interface AccountProxyState {
  accountId: string;
  state: "saved" | "applying" | "on" | "active" | "mismatch" | "error";
  label: string;
  exitIp?: string | null;
  message?: string | null;
}

export interface ProxyExitResult {
  ok: boolean;
  state: "active" | "mismatch" | "error" | "off";
  label: string;
  exitIp: string | null;
  expectedIp: string | null;
  message: string;
}

export interface DownloadItemRecord {
  id: string;
  filename: string;
  path: string;
  receivedBytes: number;
  totalBytes: number;
  status: "downloading" | "done" | "error" | "canceled";
  error?: string | null;
  updatedAtMs: number;
}

export type ExternalAgentKind = "openai_api" | "local_cli";

export interface ExternalAgentRecord {
  id: string;
  kind: ExternalAgentKind;
  name: string;
  baseUrl: string;
  apiKey: string;
  model: string;
  command: string;
  args: string[];
  workdir: string | null;
  createdAtMs: number;
}

export type ByokUsageSource = "external_api" | "group_chat";

export interface MuseAccountDayUsage {
  accountId: string;
  alias: string;
  turns: number;
  estimatedInputTokens: number;
  estimatedOutputTokens: number;
  quotaDeltaPercent: number;
  lastSeenUsedPercent: number | null;
}

export interface ByokModelDayUsage {
  source: ByokUsageSource;
  providerId: string;
  providerName: string;
  model: string;
  requests: number;
  inputTokens: number;
  outputTokens: number;
  totalTokens: number;
  exactRequests: number;
}

export interface UsageDayBucket {
  date: string; // YYYY-MM-DD
  museAccounts: Record<string, MuseAccountDayUsage>;
  byokModels: Record<string, ByokModelDayUsage>;
}

export interface UsageHourBucket {
  /** UTC epoch hour start in ms (Math.floor(nowMs / 3_600_000) * 3_600_000) */
  hourStartMs: number;
  museAccounts: Record<string, MuseAccountDayUsage>;
  byokModels: Record<string, ByokModelDayUsage>;
}

export interface UsageLedger {
  version: number;
  updatedAtMs: number;
  days: UsageDayBucket[];
  hours?: UsageHourBucket[];
}

export type SkillScope = "global" | "muse_chat" | "group_chat";

export interface SkillRecord {
  id: string;
  name: string;
  slug: string;
  description: string;
  category: string;
  content: string;
  enabled: boolean;
  scope: SkillScope;
  sourcePath: string | null;
  pluginId: string | null;
  updatedAtMs: number;
}

export interface PluginSlashCommand {
  command: string;
  title: string;
  description: string;
  template: string;
}

export interface PluginWebhookAction {
  id: string;
  name: string;
  description: string;
  url: string;
  method: "POST" | "GET";
  headers: Record<string, string>;
  bodyTemplate: string;
  insertMode: "append_composer" | "copy" | "notify";
}

export interface PluginRecord {
  id: string;
  name: string;
  version: string;
  description: string;
  author: string;
  builtin: boolean;
  enabled: boolean;
  category: "automation" | "ui" | "prompt" | "connector" | "bundle";
  config: Record<string, unknown>;
  customCss?: string;
  slashCommands?: PluginSlashCommand[];
  webhooks?: PluginWebhookAction[];
  bundledSkills?: Array<{
    name: string;
    slug?: string;
    description: string;
    category?: string;
    content: string;
  }>;
  updatedAtMs: number;
}

export type GroupReplyStatus =
  | "queued"
  | "sending"
  | "streaming"
  | "done"
  | "stopped"
  | "needs_auth"
  | "error";

export interface GroupChatAttachment {
  id: string;
  kind?: "image";
  mimeType: string;
  dataUrl: string;
  name?: string | null;
  sizeBytes?: number | null;
}

export interface GroupQuoteRef {
  messageId: string;
  senderName: string;
  snippet: string;
}

export interface GroupSharedSkill {
  id: string;
  name: string;
  description: string;
  content: string;
  enabled: boolean;
  globalSkillId?: string | null;
}

export interface GroupMemberRole {
  member: MemberKey;
  role: string;
}

export type GroupWorkflowMode = "parallel" | "review" | "a2a_relay" | "commander";

export interface GroupThreadBinding {
  member: MemberKey;
  threadUrl: string;
  updatedAtMs: number;
}

export interface GroupChatMessage {
  id: string;
  role: "user" | "assistant";
  sender: MemberKey | null;
  senderName: string;
  content: string;
  createdAtMs: number;
  status: GroupReplyStatus;
  targets: MemberKey[];
  error: string | null;
  stageLabel?: string | null;
  hopDepth?: number;
  autoRoutedChannel?: string | null;
  attachments?: GroupChatAttachment[];
  quote?: GroupQuoteRef | null;
}

export interface GroupChatRecord {
  id: string;
  name: string;
  members: MemberKey[];
  createdAtMs: number;
  messages: GroupChatMessage[];
  sharedContext: string;
  sharedSkills: GroupSharedSkill[];
  memberRoles: GroupMemberRole[];
  workflowMode: GroupWorkflowMode;
  maxRelayHops: number;
  threadBindings: GroupThreadBinding[];
}

export interface SiteAdapterConfig {
  id: string;
  name: string;
  hostPatterns: string[];
  composerSelectors: string[];
  sendButtonSelectors: string[];
  stopButtonSelectors: string[];
  messageListSelectors: string[];
  assistantMessageSelectors: string[];
  newChatSelectors: string[];
  newChatUrl: string | null;
  threadUrlPatterns: string[];
  transientStatusWords: string[];
  chatApiPatterns: string[];
  preferEnterSubmit: boolean;
  asyncAgent: boolean;
}

export interface SiteAdaptersSnapshot {
  adapters: SiteAdapterConfig[];
  hasOverrides: boolean;
  overrideJson: string;
}

export interface WebDavConfig {
  url: string;
  username: string;
  password: string;
  filename: string;
}

export interface RelayConfig {
  enabled: boolean;
  port: number;
  token: string;
  relayUrl: string;
  roomId: string;
  e2eeKey: string;
  mobileBaseUrl: string;
}

export interface RelayState {
  running: boolean;
  port: number;
  lanUrls: string[];
  pairUrl: string | null;
  remoteConnected: boolean;
  remotePairUrl: string | null;
  lastClientAtMs: number | null;
  connectedPeers: number;
  error: string | null;
}

export interface AppSettings {
  theme: ThemeMode;
  language?: LanguageMode;
  minimizeToTray: boolean;
  globalShortcut: string;
  autoApprove: boolean;
  isolateSameProxyKeepAlive: boolean;
  sameProxyWarmLimit?: number;
  pauseBackgroundConnections?: boolean;
  desktopNotifications?: boolean;
  silentSyncIntervalMins: number;
  skillsWatchDir: string;
  downloadDir?: string;
  webdav: WebDavConfig;
  autoCheckUpdates?: boolean;
  relay?: RelayConfig;
}

export type UpdateStatusKind =
  | "idle"
  | "checking"
  | "available"
  | "up_to_date"
  | "downloading"
  | "installing"
  | "error";

export interface UpdateState {
  status: UpdateStatusKind;
  currentVersion: string;
  latestVersion: string | null;
  hasUpdate: boolean;
  releaseTitle: string | null;
  releaseNotes: string | null;
  releaseUrl: string | null;
  downloadUrl: string | null;
  assetName: string | null;
  assetSize: number | null;
  assetSha256?: string | null;
  publishedAt: string | null;
  checkedAtMs: number | null;
  progress: number;
  message: string | null;
}

export interface ProxyTestResult {
  ok: boolean;
  latencyMs: number;
  statusCode: number | null;
  targetHost: string;
  usedProxy: boolean;
  message: string;
  /**
   * Exit IP observed through the tested proxy chain itself. Absent/null
   * when no proxy was configured (the lookup is not run at all then) or
   * when the lookup failed — see exitIpError. Never filled from a direct
   * connection as a fallback.
   */
  exitIp?: string | null;
  /** Two-letter country code for the exit IP, when the endpoint gives one. */
  exitCountry?: string | null;
  /**
   * Why the exit IP lookup failed, with proxy credentials redacted.
   * Separate from `ok`, which still describes muse.ai connectivity only.
   */
  exitIpError?: string | null;
}

export interface CookieSpec {
  name: string;
  value: string;
  domain: string;
  path: string;
  secure: boolean;
  httpOnly: boolean;
  sameSite?: "lax" | "strict" | "none" | "unspecified";
  expirationDate?: number;
  hostOnly?: boolean;
  session?: boolean;
}

export interface CookieExpirySummary {
  expiresAtMs: number | null;
  sessionOnly: boolean;
}

export interface SyncImportSummary {
  addedAccounts: number;
  updatedAccounts: number;
  importedCookieAccounts: number;
  mergedGroups: number;
  mergedExternalAgents: number;
  mergedSkills: number;
  mergedPlugins: number;
}

export interface WebDavTestResult {
  ok: boolean;
  remoteUrl: string;
  fileExists: boolean;
  message: string;
}

export interface WebDavPushResult {
  remoteUrl: string;
  accountCount: number;
  cookieAccountCount: number;
  sizeBytes: number;
}

export interface MuseStoreFile {
  version: number;
  accounts: MuseAccountRecord[];
  lastActiveAccountId: string | null;
  groupChats: GroupChatRecord[];
  externalAgents: ExternalAgentRecord[];
  usageLedger?: UsageLedger;
  skills: SkillRecord[];
  plugins: PluginRecord[];
  siteAdapterOverrides: SiteAdapterConfig[];
  settings: AppSettings;
}

export interface ManagerSnapshot {
  platform: string;
  appVersion: string;
  activeSection: AppSection;
  accounts: MuseAccountRecord[];
  activeAccountId: string | null;
  warmAccountIds: string[];
  accountErrors: AccountPageError[];
  accountBotStates?: AccountBotState[];
  proxyStates?: AccountProxyState[];
  syncingAccountIds?: string[];
  groupChats: GroupChatRecord[];
  activeGroupId: string | null;
  externalAgents: ExternalAgentRecord[];
  usageLedger?: UsageLedger;
  skills: SkillRecord[];
  plugins: PluginRecord[];
  quickPrompts?: QuickPromptRecord[];
  siteAdapters: SiteAdaptersSnapshot;
  settings: AppSettings;
  globalShortcutActive: boolean;
  globalShortcutError: string | null;
  notice: string | null;
  userDataDir: string;
  skillsDir: string;
  updateState?: UpdateState;
  downloads?: DownloadItemRecord[];
  relayState?: RelayState;
  autoApproveLog?: AutoApproveLogEntry[];
}
