import SwiftUI
import UIKit

/// Shared design language for the whole app: one place for account colors,
/// quota colors, cards, avatars and quota meters so the dashboard, the
/// account switcher and the add-account sheet all look like one app.
///
/// Surfaces always come from semantic system colors (grouped backgrounds),
/// never hardcoded white/black, so dark mode works without a second palette.
/// The only fixed colors are the hero gradient and each account's own color.
enum AppTheme {
    static let cardCornerRadius: CGFloat = 20

    /// Gradient used for the dashboard summary card and the add-account header.
    static let heroGradient = LinearGradient(
        colors: [Color.indigo, Color.blue],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Quota color by how much is LEFT: comfortable, getting low, almost out.
    /// Orange instead of yellow for the middle step — yellow text and bars
    /// are hard to read on a light card.
    static func quotaColor(remainingPercent: Int) -> Color {
        if remainingPercent <= 10 { return .red }
        if remainingPercent <= 30 { return .orange }
        return .green
    }

    static func clampedPercent(_ percent: Int) -> Int {
        min(max(percent, 0), 100)
    }

    /// "5 min. ago", "2 hr. ago", "yesterday" — same style everywhere.
    static func relativeText(for date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: UserDefaults.standard.string(forKey: "appLanguage") ?? "zh-Hans")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

extension QuotaSnapshot {
    /// Percent left for display, derived from percent used when the page
    /// only reported usage. Clamped so a weird page reading can never
    /// produce a bar wider than its track.
    var displayPlanRemainingPercent: Int? {
        if let remaining = planRemainingPercent {
            return AppTheme.clampedPercent(remaining)
        }
        if let used = planUsedPercent {
            return AppTheme.clampedPercent(100 - used)
        }
        return nil
    }

    var displayExtraRemainingPercent: Int? {
        if let remaining = extraRemainingPercent {
            return AppTheme.clampedPercent(remaining)
        }
        if let used = extraUsedPercent {
            return AppTheme.clampedPercent(100 - used)
        }
        return nil
    }
}

extension Color {
    /// Hex like "#3B82F6" or "3B82F6". `brightness` below 1 darkens the
    /// color, which is how the avatar gradient gets its deep end from the
    /// single color stored on the account.
    init(hex: String, brightness: Double = 1) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let red = Double((int >> 16) & 0xFF) / 255 * brightness
        let green = Double((int >> 8) & 0xFF) / 255 * brightness
        let blue = Double(int & 0xFF) / 255 * brightness
        self.init(red: red, green: green, blue: blue)
    }
}

extension View {
    /// The standard card surface: semantic grouped background, hairline
    /// border, soft shadow. Looks right in light and dark mode.
    func appCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
        return self
            .background(shape.fill(Color(uiColor: .secondarySystemGroupedBackground)))
            .overlay(shape.stroke(Color.primary.opacity(0.06), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 2)
    }
}

/// Round avatar with the account's initial over a gradient of its color,
/// plus a small status dot (green = session cookies saved, gray = none).
struct AccountAvatar: View {
    let account: MuseAccount
    var size: CGFloat = 52
    var showsStatus: Bool = true

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: account.colorHex),
                            Color(hex: account.colorHex, brightness: 0.68)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Text(initial)
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if showsStatus {
                Circle()
                    .fill(account.isLoggedIn ? Color.green : Color(uiColor: .systemGray3))
                    .frame(width: max(size * 0.28, 9), height: max(size * 0.28, 9))
                    .overlay(
                        Circle().stroke(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2)
                    )
            }
        }
        .accessibilityHidden(true)
    }

    private var initial: String {
        let trimmed = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }
}

/// A quota bar that fills with what is LEFT, colored by how much remains.
struct QuotaBar: View {
    let remainingPercent: Int
    var height: CGFloat = 8
    /// White track/bar for the colored big account card, where the
    /// semantic colors would wash out.
    var onDark: Bool = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(onDark ? Color.white.opacity(0.3) : Color.primary.opacity(0.08))
                Capsule()
                    .fill(onDark ? Color.white : AppTheme.quotaColor(remainingPercent: remainingPercent))
                    .frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: height)
        .animation(.easeInOut(duration: 0.35), value: remainingPercent)
        .accessibilityHidden(true)
    }

    private var fraction: CGFloat {
        CGFloat(AppTheme.clampedPercent(remainingPercent)) / 100
    }
}

