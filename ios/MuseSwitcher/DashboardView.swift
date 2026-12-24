import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

/// Tab shell screens (redesign): Akun (DashboardView), Monitor,
/// Pengaturan and the account detail sheet. The Sesi tab is
/// GroupChatsView embedded, and the middle + tab opens
/// AddAccountView — both wired in ContentView.
///
/// Quota is always two separate lines wherever it appears — the
/// plan line (Free plan / Paid plan, percent left plus reset) and
/// Additional tokens (percent left plus token amount) — never
/// merged into one number. Quota is filled in when an account is
/// opened; these screens never open web views on their own, the
/// refresh button only re-checks accounts whose page is live.

// MARK: - Shared quota / badges

/// The two quota lines for one account. With no snapshot yet it
/// says so instead of inventing numbers; with a snapshot but no
/// additional-token balance reported by the backend, the second
/// line still shows, with an em dash.
struct QuotaTwoLinesView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let account: MuseAccount
    var onDark: Bool = false

    @ObservedObject private var quota = QuotaService.shared

    var body: some View {
        if let snapshot = quota.snapshots[account.id] {
            VStack(alignment: .leading, spacing: 12) {
                QuotaMeter(
                    label: snapshot.planLabel,
                    value: snapshot.planValue,
                    subtext: snapshot.planSubtext,
                    remainingPercent: snapshot.displayPlanRemainingPercent,
                    onDark: onDark
                )
                if snapshot.extraLabel != nil || snapshot.extraValue != nil
                    || snapshot.displayExtraRemainingPercent != nil {
                    QuotaMeter(
                        label: "Additional tokens",
                        value: snapshot.extraValue ?? "",
                        subtext: snapshot.extraSubtext,
                        remainingPercent: snapshot.displayExtraRemainingPercent,
                        onDark: onDark
                    )
                } else {
                    // Placeholder meter, exactly as tall as a loaded
                    // one, so the card never changes height.
                    QuotaMeter(
                        label: "Additional tokens",
                        value: "—",
                        subtext: " ",
                        remainingPercent: nil,
                        onDark: onDark
                    )
                }
            }
        } else {
            // Not checked yet: two placeholder meters with empty
            // bars, identical height to loaded quota. The deck
            // card must never be shorter just because its info
            // has not loaded.
            VStack(alignment: .leading, spacing: 12) {
                QuotaMeter(
                    label: "Free plan",
                    value: "—",
                    subtext: L("Open to check quota") + lastOpenedText,
                    remainingPercent: nil,
                    onDark: onDark
                )
                QuotaMeter(
                    label: "Additional tokens",
                    value: "—",
                    subtext: " ",
                    remainingPercent: nil,
                    onDark: onDark
                )
            }
        }
    }

    private var lastOpenedText: String {
        guard let date = account.lastOpenedAt else { return "" }
        return String(format: L(" · last opened %@"), AppTheme.relativeText(for: date))
    }
}

/// AUTO-APPROVE / PROXY capsules for the big card, grid and
/// Monitor rows. Proxy only badges when it is actually enabled;
/// a configured-but-off proxy is stated in the detail sheet.
struct AccountBadgesView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let account: MuseAccount
    var onDark: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if account.autoApprove {
                badge(
                    text: L("AUTO-APPROVE") + " · " + account.autoApproveModeLabel,
                    systemImage: "checkmark.shield.fill",
                    tint: .orange
                )
            }
            if let proxy = account.proxy, proxy.enabled {
                badge(
                    text: L("PROXY"),
                    systemImage: "network",
                    tint: .indigo
                )
                .accessibilityLabel(String(
                    format: L("Dedicated proxy on, %@, %@ port %@"),
                    proxy.type.label, proxy.host, "\(proxy.port)"))
            }
        }
    }

    private func badge(text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(onDark ? Color.white : tint)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(onDark ? Color.white.opacity(0.25) : tint.opacity(0.14)))
    }
}

/// Re-checks quota only where a web view is already alive, and
/// drains the auto-approve log for those accounts. Shared by the
/// Akun header refresh, pull-to-refresh and Monitor.
@MainActor
func refreshLiveAccountQuota() {
    for id in WebViewManager.shared.liveAccountIDs {
        WebViewManager.shared.drainAutoApproveLog(accountID: id)
        if let webView = WebViewManager.shared.existingWebView(for: id) {
            QuotaService.shared.refresh(accountID: id, webView: webView, force: true)
        }
    }
}