/// One quota line, readable at a glance: label and "% left" on top, the bar
/// under it, then the page's own value and reset/subtext as a caption.
///
/// When the page gave no percentage at all, the bar is dropped and the raw
/// value takes the "% left" spot instead of inventing a number.
struct QuotaMeter: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let label: String
    let value: String
    let subtext: String?
    let remainingPercent: Int?
    var onDark: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L(label))
                    .lineLimit(1)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(onDark ? Color.white : Color.primary)
                Spacer(minLength: 8)
                if let remaining = remainingPercent {
                    Text(String(format: L("%@%% left"), "\(remaining)"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(onDark ? Color.white : AppTheme.quotaColor(remainingPercent: remaining))
                        .monospacedDigit()
                } else if !value.isEmpty {
                    Text(value)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(onDark ? Color.white : Color.primary)
                        .multilineTextAlignment(.trailing)
                }
            }
            // Bar and detail line are always present (empty track
            // / blank caption when unknown) so a meter is exactly
            // as tall before its info loads as after.
            QuotaBar(remainingPercent: remainingPercent ?? 0, onDark: onDark)
            Text(detailText ?? " ")
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(onDark ? Color.white.opacity(0.85) : Color.secondary)
        }
    }

    /// The page's own words under the bar: its value (unless that value is
    /// already shown in place of a missing percentage) and its subtext,
    /// e.g. a reset time.
    private var detailText: String? {
        var parts: [String] = []
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if remainingPercent != nil, !trimmedValue.isEmpty {
            parts.append(trimmedValue)
        }
        if let subtext = subtext {
            let trimmedSubtext = subtext.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedSubtext.isEmpty {
                parts.append(trimmedSubtext)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Compact quota readout for list rows (the account switcher): percent left
/// over a short bar, or a quiet placeholder when nothing was checked yet.
struct QuotaMiniReadout: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let snapshot: QuotaSnapshot?

    var body: some View {
        if let snapshot = snapshot {
            if let remaining = snapshot.displayPlanRemainingPercent {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(String(format: L("%@%% left"), "\(remaining)"))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.quotaColor(remainingPercent: remaining))
                        .monospacedDigit()
                    QuotaBar(remainingPercent: remaining, height: 5)
                        .frame(width: 64)
                }
            } else {
                Text(snapshot.planValue)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        } else {
            Text(L("No quota yet"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Language (简体中文 / English / Bahasa Indonesia)

/// App language, stored in UserDefaults under "appLanguage"
/// ("zh-Hans" default in this Chinese build, "en", or "id"). Views read it through
/// `@AppStorage("appLanguage")` so changing it re-renders them
/// right away; `L(_:)` below reads the same key for the lookup.
/// Only this app's own UI text goes through `L(_:)` — approval /
/// quota matching against muse.ai page text is untouched.
enum AppLanguage: String, CaseIterable {
    case zhHans = "zh-Hans"
    case en
    case id

    var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        case .id: return "Bahasa Indonesia"
        }
    }
}

/// App appearance, stored in UserDefaults under "appAppearance"
/// ("system" default, "light", or "dark"). ContentView applies it
/// with `preferredColorScheme`, so picking one in Pengaturan takes
/// effect immediately on every tab and sheet; "system" passes nil
/// and follows the iPhone's own setting.
enum AppAppearance: String, CaseIterable {
    case system
    case light
    case dark

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var label: String {
        switch self {
        case .system: return L("System")
        case .light: return L("Light")
        case .dark: return L("Dark")
        }
    }
}

/// Localizes one hardcoded English UI string. English (and any
/// string missing from the Indonesian dictionary) falls back to
/// the string itself, so untranslated text still shows in English
/// instead of breaking. Format strings keep their `%@`
/// placeholders in both languages and are filled by the caller
/// with `String(format:)`.
func L(_ en: String) -> String {
    // Unset means a fresh install of this Chinese build: default to zh-Hans.
    switch UserDefaults.standard.string(forKey: "appLanguage") ?? AppLanguage.zhHans.rawValue {
    case AppLanguage.zhHans.rawValue:
        return AppLocalization.simplifiedChinese[en] ?? en
    case AppLanguage.id.rawValue:
        return AppLocalization.indonesian[en] ?? en
    default:
        return en
    }
}

enum AppLocalization {
    static let simplifiedChinese: [String: String] = [
        "Search messages": "搜索消息",
        "Compare view": "对比视图",
        "Compare view — replies side by side": "对比视图 — 并排查看回复",
        "Swipe sideways to see every reply. Tap Adopt to make one the shared baseline for the next round.": "横向滑动查看每条回复。点“采用”可将其设为下一轮的共同基准。",
        "No member replies yet. Send a question and replies will appear side by side here.": "暂无成员回复。发送问题后，回复会在这里并排显示。",
        "No replies match the search. Clear the search to see replies side by side.": "没有回复符合搜索条件。清除搜索即可并排查看回复。",
        "Waiting for member replies…": "正在等待成员回复…",
        "List view": "列表视图",
        "Export as Markdown": "导出为 Markdown",
        "Export failed": "导出失败",
        "Adopt": "采用",
        "Adopted": "已采用",
        "Adopted baseline": "已采用的基准",
        "Share this proxy with another account?": "要与另一个账号共享此代理吗？",
        "Share anyway": "仍要共享",
        "Account(s) %@ already use this proxy. Sharing one exit IP can link the accounts.": "账号 %@ 已在使用此代理。共享同一个出口 IP 可能会关联这些账号。",
        "Commander": "指挥者",
        "Stopped": "已停止",
        "Quote": "引用",
        "Replying to": "回复",
        "Replying to %@": "回复 %@",
        "Clear quote": "清除引用",
        "Photo": "照片",
        "%@ photo(s)": "%@ 张照片",
        "%@ photo(s) attached": "已附加 %@ 张照片",
        "1 round": "1 轮",
        "%@ rounds": "%@ 轮",
        "Members reply to each other each extra round — quota multiplies.": "每多一轮，成员都会互相回复 — 额度消耗成倍增加。",
        "Share latest round as PNG": "将最新一轮分享为 PNG",
        "Share all as long PNG": "将全部内容分享为长图 PNG",
        "Apply scenario template": "应用场景模板",
        "Template applied: %@": "已应用模板：%@",
        "A template sets Commander mode, member roles in order, and shared context. Apply it in the thread after saving if you want roles written immediately.": "模板会设置指挥者模式、按顺序排列的成员角色和共享上下文。如想立即写入角色，请保存后在对话中应用它。",
        "First target is commander: it assigns sub-tasks, the rest execute in parallel, then the commander synthesizes. Member order matters.": "第一个目标是指挥者：它分配子任务，其余成员并行执行，最后由指挥者汇总。成员顺序很重要。",
        "First member commands: assigns sub-tasks, others execute in parallel, commander synthesizes.": "第一个成员负责指挥：分配子任务，其他成员并行执行，指挥者汇总。",
        "Commander needs at least two members — the first commands, the rest execute.": "指挥者模式至少需要两名成员 — 第一名指挥，其余执行。",
        "Commander dispatch": "指挥者分派",
        "Commander task": "指挥者任务",
        "Commander synthesis": "指挥者汇总",
        "Diagram": "图表",
        "Source": "源码",
        "Share failed": "分享失败",
        "Usage, last 24 hours": "最近 24 小时用量",
        "+%@%% plan quota": "+%@%% 套餐额度",
        "Observed from plan-quota increases between readings on this iPhone. A reset or a missed reading is never counted as usage.": "根据本 iPhone 上两次读数之间套餐额度的增幅推算。重置或漏读绝不会计为用量。",
        "Scheduled tasks": "定时任务",
        "None detected yet. Open an account — tasks the page itself loads are listed here, per account.": "尚未检测到。打开一个账号 — 页面本身加载的任务会按账号列在这里。",
        "Cancel": "取消",
        "Done": "完成",
        "Save": "保存",
        "Edit": "编辑",
        "Close": "关闭",
        "Open": "打开",
        "Later": "稍后",
        "Update": "更新",
        "Share": "分享",
        "Dismiss": "忽略",
        "Create": "创建",
        "Select": "选择",
        "Rename": "重命名",
        "Remove": "移除",
        "Copy": "复制",
        "Copied": "已复制",
        "Retry": "重试",
        "Stop": "停止",
        "Name": "名称",
        "Account": "账号",
        "Accounts": "账号",
        "Dashboard": "仪表盘",
        "Language": "语言",
        "Type": "类型",
        "Enabled": "已启用",
        "Description": "描述",
        "Instructions": "指令",
        "Members": "成员",
        "Archive": "归档",
        "Running": "运行中",
        "Selected": "已选中",
        "Status": "状态",
        "Proxy": "代理",
        "Not selected": "未选中",
        "Member": "成员",
        "Full": "Full（全部允许）",
        "Filtered": "Filtered（过滤）",
        "Additional tokens": "额外 tokens",
        "No quota yet": "暂无额度",
        "Quota not checked yet": "尚未检查额度",
        "Quota": "额度",
        "Logged in": "已登录",
        "Not logged in": "未登录",
        "Sign in": "登录",
        "Current account": "当前账号",
        "Opening account…": "正在打开账号…",
        "This account no longer exists.": "该账号已不存在。",
        "Back to dashboard": "返回仪表盘",
        "All accounts and quota": "全部账号与额度",
        "Switch account": "切换账号",
        "Next account": "下一个账号",
        "Previous account": "上一个账号",
        "Swipe up or down to change account": "上下滑动切换账号",
        "Reload": "重新加载",
        "Reload page": "重新加载页面",
        "Refresh quota": "刷新额度",
        "More actions": "更多操作",
        "☀️ Keep-awake on — screen stays on for auto-approve": "☀️ 保持唤醒已开启 — 屏幕常亮以便自动批准",
        "Keep-awake on, screen stays on for auto-approve": "保持唤醒已开启，屏幕常亮以便自动批准",
        "Add account": "添加账号",
        "Import backup": "导入备份",
        "Delete account?": "删除账号？",
        "The account, its saved session cookies and its quota are removed from this iPhone. This cannot be undone.": "该账号、其保存的会话 cookie 和额度将从这台 iPhone 上移除。此操作无法撤销。",
        "Filtered — danger cards stay manual": "Filtered — 危险卡片保持手动处理",
        "Full — allow everything": "Full — 允许一切",
        "Filtered: one-time tool “Allow” buttons for this account are clicked automatically, including publish/post/upload/schedule content. Payment/purchase, sending email or messages to people, cards whose main purpose is deleting, password/credential/security changes, “Always allow”, and anything ambiguous stay manual.\n\nFull: EVERY standard one-time “Allow”/“Approve” card is clicked automatically, whatever the task — including payment, deleting and password cards. Only “Always allow” (permanent permission) is never clicked. Full is dangerous: only choose it for an account where that is really what you want. Detection is text-based and cannot be perfect in either mode.": "Filtered：此账号的一次性工具“Allow”按钮会被自动点击，包括发布/发帖/上传/定时发布内容。付款/购买、向他人发送电子邮件或消息、主要目的是删除的卡片、密码/凭据/安全设置更改、“Always allow”以及任何含义不明确的卡片都保持手动处理。\n\nFull：无论任务是什么，每张标准的一次性“Allow”/“Approve”卡片都会被自动点击 — 包括付款、删除和密码卡片。只有“Always allow”（永久权限）绝不会被点击。Full 很危险：仅当你确实希望某个账号如此时才选择它。两种模式的检测都基于文本，无法做到完美。",
        "Hides this update until a newer version is released": "隐藏此更新，直到发布更新的版本",
        "Most quota left": "剩余额度最多",
        "Open an account and its quota will show up here.": "打开一个账号，其额度就会显示在这里。",
        "Refresh quota for open accounts": "刷新已打开账号的额度",
        "Group Chats": "群聊",
        "Your groups, with @mentions, roles, review and A2A relay.": "你的群组，支持 @mention、角色、审核和 A2A 中继。",
        "Open your group chats": "打开你的群聊",
        "Manage": "管理",
        "Manage accounts: reorder, rename or delete": "管理账号：重新排序、重命名或删除",
        "Search accounts by name or email": "按名称或电子邮箱搜索账号",
        "Clear search": "清除搜索",
        "Open account": "打开账号",
        "Dedicated proxy…": "专属代理…",
        "Reorder accounts": "重新排序账号",
        "Change auto-approve mode…": "更改自动批准模式…",
        "Turn on auto-approve…": "开启自动批准…",
        "Delete account": "删除账号",
        "Open to check quota": "打开以检查额度",
        "Opens this account": "打开此账号",
        "Dedicated proxy": "专属代理",
        "Proxy off": "代理已关闭",
        "Proxy configured but off": "代理已配置但未开启",
        "No accounts yet": "暂无账号",
        "Add your first Muse account and switch between accounts without logging in again. Each one keeps its own isolated session, with the real desktop muse.ai.": "添加你的第一个 Muse 账号，无需重新登录即可在账号之间切换。每个账号都保留自己隔离的会话，并使用真实的桌面版 muse.ai。",
        "Import a backup instead": "改为导入备份",
        "Auto-approve": "自动批准",
        "Off by default, per account (long-press an account card): Filtered clicks one-time “Allow” buttons but keeps payment, sending email/messages to people, delete-purpose, password/security and “Always allow” cards manual — publish/post/upload/schedule content is allowed. Full clicks every standard one-time “Allow”/“Approve” card whatever the task, payment/delete/password included; only “Always allow” is never clicked. While the app is in front, up to 4 auto-approve accounts are watched in hidden pages (rotating every 60 seconds when more are on), so you do not need to open each chat. The setting is local to this iPhone and is not included in cookie backups.": "默认关闭，按账号设置（长按账号卡片）：Filtered 会点击一次性“Allow”按钮，但付款、向他人发送电子邮件/消息、以删除为目的、密码/安全以及“Always allow”卡片保持手动处理 — 发布/发帖/上传/定时发布内容则允许自动点击。Full 无论任务是什么，都会点击每张标准的一次性“Allow”/“Approve”卡片，包括付款/删除/密码；只有“Always allow”绝不会被点击。当 App 位于前台时，最多有 4 个开启自动批准的账号会在隐藏页面中被监控（开启的账号更多时每 60 秒轮换），因此你无需打开每个对话。此设置仅保存在这台 iPhone 上，不包含在 cookie 备份中。",
        "Keep screen awake for auto-approve": "为自动批准保持屏幕唤醒",
        "iOS cannot run auto-approve in the background. With this on, the screen will not dim or lock while Muse Switcher is in front, so approvals keep being clicked while you are away. You can leave the app on the dashboard — auto-approve accounts are watched in hidden pages. Uses more battery.": "iOS 无法在后台运行自动批准。开启后，只要 Muse Switcher 位于前台，屏幕就不会变暗或锁定，这样即使你不在旁边，批准也会持续被点击。你可以让 App 停留在仪表盘 — 开启自动批准的账号会在隐藏页面中被监控。会消耗更多电量。",
        "No account has auto-approve on yet — long-press an account card to turn it on.": "尚无账号开启自动批准 — 长按账号卡片即可开启。",
        "No auto-approvals logged yet.": "尚未记录任何自动批准。",
        "Updates": "更新",
        "Check for updates": "检查更新",
        "Checking for updates…": "正在检查更新…",
        "Checks GitHub for a newer Muse Switcher release now": "立即向 GitHub 检查是否有更新的 Muse Switcher 版本",
        "Backup": "备份",
        "Export all cookies": "导出全部 cookie",
        "Plain cookies backup (JSON)": "明文 cookie 备份（JSON）",
        "Same format as the Mac app": "与 Mac 版应用格式相同",
        "The backup file is unprotected — treat it like a password. It uses the same format as the Mac app, so you can move accounts between devices. Proxy settings and passwords are not included.": "备份文件未加密——请像保管密码一样保管它。它与 Mac 版应用格式相同，可在设备间迁移账号。其中不包含代理设置和密码。",
        "Could not write the backup file.": "无法写入备份文件。",
        "Could not access the selected file.": "无法访问所选文件。",
        "Could not read the selected file.": "无法读取所选文件。",
        "This file does not look like a Muse Switcher backup.": "该文件看起来不是 Muse Switcher 备份文件。",
        "Couldn't check for updates. Check your connection and try again.": "无法检查更新。请检查网络连接后重试。",
        "Choose the language for this app. It applies right away and is saved on this iPhone.": "选择本应用的语言。选择后立即生效，并保存在这台 iPhone 上。",
        "Select accounts": "选择账号",
        "Manage accounts": "管理账号",
        "Select All": "全选",
        "Deselect All": "取消全选",
        "Stops reordering": "停止排序",
        "Shows drag handles to reorder accounts": "显示拖动手柄以重新排序账号",
        "Select several accounts to delete at once": "选择多个账号以一次性删除",
        "Tap accounts to select them, then Delete. Select All picks every account in this list.": "点按账号将其选中，然后点按“删除”。“全选”会选中此列表中的所有账号。",
        "Tap Edit, then drag the handles to change the order accounts appear in on the dashboard and in the switcher. Tap Select to delete several accounts at once.": "点按“编辑”，然后拖动手柄，调整账号在仪表盘和切换器中的显示顺序。点按“选择”可一次删除多个账号。",
        "No accounts": "暂无账号",
        "There are no accounts on this iPhone. Tap Done and add one from the dashboard.": "这台 iPhone 上暂无账号。点按“完成”，从仪表盘添加账号。",
        "Tap to deselect": "点按取消选择",
        "Tap to select for deletion": "点按选择以删除",
        "None selected": "未选择任何账号",
        "Delete, nothing selected": "删除，未选择任何账号",
        "Delete 1 account?": "删除 1 个账号？",
        "Delete 1 account": "删除 1 个账号",
        "Account name": "账号名称",
        "Rename account": "重命名账号",
        "Only the name shown in this app changes. The Muse account itself is untouched.": "仅更改本应用中显示的名称，Muse 账号本身不受影响。",
        "Use a dedicated proxy for this account": "为此账号使用专属代理",
        "Only this account's traffic uses it — sign-in, chats, quota and group chats included. Other accounts keep their own connection. If the proxy is down, this account will not load instead of silently using your real IP.": "仅此账号的流量使用该代理——包括登录、聊天、额度和群聊。其他账号保持各自的连接。如果代理不可用，此账号将无法加载，而不会悄悄改用你的真实 IP。",
        "Host (gate.example.com)": "主机（gate.example.com）",
        "Port (8080)": "端口（8080）",
        "Username (optional)": "用户名（可选）",
        "Password (saved — leave blank to keep)": "密码（已保存——留空则保留）",
        "Password (optional)": "密码（可选）",
        "Leave username and password empty if your provider whitelists your IP instead. The password is stored in this iPhone's Keychain only — never in the cookie backup.": "如果服务商改为将你的 IP 加入白名单，请将用户名和密码留空。密码仅存储在这台 iPhone 的钥匙串中——绝不会写入 cookie 备份。",
        "Fill the fields from this": "用此内容填充字段",
        "How do I get a proxy?": "如何获取代理？",
        "Paste what your provider gave you": "粘贴服务商提供的信息",
        "Also accepts host:port:user:pass. Filling only puts the values in the fields above — check them, test, then Save.": "也支持 host:port:user:pass 格式。填充只是将值填入上方字段——请核对、测试，然后点按“保存”。",
        "Testing…": "正在测试…",
        "Test connection": "测试连接",
        "Saving reloads this account's page next time you open it, so the new route applies to everything. The login itself is kept.": "保存后，下次打开此账号时将重新加载其页面，使新线路对所有流量生效。登录状态本身会保留。",
        "Remove proxy from this account": "移除此账号的代理",
        "Remove this account's proxy?": "移除此账号的代理？",
        "Remove proxy": "移除代理",
        "The saved password is deleted too, and the account goes back to your normal connection.": "已保存的密码也会一并删除，该账号将恢复使用你的正常连接。",
        "Enter the proxy host — the address your provider gave you, like gate.example.com or 203.0.113.10.": "请输入代理主机——即服务商提供给你的地址，如 gate.example.com 或 203.0.113.10。",
        "The port must be a number between 1 and 65535, like 8080 or 1080.": "端口必须是 1 到 65535 之间的数字，如 8080 或 1080。",
        "The username cannot contain spaces. Copy it exactly as your provider gave it.": "用户名不能包含空格。请按服务商提供的内容原样复制。",
        "You typed a password but no username. Fill in both, or clear both if your provider whitelists your IP.": "你填写了密码但未填写用户名。请将两者都填好；如果服务商将你的 IP 加入白名单，则将两者都清空。",
        "You typed a username but no password. Fill in both, or clear both if your provider whitelists your IP.": "你填写了用户名但未填写密码。请将两者都填好；如果服务商将你的 IP 加入白名单，则将两者都清空。",
        "The password could not be saved to the Keychain, so nothing was changed. Unlock the iPhone and try again.": "密码无法保存到钥匙串，因此未做任何更改。请解锁 iPhone 后重试。",
        "The proxy could not be removed. Try again.": "无法移除代理。请重试。",
        "That does not look like a proxy address. Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — the tutorial shows examples.": "这看起来不像代理地址。请使用 protocol://user:pass@host:port（protocol 为 http 或 socks5）或 host:port:user:pass 格式——教程中有示例。",
        "Filled in. Test the connection, then Save.": "已填充。请测试连接，然后点按“保存”。",
        "Method": "方式",
        "Login in app": "在应用内登录",
        "Import cookies": "导入 cookie",
        "How to add this account": "如何添加此账号",
        "Email (optional)": "邮箱（可选）",
        "The name is only a label in this app, so make it easy to tell apart — for example the account's purpose.": "名称只是本应用中的标签，请取一个便于区分的名称——例如账号的用途。",
        "Could not add account": "无法添加账号",
        "Add a Muse account": "添加 Muse 账号",
        "Its own isolated session, switchable any time without logging in again.": "拥有独立隔离的会话，可随时切换，无需重新登录。",
        "After creating the account, muse.ai opens in its own isolated view. Sign in once — your session is saved automatically.": "创建账号后，muse.ai 将在其独立隔离的视图中打开。登录一次即可——会话会自动保存。",
        "Create account": "创建账号",
        "How do I get my cookies?": "如何获取我的 cookie？",
        "Step by step, in plain words — from Muse Switcher on your Mac or from your browser. Ada ringkasan Bahasa Indonesia juga.": "用通俗易懂的话分步说明——从 Mac 上的 Muse Switcher 或浏览器获取。Ada ringkasan Bahasa Indonesia juga.",
        "Opens a step-by-step cookie tutorial": "打开分步 cookie 教程",
        "Pasted cookies": "粘贴的 cookie",
        "Paste cookies": "粘贴 cookie",
        "Accepts a JSON array, Netscape cookies.txt, or a raw name=value; header. Get them from the Cookie Editor browser extension on your Mac.": "支持 JSON 数组、Netscape 格式的 cookies.txt，或原始的 name=value; 请求头。可在 Mac 上通过 Cookie Editor 浏览器扩展获取。",
        "Choose a file…": "选择文件…",
        "A full Muse Switcher backup file works here too — every account in it is added, duplicates skipped.": "完整的 Muse Switcher 备份文件也可以在此使用——其中每个账号都会被添加，重复的会跳过。",
        "Dedicated proxy address, optional": "专属代理地址，可选",
        "Dedicated proxy (optional)": "专属代理（可选）",
        "Leave empty for your normal connection. Accepts http:// or socks5:// with user:pass@host:port, or host:port:user:pass. It applies to the account created here; a multi-account backup file keeps each account proxy-free, set them afterwards from the account card. Never use a free proxy for a logged-in account.": "留空则使用正常连接。支持带 user:pass@host:port 的 http:// 或 socks5:// 格式，或 host:port:user:pass 格式。它适用于此处创建的账号；多账号备份文件中的每个账号均不带代理，请之后在账号卡片中设置。切勿为已登录账号使用免费代理。",
        "That proxy address does not look right. Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — or clear the field to use your normal connection.": "该代理地址看起来不正确。请使用 protocol://user:pass@host:port（protocol 为 http 或 socks5）或 host:port:user:pass 格式——或清空该字段以使用正常连接。",
        "No cookies found. Paste a JSON array, Netscape cookies.txt, or a raw Cookie header.": "未找到 cookie。请粘贴 JSON 数组、Netscape 格式的 cookies.txt，或原始 Cookie 请求头。",
        "No cookies found in this file.": "此文件中未找到 cookie。",
        "This group is gone": "此群聊已不存在",
        "It was deleted, so there is no thread to show.": "它已被删除，因此没有可显示的对话。",
        "Delete this group?": "删除此群聊？",
        "Start a new topic?": "开始新话题？",
        "Keep shared context": "保留共享上下文",
        "Clear shared context too": "同时清除共享上下文",
        "The group and its whole message history, shared context and skills are removed from this iPhone. The accounts themselves are untouched. This cannot be undone.": "该群聊及其全部消息记录、共享上下文和技能将从这台 iPhone 上移除。账号本身不受影响。此操作无法撤销。",
        "Kept from the old one-prompt group chats. Read-only — open one to reread it, or delete it from its menu.": "保留自旧版单提示词群聊。只读——打开可重读，或在其菜单中删除。",
        "New group": "新建群聊",
        "A round is running — keep this screen open. You can read any group meanwhile, but sending waits until it finishes.": "一轮对话正在进行——请保持此界面打开。其间你可以查看任意群聊，但发送需等本轮结束。",
        "Several accounts, one room": "多个账号，一个房间",
        "A group keeps its members, its history and what they share: background context, a role for each member, and skills. Ask everyone at once, let one draft and the others review, or let members hand off to each other — the same collaboration modes as the Mac app.": "群聊会保留其成员、历史记录和共享内容：背景上下文、每位成员的角色以及技能。可同时向所有人提问、让一位成员起草而其他成员评审，或让成员彼此交接——与 Mac 版应用相同的协作模式。",
        "Add an account first": "先添加账号",
        "A group is made of your Muse accounts, and there are none on this iPhone yet. Add one or two on the dashboard, then come back.": "群聊由你的 Muse 账号组成，而这台 iPhone 上还没有账号。请先在仪表盘添加一两个账号，再回来。",
        "Create your first group": "创建你的第一个群聊",
        "Prompts go into each account's chat that is already open, like the Mac app — a group does not start new muse.ai chats. An account sitting on Spaces or settings is taken to muse.ai home first.": "与 Mac 版应用一样，提示词会发送到每个账号已打开的聊天中——群聊不会新建 muse.ai 聊天。停留在 Spaces 或设置页面的账号会先被带到 muse.ai 首页。",
        "An account with an unsent draft in its chat box is skipped, never overwritten.": "聊天框中有未发送草稿的账号会被跳过，绝不会被覆盖。",
        "No member limit, but accounts run in waves so the phone is never holding every desktop page at once — big groups simply take longer. Keep this screen open while a round runs; iOS can still reclaim a page under memory pressure, and that member will say so instead of hanging.": "成员数量不限，但账号会分批运行，因此手机无需同时保留每个桌面页面——大群聊只是需要更久。一轮对话运行时请保持此界面打开；iOS 在内存压力下仍可能回收页面，该成员会明确提示，而不会一直卡住。",
        "Every account spends its own quota, and review chains and handoffs spend it more than once.": "每个账号消耗各自的额度，评审链和交接会多次消耗额度。",
        "Archive · read-only": "存档 · 只读",
        "Readable now; sending waits for the running round.": "现在可阅读；发送需等当前一轮结束。",
        "No members left — edit to add accounts": "已无成员——编辑以添加账号",
        "Delete group…": "删除群聊…",
        "Edit group": "编辑群聊",
        "Knowledge & skills": "知识与技能",
        "New topic…": "新话题…",
        "e.g. Code review board": "例如：代码评审组",
        "Pick at least one": "至少选择一个",
        "No upper limit — but every member is a full desktop muse.ai, run in waves, so a big group takes a while and every account spends its own quota. Two to five is the sweet spot on a phone.": "无上限——但每位成员都是完整的桌面版 muse.ai，分批运行，因此大群聊需要一段时间，且每个账号都会消耗各自的额度。在手机上，2 到 5 位成员最合适。",
        "Not logged in yet — it will be skipped until it is": "尚未登录——登录前将被跳过",
        "Speaking order": "发言顺序",
        "drafts": "起草",
        "finalises": "定稿",
        "reviews": "评审",
        "Review flow is defined by this order: the first member drafts, the middle members cross-review, the last one finalises.": "评审流程由此顺序决定：第一位成员起草，中间成员交叉评审，最后一位成员定稿。",
        "Answers are shown in this order, and it is the order waves start in.": "回答按此顺序显示，这也是分批开始的顺序。",
        "Collaboration mode": "协作模式",
        "Handoff limit": "交接上限",
        "How many times a reply may hand off to another member before the round stops on its own. Each hop is another full answer, on that account's quota.": "一条回复最多可交接给其他成员多少次，之后本轮自动停止。每次交接都是一次完整回答，消耗该账号的额度。",
        "Pick at least two members for a real draft-and-review chain.": "至少选择两位成员，才能形成真正的起草—评审链。",
        "A handoff needs someone to hand off to — pick at least two members.": "交接需要有接收者——至少选择两位成员。",
        "All target members answer at the same time — best for comparing takes.": "所有目标成员同时回答——最适合比较不同观点。",
        "First member drafts → middle members cross-review → last member finalises.": "第一位成员起草 → 中间成员交叉评审 → 最后一位成员定稿。",
        "Members can @mention another member in a reply to hand off automatically.": "成员可在回复中 @mention 其他成员以自动交接。",
        "Shared context, a role per member, group skills. Uses the saved members — save member changes first if you just made some.": "共享上下文、每位成员的角色、群聊技能。使用已保存的成员——如刚修改成员，请先保存。",
        "Delete group": "删除群聊",
        "Folded into the next prompt each member receives after you save — once per account, inside its own open chat, so that first reply carries a little extra quota.": "保存后会并入每位成员收到的下一条提示词——每个账号一次，在其已打开的聊天内，因此第一次回复会多消耗一点额度。",
        "Shared context": "共享上下文",
        "Project background, goals, constraints, or conclusions from past discussions…": "项目背景、目标、约束条件，或过往讨论的结论…",
        "Member roles": "成员角色",
        "No members left in the app — edit the group to add accounts before giving anyone a role.": "应用中已无成员——请先编辑群聊添加账号，再分配角色。",
        "Free text, told to that member and listed for the others — “you are the security auditor” genuinely changes the answers. Leave blank for no role.": "自由文本，会告知该成员并列给其他成员看——“你是安全审计员”确实会改变回答。留空则不设角色。",
        "Group skills": "群聊技能",
        "The Mac app imports these from a global skill library; this app has no library, so a skill here is written or pasted per group. Enabled skills are briefed to every member with the shared context.": "Mac 版应用从全局技能库导入这些技能；本应用没有技能库，因此此处的技能需为每个群聊单独编写或粘贴。启用的技能会随共享上下文一同告知每位成员。",
        "Add a skill": "添加技能",
        "Off — kept here, not briefed": "已关闭——保留在此，不会告知成员",
        "e.g. Senior architect / Security auditor / Product manager": "例如：高级架构师 / 安全审计员 / 产品经理",
        "Skill name": "技能名称",
        "e.g. Code security review": "例如：代码安全审查",
        "One line: when should members use this?": "一句话：成员应在什么时候使用它？",
        "The skill itself — rules, checklists, house style. Pasting a SKILL.md body from the Mac app works.": "技能本身——规则、清单、内部风格。可以粘贴 Mac 应用中的 SKILL.md 正文。",
        "Off keeps the skill in the group without briefing it to anyone.": "关闭后，技能仍保留在群组中，但不会向任何人说明。",
        "New skill": "新建技能",
        "Edit skill": "编辑技能",
        "Parallel": "并行",
        "Review": "评审",
        "A2A relay": "A2A 接力",
        "Queued": "排队中",
        "Preparing": "准备中",
        "Sending": "发送中",
        "Waiting for reply": "等待回复",
        "Failed": "失败",
        "Needs sign-in": "需要登录",
        "Timed out": "已超时",
        "Cancelled": "已取消",
        "Group no longer exists": "群组已不存在",
        "It may have been deleted. Go back to see your other group chats.": "它可能已被删除。返回查看你的其他群聊。",
        "Save this round": "保存本轮",
        "How group chats work": "群聊如何运作",
        "More": "更多",
        "All target members respond in parallel.": "所有目标成员并行回复。",
        "First member drafts → middle members cross-review → last member finalizes.": "第一个成员起草 → 中间成员交叉评审 → 最后一个成员定稿。",
        "Members can @ another member in a reply to hand off automatically. Target one member to start a relay — @all leaves nobody to hand off to.": "成员可以在回复中 @ 另一位成员自动接力。指定一位成员开始接力——@all 会让所有人都已参与，无人可接力。",
        "Jump to latest message": "跳到最新消息",
        "Nothing was kept from this chat": "此聊天未保留任何内容",
        "Ask a question below": "在下方提问",
        "This archived entry has no messages.": "此归档条目没有消息。",
        "Type @ to mention a specific member, use @Muse auto-select to route by remaining quota, or send to all members — no mention means everyone answers.": "输入 @ 提及特定成员，使用 @Muse 自动选择按剩余额度路由，或发送给所有成员——不提及任何人表示所有人都会回复。",
        "Archived group chat — read-only. It is kept for the answers, not for sending; start a new group to ask these accounts again.": "已归档群聊——只读。它保留是为了查看回答，不能发送；如需再次询问这些账号，请新建群组。",
        "Another group chat is running. Draft here if you like — sending unlocks when that round finishes.": "另一个群聊正在运行。你可以先在此起草——那一轮结束后即可发送。",
        "None of this group's accounts still exist, so there is nobody to send to. Edit the group to add accounts back.": "此群组的账号均已不存在，因此没有可发送的对象。编辑群组以重新添加账号。",
        "@All members": "@所有成员",
        "@Muse auto-select": "@Muse 自动选择",
        "Everyone in the group": "群组中的所有人",
        "Auto-select by remaining quota": "按剩余额度自动选择",
        "Message the group… @member, @all, or @Muse": "给群组发消息… @member、@all 或 @Muse",
        "Send to group": "发送到群组",
        "Not sent": "未发送",
        "Could not retry": "无法重试",
        "Saved to shared context": "已保存到共享上下文",
        "account deleted": "账号已删除",
        "No reply came back.": "没有收到回复。",
        "Save context": "保存上下文",
        "Continue in account": "在账号中继续",
        "Auto-selected": "已自动选择",
        "Where your message goes": "你的消息发送到哪里",
        "Who answers": "谁来回复",
        "Modes and context": "模式与上下文",
        "Into each account's chat that is already open — it does not start a new chat. An account sitting on a page without a chat box, like Spaces or settings, is taken to muse.ai home first.": "发送到每个账号已打开的聊天中——不会新建聊天。如果账号停留在没有聊天框的页面（如 Spaces 或设置），会先带它前往 muse.ai 首页。",
        "An account with an unsent draft in its chat box is skipped, never overwritten. Its card says so, and Retry works once you have sent or cleared that draft.": "聊天框中有未发送草稿的账号会被跳过，绝不覆盖。其卡片会说明这一点；发送或清除草稿后即可重试。",
        "Keep this screen open while a round runs. The accounts' pages stay alive behind it; leaving can strand answers halfway.": "一轮运行期间请保持此屏幕打开。账号页面会在后台保持活跃；离开可能会使回答中断。",
        "Every account that answers spends its own quota.": "每个回复的账号都会消耗自己的额度。",
        "No mention and no chips selected means all members. Chips above the composer pick targets without touching your text; mentions in the text work too — type @ and choose, names with spaces included.": "不提及任何人且未选择标签，表示所有成员。输入框上方的标签可在不改动文本的情况下选择目标；文本中的提及也有效——输入 @ 并选择，包括带空格的名称。",
        "@Muse auto-select routes to the member with the most quota left, instead of asking everyone.": "@Muse 自动选择会路由到剩余额度最多的成员，而不是询问所有人。",
        "A2A handoff needs someone left to hand off to: @all will not relay, because everyone is already in. Target one member to start a relay, and they can @ the next member themselves.": "A2A 接力需要留有可接力的人：@all 不会接力，因为所有人都已参与。指定一位成员开始接力，他们可以自行 @ 下一位成员。",
        "Parallel: all target members answer the same question. Review flow: the first member drafts, the middle members cross-review, the last one finalizes — member order is the pipeline.": "并行：所有目标成员回答同一个问题。评审流程：第一个成员起草，中间成员交叉评审，最后一个成员定稿——成员顺序即流水线。",
        "Save context keeps the start of a reply in the group's shared context, and Save this round keeps a summary of the latest answers. Members are given that context with later messages; the oldest entries fall off once it grows past 8,000 characters.": "保存上下文会将回复的开头保留在群组的共享上下文中，保存本轮则保留最新回答的摘要。后续消息会向成员提供该上下文；超过 8,000 个字符后，最旧的条目会被移除。",
        "How to get cookies": "如何获取 cookie",
        "What are cookies?": "什么是 cookie？",
        "A small piece of text that proves you are already logged in. Copy it from your computer, paste it here, and this app opens the account — no password typing. Pick the one way below that fits you.": "一小段证明你已登录的文本。从电脑复制它，粘贴到这里，此应用即可打开账号——无需输入密码。选择下面适合你的方式。",
        "Cookies are your login": "cookie 就是你的登录凭证",
        "Anyone who has them can open your account without your password. Never send them to anyone, and never paste them into a website, a chat, or an AI — only move them between your own devices.": "任何拿到它们的人都能在没有你密码的情况下打开你的账号。切勿将它们发送给任何人，也切勿粘贴到网站、聊天或 AI 中——只能在你自己的设备之间传输。",
        "Easiest: one account from Muse Switcher on your Mac": "最简单：从 Mac 上的 Muse Switcher 导入一个账号",
        "Open Muse Switcher on your Mac. Click the account you want, so it opens and its card expands. Check that it is logged in — you can see its chats.": "在 Mac 上打开 Muse Switcher。点击你要的账号，使其打开且卡片展开。确认它已登录——你能看到它的聊天。",
        "On that account's card, click the small cookie icon in the bottom row. When you hover over it, it says “Copy Cookie (Netscape)”. A message like “Copied 12 cookies (NETSCAPE)” appears. The cookies are now copied — you will not see them yet.": "在该账号卡片的底部一行，点击小 cookie 图标。悬停时显示“Copy Cookie (Netscape)”。会出现类似“Copied 12 cookies (NETSCAPE)”的消息。cookie 现已复制——你暂时还看不到它们。",
        "Get the copy to your iPhone. If your Mac and iPhone use the same Apple ID and are near each other, the copy usually appears on the iPhone by itself (Universal Clipboard) — just paste in the next step. If not, paste it into a note or text file on the Mac, AirDrop that file to your own iPhone, open it, and copy everything.": "将复制内容传到 iPhone。如果 Mac 和 iPhone 使用同一 Apple ID 且彼此靠近，复制内容通常会自动出现在 iPhone 上（通用剪贴板）——下一步直接粘贴即可。如果没有，将其粘贴到 Mac 上的备忘录或文本文件，通过 AirDrop 将该文件发送到你自己的 iPhone，打开它并复制全部内容。",
        "Back here: type a name for the account, tap the “Paste cookies” box, and paste. Long lines of gibberish are normal. Do not edit or shorten them.": "回到这里：为账号输入名称，点击“粘贴 cookie”框并粘贴。长串乱码是正常的。不要编辑或缩短它们。",
        "Tap “Import cookies”. The account is added and opened.": "点击“导入 cookie”。账号即被添加并打开。",
        "The cookie icon only shows on the account that is currently open, so always click the right account first.": "cookie 图标仅显示在当前打开的账号上，因此务必先点击正确的账号。",
        "All accounts at once: a backup file": "一次导入所有账号：备份文件",
        "In Muse Switcher on your Mac, click the cloud icon at the top. When you hover over it, it says “Encrypted backup & WebDAV sync”.": "在 Mac 上的 Muse Switcher 中，点击顶部的云图标。悬停时显示“Encrypted backup & WebDAV sync”。",
        "Find the card called “Plain cookies backup (JSON)” and click “Export all cookies”. Save the file. Its name looks like muse-switcher-cookies-2026-12-11.json.": "找到名为“Plain cookies backup (JSON)”的卡片，点击“Export all cookies”。保存文件。其名称类似 muse-switcher-cookies-2026-12-11.json。",
        "AirDrop that file to your own iPhone, so it ends up in the Files app.": "通过 AirDrop 将该文件发送到你自己的 iPhone，使其进入“文件”应用。",
        "Back here, tap “Choose a file…” and pick it. Every account in the file is added, and accounts you already have are skipped.": "回到这里，点击“选择文件…”并选中它。文件中的每个账号都会被添加，你已有的账号会被跳过。",
        "Do not paste a backup file into the text box — always use “Choose a file…”. And the encrypted .musebackup file from that same page does not work in this app; you need the plain JSON one, so treat the file like a password and delete it when you are done.": "不要将备份文件粘贴到文本框中——务必使用“选择文件…”。同一页面上的加密 .musebackup 文件在此应用中无法使用；你需要的是明文 JSON 文件，因此请像对待密码一样对待该文件，用完后删除。",
        "No desktop app? Copy from your browser": "没有桌面应用？从浏览器复制",
        "On your computer, open muse.ai in your browser and log in. Check that your chats load. Make sure it is the account you want.": "在电脑浏览器中打开 muse.ai 并登录。确认聊天已加载。确保这是你要的账号。",
        "Install a cookie exporter extension, for example Cookie Editor. Only get it from your browser's official extension store.": "安装 cookie 导出扩展，例如 Cookie Editor。只能从浏览器的官方扩展商店获取。",
        "Keep the muse.ai tab open and in front, then open the extension. Export or copy ALL cookies for this site, as JSON. Button names differ per extension — look for words like “Export” or “Copy”, and choose JSON.": "保持 muse.ai 标签页打开并置于前台，然后打开扩展。以 JSON 形式导出或复制此站点的全部 cookie。不同扩展的按钮名称不同——寻找“Export”或“Copy”等字样，并选择 JSON。",
        "Move the text or file to your own iPhone the same way as above: your own clipboard, or AirDrop. Then paste it into the “Paste cookies” box here — or, if it is a .json file, use “Choose a file…”.": "以与上面相同的方式将文本或文件传到你自己的 iPhone：你自己的剪贴板，或 AirDrop。然后将其粘贴到这里的“粘贴 cookie”框中——如果是 .json 文件，则使用“选择文件…”。",
        "Type a name and tap “Import cookies”.": "输入名称并点击“导入 cookie”。",
        "Export while you are on muse.ai, not on another site. One browser profile holds one Muse account, so repeat this per account.": "在 muse.ai 页面上导出，不要在其他站点。一个浏览器配置文件保存一个 Muse 账号，因此每个账号都要重复此过程。",
        "What this app accepts": "此应用接受什么",
        "In the paste box:": "在粘贴框中：",
        "A JSON array — text that starts with [ — like a browser extension export.": "JSON 数组——以 [ 开头的文本——例如浏览器扩展导出。",
        "Netscape cookies.txt — lines separated by tabs. This is what the Mac app's cookie icon copies.": "Netscape cookies.txt——以制表符分隔的行。这正是 Mac 应用的 cookie 图标所复制的格式。",
        "A raw cookie header, like name=value; name2=value2. This works, but it leaves out details, so JSON or Netscape is better.": "原始 cookie 标头，例如 name=value; name2=value2。这也可以，但缺少详细信息，因此 JSON 或 Netscape 更好。",
        "With “Choose a file…” (only .json files can be picked):": "使用“选择文件…”时（只能选择 .json 文件）：",
        "A Muse Switcher plain backup file — all its accounts are added, duplicates skipped.": "Muse Switcher 明文备份文件——其中所有账号都会被添加，重复的会被跳过。",
        "A .json file holding one account's cookies.": "包含一个账号 cookie 的 .json 文件。",
        "If something goes wrong": "如果出现问题",
        "“No cookies found”": "“未找到 cookie”",
        "The box was empty, only part of the text got copied, or a backup file was pasted as text. Copy again and paste everything without editing it. A backup file goes through “Choose a file…”, not the box.": "文本框为空、只复制了部分文本，或将备份文件作为文本粘贴了。重新复制并粘贴全部内容，不要编辑。备份文件应通过“选择文件…”，而不是文本框。",
        "It still asks me to log in": "它仍要求我登录",
        "The cookies are old or expired, the account was not logged in when you copied, or only some cookies came along. Easiest fix: just log in once inside this app. Or log in on the Mac or in the browser first, then copy fresh cookies — all of them — and import again.": "cookie 已旧或已过期、复制时账号未登录，或只复制了部分 cookie。最简单的解决办法：直接在此应用内登录一次。或者先在 Mac 或浏览器中登录，然后复制新的 cookie——全部复制——并重新导入。",
        "It opened the wrong account": "它打开了错误的账号",
        "The cookies came from a different account or browser profile. On the Mac, click the right account before the cookie icon. In a browser, check who is logged in on muse.ai before you export.": "cookie 来自不同的账号或浏览器配置文件。在 Mac 上，点击 cookie 图标前先点击正确的账号。在浏览器中，导出前确认 muse.ai 上登录的是谁。",
        "My file is greyed out": "我的文件变灰了",
        "The file picker only takes .json. For a .txt file, open it, copy everything, and paste it into the box instead. An encrypted .musebackup file is not accepted here — export the plain JSON backup instead.": "文件选择器只接受 .json。对于 .txt 文件，打开它，复制全部内容，改为粘贴到文本框中。此处不接受加密的 .musebackup 文件——请改为导出明文 JSON 备份。",
        "The pasted text looks like gibberish": "粘贴的文本看起来像乱码",
        "That is normal. Cookies are meant for computers, not people. Leave the text exactly as it is.": "这是正常的。cookie 是给电脑看的，不是给人看的。保持文本原样，不要改动。",
        "How to get a proxy": "如何获取代理",
        "What is a dedicated proxy?": "什么是专属代理？",
        "A go-between server for one account. That account's traffic leaves through the proxy's address (its IP) instead of your phone's, like the account is sitting in another city or country. Give each account its own proxy and they no longer share one IP. Accounts without a proxy keep using your normal connection.": "为一个账号服务的中转服务器。该账号的流量通过代理的地址（其 IP）发出，而不是你手机的地址，就像该账号位于另一座城市或另一个国家。为每个账号分配自己的代理，它们就不再共享同一个 IP。没有代理的账号继续使用你的正常连接。",
        "Never use a free proxy for a logged-in account": "切勿为已登录账号使用免费代理",
        "Whoever runs the proxy can see which sites the account connects to and when, and a dishonest one can tamper with unencrypted traffic or harvest sessions. Free proxies are also shared by thousands of strangers, so their IP is usually already flagged, slow, or banned. A proxy you pay a known provider for is the only kind worth putting a login behind.": "运营代理的人可以看到账号连接了哪些站点以及何时连接，不诚实的运营者可以篡改未加密流量或窃取会话。免费代理还被成千上万的陌生人共享，因此其 IP 通常已被标记、速度慢或已被封禁。只有向知名提供商付费购买的代理，才值得用来承载登录。",
        "Buying one (residential is the usual choice)": "购买代理（通常选择住宅代理）",
        "Pick a proxy provider and a plan. For Muse accounts most people buy residential proxies — addresses that look like normal home internet — ideally static (the same IP every day) rather than rotating, so the account's location does not jump around.": "选择代理提供商和套餐。对于 Muse 账号，大多数人购买住宅代理——看起来像普通家庭宽带的地址——最好是静态的（每天使用同一 IP）而非轮换的，以免账号位置跳来跳去。",
        "Choose the country or city you want the account to appear from, and how many proxies you need — one per account you want to separate.": "选择你希望账号显示所在的国家或城市，以及你需要的代理数量——每个要分离的账号一个。",
        "The provider gives you a host, a port, and usually a username and password, often as one line like this:": "提供商会给你主机、端口，通常还有用户名和密码，常常是这样一行：",
        "HTTP and SOCKS5 both work here. If the provider offers both for the same proxy, either is fine on iPhone — use the host and port that match the type you pick, they are often different ports.": "HTTP 和 SOCKS5 在这里都可以使用。如果提供商为同一代理同时提供两者，在 iPhone 上用哪种都可以——使用与所选类型匹配的主机和端口，它们通常是不同的端口。",
        "Some providers authenticate by IP whitelist instead of a password: you register your own IP with them and leave username and password empty here. That breaks when your IP changes (mobile data changes it often), so username + password is easier on a phone.": "一些提供商通过 IP 白名单而非密码进行身份验证：你向他们登记自己的 IP，并在此处将用户名和密码留空。当你的 IP 变化时这会失效（移动数据经常改变 IP），因此在手机上使用用户名 + 密码更方便。",
        "Putting it on an account": "将代理应用到账号",
        "On the dashboard, long-press the account's card and tap “Dedicated proxy…”. Or tap Manage, then the … menu on the account's row. You can also paste a proxy address while adding a new account, so even the first sign-in uses it.": "在仪表盘上，长按账号卡片并点击“专属代理…”。或者点击“管理”，然后点击账号行上的 … 菜单。你也可以在添加新账号时粘贴代理地址，这样首次登录也会使用它。",
        "Paste the whole line from your provider into “Paste what your provider gave you” and tap “Fill the fields from this”. Check the filled host, port, type and username look right.": "将提供商给你的整行粘贴到“粘贴提供商给你的内容”中，然后点击“从中填写字段”。检查填写的主机、端口、类型和用户名是否正确。",
        "Tap “Test connection”. “Proxy reachable” with a time in ms means the address and password work. Anything else, fix the fields before saving — the troubleshooting below covers the usual causes.": "点击“测试连接”。显示“代理可达”并附带以 ms 为单位的时间，表示地址和密码有效。其他任何情况，都应在保存前修正字段——下面的故障排查涵盖常见原因。",
        "Make sure the switch at the top is on, then Save. The account's card now shows a “Dedicated proxy” badge with the endpoint.": "确保顶部的开关已打开，然后保存。账号卡片现在会显示带有端点的“专属代理”徽标。",
        "Open the account. Its page reloads once so everything — sign-in, chats, quota, group chats — goes through the proxy from then on. Your login is kept.": "打开账号。其页面会重新加载一次，此后所有内容——登录、聊天、额度、群聊——都会通过代理。你的登录状态会保留。",
        "The password is stored in this iPhone's Keychain only. It is not in the cookie backup file, so after moving accounts to another device you type the proxy password there once more.": "密码仅存储在此 iPhone 的钥匙串中。它不在 cookie 备份文件中，因此将账号迁移到另一台设备后，你需要在那里再输入一次代理密码。",
        "Test says “Proxy unavailable”": "测试显示“代理不可用”",
        "The host, port, username or password is wrong, the proxy plan expired, or the provider only allows whitelisted IPs. Copy the line from the provider again exactly, check the type (HTTP vs SOCKS5) matches the port, and confirm the plan is still active.": "主机、端口、用户名或密码错误，代理套餐已过期，或提供商只允许白名单 IP。再次准确复制提供商给的那一行，检查类型（HTTP 与 SOCKS5）是否与端口匹配，并确认套餐仍有效。",
        "The account page will not load at all": "账号页面完全无法加载",
        "That is this app refusing to fall back to your real IP when the proxy is down — by design, so the account never leaks its real location by accident. Fix the proxy, or turn its switch off to use your normal connection again.": "这是此应用在代理故障时拒绝回退到你的真实 IP——这是有意设计，以免账号意外泄露真实位置。修复代理，或关闭其开关以重新使用正常连接。",
        "It asks me to sign in again": "它要求我再次登录",
        "A new IP can look like a new location to Muse, so a fresh sign-in or a security check the first time is normal. Sign in once through the proxy and it settles. Avoid switching one account between many IPs.": "新 IP 对 Muse 来说可能看起来像新位置，因此首次重新登录或进行安全检查是正常的。通过代理登录一次后就会稳定。避免让一个账号在多个 IP 之间切换。",
        "Everything is slow": "一切都很慢",
        "Pick a proxy city closer to you, or a static residential plan instead of a rotating one. The test button's ms number is a quick way to compare.": "选择离你更近的代理城市，或选择静态住宅套餐而非轮换套餐。测试按钮的 ms 数值是快速比较的方法。",
        "Update v%@ available": "有可用更新 v%@",
        "You have v%@. On iOS the new version still installs via Sideloadly, AltStore or Xcode.": "你当前是 v%@。在 iOS 上，新版本仍通过 Sideloadly、AltStore 或 Xcode 安装。",
        "Opens the v%@ release page in Safari": "在 Safari 中打开 v%@ 发布页面",
        "%@ — %@%% left": "%@ — 剩余 %@%%",
        "%@%% left": "剩余 %@%%",
        "1 account": "1 个账号",
        "%@ accounts": "%@ 个账号",
        "%@ logged in · %@ quota checked": "%@ 已登录 · %@ 已检查额度",
        "%@ of %@": "%@ / %@",
        "No accounts match \\\"%@\\\"": "没有账号匹配 \\\"%@\\\"",
        "Try a different name or email, or clear the search to see all %@ accounts.": "尝试其他名称或邮箱，或清除搜索以查看全部 %@ 个账号。",
        "Auto-approve %@ — tool Allow buttons are clicked automatically": "自动批准 %@ — 工具的 Allow 按钮会被自动点击",
        "Turn off auto-approve (%@)": "关闭自动批准 (%@)",
        "Auto-approve %@": "自动批准 %@",
        "Auto-approve for %@?": "为 %@ 开启自动批准？",
        "Auto-approve %@ — turn off": "关闭 %@ 的自动批准",
        "Delete %@": "删除 %@",
        "Checked %@": "已检查 %@",
        " · last opened %@": " · 上次打开 %@",
        "Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s).": "已导入 %@ 个账号（含 %@ 个 cookies），跳过 %@ 个重复账号。",
        "Update v%@ available — see the banner at the top.": "有新版本 v%@ 可更新 — 见顶部横幅。",
        "You're on the latest version (%@).": "你已是最新版本（%@）。",
        "Actions for %@": "%@ 的操作",
        "%@ cookies": "%@ 个 cookies",
        "Delete (%@)": "删除（%@）",
        "Delete %@ selected accounts": "删除选中的 %@ 个账号",
        "%@ of %@ selected": "已选 %@ / %@",
        "Delete %@ accounts?": "删除 %@ 个账号？",
        "Delete %@ accounts": "删除 %@ 个账号",
        "Proxy — %@": "代理 — %@",
        "Switch account, currently %@": "切换账号，当前为 %@",
        "Account %@": "账号 %@",
        "Delete “%@”": "删除“%@”",
        "The group and its whole message history (%@ %@), shared context and skills are removed from this iPhone. The accounts themselves, and the chats inside muse.ai, are untouched. This cannot be undone.": "该群组及其全部消息历史（%@ %@）、共享上下文和技能将从此 iPhone 上移除。账号本身以及 muse.ai 内的聊天不受影响。此操作无法撤销。",
        "message": "条消息",
        "messages": "条消息",
        "“%@” starts over: its messages here are cleared and every member is re-briefed on the next send. Members, roles and skills stay. Nothing is deleted inside the accounts' own muse.ai chats.": "“%@”将重新开始：这里的消息会被清空，下次发送时每位成员都会重新收到背景说明。成员、角色和技能保留。账号各自 muse.ai 聊天中的内容不会被删除。",
        "“%@” is running — keep this screen open. You can read any group meanwhile, but sending waits until this round finishes, and Close is paused so the pages stay alive.": "“%@”正在运行 — 请保持此页面打开。期间可以查看任意群组，但发送需等本轮结束；为保持页面存活，关闭功能已暂停。",
        "%@ members": "%@ 位成员",
        "%@ member": "%@ 位成员",
        " · %@ no longer in the app": " · %@ 已不在应用中",
        " · %@ removed — edit to tidy up": " · %@ 已移除 — 编辑以清理",
        "Options for %@": "%@ 的选项",
        "Move %@ earlier": "将 %@ 前移",
        "Move %@ later": "将 %@ 后移",
        "%@ picked": "已选 %@",
        "%@ former %@ deleted from the app and will be dropped when you save. Their old messages stay in the thread under their name.": "%@ 位原%@已从应用中删除，保存时将被移除。他们之前的消息仍会以其名字保留在对话中。",
        "member was": "成员",
        "members were": "成员",
        "1 hop": "1 跳",
        "%@ hops": "%@ 跳",
        "Over the %@-character limit the Mac app uses — trim it to save. Nothing is cut off behind your back.": "超过了 Mac 应用使用的 %@ 字符上限 — 请删减后再保存。不会在你不知情时截断内容。",
        "Background every member should know, up to %@ characters. It is sent into each account's open chat, so keep secrets you would not type there out of it.": "每位成员都应了解的背景，最多 %@ 个字符。它会发送到每个账号已打开的聊天中，因此不要写入你不会在那里输入的秘密。",
        "%@ on": "%@ 已开启",
        "%@ enabled": "%@ 已启用",
        "%@ characters": "%@ 个字符",
        "Collaboration mode: %@": "协作模式：%@",
        "Working — keep this screen open. Up to %@ accounts answer at once, the rest queue. The composer unlocks when the round ends.": "正在工作 — 请保持此页面打开。最多 %@ 个账号同时回复，其余排队等待。本轮结束后输入框解锁。",
        "Queued — starts when a slot frees up. Only %@ accounts run at once, so nobody is left fighting for memory.": "排队中 — 有空位时开始。同时仅运行 %@ 个账号，以免大家争抢内存。",
        "At most %@ accounts run at the same time — every one is a full desktop muse.ai, which is real memory on a phone. The rest queue and start as slots free up.": "同时最多运行 %@ 个账号 — 每个都是完整的桌面版 muse.ai，在手机上确实占用内存。其余账号排队，有空位时依次开始。",
        "Handoff %@": "交接 %@",
        "To %@": "交给 %@",
        "%@ and its saved session cookies and quota are removed from this iPhone. This cannot be undone.": "%@ 及其保存的会话 cookies 和额度将从此 iPhone 上移除。此操作无法撤销。",
        "%@ — these %@ accounts, their saved session cookies and quota are removed from this iPhone. This cannot be undone.": "%@ — 这 %@ 个账号、其保存的会话 cookies 和额度将从此 iPhone 上移除。此操作无法撤销。",
        " and %@ more": " 以及另外 %@ 个",
        " and ": " 和 ",
        ", and ": "，和 ",
        "account": "账号",
        "skill": "技能",
        "skills": "技能",
        "on": "已开启",
        "created": "已创建",
        "active": "活跃",
        "archived, read-only": "已归档，只读",
        ", running": "，运行中",
        "Your draft is still here.": "你的草稿还在。",
        "Dedicated proxy on, %@, %@ port %@": "专属代理已开启，%@，%@ 端口 %@",
        "%@, %@, %@ members, %@ messages%@": "%@，%@，%@ 位成员，%@ 条消息%@",
        "%@ members · %@ missing": "%@ 位成员 · %@ 位缺失",
        "\\\"%@\\\" does not look like a host. Use only the address, without http://, a port, or a path — for example gate.example.com.": "\\\"%@\\\" 不像是主机地址。请只填写地址，不要带 http://、端口或路径 — 例如 gate.example.com。",
        "Monitor": "监控",
        "Sessions": "会话",
        "Settings": "设置",
        "All": "全部",
        "Active": "活跃",
        "All cards": "全部卡片",
        "Online · %@ accounts": "在线 · %@ 个账号",
        "Online · 1 account": "在线 · 1 个账号",
        "Appearance": "外观",
        "Light": "浅色",
        "Dark": "深色",
        "System": "跟随系统",
        "Follow the iPhone setting, or always use light or dark. It applies right away and is saved on this iPhone.": "跟随 iPhone 设置，或始终使用浅色/深色。立即生效，并保存在此 iPhone 上。",
        "Account detail": "账号详情",
        "Details": "详情",
        "AUTO-APPROVE": "自动批准",
        "PROXY": "代理",
        "Encrypted backup": "加密备份",
        "Export encrypted backup": "导出加密备份",
        "Import encrypted backup": "导入加密备份",
        "Backup password": "备份密码",
        "Password (at least 4 characters)": "密码（至少 4 个字符）",
        "Repeat password": "再次输入密码",
        "Passwords do not match.": "两次输入的密码不一致。",
        "Include group chats": "包含群聊",
        "Group chats (members, history, roles, hop depth) are included. Thread bindings from desktop are not used on iPhone.": "包含群聊（成员、历史记录、角色、转发跳数）。桌面端的对话绑定在 iPhone 上不使用。",
        "Same .musebackup format as Mac and Windows. Auto-approve and proxy settings stay on this iPhone and are not included.": "与 Mac 和 Windows 相同的 .musebackup 格式。自动批准和代理设置保留在此 iPhone 上，不包含在备份中。",
        "Enter the password for this backup file. Accounts already on this iPhone are skipped; imported accounts start with auto-approve off and no proxy.": "输入此备份文件的密码。此 iPhone 上已有的账号会被跳过；导入的账号默认关闭自动批准且不设代理。",
        "The backup password must be at least 4 characters.": "备份密码至少需要 4 个字符。",
        "This is not a .musebackup file.": "这不是 .musebackup 文件。",
        "The backup file is corrupted.": "备份文件已损坏。",
        "Decryption failed: wrong password or corrupted file.": "解密失败：密码错误或文件已损坏。",
        "Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s), added %@ group chat(s).": "已导入 %@ 个账号（含 %@ 个 cookies），跳过 %@ 个重复账号，新增 %@ 个群聊。",
        "Export": "导出",
        "Import": "导入",
        "Plain JSON backup": "明文 JSON 备份",
        "About": "关于",
        "Version %@": "版本 %@",
        "A fork of muse-switcher by lucaisgrowing (MIT). Each account keeps its own isolated session with the real desktop muse.ai.": "这是 lucaisgrowing 的 muse-switcher 的一个 fork（MIT）。每个账号都与真实的桌面版 muse.ai 保持各自隔离的会话。",
        "Open release page": "打开发布页面",
        "Sorted by Free plan quota left. Additional tokens are shown separately for each account, never combined.": "按免费套餐剩余额度排序。额外 tokens 按每个账号单独显示，绝不合并。",
        "Auto-approve status": "自动批准状态",
        "%@ of %@ accounts have auto-approve on": "%@ / %@ 个账号已开启自动批准",
        "Background mode": "后台模式",
        "Keep-awake is on — the screen stays on while the app is in front.": "保持唤醒已开启 — 应用在前台时屏幕保持常亮。",
        "Keep-awake is off. iOS cannot run auto-approve in the background; turn it on to keep approvals clicking while you are away.": "保持唤醒已关闭。iOS 无法在后台运行自动批准；开启后，即使你不在旁边也能持续点击批准。",
        "Recent auto-approvals": "最近的自动批准记录",
        "Quota not checked yet — open the account to check.": "尚未检查额度 — 打开账号即可检查。",
        "Free plan": "免费套餐",
        "Add account, import cookies or import a backup": "添加账号、导入 cookies 或导入备份",
        "Update v%@ — tap to open the release page": "更新 v%@ — 点按打开发布页面",
        "No active accounts": "没有活跃账号",
        "Active shows accounts with auto-approve on or a live page. Switch to All to see every account.": "“活跃”显示已开启自动批准或有活跃页面的账号。切换到“全部”可查看所有账号。",
        "Check IP / test proxy…": "检查 IP / 测试代理…",
        "Proxy is off for this account.": "此账号的代理已关闭。",
        "No proxy set for this account.": "此账号未设置代理。",
        "Mode": "模式",
        "Off": "关闭",
        "Last opened %@": "上次打开 %@",
        "Never opened on this iPhone": "从未在此 iPhone 上打开",
        "Add one or two in the Accounts tab, then come back.": "在“账号”标签页添加一两个，然后再回来。",
        "Could not create the encrypted backup.": "无法创建加密备份。",
        "Choose a .musebackup file": "选择 .musebackup 文件",
        "Anyone with the file and its password is logged in as you. Keep both safe.": "任何拿到该文件及其密码的人都能以你的身份登录。请妥善保管两者。",
        "A group is made of your Muse accounts, and there are none on this iPhone yet. Add one or two in the Accounts tab, then come back.": "群组由你的 Muse 账号组成，而此 iPhone 上还没有账号。在“账号”标签页添加一两个，然后再回来。",
        "Account %@ of %@": "账号 %@ / %@",
        "Allow everything except “Always allow”.": "允许除“Always allow”外的一切。",
        "Approvals stay manual.": "批准保持手动。",
        "Danger cards stay manual; publish/post/upload is allowed.": "危险卡片保持手动；允许发布/发帖/上传。",
        "From Mac, Windows, iOS or Android": "来自 Mac、Windows、iOS 或 Android",
        "Proxy settings and passwords stay on this iPhone and are not included in backups.": "代理设置和密码保留在此 iPhone 上，不包含在备份中。",
        "Reorder, rename, proxy or delete": "重新排序、重命名、设置代理或删除",
        "The setting is local to this iPhone and is not included in backups. “Always allow” is never clicked automatically, in either mode.": "该设置仅保存在此 iPhone 上，不包含在备份中。两种模式下都不会自动点击“Always allow”。",
        "Me": "我",
        "Step": "第",
        "Paid plan": "付费套餐",
        "Base quota": "基础额度",
        "On": "开启",
        "HTTP": "HTTP",
        "SOCKS5": "SOCKS5",
    ]
    static let indonesian: [String: String] = [
        "Search messages": "Cari pesan",
        "Compare view": "Tampilan banding",
        "Compare view — replies side by side": "Tampilan banding — balasan berdampingan",
        "Swipe sideways to see every reply. Tap Adopt to make one the shared baseline for the next round.": "Geser menyamping untuk melihat semua balasan. Ketuk Adopsi untuk menjadikannya baseline bersama ronde berikutnya.",
        "No member replies yet. Send a question and replies will appear side by side here.": "Belum ada balasan anggota. Kirim pertanyaan dan balasan akan tampil berdampingan di sini.",
        "No replies match the search. Clear the search to see replies side by side.": "Tidak ada balasan yang cocok dengan pencarian. Hapus pencarian untuk melihat balasan berdampingan.",
        "Waiting for member replies…": "Menunggu balasan anggota…",
        "List view": "Tampilan daftar",
        "Export as Markdown": "Ekspor sebagai Markdown",
        "Export failed": "Ekspor gagal",
        "Adopt": "Adopsi",
        "Adopted": "Teradopsi",
        "Adopted baseline": "Baseline teradopsi",
        "Share this proxy with another account?": "Bagikan proxy ini dengan akun lain?",
        "Share anyway": "Tetap bagikan",
        "Account(s) %@ already use this proxy. Sharing one exit IP can link the accounts.": "Akun %@ sudah memakai proxy ini. Berbagi satu IP keluar bisa mengaitkan akun-akun itu.",
        "Commander": "Komandan",
        "Stopped": "Dihentikan",
        "Quote": "Kutip",
        "Replying to": "Membalas",
        "Replying to %@": "Membalas %@",
        "Clear quote": "Hapus kutipan",
        "Photo": "Foto",
        "%@ photo(s)": "%@ foto",
        "%@ photo(s) attached": "%@ foto terlampir",
        "1 round": "1 ronde",
        "%@ rounds": "%@ ronde",
        "Members reply to each other each extra round — quota multiplies.": "Anggota saling membalas tiap ronde ekstra — kuota berlipat.",
        "Share latest round as PNG": "Bagikan ronde terakhir sebagai PNG",
        "Share all as long PNG": "Bagikan semua sebagai PNG panjang",
        "Apply scenario template": "Terapkan template skenario",
        "Template applied: %@": "Template diterapkan: %@",
        "A template sets Commander mode, member roles in order, and shared context. Apply it in the thread after saving if you want roles written immediately.": "Template mengatur mode Komandan, peran anggota sesuai urutan, dan konteks bersama. Terapkan di thread setelah menyimpan kalau peran mau langsung tertulis.",
        "First target is commander: it assigns sub-tasks, the rest execute in parallel, then the commander synthesizes. Member order matters.": "Target pertama jadi komandan: membagi sub-tugas, sisanya eksekusi paralel, lalu komandan menyusun kesimpulan. Urutan anggota penting.",
        "First member commands: assigns sub-tasks, others execute in parallel, commander synthesizes.": "Anggota pertama memimpin: membagi sub-tugas, yang lain eksekusi paralel, komandan menyusun kesimpulan.",
        "Commander needs at least two members — the first commands, the rest execute.": "Komandan butuh minimal dua anggota — yang pertama memimpin, sisanya eksekusi.",
        "Commander dispatch": "Pembagian tugas komandan",
        "Commander task": "Tugas dari komandan",
        "Commander synthesis": "Kesimpulan komandan",
        "Diagram": "Diagram",
        "Source": "Sumber",
        "Share failed": "Gagal membagikan",
        "Usage, last 24 hours": "Penggunaan 24 jam terakhir",
        "+%@%% plan quota": "+%@%% kuota paket",
        "Observed from plan-quota increases between readings on this iPhone. A reset or a missed reading is never counted as usage.": "Dari kenaikan kuota paket antar pembacaan di iPhone ini. Reset atau pembacaan yang terlewat tidak pernah dihitung sebagai penggunaan.",
        "Scheduled tasks": "Tugas terjadwal",
        "None detected yet. Open an account — tasks the page itself loads are listed here, per account.": "Belum terdeteksi. Buka akun — tugas yang dimuat halaman itu sendiri akan terdaftar di sini, per akun.",
        "Cancel": "Batal",
        "Done": "Selesai",
        "Save": "Simpan",
        "Edit": "Ubah",
        "Close": "Tutup",
        "Open": "Buka",
        "Later": "Nanti",
        "Update": "Perbarui",
        "Share": "Bagikan",
        "Dismiss": "Tutup",
        "Create": "Buat",
        "Select": "Pilih",
        "Rename": "Ganti nama",
        "Remove": "Hapus",
        "Copy": "Salin",
        "Copied": "Tersalin",
        "Retry": "Coba lagi",
        "Stop": "Berhenti",
        "Name": "Nama",
        "Account": "Akun",
        "Accounts": "Akun",
        "Dashboard": "Dashboard",
        "Language": "Bahasa",
        "Type": "Tipe",
        "Enabled": "Aktif",
        "Description": "Deskripsi",
        "Instructions": "Instruksi",
        "Members": "Anggota",
        "Archive": "Arsip",
        "Running": "Berjalan",
        "Selected": "Dipilih",
        "Status": "Status",
        "Proxy": "Proxy",
        "Not selected": "Tidak dipilih",
        "Member": "Anggota",
        "Full": "Penuh",
        "Filtered": "Tersaring",
        "Additional tokens": "Token tambahan",
        "No quota yet": "Kuota belum dicek",
        "Quota not checked yet": "Kuota belum dicek",
        "Quota": "Kuota",
        "Logged in": "Sudah login",
        "Not logged in": "Belum login",
        "Sign in": "Masuk",
        "Current account": "Akun saat ini",
        "Opening account…": "Membuka akun…",
        "This account no longer exists.": "Akun ini sudah tidak ada.",
        "Back to dashboard": "Kembali ke dashboard",
        "All accounts and quota": "Semua akun dan kuota",
        "Switch account": "Ganti akun",
        "Next account": "Akun berikutnya",
        "Previous account": "Akun sebelumnya",
        "Swipe up or down to change account": "Geser ke atas atau bawah untuk ganti akun",
        "Reload": "Muat ulang",
        "Reload page": "Muat ulang halaman",
        "Refresh quota": "Perbarui kuota",
        "More actions": "Aksi lainnya",
        "☀️ Keep-awake on — screen stays on for auto-approve": "☀️ Layar tetap menyala — untuk auto-approve",
        "Keep-awake on, screen stays on for auto-approve": "Layar tetap menyala untuk auto-approve",
        "Add account": "Tambah akun",
        "Import backup": "Impor backup",
        "Delete account?": "Hapus akun?",
        "The account, its saved session cookies and its quota are removed from this iPhone. This cannot be undone.": "Akun, cookies sesi tersimpan, dan kuotanya dihapus dari iPhone ini. Ini tidak bisa dibatalkan.",
        "Filtered — danger cards stay manual": "Tersaring — kartu berbahaya tetap manual",
        "Full — allow everything": "Penuh — izinkan semuanya",
        "Filtered: one-time tool “Allow” buttons for this account are clicked automatically, including publish/post/upload/schedule content. Payment/purchase, sending email or messages to people, cards whose main purpose is deleting, password/credential/security changes, “Always allow”, and anything ambiguous stay manual.\n\nFull: EVERY standard one-time “Allow”/“Approve” card is clicked automatically, whatever the task — including payment, deleting and password cards. Only “Always allow” (permanent permission) is never clicked. Full is dangerous: only choose it for an account where that is really what you want. Detection is text-based and cannot be perfect in either mode.": "Tersaring: tombol “Allow” sekali pakai untuk akun ini diklik otomatis, termasuk publish/post/upload/jadwalkan konten. Pembayaran/pembelian, kirim email atau pesan ke orang, kartu yang tujuan utamanya menghapus, perubahan password/kredensial/keamanan, “Always allow”, dan apa pun yang ambigu tetap manual.\n\nPenuh: SEMUA kartu “Allow”/“Approve” sekali pakai standar diklik otomatis, apa pun tugasnya — termasuk pembayaran, hapus, dan password. Hanya “Always allow” (izin permanen) yang tidak pernah diklik. Mode Penuh berbahaya: pilih hanya untuk akun yang memang kamu mau begitu. Deteksinya berbasis teks dan tidak bisa sempurna di mode mana pun.",
        "Hides this update until a newer version is released": "Sembunyikan update ini sampai versi lebih baru dirilis",
        "Most quota left": "Kuota tersisa terbanyak",
        "Open an account and its quota will show up here.": "Buka satu akun dan kuotanya akan muncul di sini.",
        "Refresh quota for open accounts": "Perbarui kuota akun yang terbuka",
        "Group Chats": "Chat Grup",
        "Your groups, with @mentions, roles, review and A2A relay.": "Grup kamu, dengan @mention, peran, review, dan relay A2A.",
        "Open your group chats": "Buka chat grup kamu",
        "Manage": "Kelola",
        "Manage accounts: reorder, rename or delete": "Kelola akun: urutkan, ganti nama, atau hapus",
        "Search accounts by name or email": "Cari akun berdasarkan nama atau email",
        "Clear search": "Hapus pencarian",
        "Open account": "Buka akun",
        "Dedicated proxy…": "Proxy khusus…",
        "Reorder accounts": "Urutkan akun",
        "Change auto-approve mode…": "Ganti mode auto-approve…",
        "Turn on auto-approve…": "Nyalakan auto-approve…",
        "Delete account": "Hapus akun",
        "Open to check quota": "Buka untuk cek kuota",
        "Opens this account": "Membuka akun ini",
        "Dedicated proxy": "Proxy khusus",
        "Proxy off": "Proxy mati",
        "Proxy configured but off": "Proxy diatur tapi mati",
        "No accounts yet": "Belum ada akun",
        "Add your first Muse account and switch between accounts without logging in again. Each one keeps its own isolated session, with the real desktop muse.ai.": "Tambahkan akun Muse pertamamu dan berpindah antar akun tanpa login lagi. Setiap akun punya sesi terpisah sendiri, dengan muse.ai desktop asli.",
        "Import a backup instead": "Impor backup saja",
        "Auto-approve": "Auto-approve",
        "Off by default, per account (long-press an account card): Filtered clicks one-time “Allow” buttons but keeps payment, sending email/messages to people, delete-purpose, password/security and “Always allow” cards manual — publish/post/upload/schedule content is allowed. Full clicks every standard one-time “Allow”/“Approve” card whatever the task, payment/delete/password included; only “Always allow” is never clicked. While the app is in front, up to 4 auto-approve accounts are watched in hidden pages (rotating every 60 seconds when more are on), so you do not need to open each chat. The setting is local to this iPhone and is not included in cookie backups.": "Mati secara default, per akun (tekan lama kartu akun): mode Tersaring mengklik tombol “Allow” sekali pakai tapi pembayaran, kirim email/pesan ke orang, kartu hapus, password/keamanan, dan “Always allow” tetap manual — publish/post/upload/jadwalkan konten diizinkan. Mode Penuh mengklik semua kartu “Allow”/“Approve” sekali pakai standar apa pun tugasnya, termasuk pembayaran/hapus/password; hanya “Always allow” yang tidak pernah diklik. Selama app di depan, sampai 4 akun auto-approve dipantau di halaman tersembunyi (bergantian tiap 60 detik kalau yang menyala lebih banyak), jadi kamu tidak perlu membuka tiap chat. Pengaturan ini lokal di iPhone ini dan tidak ikut backup cookies.",
        "Keep screen awake for auto-approve": "Layar tetap menyala untuk auto-approve",
        "iOS cannot run auto-approve in the background. With this on, the screen will not dim or lock while Muse Switcher is in front, so approvals keep being clicked while you are away. You can leave the app on the dashboard — auto-approve accounts are watched in hidden pages. Uses more battery.": "iOS tidak bisa menjalankan auto-approve di latar belakang. Dengan ini menyala, layar tidak akan redup atau terkunci selama Muse Switcher di depan, jadi approval tetap diklik saat kamu pergi. Kamu bisa meninggalkan app di dashboard — akun auto-approve dipantau di halaman tersembunyi. Memakai baterai lebih banyak.",
        "No account has auto-approve on yet — long-press an account card to turn it on.": "Belum ada akun dengan auto-approve menyala — tekan lama kartu akun untuk menyalakannya.",
        "No auto-approvals logged yet.": "Belum ada auto-approve yang tercatat.",
        "Updates": "Pembaruan",
        "Check for updates": "Cek pembaruan",
        "Checking for updates…": "Mengecek pembaruan…",
        "Checks GitHub for a newer Muse Switcher release now": "Cek GitHub sekarang untuk rilis Muse Switcher yang lebih baru",
        "Backup": "Backup",
        "Export all cookies": "Ekspor semua cookies",
        "Plain cookies backup (JSON)": "Backup cookies biasa (JSON)",
        "Same format as the Mac app": "Format sama seperti app Mac",
        "The backup file is unprotected — treat it like a password. It uses the same format as the Mac app, so you can move accounts between devices. Proxy settings and passwords are not included.": "File backup tidak terproteksi — perlakukan seperti password. Formatnya sama seperti app Mac, jadi akun bisa dipindah antar perangkat. Pengaturan dan password proxy tidak ikut.",
        "Could not write the backup file.": "Tidak bisa menulis file backup.",
        "Could not access the selected file.": "Tidak bisa mengakses file yang dipilih.",
        "Could not read the selected file.": "Tidak bisa membaca file yang dipilih.",
        "This file does not look like a Muse Switcher backup.": "File ini tidak terlihat seperti backup Muse Switcher.",
        "Couldn't check for updates. Check your connection and try again.": "Tidak bisa mengecek pembaruan. Cek koneksimu dan coba lagi.",
        "Choose the language for this app. It applies right away and is saved on this iPhone.": "Pilih bahasa untuk app ini. Langsung berlaku dan tersimpan di iPhone ini.",
        "Select accounts": "Pilih akun",
        "Manage accounts": "Kelola akun",
        "Select All": "Pilih Semua",
        "Deselect All": "Batalkan Pilihan",
        "Stops reordering": "Berhenti mengurutkan",
        "Shows drag handles to reorder accounts": "Tampilkan pegangan seret untuk mengurutkan akun",
        "Select several accounts to delete at once": "Pilih beberapa akun untuk dihapus sekaligus",
        "Tap accounts to select them, then Delete. Select All picks every account in this list.": "Ketuk akun untuk memilihnya, lalu Hapus. Pilih Semua memilih semua akun di daftar ini.",
        "Tap Edit, then drag the handles to change the order accounts appear in on the dashboard and in the switcher. Tap Select to delete several accounts at once.": "Ketuk Ubah, lalu seret pegangannya untuk mengubah urutan akun di dashboard dan di switcher. Ketuk Pilih untuk menghapus beberapa akun sekaligus.",
        "No accounts": "Tidak ada akun",
        "There are no accounts on this iPhone. Tap Done and add one from the dashboard.": "Tidak ada akun di iPhone ini. Ketuk Selesai dan tambahkan dari dashboard.",
        "Tap to deselect": "Ketuk untuk batal memilih",
        "Tap to select for deletion": "Ketuk untuk memilih untuk dihapus",
        "None selected": "Tidak ada yang dipilih",
        "Delete, nothing selected": "Hapus, tidak ada yang dipilih",
        "Delete 1 account?": "Hapus 1 akun?",
        "Delete 1 account": "Hapus 1 akun",
        "Account name": "Nama akun",
        "Rename account": "Ganti nama akun",
        "Only the name shown in this app changes. The Muse account itself is untouched.": "Hanya nama yang tampil di app ini yang berubah. Akun Muse-nya sendiri tidak disentuh.",
        "Use a dedicated proxy for this account": "Pakai proxy khusus untuk akun ini",
        "Only this account's traffic uses it — sign-in, chats, quota and group chats included. Other accounts keep their own connection. If the proxy is down, this account will not load instead of silently using your real IP.": "Hanya trafik akun ini yang memakainya — termasuk masuk, chat, kuota, dan chat grup. Akun lain tetap dengan koneksinya sendiri. Kalau proxy mati, akun ini tidak akan termuat, bukan diam-diam memakai IP aslimu.",
        "Host (gate.example.com)": "Host (gate.example.com)",
        "Port (8080)": "Port (8080)",
        "Username (optional)": "Username (opsional)",
        "Password (saved — leave blank to keep)": "Password (tersimpan — kosongkan untuk tetap pakai)",
        "Password (optional)": "Password (opsional)",
        "Leave username and password empty if your provider whitelists your IP instead. The password is stored in this iPhone's Keychain only — never in the cookie backup.": "Kosongkan username dan password kalau providermu memakai whitelist IP. Password disimpan hanya di Keychain iPhone ini — tidak pernah di backup cookies.",
        "Fill the fields from this": "Isi kolom dari teks ini",
        "How do I get a proxy?": "Bagaimana cara dapat proxy?",
        "Paste what your provider gave you": "Tempel yang diberikan providermu",
        "Also accepts host:port:user:pass. Filling only puts the values in the fields above — check them, test, then Save.": "Juga menerima host:port:user:pass. Mengisi hanya memasukkan nilai ke kolom di atas — cek, tes, lalu Simpan.",
        "Testing…": "Mengetes…",
        "Test connection": "Tes koneksi",
        "Saving reloads this account's page next time you open it, so the new route applies to everything. The login itself is kept.": "Menyimpan akan memuat ulang halaman akun ini saat berikutnya dibuka, supaya rute baru berlaku untuk semuanya. Loginnya sendiri tetap tersimpan.",
        "Remove proxy from this account": "Hapus proxy dari akun ini",
        "Remove this account's proxy?": "Hapus proxy akun ini?",
        "Remove proxy": "Hapus proxy",
        "The saved password is deleted too, and the account goes back to your normal connection.": "Password tersimpan juga dihapus, dan akun kembali ke koneksi biasamu.",
        "Enter the proxy host — the address your provider gave you, like gate.example.com or 203.0.113.10.": "Masukkan host proxy — alamat dari providermu, seperti gate.example.com atau 203.0.113.10.",
        "The port must be a number between 1 and 65535, like 8080 or 1080.": "Port harus angka antara 1 dan 65535, seperti 8080 atau 1080.",
        "The username cannot contain spaces. Copy it exactly as your provider gave it.": "Username tidak boleh mengandung spasi. Salin persis seperti dari providermu.",
        "You typed a password but no username. Fill in both, or clear both if your provider whitelists your IP.": "Kamu mengisi password tapi tanpa username. Isi keduanya, atau kosongkan keduanya kalau providermu memakai whitelist IP.",
        "You typed a username but no password. Fill in both, or clear both if your provider whitelists your IP.": "Kamu mengisi username tapi tanpa password. Isi keduanya, atau kosongkan keduanya kalau providermu memakai whitelist IP.",
        "The password could not be saved to the Keychain, so nothing was changed. Unlock the iPhone and try again.": "Password tidak bisa disimpan ke Keychain, jadi tidak ada yang berubah. Buka kunci iPhone dan coba lagi.",
        "The proxy could not be removed. Try again.": "Proxy tidak bisa dihapus. Coba lagi.",
        "That does not look like a proxy address. Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — the tutorial shows examples.": "Itu tidak terlihat seperti alamat proxy. Pakai protocol://user:pass@host:port (protocol http atau socks5) atau host:port:user:pass — tutorialnya menunjukkan contoh.",
        "Filled in. Test the connection, then Save.": "Sudah terisi. Tes koneksinya, lalu Simpan.",
        "Method": "Cara",
        "Login in app": "Login di app",
        "Import cookies": "Impor cookies",
        "How to add this account": "Cara menambahkan akun ini",
        "Email (optional)": "Email (opsional)",
        "The name is only a label in this app, so make it easy to tell apart — for example the account's purpose.": "Nama hanya label di app ini, jadi buat yang gampang dibedakan — misalnya tujuan akunnya.",
        "Could not add account": "Tidak bisa menambahkan akun",
        "Add a Muse account": "Tambah akun Muse",
        "Its own isolated session, switchable any time without logging in again.": "Sesinya terpisah sendiri, bisa diganti kapan saja tanpa login lagi.",
        "After creating the account, muse.ai opens in its own isolated view. Sign in once — your session is saved automatically.": "Setelah akun dibuat, muse.ai terbuka di tampilannya sendiri yang terpisah. Masuk sekali — sesimu tersimpan otomatis.",
        "Create account": "Buat akun",
        "How do I get my cookies?": "Bagaimana cara dapat cookies saya?",
        "Step by step, in plain words — from Muse Switcher on your Mac or from your browser. Ada ringkasan Bahasa Indonesia juga.": "Langkah demi langkah, dengan kata sederhana — dari Muse Switcher di Mac kamu atau dari browser.",
        "Opens a step-by-step cookie tutorial": "Membuka tutorial cookies langkah demi langkah",
        "Pasted cookies": "Cookies yang ditempel",
        "Paste cookies": "Tempel cookies",
        "Accepts a JSON array, Netscape cookies.txt, or a raw name=value; header. Get them from the Cookie Editor browser extension on your Mac.": "Menerima array JSON, Netscape cookies.txt, atau header name=value; mentah. Ambil dari ekstensi browser Cookie Editor di Mac kamu.",
        "Choose a file…": "Pilih file…",
        "A full Muse Switcher backup file works here too — every account in it is added, duplicates skipped.": "File backup Muse Switcher lengkap juga bisa di sini — semua akun di dalamnya ditambahkan, yang duplikat dilewati.",
        "Dedicated proxy address, optional": "Alamat proxy khusus, opsional",
        "Dedicated proxy (optional)": "Proxy khusus (opsional)",
        "Leave empty for your normal connection. Accepts http:// or socks5:// with user:pass@host:port, or host:port:user:pass. It applies to the account created here; a multi-account backup file keeps each account proxy-free, set them afterwards from the account card. Never use a free proxy for a logged-in account.": "Kosongkan untuk koneksi biasamu. Menerima http:// atau socks5:// dengan user:pass@host:port, atau host:port:user:pass. Ini berlaku untuk akun yang dibuat di sini; file backup banyak akun tetap tanpa proxy untuk tiap akun, atur setelahnya dari kartu akun. Jangan pernah pakai proxy gratis untuk akun yang sudah login.",
        "That proxy address does not look right. Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — or clear the field to use your normal connection.": "Alamat proxy itu terlihat tidak benar. Pakai protocol://user:pass@host:port (protocol http atau socks5) atau host:port:user:pass — atau kosongkan kolomnya untuk memakai koneksi biasamu.",
        "No cookies found. Paste a JSON array, Netscape cookies.txt, or a raw Cookie header.": "Tidak ada cookies ditemukan. Tempel array JSON, Netscape cookies.txt, atau header Cookie mentah.",
        "No cookies found in this file.": "Tidak ada cookies ditemukan di file ini.",
        "This group is gone": "Grup ini sudah tidak ada",
        "It was deleted, so there is no thread to show.": "Grupnya sudah dihapus, jadi tidak ada thread untuk ditampilkan.",
        "Delete this group?": "Hapus grup ini?",
        "Start a new topic?": "Mulai topik baru?",
        "Keep shared context": "Pertahankan konteks bersama",
        "Clear shared context too": "Hapus konteks bersama juga",
        "The group and its whole message history, shared context and skills are removed from this iPhone. The accounts themselves are untouched. This cannot be undone.": "Grup dan seluruh riwayat pesannya, konteks bersama, dan skill dihapus dari iPhone ini. Akunnya sendiri tidak disentuh. Ini tidak bisa dibatalkan.",
        "Kept from the old one-prompt group chats. Read-only — open one to reread it, or delete it from its menu.": "Disimpan dari chat grup satu-prompt lama. Hanya-baca — buka untuk membaca ulang, atau hapus dari menunya.",
        "New group": "Grup baru",
        "A round is running — keep this screen open. You can read any group meanwhile, but sending waits until it finishes.": "Satu ronde sedang berjalan — biarkan layar ini terbuka. Kamu bisa membaca grup mana pun sementara itu, tapi mengirim menunggu sampai selesai.",
        "Several accounts, one room": "Beberapa akun, satu ruangan",
        "A group keeps its members, its history and what they share: background context, a role for each member, and skills. Ask everyone at once, let one draft and the others review, or let members hand off to each other — the same collaboration modes as the Mac app.": "Grup menyimpan anggotanya, riwayatnya, dan yang mereka bagi: konteks latar, peran untuk tiap anggota, dan skill. Tanya semua sekaligus, biarkan satu membuat draf dan yang lain me-review, atau biarkan anggota saling serah-terima — mode kolaborasi yang sama seperti app Mac.",
        "Add an account first": "Tambahkan akun dulu",
        "A group is made of your Muse accounts, and there are none on this iPhone yet. Add one or two on the dashboard, then come back.": "Grup terdiri dari akun Muse kamu, dan belum ada satu pun di iPhone ini. Tambahkan satu atau dua di dashboard, lalu kembali.",
        "Create your first group": "Buat grup pertamamu",
        "Prompts go into each account's chat that is already open, like the Mac app — a group does not start new muse.ai chats. An account sitting on Spaces or settings is taken to muse.ai home first.": "Prompt masuk ke chat tiap akun yang sudah terbuka, seperti app Mac — grup tidak memulai chat muse.ai baru. Akun yang sedang di Spaces atau pengaturan dibawa ke beranda muse.ai dulu.",
        "An account with an unsent draft in its chat box is skipped, never overwritten.": "Akun dengan draf belum terkirim di kotak chatnya dilewati, tidak pernah ditimpa.",
        "No member limit, but accounts run in waves so the phone is never holding every desktop page at once — big groups simply take longer. Keep this screen open while a round runs; iOS can still reclaim a page under memory pressure, and that member will say so instead of hanging.": "Tidak ada batas anggota, tapi akun berjalan bergelombang supaya HP tidak menampung semua halaman desktop sekaligus — grup besar hanya butuh waktu lebih lama. Biarkan layar ini terbuka selama ronde berjalan; iOS masih bisa mengambil kembali halaman saat memori tertekan, dan anggota itu akan mengatakannya, bukan menggantung.",
        "Every account spends its own quota, and review chains and handoffs spend it more than once.": "Setiap akun memakai kuotanya sendiri, dan rantai review serta serah-terima memakainya lebih dari sekali.",
        "Archive · read-only": "Arsip · hanya-baca",
        "Readable now; sending waits for the running round.": "Bisa dibaca sekarang; mengirim menunggu ronde yang berjalan.",
        "No members left — edit to add accounts": "Tidak ada anggota tersisa — ubah untuk menambah akun",
        "Delete group…": "Hapus grup…",
        "Edit group": "Ubah grup",
        "Knowledge & skills": "Pengetahuan & skill",
        "New topic…": "Topik baru…",
        "e.g. Code review board": "mis. Dewan review kode",
        "Pick at least one": "Pilih minimal satu",
        "No upper limit — but every member is a full desktop muse.ai, run in waves, so a big group takes a while and every account spends its own quota. Two to five is the sweet spot on a phone.": "Tidak ada batas atas — tapi setiap anggota adalah muse.ai desktop penuh, berjalan bergelombang, jadi grup besar butuh waktu dan setiap akun memakai kuotanya sendiri. Dua sampai lima paling pas di HP.",
        "Not logged in yet — it will be skipped until it is": "Belum login — akan dilewati sampai sudah login",
        "Speaking order": "Urutan bicara",
        "drafts": "membuat draf",
        "finalises": "memfinalkan",
        "reviews": "me-review",
        "Review flow is defined by this order: the first member drafts, the middle members cross-review, the last one finalises.": "Alur review ditentukan urutan ini: anggota pertama membuat draf, anggota tengah saling me-review, yang terakhir memfinalkan.",
        "Answers are shown in this order, and it is the order waves start in.": "Jawaban ditampilkan dalam urutan ini, dan ini urutan gelombang dimulai.",
        "Collaboration mode": "Mode kolaborasi",
        "Handoff limit": "Batas serah-terima",
        "How many times a reply may hand off to another member before the round stops on its own. Each hop is another full answer, on that account's quota.": "Berapa kali balasan boleh serah-terima ke anggota lain sebelum ronde berhenti sendiri. Setiap lompatan adalah jawaban penuh lain, memakai kuota akun itu.",
        "Pick at least two members for a real draft-and-review chain.": "Pilih minimal dua anggota untuk rantai draf-dan-review yang nyata.",
        "A handoff needs someone to hand off to — pick at least two members.": "Serah-terima butuh seseorang untuk menerima — pilih minimal dua anggota.",
        "All target members answer at the same time — best for comparing takes.": "Semua anggota target menjawab bersamaan — terbaik untuk membandingkan pendapat.",
        "First member drafts → middle members cross-review → last member finalises.": "Anggota pertama membuat draf → anggota tengah saling me-review → anggota terakhir memfinalkan.",
        "Members can @mention another member in a reply to hand off automatically.": "Anggota bisa @mention anggota lain dalam balasan untuk serah-terima otomatis.",
        "Shared context, a role per member, group skills. Uses the saved members — save member changes first if you just made some.": "Konteks bersama, peran per anggota, skill grup. Memakai anggota tersimpan — simpan perubahan anggota dulu kalau baru kamu buat.",
        "Delete group": "Hapus grup",
        "Folded into the next prompt each member receives after you save — once per account, inside its own open chat, so that first reply carries a little extra quota.": "Dimasukkan ke prompt berikutnya yang diterima tiap anggota setelah kamu simpan — sekali per akun, di dalam chat terbukanya sendiri, jadi balasan pertama itu memakai sedikit kuota ekstra.",
        "Shared context": "Konteks bersama",
        "Project background, goals, constraints, or conclusions from past discussions…": "Latar proyek, tujuan, batasan, atau kesimpulan diskusi sebelumnya…",
        "Member roles": "Peran anggota",
        "No members left in the app — edit the group to add accounts before giving anyone a role.": "Tidak ada anggota tersisa di app — ubah grup untuk menambah akun sebelum memberi peran ke siapa pun.",
        "Free text, told to that member and listed for the others — “you are the security auditor” genuinely changes the answers. Leave blank for no role.": "Teks bebas, diberitahukan ke anggota itu dan didaftar untuk yang lain — “kamu auditor keamanan” benar-benar mengubah jawaban. Kosongkan untuk tanpa peran.",
        "Group skills": "Skill grup",
        "The Mac app imports these from a global skill library; this app has no library, so a skill here is written or pasted per group. Enabled skills are briefed to every member with the shared context.": "App Mac mengimpor ini dari pustaka skill global; app ini tidak punya pustaka, jadi skill di sini ditulis atau ditempel per grup. Skill yang aktif diberitahukan ke setiap anggota bersama konteks bersama.",
        "Add a skill": "Tambah skill",
        "Off — kept here, not briefed": "Mati — disimpan di sini, tidak diberitahukan",
        "e.g. Senior architect / Security auditor / Product manager": "mis. Arsitek senior / Auditor keamanan / Manajer produk",
        "Skill name": "Nama skill",
        "e.g. Code security review": "mis. Review keamanan kode",
        "One line: when should members use this?": "Satu baris: kapan anggota harus memakai ini?",
        "The skill itself — rules, checklists, house style. Pasting a SKILL.md body from the Mac app works.": "Skill-nya sendiri — aturan, checklist, gaya rumah. Menempel isi SKILL.md dari app Mac bisa.",
        "Off keeps the skill in the group without briefing it to anyone.": "Mati berarti skill tetap di grup tanpa diberitahukan ke siapa pun.",
        "New skill": "Skill baru",
        "Edit skill": "Ubah skill",
        "Parallel": "Paralel",
        "Review": "Review",
        "A2A relay": "Relay A2A",
        "Queued": "Antre",
        "Preparing": "Menyiapkan",
        "Sending": "Mengirim",
        "Waiting for reply": "Menunggu balasan",
        "Failed": "Gagal",
        "Needs sign-in": "Perlu masuk",
        "Timed out": "Kehabisan waktu",
        "Cancelled": "Dibatalkan",
        "Group no longer exists": "Grup sudah tidak ada",
        "It may have been deleted. Go back to see your other group chats.": "Mungkin sudah dihapus. Kembali untuk melihat chat grup lainnya.",
        "Save this round": "Simpan ronde ini",
        "How group chats work": "Cara kerja chat grup",
        "More": "Lainnya",
        "All target members respond in parallel.": "Semua anggota target merespons secara paralel.",
        "First member drafts → middle members cross-review → last member finalizes.": "Anggota pertama membuat draf → anggota tengah saling me-review → anggota terakhir memfinalkan.",
        "Members can @ another member in a reply to hand off automatically. Target one member to start a relay — @all leaves nobody to hand off to.": "Anggota bisa @ anggota lain dalam balasan untuk serah-terima otomatis. Targetkan satu anggota untuk memulai relay — @all tidak menyisakan siapa pun untuk serah-terima.",
        "Jump to latest message": "Lompat ke pesan terbaru",
        "Nothing was kept from this chat": "Tidak ada yang disimpan dari chat ini",
        "Ask a question below": "Ajukan pertanyaan di bawah",
        "This archived entry has no messages.": "Entri arsip ini tidak punya pesan.",
        "Type @ to mention a specific member, use @Muse auto-select to route by remaining quota, or send to all members — no mention means everyone answers.": "Ketik @ untuk menyebut anggota tertentu, pakai @Muse auto-select untuk diarahkan berdasarkan sisa kuota, atau kirim ke semua anggota — tanpa mention berarti semua menjawab.",
        "Archived group chat — read-only. It is kept for the answers, not for sending; start a new group to ask these accounts again.": "Chat grup arsip — hanya-baca. Disimpan untuk jawabannya, bukan untuk mengirim; mulai grup baru untuk bertanya ke akun-akun ini lagi.",
        "Another group chat is running. Draft here if you like — sending unlocks when that round finishes.": "Chat grup lain sedang berjalan. Buat draf di sini kalau mau — mengirim terbuka saat ronde itu selesai.",
        "None of this group's accounts still exist, so there is nobody to send to. Edit the group to add accounts back.": "Tidak ada akun grup ini yang masih ada, jadi tidak ada yang bisa dikirimi. Ubah grup untuk menambah akun kembali.",
        "@All members": "@Semua anggota",
        "@Muse auto-select": "@Muse pilih-otomatis",
        "Everyone in the group": "Semua orang di grup",
        "Auto-select by remaining quota": "Pilih otomatis berdasarkan sisa kuota",
        "Message the group… @member, @all, or @Muse": "Pesan ke grup… @anggota, @all, atau @Muse",
        "Send to group": "Kirim ke grup",
        "Not sent": "Tidak terkirim",
        "Could not retry": "Tidak bisa mencoba lagi",
        "Saved to shared context": "Tersimpan ke konteks bersama",
        "account deleted": "akun dihapus",
        "No reply came back.": "Tidak ada balasan yang kembali.",
        "Save context": "Simpan konteks",
        "Continue in account": "Lanjut di akun",
        "Auto-selected": "Dipilih otomatis",
        "Where your message goes": "Ke mana pesanmu pergi",
        "Who answers": "Siapa yang menjawab",
        "Modes and context": "Mode dan konteks",
        "Into each account's chat that is already open — it does not start a new chat. An account sitting on a page without a chat box, like Spaces or settings, is taken to muse.ai home first.": "Ke chat tiap akun yang sudah terbuka — tidak memulai chat baru. Akun yang sedang di halaman tanpa kotak chat, seperti Spaces atau pengaturan, dibawa ke beranda muse.ai dulu.",
        "An account with an unsent draft in its chat box is skipped, never overwritten. Its card says so, and Retry works once you have sent or cleared that draft.": "Akun dengan draf belum terkirim di kotak chatnya dilewati, tidak pernah ditimpa. Kartunya mengatakan itu, dan Coba lagi bisa dipakai setelah kamu mengirim atau menghapus draf itu.",
        "Keep this screen open while a round runs. The accounts' pages stay alive behind it; leaving can strand answers halfway.": "Biarkan layar ini terbuka selama ronde berjalan. Halaman akun tetap hidup di belakangnya; pergi bisa membuat jawaban tertahan di tengah jalan.",
        "Every account that answers spends its own quota.": "Setiap akun yang menjawab memakai kuotanya sendiri.",
        "No mention and no chips selected means all members. Chips above the composer pick targets without touching your text; mentions in the text work too — type @ and choose, names with spaces included.": "Tanpa mention dan tanpa chip dipilih berarti semua anggota. Chip di atas kotak pesan memilih target tanpa menyentuh teksmu; mention dalam teks juga bisa — ketik @ dan pilih, termasuk nama dengan spasi.",
        "@Muse auto-select routes to the member with the most quota left, instead of asking everyone.": "@Muse pilih-otomatis mengarahkan ke anggota dengan sisa kuota terbanyak, bukan bertanya ke semua.",
        "A2A handoff needs someone left to hand off to: @all will not relay, because everyone is already in. Target one member to start a relay, and they can @ the next member themselves.": "Serah-terima A2A butuh seseorang yang tersisa untuk menerima: @all tidak akan me-relay, karena semua sudah ikut. Targetkan satu anggota untuk memulai relay, dan mereka bisa @ anggota berikutnya sendiri.",
        "Parallel: all target members answer the same question. Review flow: the first member drafts, the middle members cross-review, the last one finalizes — member order is the pipeline.": "Paralel: semua anggota target menjawab pertanyaan yang sama. Alur review: anggota pertama membuat draf, anggota tengah saling me-review, yang terakhir memfinalkan — urutan anggota adalah pipelinenya.",
        "Save context keeps the start of a reply in the group's shared context, and Save this round keeps a summary of the latest answers. Members are given that context with later messages; the oldest entries fall off once it grows past 8,000 characters.": "Simpan konteks menyimpan awal balasan di konteks bersama grup, dan Simpan ronde ini menyimpan ringkasan jawaban terbaru. Anggota diberi konteks itu bersama pesan berikutnya; entri tertua hilang saat ukurannya melewati 8.000 karakter.",
        "How to get cookies": "Cara mendapatkan cookies",
        "What are cookies?": "Apa itu cookies?",
        "A small piece of text that proves you are already logged in. Copy it from your computer, paste it here, and this app opens the account — no password typing. Pick the one way below that fits you.": "Potongan teks kecil yang membuktikan kamu sudah login. Salin dari komputermu, tempel di sini, dan app ini membuka akunnya — tanpa mengetik password. Pilih satu cara di bawah yang cocok untukmu.",
        "Cookies are your login": "Cookies adalah login kamu",
        "Anyone who has them can open your account without your password. Never send them to anyone, and never paste them into a website, a chat, or an AI — only move them between your own devices.": "Siapa pun yang memilikinya bisa membuka akunmu tanpa password. Jangan pernah kirim ke siapa pun, dan jangan tempel ke website, chat, atau AI — hanya pindahkan antar perangkatmu sendiri.",
        "Easiest: one account from Muse Switcher on your Mac": "Paling gampang: satu akun dari Muse Switcher di Mac kamu",
        "Open Muse Switcher on your Mac. Click the account you want, so it opens and its card expands. Check that it is logged in — you can see its chats.": "Buka Muse Switcher di Mac kamu. Klik akun yang kamu mau, supaya terbuka dan kartunya mengembang. Pastikan sudah login — kamu bisa melihat chatnya.",
        "On that account's card, click the small cookie icon in the bottom row. When you hover over it, it says “Copy Cookie (Netscape)”. A message like “Copied 12 cookies (NETSCAPE)” appears. The cookies are now copied — you will not see them yet.": "Di kartu akun itu, klik ikon cookie kecil di baris bawah. Saat diarahkan, tulisannya “Copy Cookie (Netscape)”. Pesan seperti “Copied 12 cookies (NETSCAPE)” muncul. Cookies sekarang tersalin — kamu belum akan melihatnya.",
        "Get the copy to your iPhone. If your Mac and iPhone use the same Apple ID and are near each other, the copy usually appears on the iPhone by itself (Universal Clipboard) — just paste in the next step. If not, paste it into a note or text file on the Mac, AirDrop that file to your own iPhone, open it, and copy everything.": "Pindahkan salinannya ke iPhone kamu. Kalau Mac dan iPhone memakai Apple ID yang sama dan berdekatan, salinan biasanya muncul sendiri di iPhone (Universal Clipboard) — tinggal tempel di langkah berikutnya. Kalau tidak, tempel ke catatan atau file teks di Mac, AirDrop file itu ke iPhone kamu sendiri, buka, dan salin semuanya.",
        "Back here: type a name for the account, tap the “Paste cookies” box, and paste. Long lines of gibberish are normal. Do not edit or shorten them.": "Kembali di sini: ketik nama untuk akunnya, ketuk kotak “Tempel cookies”, dan tempel. Baris panjang yang terlihat acak itu normal. Jangan ubah atau persingkat.",
        "Tap “Import cookies”. The account is added and opened.": "Ketuk “Impor cookies”. Akun ditambahkan dan dibuka.",
        "The cookie icon only shows on the account that is currently open, so always click the right account first.": "Ikon cookie hanya tampil di akun yang sedang terbuka, jadi selalu klik akun yang benar dulu.",
        "All accounts at once: a backup file": "Semua akun sekaligus: file backup",
        "In Muse Switcher on your Mac, click the cloud icon at the top. When you hover over it, it says “Encrypted backup & WebDAV sync”.": "Di Muse Switcher di Mac kamu, klik ikon awan di atas. Saat diarahkan, tulisannya “Encrypted backup & WebDAV sync”.",
        "Find the card called “Plain cookies backup (JSON)” and click “Export all cookies”. Save the file. Its name looks like muse-switcher-cookies-2026-12-11.json.": "Cari kartu bernama “Plain cookies backup (JSON)” dan klik “Export all cookies”. Simpan filenya. Namanya seperti muse-switcher-cookies-2026-12-11.json.",
        "AirDrop that file to your own iPhone, so it ends up in the Files app.": "AirDrop file itu ke iPhone kamu sendiri, supaya berakhir di app Files.",
        "Back here, tap “Choose a file…” and pick it. Every account in the file is added, and accounts you already have are skipped.": "Kembali di sini, ketuk “Pilih file…” dan pilih file itu. Setiap akun di file ditambahkan, dan akun yang sudah kamu punya dilewati.",
        "Do not paste a backup file into the text box — always use “Choose a file…”. And the encrypted .musebackup file from that same page does not work in this app; you need the plain JSON one, so treat the file like a password and delete it when you are done.": "Jangan tempel file backup ke kotak teks — selalu pakai “Pilih file…”. Dan file .musebackup terenkripsi dari halaman yang sama tidak bekerja di app ini; kamu butuh yang JSON biasa, jadi perlakukan file itu seperti password dan hapus saat selesai.",
        "No desktop app? Copy from your browser": "Tidak punya app desktop? Salin dari browser kamu",
        "On your computer, open muse.ai in your browser and log in. Check that your chats load. Make sure it is the account you want.": "Di komputermu, buka muse.ai di browser dan masuk. Pastikan chatmu termuat. Pastikan itu akun yang kamu mau.",
        "Install a cookie exporter extension, for example Cookie Editor. Only get it from your browser's official extension store.": "Pasang ekstensi pengekspor cookie, misalnya Cookie Editor. Ambil hanya dari toko ekstensi resmi browser kamu.",
        "Keep the muse.ai tab open and in front, then open the extension. Export or copy ALL cookies for this site, as JSON. Button names differ per extension — look for words like “Export” or “Copy”, and choose JSON.": "Biarkan tab muse.ai terbuka dan di depan, lalu buka ekstensinya. Ekspor atau salin SEMUA cookies situs ini, sebagai JSON. Nama tombol berbeda tiap ekstensi — cari kata seperti “Export” atau “Copy”, dan pilih JSON.",
        "Move the text or file to your own iPhone the same way as above: your own clipboard, or AirDrop. Then paste it into the “Paste cookies” box here — or, if it is a .json file, use “Choose a file…”.": "Pindahkan teks atau file ke iPhone kamu sendiri dengan cara yang sama seperti di atas: clipboard kamu sendiri, atau AirDrop. Lalu tempel ke kotak “Tempel cookies” di sini — atau, kalau file .json, pakai “Pilih file…”.",
        "Type a name and tap “Import cookies”.": "Ketik nama dan ketuk “Impor cookies”.",
        "Export while you are on muse.ai, not on another site. One browser profile holds one Muse account, so repeat this per account.": "Ekspor saat kamu di muse.ai, bukan di situs lain. Satu profil browser menampung satu akun Muse, jadi ulangi ini per akun.",
        "What this app accepts": "Yang diterima app ini",
        "In the paste box:": "Di kotak tempel:",
        "A JSON array — text that starts with [ — like a browser extension export.": "Array JSON — teks yang diawali [ — seperti ekspor ekstensi browser.",
        "Netscape cookies.txt — lines separated by tabs. This is what the Mac app's cookie icon copies.": "Netscape cookies.txt — baris dipisah tab. Ini yang disalin ikon cookie app Mac.",
        "A raw cookie header, like name=value; name2=value2. This works, but it leaves out details, so JSON or Netscape is better.": "Header cookie mentah, seperti name=value; name2=value2. Ini bekerja, tapi meninggalkan detail, jadi JSON atau Netscape lebih baik.",
        "With “Choose a file…” (only .json files can be picked):": "Dengan “Pilih file…” (hanya file .json yang bisa dipilih):",
        "A Muse Switcher plain backup file — all its accounts are added, duplicates skipped.": "File backup biasa Muse Switcher — semua akunnya ditambahkan, duplikat dilewati.",
        "A .json file holding one account's cookies.": "File .json berisi cookies satu akun.",
        "If something goes wrong": "Kalau ada yang salah",
        "“No cookies found”": "“Tidak ada cookies ditemukan”",
        "The box was empty, only part of the text got copied, or a backup file was pasted as text. Copy again and paste everything without editing it. A backup file goes through “Choose a file…”, not the box.": "Kotaknya kosong, hanya sebagian teks tersalin, atau file backup ditempel sebagai teks. Salin lagi dan tempel semuanya tanpa mengubahnya. File backup lewat “Pilih file…”, bukan kotak.",
        "It still asks me to log in": "Masih meminta saya login",
        "The cookies are old or expired, the account was not logged in when you copied, or only some cookies came along. Easiest fix: just log in once inside this app. Or log in on the Mac or in the browser first, then copy fresh cookies — all of them — and import again.": "Cookies sudah lama atau kedaluwarsa, akun belum login saat kamu menyalin, atau hanya sebagian cookies ikut. Perbaikan paling gampang: login sekali di dalam app ini. Atau login di Mac atau browser dulu, lalu salin cookies segar — semuanya — dan impor lagi.",
        "It opened the wrong account": "Membuka akun yang salah",
        "The cookies came from a different account or browser profile. On the Mac, click the right account before the cookie icon. In a browser, check who is logged in on muse.ai before you export.": "Cookies berasal dari akun atau profil browser lain. Di Mac, klik akun yang benar sebelum ikon cookie. Di browser, cek siapa yang login di muse.ai sebelum ekspor.",
        "My file is greyed out": "File saya berwarna abu-abu",
        "The file picker only takes .json. For a .txt file, open it, copy everything, and paste it into the box instead. An encrypted .musebackup file is not accepted here — export the plain JSON backup instead.": "Pemilih file hanya menerima .json. Untuk file .txt, buka, salin semuanya, dan tempel ke kotak. File .musebackup terenkripsi tidak diterima di sini — ekspor backup JSON biasa.",
        "The pasted text looks like gibberish": "Teks yang ditempel terlihat acak",
        "That is normal. Cookies are meant for computers, not people. Leave the text exactly as it is.": "Itu normal. Cookies memang untuk komputer, bukan orang. Biarkan teksnya persis seperti itu.",
        "How to get a proxy": "Cara mendapatkan proxy",
        "What is a dedicated proxy?": "Apa itu proxy khusus?",
        "A go-between server for one account. That account's traffic leaves through the proxy's address (its IP) instead of your phone's, like the account is sitting in another city or country. Give each account its own proxy and they no longer share one IP. Accounts without a proxy keep using your normal connection.": "Server perantara untuk satu akun. Trafik akun itu keluar lewat alamat proxy (IP-nya), bukan IP HP kamu, seperti akun itu berada di kota atau negara lain. Beri tiap akun proxynya sendiri dan mereka tidak lagi berbagi satu IP. Akun tanpa proxy tetap memakai koneksi biasamu.",
        "Never use a free proxy for a logged-in account": "Jangan pernah pakai proxy gratis untuk akun yang sudah login",
        "Whoever runs the proxy can see which sites the account connects to and when, and a dishonest one can tamper with unencrypted traffic or harvest sessions. Free proxies are also shared by thousands of strangers, so their IP is usually already flagged, slow, or banned. A proxy you pay a known provider for is the only kind worth putting a login behind.": "Siapa pun yang menjalankan proxy bisa melihat situs apa yang dihubungi akun dan kapan, dan yang tidak jujur bisa mengutak-atik trafik tidak terenkripsi atau memanen sesi. Proxy gratis juga dipakai bersama ribuan orang asing, jadi IP-nya biasanya sudah kena flag, lambat, atau diblokir. Proxy yang kamu bayar ke provider dikenal adalah satu-satunya yang layak untuk login.",
        "Buying one (residential is the usual choice)": "Membeli satu (residential pilihan biasanya)",
        "Pick a proxy provider and a plan. For Muse accounts most people buy residential proxies — addresses that look like normal home internet — ideally static (the same IP every day) rather than rotating, so the account's location does not jump around.": "Pilih provider proxy dan paketnya. Untuk akun Muse kebanyakan orang membeli proxy residential — alamat yang terlihat seperti internet rumah biasa — idealnya static (IP sama tiap hari) bukan rotating, supaya lokasi akun tidak melompat-lompat.",
        "Choose the country or city you want the account to appear from, and how many proxies you need — one per account you want to separate.": "Pilih negara atau kota tempat akun ingin terlihat berasal, dan berapa proxy yang kamu butuh — satu per akun yang ingin dipisah.",
        "The provider gives you a host, a port, and usually a username and password, often as one line like this:": "Provider memberimu host, port, dan biasanya username dan password, sering dalam satu baris seperti ini:",
        "HTTP and SOCKS5 both work here. If the provider offers both for the same proxy, either is fine on iPhone — use the host and port that match the type you pick, they are often different ports.": "HTTP dan SOCKS5 keduanya bekerja di sini. Kalau provider menawarkan keduanya untuk proxy yang sama, mana pun boleh di iPhone — pakai host dan port yang cocok dengan tipe pilihanmu, portnya sering berbeda.",
        "Some providers authenticate by IP whitelist instead of a password: you register your own IP with them and leave username and password empty here. That breaks when your IP changes (mobile data changes it often), so username + password is easier on a phone.": "Sebagian provider autentikasi lewat whitelist IP, bukan password: kamu mendaftarkan IP kamu ke mereka dan mengosongkan username dan password di sini. Itu rusak saat IP kamu berubah (data seluler sering mengubahnya), jadi username + password lebih gampang di HP.",
        "Putting it on an account": "Memasangnya ke akun",
        "On the dashboard, long-press the account's card and tap “Dedicated proxy…”. Or tap Manage, then the … menu on the account's row. You can also paste a proxy address while adding a new account, so even the first sign-in uses it.": "Di dashboard, tekan lama kartu akun dan ketuk “Proxy khusus…”. Atau ketuk Kelola, lalu menu … di baris akun. Kamu juga bisa menempel alamat proxy saat menambahkan akun baru, supaya masuk pertama pun memakainya.",
        "Paste the whole line from your provider into “Paste what your provider gave you” and tap “Fill the fields from this”. Check the filled host, port, type and username look right.": "Tempel seluruh baris dari providermu ke “Tempel yang diberikan providermu” dan ketuk “Isi kolom dari teks ini”. Cek host, port, tipe, dan username yang terisi terlihat benar.",
        "Tap “Test connection”. “Proxy reachable” with a time in ms means the address and password work. Anything else, fix the fields before saving — the troubleshooting below covers the usual causes.": "Ketuk “Tes koneksi”. “Proxy reachable” dengan waktu dalam ms berarti alamat dan password bekerja. Selain itu, perbaiki kolomnya sebelum menyimpan — pemecahan masalah di bawah mencakup penyebab biasanya.",
        "Make sure the switch at the top is on, then Save. The account's card now shows a “Dedicated proxy” badge with the endpoint.": "Pastikan switch di atas menyala, lalu Simpan. Kartu akun sekarang menunjukkan lencana “Proxy khusus” dengan endpointnya.",
        "Open the account. Its page reloads once so everything — sign-in, chats, quota, group chats — goes through the proxy from then on. Your login is kept.": "Buka akunnya. Halamannya dimuat ulang sekali supaya semuanya — masuk, chat, kuota, chat grup — lewat proxy sejak saat itu. Loginmu tetap tersimpan.",
        "The password is stored in this iPhone's Keychain only. It is not in the cookie backup file, so after moving accounts to another device you type the proxy password there once more.": "Password disimpan hanya di Keychain iPhone ini. Tidak ada di file backup cookies, jadi setelah memindah akun ke perangkat lain kamu mengetik password proxy di sana sekali lagi.",
        "Test says “Proxy unavailable”": "Tes mengatakan “Proxy unavailable”",
        "The host, port, username or password is wrong, the proxy plan expired, or the provider only allows whitelisted IPs. Copy the line from the provider again exactly, check the type (HTTP vs SOCKS5) matches the port, and confirm the plan is still active.": "Host, port, username, atau password salah, paket proxy kedaluwarsa, atau provider hanya mengizinkan IP whitelist. Salin baris dari provider lagi persis, cek tipe (HTTP vs SOCKS5) cocok dengan port, dan pastikan paket masih aktif.",
        "The account page will not load at all": "Halaman akun tidak mau termuat sama sekali",
        "That is this app refusing to fall back to your real IP when the proxy is down — by design, so the account never leaks its real location by accident. Fix the proxy, or turn its switch off to use your normal connection again.": "Itu app ini menolak kembali ke IP aslimu saat proxy mati — memang disengaja, supaya akun tidak pernah membocorkan lokasi aslinya tanpa sengaja. Perbaiki proxynya, atau matikan switch-nya untuk memakai koneksi biasamu lagi.",
        "It asks me to sign in again": "Meminta saya masuk lagi",
        "A new IP can look like a new location to Muse, so a fresh sign-in or a security check the first time is normal. Sign in once through the proxy and it settles. Avoid switching one account between many IPs.": "IP baru bisa terlihat seperti lokasi baru bagi Muse, jadi masuk ulang atau cek keamanan pertama kali itu normal. Masuk sekali lewat proxy dan akan tenang. Hindari memindah satu akun antar banyak IP.",
        "Everything is slow": "Semuanya lambat",
        "Pick a proxy city closer to you, or a static residential plan instead of a rotating one. The test button's ms number is a quick way to compare.": "Pilih kota proxy yang lebih dekat denganmu, atau paket residential static bukan rotating. Angka ms tombol tes adalah cara cepat membandingkan.",
        "Update v%@ available": "Pembaruan v%@ tersedia",
        "You have v%@. On iOS the new version still installs via Sideloadly, AltStore or Xcode.": "Kamu punya v%@. Di iOS versi baru tetap dipasang lewat Sideloadly, AltStore, atau Xcode.",
        "Opens the v%@ release page in Safari": "Membuka halaman rilis v%@ di Safari",
        "%@ — %@%% left": "%@ — tersisa %@%%",
        "%@%% left": "tersisa %@%%",
        "1 account": "1 akun",
        "%@ accounts": "%@ akun",
        "%@ logged in · %@ quota checked": "%@ sudah login · kuota %@ dicek",
        "%@ of %@": "%@ dari %@",
        "No accounts match \"%@\"": "Tidak ada akun cocok dengan \"%@\"",
        "Try a different name or email, or clear the search to see all %@ accounts.": "Coba nama atau email lain, atau hapus pencarian untuk melihat semua %@ akun.",
        "Auto-approve %@ — tool Allow buttons are clicked automatically": "Auto-approve %@ — tombol Allow tool diklik otomatis",
        "Turn off auto-approve (%@)": "Matikan auto-approve (%@)",
        "Auto-approve %@": "Auto-approve %@",
        "Auto-approve for %@?": "Auto-approve untuk %@?",
        "Auto-approve %@ — turn off": "Auto-approve %@ — matikan",
        "Delete %@": "Hapus %@",
        "Checked %@": "Dicek %@",
        " · last opened %@": " · terakhir dibuka %@",
        "Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s).": "Mengimpor %@ akun dengan %@ cookies, melewati %@ duplikat.",
        "Update v%@ available — see the banner at the top.": "Pembaruan v%@ tersedia — lihat banner di atas.",
        "You're on the latest version (%@).": "Kamu sudah di versi terbaru (%@).",
        "Actions for %@": "Aksi untuk %@",
        "%@ cookies": "%@ cookies",
        "Delete (%@)": "Hapus (%@)",
        "Delete %@ selected accounts": "Hapus %@ akun terpilih",
        "%@ of %@ selected": "%@ dari %@ dipilih",
        "Delete %@ accounts?": "Hapus %@ akun?",
        "Delete %@ accounts": "Hapus %@ akun",
        "Proxy — %@": "Proxy — %@",
        "Switch account, currently %@": "Ganti akun, saat ini %@",
        "Account %@": "Akun %@",
        "Delete “%@”": "Hapus “%@”",
        "The group and its whole message history (%@ %@), shared context and skills are removed from this iPhone. The accounts themselves, and the chats inside muse.ai, are untouched. This cannot be undone.": "Grup dan seluruh riwayat pesannya (%@ %@), konteks bersama, dan skill dihapus dari iPhone ini. Akunnya sendiri, dan chat di dalam muse.ai, tidak disentuh. Ini tidak bisa dibatalkan.",
        "message": "pesan",
        "messages": "pesan",
        "“%@” starts over: its messages here are cleared and every member is re-briefed on the next send. Members, roles and skills stay. Nothing is deleted inside the accounts' own muse.ai chats.": "“%@” mulai dari awal: pesannya di sini dihapus dan setiap anggota diberi pengarahan ulang pada kiriman berikutnya. Anggota, peran, dan skill tetap. Tidak ada yang dihapus di dalam chat muse.ai akun itu sendiri.",
        "“%@” is running — keep this screen open. You can read any group meanwhile, but sending waits until this round finishes, and Close is paused so the pages stay alive.": "“%@” sedang berjalan — biarkan layar ini terbuka. Kamu bisa membaca grup mana pun sementara itu, tapi mengirim menunggu sampai ronde ini selesai, dan Tutup dijeda supaya halaman tetap hidup.",
        "%@ members": "%@ anggota",
        "%@ member": "%@ anggota",
        " · %@ no longer in the app": " · %@ tidak lagi di app",
        " · %@ removed — edit to tidy up": " · %@ dihapus — ubah untuk merapikan",
        "Options for %@": "Opsi untuk %@",
        "Move %@ earlier": "Pindah %@ lebih awal",
        "Move %@ later": "Pindah %@ lebih akhir",
        "%@ picked": "%@ dipilih",
        "%@ former %@ deleted from the app and will be dropped when you save. Their old messages stay in the thread under their name.": "%@ mantan %@ dihapus dari app dan akan dibuang saat kamu simpan. Pesan lama mereka tetap di thread dengan nama mereka.",
        "member was": "anggota",
        "members were": "anggota",
        "1 hop": "1 lompatan",
        "%@ hops": "%@ lompatan",
        "Over the %@-character limit the Mac app uses — trim it to save. Nothing is cut off behind your back.": "Melebihi batas %@ karakter yang dipakai app Mac — persingkat untuk menyimpan. Tidak ada yang dipotong diam-diam.",
        "Background every member should know, up to %@ characters. It is sent into each account's open chat, so keep secrets you would not type there out of it.": "Latar yang harus diketahui setiap anggota, sampai %@ karakter. Ini dikirim ke chat terbuka tiap akun, jadi jangan masukkan rahasia yang tidak akan kamu ketik di sana.",
        "%@ on": "%@ menyala",
        "%@ enabled": "%@ aktif",
        "%@ characters": "%@ karakter",
        "Collaboration mode: %@": "Mode kolaborasi: %@",
        "Working — keep this screen open. Up to %@ accounts answer at once, the rest queue. The composer unlocks when the round ends.": "Bekerja — biarkan layar ini terbuka. Sampai %@ akun menjawab sekaligus, sisanya antre. Kotak pesan terbuka saat ronde berakhir.",
        "Queued — starts when a slot frees up. Only %@ accounts run at once, so nobody is left fighting for memory.": "Antre — mulai saat slot kosong. Hanya %@ akun berjalan sekaligus, jadi tidak ada yang berebut memori.",
        "At most %@ accounts run at the same time — every one is a full desktop muse.ai, which is real memory on a phone. The rest queue and start as slots free up.": "Paling banyak %@ akun berjalan bersamaan — setiap satu adalah muse.ai desktop penuh, yang memakan memori nyata di HP. Sisanya antre dan mulai saat slot kosong.",
        "Handoff %@": "Serah-terima %@",
        "To %@": "Ke %@",
        "%@ and its saved session cookies and quota are removed from this iPhone. This cannot be undone.": "%@ dan cookies sesi tersimpan serta kuotanya dihapus dari iPhone ini. Ini tidak bisa dibatalkan.",
        "%@ — these %@ accounts, their saved session cookies and quota are removed from this iPhone. This cannot be undone.": "%@ — %@ akun ini, cookies sesi tersimpan dan kuotanya dihapus dari iPhone ini. Ini tidak bisa dibatalkan.",
        " and %@ more": " dan %@ lagi",
        " and ": " dan ",
        ", and ": ", dan ",
        "account": "akun",
        "skill": "skill",
        "skills": "skill",
        "on": "menyala",
        "created": "dibuat",
        "active": "aktif",
        "archived, read-only": "diarsipkan, hanya-baca",
        ", running": ", berjalan",
        "Your draft is still here.": "Drafmu masih di sini.",
        "Dedicated proxy on, %@, %@ port %@": "Proxy khusus menyala, %@, %@ port %@",
        "%@, %@, %@ members, %@ messages%@": "%@, %@, %@ anggota, %@ pesan%@",
        "%@ members · %@ missing": "%@ anggota · %@ hilang",
        "\"%@\" does not look like a host. Use only the address, without http://, a port, or a path — for example gate.example.com.": "\"%@\" tidak terlihat seperti host. Pakai alamatnya saja, tanpa http://, port, atau path — misalnya gate.example.com.",
        "Monitor": "Monitor",
        "Sessions": "Sesi",
        "Settings": "Pengaturan",
        "All": "Semua",
        "Active": "Aktif",
        "All cards": "Semua Kartu",
        "Online · %@ accounts": "Online · %@ akun",
        "Online · 1 account": "Online · 1 akun",
        "Appearance": "Tampilan",
        "Light": "Terang",
        "Dark": "Gelap",
        "System": "Sistem",
        "Follow the iPhone setting, or always use light or dark. It applies right away and is saved on this iPhone.": "Ikut pengaturan iPhone, atau selalu terang atau gelap. Langsung berlaku dan tersimpan di iPhone ini.",
        "Account detail": "Detail akun",
        "Details": "Detail",
        "AUTO-APPROVE": "AUTO-APPROVE",
        "PROXY": "PROXY",
        "Encrypted backup": "Backup terenkripsi",
        "Export encrypted backup": "Ekspor backup terenkripsi",
        "Import encrypted backup": "Impor backup terenkripsi",
        "Backup password": "Password backup",
        "Password (at least 4 characters)": "Password (minimal 4 karakter)",
        "Repeat password": "Ulangi password",
        "Passwords do not match.": "Password tidak sama.",
        "Include group chats": "Sertakan group chats",
        "Group chats (members, history, roles, hop depth) are included. Thread bindings from desktop are not used on iPhone.": "Group chats (anggota, riwayat, peran, hop depth) ikut disertakan. Thread bindings dari desktop tidak dipakai di iPhone.",
        "Same .musebackup format as Mac and Windows. Auto-approve and proxy settings stay on this iPhone and are not included.": "Format .musebackup yang sama dengan Mac dan Windows. Pengaturan auto-approve dan proxy tetap di iPhone ini dan tidak ikut disertakan.",
        "Enter the password for this backup file. Accounts already on this iPhone are skipped; imported accounts start with auto-approve off and no proxy.": "Masukkan password file backup ini. Akun yang sudah ada di iPhone ini di-skip; akun hasil impor mulai dengan auto-approve mati dan tanpa proxy.",
        "The backup password must be at least 4 characters.": "Password backup minimal 4 karakter.",
        "This is not a .musebackup file.": "Ini bukan file .musebackup.",
        "The backup file is corrupted.": "File backup rusak.",
        "Decryption failed: wrong password or corrupted file.": "Dekripsi gagal: password salah atau file rusak.",
        "Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s), added %@ group chat(s).": "Impor %@ akun dengan %@ cookies, skip %@ duplikat, tambah %@ group chat.",
        "Export": "Ekspor",
        "Import": "Impor",
        "Plain JSON backup": "Backup JSON biasa",
        "About": "Tentang",
        "Version %@": "Versi %@",
        "A fork of muse-switcher by lucaisgrowing (MIT). Each account keeps its own isolated session with the real desktop muse.ai.": "Fork dari muse-switcher oleh lucaisgrowing (MIT). Setiap akun punya sesi terisolasi sendiri dengan muse.ai desktop asli.",
        "Open release page": "Buka halaman rilis",
        "Sorted by Free plan quota left. Additional tokens are shown separately for each account, never combined.": "Diurutkan dari sisa quota Free plan terbanyak. Additional tokens ditampilkan terpisah per akun, tidak pernah digabung.",
        "Auto-approve status": "Status auto-approve",
        "%@ of %@ accounts have auto-approve on": "%@ dari %@ akun auto-approve-nya menyala",
        "Background mode": "Mode background",
        "Keep-awake is on — the screen stays on while the app is in front.": "Keep-awake menyala — layar tetap menyala selama app di depan.",
        "Keep-awake is off. iOS cannot run auto-approve in the background; turn it on to keep approvals clicking while you are away.": "Keep-awake mati. iOS tidak bisa menjalankan auto-approve di background; nyalakan supaya persetujuan tetap diklik saat kamu pergi.",
        "Recent auto-approvals": "Auto-approve terakhir",
        "Quota not checked yet — open the account to check.": "Quota belum dicek — buka akunnya untuk cek.",
        "Free plan": "Free plan",
        "Add account, import cookies or import a backup": "Tambah akun, impor cookies, atau impor backup",
        "Update v%@ — tap to open the release page": "Update v%@ — ketuk untuk buka halaman rilis",
        "No active accounts": "Tidak ada akun aktif",
        "Active shows accounts with auto-approve on or a live page. Switch to All to see every account.": "Aktif menampilkan akun dengan auto-approve menyala atau halaman yang sedang hidup. Pindah ke Semua untuk melihat semua akun.",
        "Check IP / test proxy…": "Cek IP / tes proxy…",
        "Proxy is off for this account.": "Proxy mati untuk akun ini.",
        "No proxy set for this account.": "Belum ada proxy untuk akun ini.",
        "Mode": "Mode",
        "Off": "Mati",
        "Last opened %@": "Terakhir dibuka %@",
        "Never opened on this iPhone": "Belum pernah dibuka di iPhone ini",
        "Add one or two in the Accounts tab, then come back.": "Tambah satu atau dua di tab Akun, lalu kembali ke sini.",
        "Could not create the encrypted backup.": "Tidak bisa membuat backup terenkripsi.",
        "Choose a .musebackup file": "Pilih file .musebackup",
        "Anyone with the file and its password is logged in as you. Keep both safe.": "Siapa pun yang punya file dan password-nya bisa login sebagai kamu. Jaga keduanya.",
        "A group is made of your Muse accounts, and there are none on this iPhone yet. Add one or two in the Accounts tab, then come back.": "Grup terdiri dari akun Muse kamu, dan belum ada satu pun di iPhone ini. Tambah satu atau dua di tab Akun, lalu kembali ke sini.",
        "Account %@ of %@": "Akun %@ dari %@",
        "Allow everything except “Always allow”.": "Izinkan semuanya kecuali “Always allow”.",
        "Approvals stay manual.": "Persetujuan tetap manual.",
        "Danger cards stay manual; publish/post/upload is allowed.": "Kartu berbahaya tetap manual; publish/post/upload diizinkan.",
        "From Mac, Windows, iOS or Android": "Dari Mac, Windows, iOS, atau Android",
        "Proxy settings and passwords stay on this iPhone and are not included in backups.": "Pengaturan dan password proxy tetap di iPhone ini dan tidak ikut backup.",
        "Reorder, rename, proxy or delete": "Urutkan, ganti nama, proxy, atau hapus",
        "The setting is local to this iPhone and is not included in backups. “Always allow” is never clicked automatically, in either mode.": "Pengaturan ini lokal di iPhone ini dan tidak ikut backup. “Always allow” tidak pernah diklik otomatis, di mode mana pun.",
    ]
}