/// Vertical card deck, isolated in its own View on purpose:
/// the drag offset is @State here, so swiping re-renders only
/// these four cards and the indicator. When the offset lived in
/// DashboardView, every drag frame re-evaluated the header,
/// search bar and the entire account grid — visible jank.
/// Every card is exactly `cardHeight` tall (badges row and the
/// two quota meters are reserved/placeholder-filled), so a card
/// whose quota has not loaded is never shorter than the rest.
struct AccountsDeckView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let accounts: [MuseAccount]
    @Binding var carouselID: UUID?
    @Binding var scrollLocked: Bool
    let onOpen: (MuseAccount) -> Void
    let onDetails: (MuseAccount) -> Void
    let menu: (MuseAccount) -> AnyView

    @ObservedObject private var quota = QuotaService.shared
    @State private var dragOffset: CGFloat = 0
    @State private var settling = false

    static let cardHeight: CGFloat = 318

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            deck
            carouselIndicator
        }
    }

    // MARK: Big swipeable cards

    /// Vertical card deck like the reference: ONE front card with
    /// the top edges of the next two accounts peeking out above it,
    /// and swiping UP/DOWN on the card brings the next/previous
    /// account to the front (wrapping around). Not a horizontal
    /// carousel and not just a stacked look — the gesture is the
    /// navigation. The drag is claimed by the card itself, so the
    /// page does not scroll while starting on the card; scrolling
    /// from anywhere else on the page is untouched. Tap Open /
    /// Details / the card itself still work (the drag needs 16pt
    /// of mostly-vertical travel before it counts).
    private var deck: some View {
        let count: Int = accounts.count
        let index: Int = carouselID.flatMap { id in accounts.firstIndex { $0.id == id } } ?? 0
        let front: MuseAccount = accounts[min(index, max(0, count - 1))]
        let next: MuseAccount = accounts[(index + 1) % count]
        let next2: MuseAccount = accounts[(index + 2) % count]
        let prev: MuseAccount = accounts[(index - 1 + count) % count]
        // 0 at rest, 1 once the finger has travelled most of a
        // card. Behind cards interpolate on this, so the stack
        // morphs continuously instead of jumping on release.
        // All values are precomputed with explicit types and each
        // layer is built by its own function: inlining four
        // bigCard layers with ternary arithmetic in one ZStack
        // expression made the type checker time out
        // ("expression too complex") in Release builds.
        let progress: CGFloat = min(1, abs(dragOffset) / max(1, Self.cardHeight * 0.6))
        let up: Bool = dragOffset < 0
        let next2Scale: CGFloat = up ? 0.92 + 0.04 * progress : 0.92 - 0.02 * progress
        let next2OffsetY: CGFloat = up ? -20 + 10 * progress : -20 - 6 * progress
        let next2Opacity: Double = up ? 1 : 1 - 0.4 * Double(progress)
        let nextScale: CGFloat = up ? 0.96 + 0.04 * progress : 0.96 - 0.04 * progress
        let nextOffsetY: CGFloat = up ? -10 + 10 * progress : -10 - 10 * progress
        let frontScale: CGFloat = up ? 1 : 1 - 0.04 * progress
        let frontOffsetY: CGFloat = up ? dragOffset : -10 * progress
        let prevOffsetY: CGFloat = dragOffset - Self.cardHeight - 24
        return ZStack(alignment: .bottom) {
            if count > 2 {
                deckBackCard(next2, scale: next2Scale, offsetY: next2OffsetY, opacity: next2Opacity)
            }
            if count > 1 {
                deckBackCard(next, scale: nextScale, offsetY: nextOffsetY, opacity: 1)
            }
            deckFrontCard(front, scale: frontScale, offsetY: frontOffsetY)
            if count > 1, dragOffset > 0 {
                // Previous card slides in from the top, following
                // the finger 1:1, covering the front card.
                deckBackCard(prev, scale: 1, offsetY: prevOffsetY, opacity: 1)
            }
        }
        .frame(height: Self.cardHeight + 24, alignment: .bottom)
        .clipped()
        .contentShape(Rectangle())
        // High priority + tiny minimum distance: the deck claims
        // the drag before the page ScrollView can start scrolling,
        // so the page never moves under the card. Taps (no travel)
        // still reach Open / Details / the card.
        .highPriorityGesture(deckDragGesture)
        .accessibilityHint(L("Swipe up or down to change account"))
    }

    /// One non-interactive card behind (or sliding over) the
    /// front card. Split out of `deck` so the ZStack expression
    /// stays small enough for the type checker.
    private func deckBackCard(_ account: MuseAccount, scale: CGFloat, offsetY: CGFloat, opacity: Double) -> some View {
        bigCard(account)
            .frame(height: Self.cardHeight)
            .scaleEffect(scale)
            .offset(y: offsetY)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The interactive front card, split out of `deck` for the
    /// same type-checker reason as `deckBackCard`.
    private func deckFrontCard(_ account: MuseAccount, scale: CGFloat, offsetY: CGFloat) -> some View {
        bigCard(account, interactive: true)
            .scaleEffect(scale)
            .offset(y: offsetY)
    }

    /// Deck swipe gesture, split out of `deck` so its closures
    /// are type-checked separately from the ZStack expression.
    private var deckDragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard !settling, accounts.count > 1 else { return }
                if !scrollLocked { scrollLocked = true }
                dragOffset = value.translation.height
            }
            .onEnded { value in
                guard !settling, accounts.count > 1 else { return }
                let dy: CGFloat = value.translation.height
                let predicted: CGFloat = value.predictedEndTranslation.height
                if dy < -70 || predicted < -180 {
                    settleDeck(step: 1)
                } else if dy > 70 || predicted > 180 {
                    settleDeck(step: -1)
                } else {
                    withAnimation(.easeOut(duration: 0.22),
                                  completionCriteria: .logicallyComplete) {
                        dragOffset = 0
                    } completion: {
                        scrollLocked = false
                    }
                }
            }
    }

    /// Animates the current drag to completion (front card exits
    /// up, or previous card lands from the top), then swaps the
    /// front account with no animation — the card the user sees
    /// at the end of the animation IS the new front card, so
    /// there is no jump.
    private func settleDeck(step: Int) {
        guard accounts.count > 1, !settling else { return }
        settling = true
        scrollLocked = true
        let target: CGFloat = step > 0 ? -(Self.cardHeight + 24) : (Self.cardHeight + 24)
        // Duration follows the remaining distance and easeOut
        // lands exactly on target (a spring overshoots, then the
        // swap reads as a hitch).
        let remaining = min(1, abs(target - dragOffset) / (Self.cardHeight + 24))
        withAnimation(.easeOut(duration: 0.16 + 0.18 * remaining),
                      completionCriteria: .logicallyComplete) {
            dragOffset = target
        } completion: {
            let index = carouselID.flatMap { id in accounts.firstIndex { $0.id == id } } ?? 0
            let next = (index + step + accounts.count) % accounts.count
            // Swap with animations explicitly off: the card on
            // screen at the end IS the new front card.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                carouselID = accounts[next].id
                dragOffset = 0
                settling = false
                scrollLocked = false
            }
        }
    }

    /// Button navigation uses the same settle animation as a
    /// swipe, starting from rest.
    private func advanceDeck(by step: Int) {
        guard dragOffset == 0 else { return }
        settleDeck(step: step)
    }

    private var carouselIndicator: some View {
        let base = carouselID.flatMap { id in accounts.firstIndex { $0.id == id } } ?? 0
        let index = accounts.isEmpty ? 0
            : dragOffset < -70 ? (base + 1) % accounts.count
            : dragOffset > 70 ? (base - 1 + accounts.count) % accounts.count
            : base
        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(accounts) { account in
                    Circle()
                        .fill(accounts[index].id == account.id ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityHidden(true)
            Text("\(index + 1)/\(accounts.count)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer(minLength: 0)
            // Same navigation as the swipe, for discoverability and
            // VoiceOver: up = next card, down = previous card.
            Button {
                advanceDeck(by: -1)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .frame(width: 32, height: 28)
                    .background(Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Previous account"))
            Button {
                advanceDeck(by: 1)
            } label: {
                Image(systemName: "chevron.up")
                    .font(.caption.weight(.bold))
                    .frame(width: 32, height: 28)
                    .background(Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Next account"))
        }
        .accessibilityLabel(String(format: L("Account %@ of %@"), "\(index + 1)", "\(accounts.count)"))
    }

    private func bigCard(_ account: MuseAccount, interactive: Bool = false) -> some View {
        // Not a Button: the card contains its own Open/Details
        // buttons, and nested buttons do not reliably receive
        // taps. A tap gesture on the card opens the account.
        VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    AccountAvatar(account: account, showsStatus: false)
                        .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 2))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(account.email ?? (account.isLoggedIn ? L("Logged in") : L("Not logged in")))
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.85))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if interactive, quota.refreshing.contains(account.id) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    }
                }
                // Reserved rows: badges and quota occupy the same
                // height on every card, loaded or not, so all
                // deck cards are exactly Self.cardHeight tall.
                AccountBadgesView(account: account, onDark: true)
                    .frame(height: 24, alignment: .leading)
                QuotaTwoLinesView(account: account, onDark: true)
                    .frame(height: 124, alignment: .top)
                HStack(spacing: 10) {
                    Button {
                        onOpen(account)
                    } label: {
                        Text(L("Open"))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color(hex: account.colorHex, brightness: 0.75))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        onDetails(account)
                    } label: {
                        Text(L("Details"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.25)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .frame(height: Self.cardHeight, alignment: .top)
            .background(
                LinearGradient(
                    colors: [
                        Color(hex: account.colorHex),
                        Color(hex: account.colorHex, brightness: 0.62)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
            .shadow(color: interactive ? Color(hex: account.colorHex).opacity(0.35) : .clear,
                    radius: interactive ? 12 : 0, x: 0, y: 6)
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
        .onTapGesture {
            if interactive { onOpen(account) }
        }
        .accessibilityHint(L("Opens this account"))
        .contextMenu {
            if interactive { menu(account) }
        }
    }

}

// MARK: - Akun tab

struct DashboardView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let onAddAccount: () -> Void

    @EnvironmentObject private var store: AccountStore
    @ObservedObject private var quota = QuotaService.shared
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @State private var showImporter = false
    @State private var activeSheet: DashboardSheet?
    @State private var detailAccount: MuseAccount?
    @State private var alertMessage: String?
    @State private var showAlert = false
    @State private var pendingDeletion: MuseAccount?
    @State private var showDeleteConfirmation = false
    @State private var pendingAutoApprove: MuseAccount?
    @State private var showAutoApproveConfirmation = false
    @State private var accountSearch = ""
    @State private var showActiveOnly = false
    @State private var carouselID: UUID?
    /// True only while the deck is being dragged/settling. The
    /// drag offset itself lives in AccountsDeckView, so a swipe
    /// re-renders the deck alone — not the header, search and
    /// the whole account grid on every frame (that was the jank).
    @State private var deckScrollLocked = false

    /// Chip + search filter, display only. "Aktif" means the
    /// account is doing something right now: auto-approve is on
    /// (watched in a hidden page) or its page is already live.
    private var filteredAccounts: [MuseAccount] {
        var accounts = store.accounts
        if showActiveOnly {
            let live = WebViewManager.shared.liveAccountIDs
            accounts = accounts.filter { $0.autoApprove || live.contains($0.id) }
        }
        let query = accountSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return accounts }
        return accounts.filter { account in
            account.name.localizedCaseInsensitiveContains(query)
                || (account.email?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                    .padding(.horizontal, 16)
                if store.accounts.isEmpty {
                    emptyState
                        .padding(.horizontal, 16)
                } else {
                    filterChips
                        .padding(.horizontal, 16)
                    if let update = updateChecker.availableUpdate {
                        updateChip(update)
                            .padding(.horizontal, 16)
                    }
                    if filteredAccounts.isEmpty {
                        noMatchState
                            .padding(.horizontal, 16)
                    } else {
                        AccountsDeckView(
                            accounts: filteredAccounts,
                            carouselID: $carouselID,
                            scrollLocked: $deckScrollLocked,
                            onOpen: { store.selectAccount(id: $0.id) },
                            onDetails: { detailAccount = $0 },
                            menu: { AnyView(accountMenu($0)) }
                        )
                        .padding(.horizontal, 16)
                        searchBar
                            .padding(.horizontal, 16)
                        allCardsGrid
                            .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDisabled(deckScrollLocked)
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(L("Accounts"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            refreshLiveAccountQuota()
        }
        .onAppear {
            // At most one GitHub check per day; the checker itself
            // enforces that, so appearing again is a no-op.
            updateChecker.checkIfDue()
            if carouselID == nil {
                carouselID = filteredAccounts.first?.id
            }
        }
        .onChange(of: filteredAccounts.map { $0.id }) { _, ids in
            if let current = carouselID, !ids.contains(current) {
                carouselID = ids.first
            } else if carouselID == nil {
                carouselID = ids.first
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            importPlainBackup(result: result)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .manage:
                ManageAccountsView()
            case .rename(let account):
                RenameAccountView(account: account)
            case .proxy(let account):
                ProxySettingsView(account: account)
            case .share(let url):
                ShareSheet(items: [url])
            }
        }
        .sheet(item: $detailAccount) { account in
            AccountDetailView(accountID: account.id)
        }
        .alert(L("Import backup"), isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .confirmationDialog(L("Delete account?"), isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            if let account = pendingDeletion {
                Button(String(format: L("Delete %@"), account.name), role: .destructive) {
                    deleteMuseAccount(account, from: store)
                    pendingDeletion = nil
                }
            }
            Button(L("Cancel"), role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text(L("The account, its saved session cookies and its quota are removed from this iPhone. This cannot be undone."))
        }
        .confirmationDialog(String(format: L("Auto-approve for %@?"), pendingAutoApprove?.name ?? L("account")), isPresented: $showAutoApproveConfirmation, titleVisibility: .visible) {
            if let account = pendingAutoApprove {
                Button(L("Filtered — danger cards stay manual")) {
                    store.setAutoApprove(id: account.id, enabled: true, full: false)
                    pendingAutoApprove = nil
                }
                Button(L("Full — allow everything"), role: .destructive) {
                    store.setAutoApprove(id: account.id, enabled: true, full: true)
                    pendingAutoApprove = nil
                }
            }
            Button(L("Cancel"), role: .cancel) {
                pendingAutoApprove = nil
            }
        } message: {
            Text(L("Filtered: one-time tool “Allow” buttons for this account are clicked automatically, including publish/post/upload/schedule content. Payment/purchase, sending email or messages to people, cards whose main purpose is deleting, password/credential/security changes, “Always allow”, and anything ambiguous stay manual.\n\nFull: EVERY standard one-time “Allow”/“Approve” card is clicked automatically, whatever the task — including payment, deleting and password cards. Only “Always allow” (permanent permission) is never clicked. Full is dangerous: only choose it for an account where that is really what you want. Detection is text-based and cannot be perfect in either mode."))
        }
    }

    // MARK: Header / chips

    private var header: some View {
        HStack(spacing: 12) {
            // Same brand mark as the Mac/Windows app icon
            // (icons/icon512.png in the repo), not a generic tile.
            Image("BrandLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Muse Switcher")
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                    Text(onlineText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !WebViewManager.shared.liveAccountIDs.isEmpty {
                Button {
                    refreshLiveAccountQuota()
                } label: {
                    if quota.refreshing.isEmpty {
                        Image(systemName: "arrow.clockwise")
                            .font(.body.weight(.semibold))
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .disabled(!quota.refreshing.isEmpty)
                .accessibilityLabel(L("Refresh quota for open accounts"))
            }
        }
    }

    private var onlineText: String {
        let online = store.accounts.filter { $0.isLoggedIn }.count
        if online == 1 {
            return L("Online · 1 account")
        }
        return String(format: L("Online · %@ accounts"), "\(online)")
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            chip(title: L("All"), selected: !showActiveOnly) {
                showActiveOnly = false
            }
            chip(title: L("Active"), selected: showActiveOnly) {
                showActiveOnly = true
            }
            Spacer(minLength: 8)
            Button(L("Manage")) {
                activeSheet = .manage
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityLabel(L("Manage accounts: reorder, rename or delete"))
        }
    }

    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(selected
                        ? AnyShapeStyle(AppTheme.heroGradient)
                        : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Compact update chip; iOS cannot install the update itself,
    /// so tapping opens the release page in Safari.
    private func updateChip(_ update: UpdateChecker.AvailableUpdate) -> some View {
        HStack(spacing: 10) {
            Button {
                UIApplication.shared.open(update.releaseURL)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.white)
                    Text(String(format: L("Update v%@ — tap to open the release page"), update.version))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(Color.green))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(format: L("Opens the v%@ release page in Safari"), update.version))
            Button(L("Later")) {
                updateChecker.dismissAvailableUpdate()
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityHint(L("Hides this update until a newer version is released"))
            Spacer(minLength: 0)
        }
    }

    // MARK: Search + grid

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(L("Search accounts by name or email"), text: $accountSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !accountSearch.isEmpty {
                Button {
                    accountSearch = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(L("Clear search"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .appCard()
    }

    private var allCardsGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(L("All cards"))
                    .font(.title3.weight(.bold))
                Text(filteredAccounts.count == store.accounts.count
                    ? "\(store.accounts.count)"
                    : String(format: L("%@ of %@"), "\(filteredAccounts.count)", "\(store.accounts.count)"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(uiColor: .secondarySystemFill)))
                Spacer(minLength: 0)
            }
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 12, alignment: .top),
                    GridItem(.flexible(), spacing: 12, alignment: .top)
                ],
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(filteredAccounts) { account in
                    gridCard(account)
                }
            }
        }
    }

    private func gridCard(_ account: MuseAccount) -> some View {
        Button {
            store.selectAccount(id: account.id)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    AccountAvatar(account: account, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(account.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(account.email ?? (account.isLoggedIn ? L("Logged in") : L("Not logged in")))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if quota.refreshing.contains(account.id) {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                if account.autoApprove || (account.proxy?.enabled ?? false) {
                    AccountBadgesView(account: account)
                }
                gridQuotaLines(account)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .appCard()
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("Opens this account"))
        .contextMenu {
            accountMenu(account)
        }
    }

    /// Compact two quota lines for the small grid card: plan line
    /// with its bar, then Additional tokens with percent and
    /// amount — still two lines, never combined.
    @ViewBuilder
    private func gridQuotaLines(_ account: MuseAccount) -> some View {
        if let snapshot = quota.snapshots[account.id] {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(L(snapshot.planLabel))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let remaining = snapshot.displayPlanRemainingPercent {
                            Text(String(format: L("%@%% left"), "\(remaining)"))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppTheme.quotaColor(remainingPercent: remaining))
                                .monospacedDigit()
                        } else if !snapshot.planValue.isEmpty {
                            Text(snapshot.planValue)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                    }
                    if let remaining = snapshot.displayPlanRemainingPercent {
                        QuotaBar(remainingPercent: remaining, height: 5)
                    }
                    if let subtext = snapshot.planSubtext, !subtext.isEmpty {
                        Text(subtext)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Additional tokens"))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    if let remaining = snapshot.displayExtraRemainingPercent {
                        Text(extraLineText(remaining: remaining, value: snapshot.extraValue))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.quotaColor(remainingPercent: remaining))
                            .monospacedDigit()
                            .lineLimit(1)
                        QuotaBar(remainingPercent: remaining, height: 5)
                    } else if let value = snapshot.extraValue, !value.isEmpty {
                        Text(value)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    } else {
                        Text("—")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            Text(L("Open to check quota"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func extraLineText(remaining: Int, value: String?) -> String {
        let percent = String(format: L("%@%% left"), "\(remaining)")
        guard let value, !value.trimmingCharacters(in: .whitespaces).isEmpty else {
            return percent
        }
        return percent + " · " + value
    }

    /// Long-press menu shared by the big card and the grid card:
    /// detail first, then the same actions the old dashboard card
    /// menu had.
    @ViewBuilder
    private func accountMenu(_ account: MuseAccount) -> some View {
        Button {
            detailAccount = account
        } label: {
            Label(L("Account detail"), systemImage: "info.circle")
        }
        Button {
            store.selectAccount(id: account.id)
        } label: {
            Label(L("Open account"), systemImage: "arrow.up.forward.app")
        }
        Button {
            activeSheet = .rename(account)
        } label: {
            Label(L("Rename"), systemImage: "pencil")
        }
        Button {
            activeSheet = .proxy(account)
        } label: {
            Label(L("Dedicated proxy…"), systemImage: "network")
        }
        Button {
            activeSheet = .manage
        } label: {
            Label(L("Reorder accounts"), systemImage: "arrow.up.arrow.down")
        }
        if account.autoApprove {
            Button {
                store.setAutoApprove(id: account.id, enabled: false)
            } label: {
                Label(String(format: L("Turn off auto-approve (%@)"), account.autoApproveModeLabel), systemImage: "checkmark.shield")
            }
            Button {
                pendingAutoApprove = account
                showAutoApproveConfirmation = true
            } label: {
                Label(L("Change auto-approve mode…"), systemImage: "checkmark.shield")
            }
        } else {
            Button {
                pendingAutoApprove = account
                showAutoApproveConfirmation = true
            } label: {
                Label(L("Turn on auto-approve…"), systemImage: "checkmark.shield")
            }
        }
        Divider()
        Button(role: .destructive) {
            pendingDeletion = account
            showDeleteConfirmation = true
        } label: {
            Label(L("Delete account"), systemImage: "trash")
        }
    }

    // MARK: Empty states

    private var noMatchState: some View {
        VStack(spacing: 6) {
            if showActiveOnly && accountSearch.isEmpty {
                Text(L("No active accounts"))
                    .font(.subheadline.weight(.semibold))
                Text(L("Active shows accounts with auto-approve on or a live page. Switch to All to see every account."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text(String(format: L("No accounts match \"%@\""), accountSearch))
                    .font(.subheadline.weight(.semibold))
                Text(String(format: L("Try a different name or email, or clear the search to see all %@ accounts."), "\(store.accounts.count)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .appCard()
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 84, height: 84)
                .background(Circle().fill(AppTheme.heroGradient))
                .shadow(color: Color.indigo.opacity(0.35), radius: 12, x: 0, y: 6)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(L("No accounts yet"))
                    .font(.title2.weight(.bold))
                Text(L("Add your first Muse account and switch between accounts without logging in again. Each one keeps its own isolated session, with the real desktop muse.ai."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button {
                onAddAccount()
            } label: {
                Label(L("Add account"), systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button {
                showImporter = true
            } label: {
                Label(L("Import a backup instead"), systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .appCard()
        .padding(.top, 24)
    }

    private func importPlainBackup(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                alertMessage = L("Could not access the selected file.")
                showAlert = true
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            guard let data = try? Data(contentsOf: url) else {
                alertMessage = L("Could not read the selected file.")
                showAlert = true
                return
            }
            let imported = CookieSync.importData(data, existing: store.accounts)
            guard !imported.added.isEmpty || imported.skipped > 0 else {
                alertMessage = L("This file does not look like a Muse Switcher backup.")
                showAlert = true
                return
            }
            for account in imported.added {
                store.addAccount(name: account.name, email: account.email, cookies: account.cookies)
            }
            let totalCookies = imported.added.reduce(0) { $0 + $1.cookieCount }
            alertMessage = String(format: L("Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s)."), "\(imported.added.count)", "\(totalCookies)", "\(imported.skipped)")
            showAlert = true
        case .failure:
            alertMessage = L("Could not read the selected file.")
            showAlert = true
        }
    }
}

// MARK: - Monitor tab

/// Quota overview plus auto-approve status: most quota left,
/// every account's two quota lines sorted by plan quota left,
/// keep-awake background mode, and the recent approval log
/// (including approvals clicked through the Review sheet, which
/// the watcher drains into the same log).
struct MonitorView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    @EnvironmentObject private var store: AccountStore
    @ObservedObject private var quota = QuotaService.shared
    @AppStorage("keepAwakeForAutoApprove") private var keepAwake = false
    @State private var detailAccount: MuseAccount?

    /// Accounts sorted by plan quota left, most first; accounts
    /// never checked (or without a percentage) go last, in their
    /// stored order. Additional tokens never affect the order and
    /// are shown separately per account.
    private var sortedAccounts: [MuseAccount] {
        store.accounts.enumerated().sorted { left, right in
            let leftRemaining = quota.snapshots[left.element.id]?.displayPlanRemainingPercent
            let rightRemaining = quota.snapshots[right.element.id]?.displayPlanRemainingPercent
            switch (leftRemaining, rightRemaining) {
            case let (leftValue?, rightValue?):
                if leftValue != rightValue { return leftValue > rightValue }
                return left.offset < right.offset
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return left.offset < right.offset
            }
        }.map { $0.element }
    }

    private var bestAccount: MuseAccount? {
        sortedAccounts.first {
            quota.snapshots[$0.id]?.displayPlanRemainingPercent != nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.accounts.isEmpty {
                        Text(L("No accounts yet"))
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .appCard()
                    } else {
                        mostQuotaCard
                        Text(L("Sorted by Free plan quota left. Additional tokens are shown separately for each account, never combined."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(sortedAccounts) { account in
                            monitorRow(account)
                        }
                    }
                    hourlyUsageCard
                    scheduledTasksCard
                    autoApproveCard
                }
                .padding(16)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(L("Monitor"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        refreshLiveAccountQuota()
                    } label: {
                        Label(L("Refresh quota"), systemImage: "arrow.clockwise")
                    }
                    .disabled(WebViewManager.shared.liveAccountIDs.isEmpty || !quota.refreshing.isEmpty)
                    .accessibilityLabel(L("Refresh quota for open accounts"))
                }
            }
            .refreshable {
                refreshLiveAccountQuota()
            }
            .sheet(item: $detailAccount) { account in
                AccountDetailView(accountID: account.id)
            }
        }
    }

    private var mostQuotaCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "bolt.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.2)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("Most quota left"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.85))
                    Text(bestAccount?.name ?? "—")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let bestAccount {
                    Button(L("Open")) {
                        store.selectAccount(id: bestAccount.id)
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.indigo)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white))
                    .buttonStyle(.plain)
                }
            }
            if let bestAccount {
                QuotaTwoLinesView(account: bestAccount, onDark: true)
            } else {
                Label(L("Open an account and its quota will show up here."), systemImage: "gauge")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.9))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.heroGradient)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
        .shadow(color: Color.indigo.opacity(0.3), radius: 12, x: 0, y: 6)
    }

    private func monitorRow(_ account: MuseAccount) -> some View {
        Button {
            detailAccount = account
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AccountAvatar(account: account, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(account.email ?? (account.isLoggedIn ? L("Logged in") : L("Not logged in")))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if quota.refreshing.contains(account.id) {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                if account.autoApprove || (account.proxy?.enabled ?? false) {
                    AccountBadgesView(account: account)
                }
                QuotaTwoLinesView(account: account)
                if let snapshot = quota.snapshots[account.id] {
                    Label(String(format: L("Checked %@"), AppTheme.relativeText(for: snapshot.checkedAt)), systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .appCard()
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("Account detail"))
        .contextMenu {
            Button {
                store.selectAccount(id: account.id)
            } label: {
                Label(L("Open account"), systemImage: "arrow.up.forward.app")
            }
            Button {
                detailAccount = account
            } label: {
                Label(L("Account detail"), systemImage: "info.circle")
            }
        }
    }

    private var hourlyUsageCard: some View {
        let series = quota.hourlySeries24h()
        let maxDelta = max(series.map(\.deltaPercent).max() ?? 0, 0.1)
        let total = series.reduce(0.0) { $0 + $1.deltaPercent }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("Usage, last 24 hours")).font(.title3.weight(.bold))
                Spacer()
                Text(String(format: L("+%@%% plan quota"), String(format: "%.0f", total)))
                    .font(.caption.weight(.bold)).foregroundStyle(Color.accentColor)
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(series.enumerated()), id: \.offset) { _, point in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(point.deltaPercent > 0 ? Color.accentColor : Color.primary.opacity(0.12))
                            .frame(height: max(4, 64 * CGFloat(point.deltaPercent / maxDelta)))
                        if Calendar.current.component(.hour, from: point.hourStart) % 6 == 0 {
                            Text(point.hourStart.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1)
                        } else {
                            Text(" ").font(.system(size: 8))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(point.hourStart.formatted(date: .omitted, time: .shortened)): +\(String(format: "%.0f", point.deltaPercent))%")
                }
            }
            .frame(height: 92, alignment: .bottom)
            Text(L("Observed from plan-quota increases between readings on this iPhone. A reset or a missed reading is never counted as usage."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var scheduledTasksCard: some View {
        let rows: [(account: MuseAccount, task: ScheduledTaskItem)] = store.accounts.flatMap { account in
            (quota.scheduledByAccount[account.id] ?? []).map { (account, $0) }
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text(L("Scheduled tasks")).font(.title3.weight(.bold))
            if rows.isEmpty {
                Text(L("None detected yet. Open an account — tasks the page itself loads are listed here, per account."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Image(systemName: "calendar.badge.clock").foregroundStyle(Color.accentColor)
                            Text(row.task.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Spacer(minLength: 4)
                            if !row.task.status.isEmpty {
                                Text(row.task.status).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                            }
                        }
                        Text([row.account.name, row.task.schedule, row.task.nextRun]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var autoApproveCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Auto-approve status"))
                .font(.title3.weight(.bold))
            Text(String(
                format: L("%@ of %@ accounts have auto-approve on"),
                "\(store.accounts.filter { $0.autoApprove }.count)",
                "\(store.accounts.count)"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(store.accounts.filter { $0.autoApprove }) { account in
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(.orange)
                    Text(account.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(account.autoApproveModeLabel)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                }
            }
            Text(L("Off by default, per account (long-press an account card): Filtered clicks one-time “Allow” buttons but keeps payment, sending email/messages to people, delete-purpose, password/security and “Always allow” cards manual — publish/post/upload/schedule content is allowed. Full clicks every standard one-time “Allow”/“Approve” card whatever the task, payment/delete/password included; only “Always allow” is never clicked. While the app is in front, up to 4 auto-approve accounts are watched in hidden pages (rotating every 60 seconds when more are on), so you do not need to open each chat. The setting is local to this iPhone and is not included in cookie backups."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            Text(L("Background mode"))
                .font(.subheadline.weight(.bold))
            Toggle(isOn: $keepAwake) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Keep screen awake for auto-approve"))
                        .font(.subheadline.weight(.semibold))
                    Text(L("iOS cannot run auto-approve in the background. With this on, the screen will not dim or lock while Muse Switcher is in front, so approvals keep being clicked while you are away. You can leave the app on the dashboard — auto-approve accounts are watched in hidden pages. Uses more battery."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(keepAwake
                ? L("Keep-awake is on — the screen stays on while the app is in front.")
                : L("Keep-awake is off. iOS cannot run auto-approve in the background; turn it on to keep approvals clicking while you are away."))
                .font(.caption.weight(.semibold))
                .foregroundStyle(keepAwake ? Color.green : Color.orange)
            if keepAwake && !store.accounts.contains(where: { $0.autoApprove }) {
                Text(L("No account has auto-approve on yet — long-press an account card to turn it on."))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Divider()
            Text(L("Recent auto-approvals"))
                .font(.subheadline.weight(.bold))
            if store.autoApproveLog.isEmpty {
                Text(L("No auto-approvals logged yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.autoApproveLog.suffix(10).reversed()) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundStyle(.orange)
                        Text("\(entry.accountName) · “\(entry.label)”")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(entry.at, style: .time)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(entry.at, style: .date)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .appCard()
    }
}

// MARK: - Account detail

/// Long-press / Details destination: two quota lines, the
/// auto-approve mode picker (OFF / Filtered / Full, with the
/// same confirmation text as everywhere else), proxy status
/// with the Check IP / test sheet, rename, open and delete.
struct AccountDetailView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let accountID: UUID

    @EnvironmentObject private var store: AccountStore
    @ObservedObject private var quota = QuotaService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var activeSheet: DashboardSheet?
    @State private var showDeleteConfirmation = false
    @State private var pendingMode: AutoApproveModeChoice?

    private enum AutoApproveModeChoice {
        case filtered
        case full
    }

    private var account: MuseAccount? {
        store.account(id: accountID)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let account {
                    detailList(account)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.xmark")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(L("This account no longer exists."))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .systemGroupedBackground))
                }
            }
            .navigationTitle(L("Account detail"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .manage:
                    ManageAccountsView()
                case .rename(let account):
                    RenameAccountView(account: account)
                case .proxy(let account):
                    ProxySettingsView(account: account)
                case .share(let url):
                    ShareSheet(items: [url])
                }
            }
        }
    }

    private func detailList(_ account: MuseAccount) -> some View {
        List {
            Section {
                HStack(spacing: 14) {
                    AccountAvatar(account: account, size: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name)
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        Text(account.email ?? (account.isLoggedIn ? L("Logged in") : L("Not logged in")))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(lastOpenedLine(account))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                }
                if account.autoApprove || (account.proxy?.enabled ?? false) {
                    AccountBadgesView(account: account)
                }
                Button {
                    dismiss()
                    store.selectAccount(id: account.id)
                } label: {
                    Label(L("Open account"), systemImage: "arrow.up.forward.app")
                        .font(.body.weight(.semibold))
                }
                Button {
                    activeSheet = .rename(account)
                } label: {
                    Label(L("Rename"), systemImage: "pencil")
                }
            }

            Section {
                QuotaTwoLinesView(account: account)
                if let snapshot = quota.snapshots[account.id] {
                    Label(String(format: L("Checked %@"), AppTheme.relativeText(for: snapshot.checkedAt)), systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(L("Quota"))
            }

            Section {
                modeRow(
                    title: L("Off"),
                    subtitle: L("Approvals stay manual."),
                    selected: !account.autoApprove
                ) {
                    store.setAutoApprove(id: account.id, enabled: false)
                }
                modeRow(
                    title: L("Filtered"),
                    subtitle: L("Danger cards stay manual; publish/post/upload is allowed."),
                    selected: account.autoApprove && !account.autoApproveFull
                ) {
                    if account.autoApprove && !account.autoApproveFull {
                        return
                    }
                    pendingMode = .filtered
                }
                modeRow(
                    title: L("Full"),
                    subtitle: L("Allow everything except “Always allow”."),
                    selected: account.autoApprove && account.autoApproveFull
                ) {
                    if account.autoApprove && account.autoApproveFull {
                        return
                    }
                    pendingMode = .full
                }
            } header: {
                Text(L("Auto-approve"))
            } footer: {
                Text(L("The setting is local to this iPhone and is not included in backups. “Always allow” is never clicked automatically, in either mode."))
            }

            Section {
                if let proxy = account.proxy {
                    Label(proxy.badgeText, systemImage: "network")
                        .foregroundStyle(proxy.enabled ? Color.indigo : Color.secondary)
                    if !proxy.enabled {
                        Text(L("Proxy is off for this account."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(L("No proxy set for this account."))
                        .foregroundStyle(.secondary)
                }
                Button {
                    activeSheet = .proxy(account)
                } label: {
                    Label(L("Check IP / test proxy…"), systemImage: "network")
                }
            } header: {
                Text(L("Dedicated proxy"))
            } footer: {
                Text(L("Proxy settings and passwords stay on this iPhone and are not included in backups."))
            }

            Section {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label(L("Delete account"), systemImage: "trash")
                }
            }
        }
        .listStyle(.insetGrouped)
        .confirmationDialog(
            String(format: L("Auto-approve for %@?"), account.name),
            isPresented: Binding(
                get: { pendingMode != nil },
                set: { if !$0 { pendingMode = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L("Filtered — danger cards stay manual")) {
                store.setAutoApprove(id: account.id, enabled: true, full: false)
                pendingMode = nil
            }
            Button(L("Full — allow everything"), role: .destructive) {
                store.setAutoApprove(id: account.id, enabled: true, full: true)
                pendingMode = nil
            }
            Button(L("Cancel"), role: .cancel) {
                pendingMode = nil
            }
        } message: {
            Text(L("Filtered: one-time tool “Allow” buttons for this account are clicked automatically, including publish/post/upload/schedule content. Payment/purchase, sending email or messages to people, cards whose main purpose is deleting, password/credential/security changes, “Always allow”, and anything ambiguous stay manual.\n\nFull: EVERY standard one-time “Allow”/“Approve” card is clicked automatically, whatever the task — including payment, deleting and password cards. Only “Always allow” (permanent permission) is never clicked. Full is dangerous: only choose it for an account where that is really what you want. Detection is text-based and cannot be perfect in either mode."))
        }
        .confirmationDialog(L("Delete account?"), isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button(String(format: L("Delete %@"), account.name), role: .destructive) {
                deleteMuseAccount(account, from: store)
                dismiss()
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("The account, its saved session cookies and its quota are removed from this iPhone. This cannot be undone."))
        }
    }

    private func modeRow(
        title: String,
        subtitle: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func lastOpenedLine(_ account: MuseAccount) -> String {
        guard let date = account.lastOpenedAt else {
            return L("Never opened on this iPhone")
        }
        return String(format: L("Last opened %@"), AppTheme.relativeText(for: date))
    }
}

// MARK: - Pengaturan tab

/// Language, appearance (Terang / Gelap / Sistem, applied
/// immediately via ContentView's preferredColorScheme), update
/// check, encrypted + plain backup, manage accounts, about.
struct SettingsView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    @AppStorage("appAppearance") private var appAppearance = AppAppearance.system.rawValue
    @EnvironmentObject private var store: AccountStore
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @State private var activeSheet: SettingsSheet?
    @State private var pendingShareURL: URL?
    @State private var showPlainImporter = false
    @State private var showEncryptedImporter = false
    @State private var alertTitle = ""
    @State private var alertMessage: String?
    @State private var showAlert = false

    private enum SettingsSheet: Identifiable {
        case manage
        case share(URL)
        case encryptedExport
        case encryptedImport(Data)

        var id: String {
            switch self {
            case .manage: return "manage"
            case .share(let url): return "share-\(url.path)"
            case .encryptedExport: return "encrypted-export"
            case .encryptedImport: return "encrypted-import"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                languageSection
                appearanceSection
                updatesSection
                encryptedBackupSection
                plainBackupSection
                manageSection
                aboutSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle(L("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                updateChecker.checkIfDue()
            }
            .sheet(item: $activeSheet, onDismiss: {
                // Export finishes by handing the file to the share
                // sheet; present it only after the password sheet
                // has fully left, or the two presentations fight.
                if let url = pendingShareURL {
                    pendingShareURL = nil
                    activeSheet = .share(url)
                }
            }) { sheet in
                switch sheet {
                case .manage:
                    ManageAccountsView()
                case .share(let url):
                    ShareSheet(items: [url])
                case .encryptedExport:
                    EncryptedBackupExportView { url in
                        pendingShareURL = url
                    }
                case .encryptedImport(let data):
                    EncryptedBackupImportView(data: data) { message in
                        alertTitle = L("Import backup")
                        alertMessage = message
                        showAlert = true
                    }
                }
            }
            .fileImporter(isPresented: $showPlainImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
                importPlainBackup(result: result)
            }
            .fileImporter(
                isPresented: $showEncryptedImporter,
                allowedContentTypes: [UTType(filenameExtension: "musebackup") ?? .data, .data, .json],
                allowsMultipleSelection: false
            ) { result in
                importEncryptedFile(result: result)
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    // MARK: Sections

    private var languageSection: some View {
        Section {
            Picker(selection: $appLanguage) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(language.displayName).tag(language.rawValue)
                }
            } label: {
                Text(L("Language"))
            }
            .pickerStyle(.segmented)
        } header: {
            Text(L("Language"))
        } footer: {
            Text(L("Choose the language for this app. It applies right away and is saved on this iPhone."))
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker(selection: $appAppearance) {
                Text(L("Light")).tag(AppAppearance.light.rawValue)
                Text(L("Dark")).tag(AppAppearance.dark.rawValue)
                Text(L("System")).tag(AppAppearance.system.rawValue)
            } label: {
                Text(L("Appearance"))
            }
            .pickerStyle(.segmented)
            if let account = store.accounts.first {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        AccountAvatar(account: account, size: 36)
                        Text(account.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    QuotaTwoLinesView(account: account)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text(L("Appearance"))
        } footer: {
            Text(L("Follow the iPhone setting, or always use light or dark. It applies right away and is saved on this iPhone."))
        }
    }

    private var updatesSection: some View {
        Section {
            Button {
                updateChecker.checkManually()
            } label: {
                HStack(spacing: 12) {
                    settingsIcon(systemImage: "arrow.down.circle", tint: .green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(updateChecker.isChecking ? L("Checking for updates…") : L("Check for updates"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Muse Switcher v\(updateChecker.currentVersion ?? "—")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if updateChecker.isChecking {
                        ProgressView()
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(updateChecker.isChecking)
            .accessibilityHint(L("Checks GitHub for a newer Muse Switcher release now"))

            if let update = updateChecker.availableUpdate {
                Button {
                    UIApplication.shared.open(update.releaseURL)
                } label: {
                    HStack(spacing: 12) {
                        settingsIcon(systemImage: "arrow.down.circle.fill", tint: .green)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(String(format: L("Update v%@ available"), update.version))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(String(format: L("You have v%@. On iOS the new version still installs via Sideloadly, AltStore or Xcode."), updateChecker.currentVersion ?? "—"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let message = updateChecker.manualCheckMessage {
                Label(message, systemImage: updateChecker.manualCheckFailed
                    ? "exclamationmark.triangle.fill"
                    : "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(updateChecker.manualCheckFailed ? Color.orange : Color.green)
            }
        } header: {
            Text(L("Updates"))
        }
    }

    private var encryptedBackupSection: some View {
        Section {
            settingsRow(
                title: L("Export encrypted backup"),
                subtitle: ".musebackup",
                systemImage: "lock.doc",
                tint: .purple
            ) {
                activeSheet = .encryptedExport
            }
            settingsRow(
                title: L("Import encrypted backup"),
                subtitle: L("From Mac, Windows, iOS or Android"),
                systemImage: "lock.open",
                tint: .purple
            ) {
                showEncryptedImporter = true
            }
        } header: {
            Text(L("Encrypted backup"))
        } footer: {
            Text(L("Same .musebackup format as Mac and Windows. Auto-approve and proxy settings stay on this iPhone and are not included."))
        }
    }

    private var plainBackupSection: some View {
        Section {
            settingsRow(
                title: L("Export all cookies"),
                subtitle: L("Plain cookies backup (JSON)"),
                systemImage: "square.and.arrow.up",
                tint: .blue
            ) {
                exportPlainBackup()
            }
            settingsRow(
                title: L("Import backup"),
                subtitle: L("Same format as the Mac app"),
                systemImage: "square.and.arrow.down",
                tint: .indigo
            ) {
                showPlainImporter = true
            }
        } header: {
            Text(L("Plain JSON backup"))
        } footer: {
            Text(L("The backup file is unprotected — treat it like a password. It uses the same format as the Mac app, so you can move accounts between devices. Proxy settings and passwords are not included."))
        }
    }

    private var manageSection: some View {
        Section {
            settingsRow(
                title: L("Manage accounts"),
                subtitle: L("Reorder, rename, proxy or delete"),
                systemImage: "person.2",
                tint: .indigo
            ) {
                activeSheet = .manage
            }
        }
    }

    private var aboutSection: some View {
        Section {
            HStack(spacing: 12) {
                settingsIcon(systemImage: "person.2.fill", tint: .indigo)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Muse Switcher")
                        .font(.body.weight(.semibold))
                    Text(String(format: L("Version %@"), updateChecker.currentVersion ?? "—"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
            Text(L("A fork of muse-switcher by lucaisgrowing (MIT). Each account keeps its own isolated session with the real desktop muse.ai."))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let releaseURL = URL(string: "https://github.com/fallahibagaskara/muse-switcher/releases") {
                Link(destination: releaseURL) {
                    Label(L("Open release page"), systemImage: "arrow.up.forward.square")
                }
            }
        } header: {
            Text(L("About"))
        }
    }

    // MARK: Rows

    private func settingsIcon(systemImage: String, tint: Color) -> some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint))
            .accessibilityHidden(true)
    }

    private func settingsRow(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                settingsIcon(systemImage: systemImage, tint: tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Backup actions

    private func exportPlainBackup() {
        guard let data = CookieSync.exportData(accounts: store.accounts) else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let fileName = "muse-switcher-cookies-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url)
            activeSheet = .share(url)
        } catch {
            alertTitle = L("Backup")
            alertMessage = L("Could not write the backup file.")
            showAlert = true
        }
    }

    private func importPlainBackup(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                showImportAlert(L("Could not access the selected file."))
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            guard let data = try? Data(contentsOf: url) else {
                showImportAlert(L("Could not read the selected file."))
                return
            }
            if EncryptedBackup.isEncryptedBackup(data) {
                activeSheet = .encryptedImport(data)
                return
            }
            let imported = CookieSync.importData(data, existing: store.accounts)
            guard !imported.added.isEmpty || imported.skipped > 0 else {
                showImportAlert(L("This file does not look like a Muse Switcher backup."))
                return
            }
            for account in imported.added {
                store.addAccount(name: account.name, email: account.email, cookies: account.cookies)
            }
            let totalCookies = imported.added.reduce(0) { $0 + $1.cookieCount }
            showImportAlert(String(
                format: L("Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s)."),
                "\(imported.added.count)", "\(totalCookies)", "\(imported.skipped)"))
        case .failure:
            showImportAlert(L("Could not read the selected file."))
        }
    }

    private func importEncryptedFile(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                showImportAlert(L("Could not access the selected file."))
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            guard let data = try? Data(contentsOf: url) else {
                showImportAlert(L("Could not read the selected file."))
                return
            }
            guard EncryptedBackup.isEncryptedBackup(data) else {
                showImportAlert(L("This is not a .musebackup file."))
                return
            }
            activeSheet = .encryptedImport(data)
        case .failure:
            showImportAlert(L("Could not read the selected file."))
        }
    }

    private func showImportAlert(_ message: String) {
        alertTitle = L("Import backup")
        alertMessage = message
        showAlert = true
    }
}

// MARK: - Encrypted backup sheets

struct EncryptedBackupExportView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    /// Called with the written file before this sheet dismisses;
    /// Settings presents the share sheet from its onDismiss.
    let onExported: (URL) -> Void

    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var repeatedPassword = ""
    @State private var includeGroups = true
    @State private var errorMessage: String?
    @State private var isExporting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(L("Password (at least 4 characters)"), text: $password)
                        .textContentType(.newPassword)
                    SecureField(L("Repeat password"), text: $repeatedPassword)
                        .textContentType(.newPassword)
                } header: {
                    Text(L("Backup password"))
                } footer: {
                    Text(L("Anyone with the file and its password is logged in as you. Keep both safe."))
                }
                Section {
                    Toggle(L("Include group chats"), isOn: $includeGroups)
                } footer: {
                    Text(L("Group chats (members, history, roles, hop depth) are included. Thread bindings from desktop are not used on iPhone."))
                }
                Section {
                    Text(L("Same .musebackup format as Mac and Windows. Auto-approve and proxy settings stay on this iPhone and are not included."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(L("Export encrypted backup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Export")) {
                        exportBackup()
                    }
                    .disabled(isExporting || password.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func exportBackup() {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else {
            errorMessage = L("The backup password must be at least 4 characters.")
            return
        }
        guard password == repeatedPassword else {
            errorMessage = L("Passwords do not match.")
            return
        }
        isExporting = true
        errorMessage = nil
        let accounts = store.accounts
        let groups = GroupChatStore.shared.groups
        let includeGroups = self.includeGroups
        // PBKDF2 at 120k iterations is deliberately slow; keep it
        // off the main thread so the sheet does not freeze.
        Task.detached(priority: .userInitiated) {
            do {
                let data = try EncryptedBackup.exportData(
                    accounts: accounts,
                    groups: groups,
                    includeGroups: includeGroups,
                    password: trimmed
                )
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd"
                let fileName = "muse-switcher-backup-\(formatter.string(from: Date())).musebackup"
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
                try data.write(to: url)
                await MainActor.run {
                    isExporting = false
                    onExported(url)
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    errorMessage = (error as? LocalizedError)?.errorDescription
                        ?? L("Could not create the encrypted backup.")
                }
            }
        }
    }
}

struct EncryptedBackupImportView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let data: Data
    let onImported: (String) -> Void

    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var errorMessage: String?
    @State private var isImporting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(L("Backup password"), text: $password)
                        .textContentType(.password)
                } footer: {
                    Text(L("Enter the password for this backup file. Accounts already on this iPhone are skipped; imported accounts start with auto-approve off and no proxy."))
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(L("Import encrypted backup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Import")) {
                        importBackup()
                    }
                    .disabled(isImporting || password.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func importBackup() {
        isImporting = true
        errorMessage = nil
        let data = self.data
        let password = self.password
        let existing = store.accounts
        Task.detached(priority: .userInitiated) {
            do {
                let result = try EncryptedBackup.importData(
                    data, password: password, existing: existing)
                await MainActor.run {
                    isImporting = false
                    var addedCount = 0
                    for account in result.addedAccounts {
                        if store.addImportedAccount(account) {
                            addedCount += 1
                        }
                    }
                    let addedGroups = GroupChatStore.shared.importGroups(result.groups)
                    let message = String(
                        format: L("Imported %@ account(s) with %@ cookies, skipped %@ duplicate(s), added %@ group chat(s)."),
                        "\(addedCount)", "\(result.totalCookies)",
                        "\(result.skippedAccounts)", "\(addedGroups)")
                    dismiss()
                    onImported(message)
                }
            } catch {
                await MainActor.run {
                    isImporting = false
                    errorMessage = (error as? LocalizedError)?.errorDescription
                        ?? L("Decryption failed: wrong password or corrupted file.")
                }
            }
        }
    }
}

/// The one sheet the Akun tab / account detail can show at a time.
/// A single item-driven sheet instead of stacked `sheet` modifiers,
/// which SwiftUI has historically been flaky about.
private enum DashboardSheet: Identifiable {
    case manage
    case rename(MuseAccount)
    case proxy(MuseAccount)
    case share(URL)

    var id: String {
        switch self {
        case .manage:
            return "manage"
        case .rename(let account):
            return "rename-\(account.id.uuidString)"
        case .proxy(let account):
            return "proxy-\(account.id.uuidString)"
        case .share(let url):
            return "share-\(url.path)"
        }
    }
}

/// Deletes an account. The store purges the account's web view, on-disk
/// session data and quota as part of removal, so this is the single delete
/// path shared by the dashboard card menu and the manage page (whose
/// Select mode calls the same store pass with the whole set) — they can
/// never drift.
@MainActor
func deleteMuseAccount(_ account: MuseAccount, from store: AccountStore) {
    store.removeAccount(id: account.id)
}

// MARK: - Manage accounts

/// Where reorder lives now that the dashboard is cards instead of a List,
/// plus rename, delete with confirmation per account, and a Select mode
/// for deleting several accounts at once.
///
/// The three modes are deliberately kept apart so their gestures can never
/// be confused:
///
/// - Normal: each row's menu renames or deletes that one account. Delete
///   is deliberately NOT the List's swipe-to-delete, so it always asks
///   first.
/// - Edit: the native drag handles reorder accounts. Select and Done step
///   aside while editing, so there is only ever one "Done" on screen.
/// - Select: no drag handles, no row menus, and the list carries no
///   onMove at all (so a long press cannot lift a row either) — tapping a
///   row only checks or unchecks it. Select All / Deselect All follows
///   the list as it is right now, a bottom bar counts the selection and
///   holds Delete (n), and Cancel leaves the mode with the selection
///   cleared. Cancelling the confirmation itself keeps the selection, so
///   it can still be adjusted — same as Mail or Photos.
struct ManageAccountsView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var renameTarget: MuseAccount?
    @State private var proxyTarget: MuseAccount?
    @State private var deletionRequest: DeletionRequest?
    @State private var showDeleteConfirmation = false
    /// Owned here instead of read from the environment, so entering Select
    /// mode can always switch editing off first, whatever the navigation
    /// stack does with its own edit mode.
    @State private var editMode: EditMode = .inactive
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []

    /// One confirmation dialog for both delete shapes. Two stacked
    /// confirmationDialog modifiers have the same flaky history as stacked
    /// sheets, and the selected accounts are snapshotted when Delete is
    /// tapped, so the dialog always names exactly what it will delete.
    private enum DeletionRequest {
        case single(MuseAccount)
        case selected([MuseAccount])
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.accounts.isEmpty {
                    emptyState
                } else {
                    accountList
                }
            }
            .navigationTitle(isSelecting ? L("Select accounts") : L("Manage accounts"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if isSelecting {
                        Button(allSelected ? L("Deselect All") : L("Select All")) {
                            toggleSelectAll()
                        }
                        .disabled(store.accounts.isEmpty)
                    } else if !store.accounts.isEmpty {
                        Button(isEditing ? L("Done") : L("Edit")) {
                            withAnimation {
                                editMode = isEditing ? .inactive : .active
                            }
                        }
                        .font(.body.weight(isEditing ? .semibold : .regular))
                        .accessibilityHint(isEditing ? L("Stops reordering") : L("Shows drag handles to reorder accounts"))
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if isSelecting {
                        Button(L("Cancel")) { endSelecting() }
                    } else if !isEditing {
                        if !store.accounts.isEmpty {
                            Button(L("Select")) { beginSelecting() }
                                .accessibilityHint(L("Select several accounts to delete at once"))
                        }
                        Button(L("Done")) { dismiss() }
                            .font(.body.weight(.semibold))
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting && !store.accounts.isEmpty {
                    deleteBar
                }
            }
            .sheet(item: $renameTarget) { account in
                RenameAccountView(account: account)
            }
            .sheet(item: $proxyTarget) { account in
                ProxySettingsView(account: account)
            }
            .confirmationDialog(Text(deletionDialogTitle), isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                if let request = deletionRequest {
                    Button(deletionButtonTitle(for: request), role: .destructive) {
                        performDeletion(request)
                    }
                }
                Button(L("Cancel"), role: .cancel) {
                    deletionRequest = nil
                }
            } message: {
                Text(deletionDialogMessage)
            }
            .onChange(of: store.accounts) { _, accounts in
                // An account that leaves the list by any path leaves the
                // selection too, and an emptied list has nothing to select
                // or reorder.
                selectedIDs.formIntersection(Set(accounts.map { $0.id }))
                if accounts.isEmpty {
                    isSelecting = false
                    editMode = .inactive
                }
            }
        }
    }

    // MARK: - List

    private var accountList: some View {
        List {
            Section {
                if isSelecting {
                    // No onMove here on purpose: in Select mode a row can
                    // only be checked or unchecked, never dragged.
                    ForEach(store.accounts) { account in
                        selectableRow(account)
                    }
                } else {
                    ForEach(store.accounts) { account in
                        accountRow(account)
                    }
                    .onMove(perform: store.moveAccounts)
                }
            } header: {
                Text(L("Accounts"))
            } footer: {
                Text(footerText)
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
    }

    private var footerText: String {
        if isSelecting {
            return L("Tap accounts to select them, then Delete. Select All picks every account in this list.")
        }
        return L("Tap Edit, then drag the handles to change the order accounts appear in on the dashboard and in the switcher. Tap Select to delete several accounts at once.")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.xmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L("No accounts"))
                .font(.headline)
            Text(L("There are no accounts on this iPhone. Tap Done and add one from the dashboard."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func accountRow(_ account: MuseAccount) -> some View {
        HStack(spacing: 12) {
            AccountAvatar(account: account, size: 40)
            accountText(account)
            Spacer(minLength: 8)
            Menu {
                Button {
                    renameTarget = account
                } label: {
                    Label(L("Rename"), systemImage: "pencil")
                }
                Button {
                    proxyTarget = account
                } label: {
                    Label(L("Dedicated proxy…"), systemImage: "network")
                }
                Divider()
                Button(role: .destructive) {
                    requestDeletion(.single(account))
                } label: {
                    Label(L("Delete account"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(String(format: L("Actions for %@"), account.name))
        }
        .padding(.vertical, 2)
    }

    private func selectableRow(_ account: MuseAccount) -> some View {
        let isSelected = selectedIDs.contains(account.id)
        return Button {
            toggleSelection(of: account)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.indigo : Color(uiColor: .tertiaryLabel))
                    .accessibilityHidden(true)
                AccountAvatar(account: account, size: 40)
                accountText(account)
                Spacer(minLength: 8)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            isSelected
                ? Color.indigo.opacity(0.10)
                : Color(uiColor: .secondarySystemGroupedBackground)
        )
        .accessibilityLabel("\(account.name), \(subtitle(for: account))")
        .accessibilityValue(isSelected ? L("Selected") : L("Not selected"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? L("Tap to deselect") : L("Tap to select for deletion"))
    }

    private func accountText(_ account: MuseAccount) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(account.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(subtitle(for: account))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if account.autoApprove {
                Text(String(format: L("Auto-approve %@"), account.autoApproveModeLabel))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }
            Text(String(format: L("%@ cookies"), "\(account.cookieCount)"))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let proxy = account.proxy {
                Label(proxy.badgeText, systemImage: "network")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(proxy.enabled ? Color.indigo : Color.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func subtitle(for account: MuseAccount) -> String {
        account.email ?? (account.isLoggedIn ? L("Logged in") : L("Not logged in"))
    }

    // MARK: - Select mode

    private var isEditing: Bool { editMode == .active }

    /// The checked accounts in list order — never raw selectedIDs, so a
    /// stale ID could not inflate the count or sneak into a confirmation
    /// even if the onChange pruning somehow missed it.
    private var selectedAccounts: [MuseAccount] {
        store.accounts.filter { selectedIDs.contains($0.id) }
    }

    private var allSelected: Bool {
        !store.accounts.isEmpty && selectedAccounts.count == store.accounts.count
    }

    private var deleteBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Text(selectedCountText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: 8)
                Button(role: .destructive) {
                    let accounts = selectedAccounts
                    if !accounts.isEmpty {
                        requestDeletion(.selected(accounts))
                    }
                } label: {
                    Label(String(format: L("Delete (%@)"), "\(selectedAccounts.count)"), systemImage: "trash")
                        .font(.body.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selectedAccounts.isEmpty)
                .accessibilityLabel(selectedAccounts.isEmpty
                    ? L("Delete, nothing selected")
                    : String(format: L("Delete %@ selected accounts"), "\(selectedAccounts.count)"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(.regularMaterial)
    }

    private var selectedCountText: String {
        let count = selectedAccounts.count
        if count == 0 { return L("None selected") }
        return String(format: L("%@ of %@ selected"), "\(count)", "\(store.accounts.count)")
    }

    private func beginSelecting() {
        editMode = .inactive
        selectedIDs = []
        isSelecting = true
    }

    private func endSelecting() {
        selectedIDs = []
        isSelecting = false
    }

    private func toggleSelection(of account: MuseAccount) {
        if selectedIDs.contains(account.id) {
            selectedIDs.remove(account.id)
        } else {
            selectedIDs.insert(account.id)
        }
    }

    private func toggleSelectAll() {
        if allSelected {
            selectedIDs = []
        } else {
            selectedIDs = Set(store.accounts.map { $0.id })
        }
    }

    // MARK: - Deletion

    private func requestDeletion(_ request: DeletionRequest) {
        deletionRequest = request
        showDeleteConfirmation = true
    }

    private func performDeletion(_ request: DeletionRequest) {
        deletionRequest = nil
        switch request {
        case .single(let account):
            deleteMuseAccount(account, from: store)
        case .selected(let accounts):
            // One store pass for the whole set: selection back to the
            // dashboard if the open account is among them, accounts.json
            // written once, every web view discarded and data store
            // purged, quota forgotten. Then leave Select mode with an
            // empty selection, whether accounts remain or not.
            store.removeAccounts(ids: Set(accounts.map { $0.id }))
            endSelecting()
        }
    }

    private var deletionDialogTitle: String {
        guard let request = deletionRequest else { return L("Delete account?") }
        switch request {
        case .single:
            return L("Delete account?")
        case .selected(let accounts):
            return accounts.count == 1
                ? L("Delete 1 account?")
                : String(format: L("Delete %@ accounts?"), "\(accounts.count)")
        }
    }

    private func deletionButtonTitle(for request: DeletionRequest) -> String {
        switch request {
        case .single(let account):
            return String(format: L("Delete %@"), account.name)
        case .selected(let accounts):
            return accounts.count == 1
                ? L("Delete 1 account")
                : String(format: L("Delete %@ accounts"), "\(accounts.count)")
        }
    }

    private var deletionDialogMessage: String {
        guard let request = deletionRequest else { return "" }
        switch request {
        case .single:
            return L("The account, its saved session cookies and its quota are removed from this iPhone. This cannot be undone.")
        case .selected(let accounts):
            return selectedDeletionMessage(names: accounts.map { $0.name })
        }
    }
}

/// "A", "A and B", "A, B, and C" up to five names; past that the first
/// five plus "and N more", so a confirmation for a long list stays
/// readable instead of becoming a wall of names.
private func accountNamesSummary(_ names: [String]) -> String {
    if names.isEmpty { return "" }
    if names.count > 5 {
        let shown = Array(names.prefix(5))
        return shown.joined(separator: ", ") + String(format: L(" and %@ more"), "\(names.count - 5)")
    }
    if names.count == 1 { return names[0] }
    if names.count == 2 { return names[0] + L(" and ") + names[1] }
    let head = Array(names.dropLast())
    return head.joined(separator: ", ") + L(", and ") + (names.last ?? "")
}

/// Confirmation body for a Select-mode delete: who is going away, by name,
/// and that there is no undo. Names arrive in list order.
private func selectedDeletionMessage(names: [String]) -> String {
    let summary = accountNamesSummary(names)
    if names.count == 1 {
        return String(format: L("%@ and its saved session cookies and quota are removed from this iPhone. This cannot be undone."), summary)
    }
    return String(format: L("%@ — these %@ accounts, their saved session cookies and quota are removed from this iPhone. This cannot be undone."), summary, "\(names.count)")
}

// MARK: - Rename

/// Small focused rename sheet, used from both the dashboard card menu and
/// the manage page. (The store always supported renaming; the old UI never
/// exposed it.)
struct RenameAccountView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let account: MuseAccount

    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @FocusState private var nameIsFocused: Bool

    init(account: MuseAccount) {
        self.account = account
        _name = State(initialValue: account.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        AccountAvatar(account: account, size: 40)
                        TextField(L("Account name"), text: $name)
                            .focused($nameIsFocused)
                            .submitLabel(.done)
                            .onSubmit { save() }
                    }
                } footer: {
                    Text(L("Only the name shown in this app changes. The Muse account itself is untouched."))
                }
            }
            .navigationTitle(L("Rename account"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { nameIsFocused = true }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        store.renameAccount(id: account.id, newName: trimmed)
        dismiss()
    }
}

// MARK: - Dedicated proxy

/// Per-account proxy settings, desktop parity: one dedicated proxy
/// per account with a test-connection button and a badge on the
/// account card. Fields are host / port / type / optional username +
/// password, plus a paste box for the protocol://user:pass@host:port
/// string providers hand out (it only fills the fields — nothing is
/// saved until Save, so what will be stored is always visible first).
///
/// The password is never shown back: a saved one reads as "saved —
/// leave blank to keep", and saving stores it in the Keychain only.
struct ProxySettingsView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let account: MuseAccount

    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss

    @State private var enabled: Bool
    @State private var type: ProxyType
    @State private var host: String
    @State private var portText: String
    @State private var username: String
    @State private var password: String = ""
    @State private var pasteText: String = ""
    @State private var errorMessage: String?
    @State private var testMessage: String?
    @State private var isTesting = false
    @State private var showTutorial = false
    @State private var showRemoveConfirmation = false
    @State private var duplicateNames: String? = nil

    init(account: MuseAccount) {
        self.account = account
        let proxy = account.proxy
        _enabled = State(initialValue: proxy?.enabled ?? false)
        _type = State(initialValue: proxy?.type ?? .http)
        _host = State(initialValue: proxy?.host ?? "")
        _portText = State(initialValue: proxy.map { String($0.port) } ?? "")
        _username = State(initialValue: proxy?.username ?? "")
    }

    private var hasSavedPassword: Bool { store.hasProxyPassword(id: account.id) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $enabled) {
                        Text(L("Use a dedicated proxy for this account"))
                    }
                } footer: {
                    Text(L("Only this account's traffic uses it — sign-in, chats, quota and group chats included. Other accounts keep their own connection. If the proxy is down, this account will not load instead of silently using your real IP."))
                }

                Section {
                    Picker(selection: $type) {
                        ForEach(ProxyType.allCases, id: \.self) { proxyType in
                            Text(proxyType.label).tag(proxyType)
                        }
                    } label: {
                        Text(L("Type"))
                    }
                    .pickerStyle(.segmented)
                    TextField(L("Host (gate.example.com)"), text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField(L("Port (8080)"), text: $portText)
                        .keyboardType(.numberPad)
                    TextField(L("Username (optional)"), text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(
                        hasSavedPassword ? L("Password (saved — leave blank to keep)") : L("Password (optional)"),
                        text: $password)
                        .textContentType(.password)
                } header: {
                    Text(L("Proxy"))
                } footer: {
                    Text(L("Leave username and password empty if your provider whitelists your IP instead. The password is stored in this iPhone's Keychain only — never in the cookie backup."))
                }

                Section {
                    TextField("protocol://user:pass@host:port", text: $pasteText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button(L("Fill the fields from this")) { fillFromPaste() }
                        .disabled(pasteText.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button {
                        showTutorial = true
                    } label: {
                        Label(L("How do I get a proxy?"), systemImage: "questionmark.circle.fill")
                    }
                } header: {
                    Text(L("Paste what your provider gave you"))
                } footer: {
                    Text(L("Also accepts host:port:user:pass. Filling only puts the values in the fields above — check them, test, then Save."))
                }

                Section {
                    Button {
                        testConnection()
                    } label: {
                        if isTesting {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text(L("Testing…"))
                            }
                        } else {
                            Label(L("Test connection"), systemImage: "bolt.horizontal.circle")
                        }
                    }
                    .disabled(isTesting)
                    if let testMessage {
                        Text(L(testMessage))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text(L("Saving reloads this account's page next time you open it, so the new route applies to everything. The login itself is kept."))
                }

                if account.proxy != nil {
                    Section {
                        Button(L("Remove proxy from this account"), role: .destructive) {
                            showRemoveConfirmation = true
                        }
                    }
                }
            }
            .navigationTitle(String(format: L("Proxy — %@"), account.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) { save() }
                        .font(.body.weight(.semibold))
                }
            }
            .sheet(isPresented: $showTutorial) {
                ProxyTutorialView()
            }
            .confirmationDialog(
                L("Share this proxy with another account?"),
                isPresented: Binding(
                    get: { duplicateNames != nil },
                    set: { if !$0 { duplicateNames = nil } }),
                titleVisibility: .visible
            ) {
                Button(L("Share anyway")) {
                    duplicateNames = nil
                    performSave()
                }
                Button(L("Cancel"), role: .cancel) { duplicateNames = nil }
            } message: {
                Text(String(format: L("Account(s) %@ already use this proxy. Sharing one exit IP can link the accounts."), duplicateNames ?? ""))
            }
            .confirmationDialog(
                L("Remove this account's proxy?"),
                isPresented: $showRemoveConfirmation,
                titleVisibility: .visible
            ) {
                Button(L("Remove proxy"), role: .destructive) { removeProxy() }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("The saved password is deleted too, and the account goes back to your normal connection."))
            }
        }
    }

    // MARK: - Actions

    /// Builds validated settings from the fields, or sets the inline
    /// error and returns nil. `forTest` ignores the on/off switch —
    /// testing a proxy you have not switched on yet is the point.
    private func validatedSettings(forTest: Bool) -> AccountProxySettings? {
        errorMessage = nil
        let trimmedHost = host.trimmingCharacters(in: .whitespaces)
        let trimmedUsername = username.trimmingCharacters(in: .whitespaces)
        // Everything empty and switched off = "no proxy", a valid save.
        if !enabled && !forTest && trimmedHost.isEmpty && portText.isEmpty
            && trimmedUsername.isEmpty && password.isEmpty {
            return nil
        }
        if trimmedHost.isEmpty {
            errorMessage = L("Enter the proxy host — the address your provider gave you, like gate.example.com or 203.0.113.10.")
            return nil
        }
        guard let port = Int(portText.trimmingCharacters(in: .whitespaces)) else {
            errorMessage = L("The port must be a number between 1 and 65535, like 8080 or 1080.")
            return nil
        }
        if let problem = AccountProxySettings.validate(
            host: trimmedHost, port: port,
            username: trimmedUsername.isEmpty ? nil : trimmedUsername) {
            errorMessage = problem
            return nil
        }
        if trimmedUsername.isEmpty && !password.isEmpty {
            errorMessage = L("You typed a password but no username. Fill in both, or clear both if your provider whitelists your IP.")
            return nil
        }
        if !trimmedUsername.isEmpty && password.isEmpty && !hasSavedPassword {
            errorMessage = L("You typed a username but no password. Fill in both, or clear both if your provider whitelists your IP.")
            return nil
        }
        return AccountProxySettings(
            enabled: forTest ? true : enabled,
            type: type,
            host: trimmedHost,
            port: port,
            username: trimmedUsername.isEmpty ? nil : trimmedUsername)
    }

    private func passwordChange(for settings: AccountProxySettings?) -> ProxyPasswordChange {
        guard let settings, settings.username != nil else { return .remove }
        if !password.isEmpty { return .set(password) }
        return .keep
    }

    private func effectivePassword(for settings: AccountProxySettings) -> String? {
        if !password.isEmpty { return password }
        if settings.username != nil { return ProxyKeychain.load(accountID: account.id) }
        return nil
    }

    private func save() {
        let settings = validatedSettings(forTest: false)
        if errorMessage != nil { return }
        if let settings, settings.enabled {
            let duplicates = store.accounts.filter { other in
                other.id != account.id && other.proxy?.enabled == true
                    && other.proxy?.type == settings.type
                    && other.proxy?.host.lowercased() == settings.host.lowercased()
                    && other.proxy?.port == settings.port
                    && (other.proxy?.username ?? "") == (settings.username ?? "")
            }
            if !duplicates.isEmpty {
                duplicateNames = duplicates.map(\.name).joined(separator: ", ")
                return
            }
        }
        performSave()
    }

    private func performSave() {
        let settings = validatedSettings(forTest: false)
        if errorMessage != nil { return }
        let saved = store.updateProxy(
            id: account.id, settings: settings,
            passwordChange: passwordChange(for: settings))
        if saved {
            dismiss()
        } else {
            errorMessage = L("The password could not be saved to the Keychain, so nothing was changed. Unlock the iPhone and try again.")
        }
    }

    private func removeProxy() {
        if store.updateProxy(id: account.id, settings: nil, passwordChange: .remove) {
            dismiss()
        } else {
            errorMessage = L("The proxy could not be removed. Try again.")
        }
    }

    private func fillFromPaste() {
        errorMessage = nil
        guard let parsed = AccountProxySettings.parse(pasteText) else {
            errorMessage = L("That does not look like a proxy address. Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — the tutorial shows examples.")
            return
        }
        enabled = true
        type = parsed.settings.type
        host = parsed.settings.host
        portText = String(parsed.settings.port)
        username = parsed.settings.username ?? ""
        password = parsed.password ?? ""
        pasteText = ""
        testMessage = L("Filled in. Test the connection, then Save.")
    }

    private func testConnection() {
        guard let settings = validatedSettings(forTest: true) else { return }
        let password = effectivePassword(for: settings)
        isTesting = true
        testMessage = nil
        Task { @MainActor in
            let message = await WebViewManager.testProxy(settings: settings, password: password)
            testMessage = message
            isTesting = false
        }
    }
}

// MARK: - Update check

/// Checks GitHub for a newer Muse Switcher release, at most once a day.
///
/// Deliberately lives in this file instead of its own UpdateCheck.swift:
/// the Xcode project lists every Swift file explicitly, so a new file
/// would mean shipping a regenerated project.pbxproj, which resets the
/// signing Team selected in Xcode (and the marketing version). Keeping
/// the checker here means the update arrives as a plain file overlay.
///
/// Privacy: one unauthenticated GET to the public GitHub releases API
/// on an ephemeral URLSession with no cookie or credential storage. It
/// never touches any account's WKWebsiteDataStore, cookies or proxy, so
/// no account session can leak into the request and the check cannot
/// be routed through (or fail because of) an account proxy. The
/// automatic check fails silently — offline, rate-limited or a
/// malformed response just means no banner — while a manual check
/// from the dashboard's Updates section skips the daily throttle and
/// always reports its result (newer release, already latest, or
/// failure) instead of staying quiet.
///
/// The last release found is cached, so the banner survives relaunches
/// between the daily checks. Later dismisses that one version for the
/// automatic banner; the next newer version shows again, and a manual
/// check that finds the dismissed version shows it again too, since
/// the user explicitly asked.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    struct AvailableUpdate: Equatable {
        /// Normalized version without the leading "v", e.g. "1.7.7".
        let version: String
        let releaseURL: URL
    }

    /// Non-nil only when a newer release is known and should be
    /// shown: not dismissed, or re-found by an explicit manual check.
    @Published private(set) var availableUpdate: AvailableUpdate?

    /// True while any check (automatic or manual) is in flight; the
    /// dashboard disables its Check for updates row meanwhile.
    @Published private(set) var isChecking = false

    /// Result of the last manual check, shown under the Updates row.
    /// Nil until the user taps Check for updates (and while that
    /// check is running); the automatic check never sets it.
    @Published private(set) var manualCheckMessage: String?
    @Published private(set) var manualCheckFailed = false
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let lastCheckAt = "updateCheck.lastCheckAt"
        static let cachedVersion = "updateCheck.cachedVersion"
        static let cachedReleaseURL = "updateCheck.cachedReleaseURL"
        static let dismissedVersion = "updateCheck.dismissedVersion"
    }

    private init() {
        // Re-show the release found by a previous check right away;
        // it is re-validated against this build's version and the
        // dismissed version, so updating the app or tapping Later
        // makes a stale cache disappear on its own.
        if let version = defaults.string(forKey: Keys.cachedVersion),
           let urlString = defaults.string(forKey: Keys.cachedReleaseURL),
           let url = URL(string: urlString), Self.isReleasePageURL(url) {
            availableUpdate = Self.visibleUpdate(version: version, releaseURL: url, defaults: defaults)
        }
    }

    /// This build's version, e.g. "1.7.6".
    var currentVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    /// Starts a check if the last attempt was at least a day ago.
    /// Safe to call on every dashboard appearance.
    func checkIfDue() {
        guard !isChecking else { return }
        if let lastCheck = defaults.object(forKey: Keys.lastCheckAt) as? Date {
            let elapsed = Date().timeIntervalSince(lastCheck)
            // A last-check time in the future (clock moved backwards)
            // counts as due instead of blocking checks until it passes.
            if elapsed >= 0 && elapsed < 24 * 60 * 60 { return }
        }
        isChecking = true
        // Unstructured task on purpose: navigating into an account
        // must not cancel the one daily check halfway through.
        Task { await performCheck(manual: false) }
    }

    /// Manual check from the dashboard: runs right away, ignoring the
    /// once-a-day throttle, and always leaves a visible result in
    /// manualCheckMessage. A newer release raises the usual banner —
    /// even one previously dismissed with Later, because the user
    /// explicitly asked — and a successful check refreshes the cache
    /// and the daily throttle just like the automatic one. Taps while
    /// a check is already running are ignored.
    func checkManually() {
        guard !isChecking else { return }
        isChecking = true
        manualCheckMessage = nil
        manualCheckFailed = false
        Task { await performCheck(manual: true) }
    }

    /// Later: hide this version permanently. A newer release still shows.
    func dismissAvailableUpdate() {
        guard let update = availableUpdate else { return }
        defaults.set(update.version, forKey: Keys.dismissedVersion)
        availableUpdate = nil
    }

    private func performCheck(manual: Bool) async {
        defer { isChecking = false }
        if !manual {
            // Stamp the automatic attempt before requesting, so even a
            // failed check counts against the once-a-day budget and a
            // broken network can never turn dashboard appearances into
            // request spam. A manual check stamps only on success
            // (below), so a failed tap does not push the next
            // automatic check a day out.
            defaults.set(Date(), forKey: Keys.lastCheckAt)
        }

        guard let apiURL = URL(string: "https://api.github.com/repos/fallahibagaskara/muse-switcher/releases/latest") else {
            reportManualFailure(manual: manual)
            return
        }
        var request = URLRequest(url: apiURL)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Muse-Switcher-iOS", forHTTPHeaderField: "User-Agent")

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        struct Release: Decodable {
            let tag_name: String
            let html_url: String
            let draft: Bool?
            let prerelease: Bool?
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                reportManualFailure(manual: manual)
                return
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            // /releases/latest already skips drafts and prereleases;
            // guard anyway so a prerelease can never prompt an update.
            guard release.draft != true, release.prerelease != true,
                  let parsed = Self.parseVersion(release.tag_name),
                  let releaseURL = URL(string: release.html_url),
                  Self.isReleasePageURL(releaseURL),
                  let current = currentVersion,
                  Self.parseVersion(current) != nil else {
                reportManualFailure(manual: manual)
                return
            }
            let version = parsed.map { String($0) }.joined(separator: ".")
            // Success refreshes the cache and the daily throttle,
            // whichever kind of check this was.
            defaults.set(Date(), forKey: Keys.lastCheckAt)
            defaults.set(version, forKey: Keys.cachedVersion)
            defaults.set(releaseURL.absoluteString, forKey: Keys.cachedReleaseURL)
            // A manual check ignores the Later dismissal: the user
            // asked just now, so the banner shows even for a version
            // dismissed before. The dismissal itself is kept, so the
            // automatic banner stays hidden on later launches until
            // the next manual check or a newer release.
            availableUpdate = Self.visibleUpdate(version: version, releaseURL: releaseURL, defaults: defaults, ignoringDismissal: manual)
            if manual {
                manualCheckFailed = false
                if let update = availableUpdate {
                    manualCheckMessage = String(format: L("Update v%@ available — see the banner at the top."), update.version)
                } else {
                    manualCheckMessage = String(format: L("You're on the latest version (%@)."), current)
                }
            }
        } catch {
            // Automatic: silent by design, no banner change, and a
            // previously cached banner (if any) stays as it was.
            // Manual: say so visibly instead of leaving the tap
            // looking like it did nothing.
            reportManualFailure(manual: manual)
            return
        }
    }

    /// Visible failure for a manual check; a no-op for the automatic
    /// one. Never touches the cached banner or the throttle.
    private func reportManualFailure(manual: Bool) {
        guard manual else { return }
        manualCheckFailed = true
        manualCheckMessage = L("Couldn't check for updates. Check your connection and try again.")
    }

    /// The update to show, or nil when it is not newer than this build
    /// or (unless ignoringDismissal, for a manual check) its version
    /// was dismissed with Later.
    private static func visibleUpdate(version: String, releaseURL: URL, defaults: UserDefaults, ignoringDismissal: Bool = false) -> AvailableUpdate? {
        guard let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              isNewer(version, than: current),
              ignoringDismissal || defaults.string(forKey: Keys.dismissedVersion) != version else { return nil }
        return AvailableUpdate(version: version, releaseURL: releaseURL)
    }

    /// Only ever open a github.com release page in Safari, whatever
    /// the API (or a tampered cache) claims.
    private static func isReleasePageURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com"
    }

    /// Strict "vX.Y.Z" parsing: optional leading v, then dot-separated
    /// plain numbers only. Anything else ("v1.7.6-beta", "release-9",
    /// "") returns nil and is ignored rather than guessed at.
    static func parseVersion(_ raw: String) -> [Int]? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text = String(text.dropFirst())
        }
        guard !text.isEmpty else { return nil }
        var parts: [Int] = []
        for component in text.split(separator: ".", omittingEmptySubsequences: false) {
            guard !component.isEmpty,
                  component.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Int(component) else { return nil }
            parts.append(value)
        }
        return parts.isEmpty ? nil : parts
    }

    /// Numeric component-wise comparison, so 1.7.10 > 1.7.9 and
    /// 1.7 == 1.7.0. Unparseable input is never "newer".
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let candidateParts = parseVersion(candidate),
              let currentParts = parseVersion(current) else { return false }
        for index in 0..<max(candidateParts.count, currentParts.count) {
            let candidateValue = index < candidateParts.count ? candidateParts[index] : 0
            let currentValue = index < currentParts.count ? currentParts[index] : 0
            if candidateValue != currentValue {
                return candidateValue > currentValue
            }
        }
        return false
    }
}
