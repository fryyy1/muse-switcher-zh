// Auto-approve watcher, per-account opt-in (default OFF), three modes:
// OFF / Filtered / Full. Native code replaces the two placeholders with
// this account's setting and can flip window.__museAutoApprove /
// window.__museAutoApproveFull live when the user changes the mode.
// Identical script on iOS (embedded in WebViewManager.swift) and
// Android (assets/auto-approve.js); keep the two copies in sync.
(() => {
  try {
    if (location.protocol !== 'https:') return;
    if (window !== window.top) return;
    const host = (location.hostname || '').toLowerCase();
    if (host !== 'muse.ai' && !host.endsWith('.muse.ai')) return;
    if (window.__museAutoApproveInstalled) {
      window.__museAutoApprove = __MUSE_AUTO_APPROVE_INITIAL__;
      window.__museAutoApproveFull = __MUSE_AUTO_APPROVE_FULL__;
      return;
    }
    window.__museAutoApproveInstalled = true;
    window.__museAutoApprove = __MUSE_AUTO_APPROVE_INITIAL__;
    window.__museAutoApproveFull = __MUSE_AUTO_APPROVE_FULL__;
    // The click rule is deliberately narrow — when in doubt, do nothing
    // and let the human decide. Both modes:
    // - muse.ai top frame only;
    // - the button label is exactly a one-time "Allow" / "Approve", or
    //   exactly a publish action ("Post photo", "Post carousel",
    //   "Publish now", "Share", "Upload", 发布/发帖/上传/分享...) or an
    //   archive action ("Archive", "Archive items", 归档/封存...) on a
    //   card that clearly asks approval for that action (paired
    //   "Don't post"/"Don't archive"-style negative, approval wording,
    //   action context in the card text beyond the buttons themselves
    //   — see vetApprovalScope). Archive is reversible (unarchive),
    //   so it is Filtered-eligible like publishing; any actual delete
    //   wording on the card still blocks Filtered (see isDanger).
    //   An ordinary Post/Publish/Share button in a composer or page UI
    //   has none of that pairing and is never clicked, and neither is
    //   "Send". Never "Always allow" — a permanent grant is never
    //   auto-clicked, not even in Full — and never "Confirm",
    //   "Continue", "Authorize"...;
    // - it sits in a standard approval scope (dialog / permission /
    //   approval card, a "Needs review" sheet, or a small inline
    //   tool-approval card anywhere in the document, portals included)
    //   that also offers a Deny/Reject/Cancel button and reads like an
    //   approval request;
    // - the card contains no form fields (nothing to type into);
    // - rate caps: per-button cooldown plus at most 12 clicks/minute;
    // - every click is queued in __museAutoApproveLog as {at, label}
    //   only — never card text — for the native audit log to drain.
    // Filtered additionally refuses danger cards (see isDanger below):
    // payment/purchase, passwords/credentials/security, sign-out,
    // invites, sharing with people, sending email/messages to a person,
    // destructive shell commands, currency amounts, and cards whose
    // MAIN purpose is deleting. Publishing / posting / uploading /
    // scheduling content is NOT danger, and a delete/remove word in the
    // task description does not block a publish/upload card (the
    // WoopSocial media-upload card that says "then remove the content
    // folder" is exactly that case).
    // Full skips the danger check entirely: every standard one-time
    // Allow/Approve (or vetted publish-action) card is clicked
    // whatever the task — payment,
    // deleting and password cards included. The user picks Full
    // explicitly per account, with a warning; it is never the default
    // and an account that was simply ON before modes existed stays
    // Filtered.
    // Native code sets window.__museAutoApproveHidden = true only for a
    // page the user is NOT looking at (hidden watcher web view /
    // background service). Only then may the watcher open the global
    // Approvals panel / "Needs review" entry itself when no card is on
    // screen yet, or fall back from the muse.ai root (where the
    // per-chat Review bar may not exist) to the account's last chat.
    // A page on screen is never navigated or rearranged.
    // The per-chat "A task needs review" bar above the composer hides
    // its approval card behind a Review sheet: for an ON account the
    // watcher clicks that exact "Review" button itself (visible page
    // included — the user opted this account in), then clicks the
    // vetted Allow / publish label inside the sheet on a later tick
    // under the same Filtered/Full rules, and closes the sheet again
    // when it stays open. A card Filtered leaves manual (payment,
    // password, pure delete, send-to-a-person, "Always allow", ...)
    // is fingerprinted, the sheet is closed back, and the same bar is
    // not reopened while its signature is unchanged — the human is
    // not nagged with a sheet that flashes open every tick. Opening
    // anything (Review sheet, Approvals panel, last-chat fallback)
    // shares one 15s cooldown, so the openers never double-fire.
    // Outside-the-chat routes (the panel row is the one that used to
    // dead-end: the Approvals panel lists tasks whose row button is
    // a bare "Review" with no "needs review" wording next to it, and
    // the old scan closed the panel it had just opened instead of
    // clicking that row): panel -> row Review -> sheet card; a panel
    // that opens twice with nothing actionable in it is treated as
    // dead for 10 minutes and the watcher falls back to the last
    // chat instead of reopening it forever; a hidden page left on a
    // non-chat page (Settings/Spaces/Library) returns to root; and
    // a hidden page is reloaded at most every 2 minutes (never with
    // a card/bar/manual sheet/draft on it), because a hidden
    // webview's live updates can be throttled and its DOM goes
    // stale — the new task simply never appears on it.
    const HARD_DANGER_RE = /注销|退出登录|退出账户|确认退出|支付|付款|购买|订阅|充值|转账|密码|更改邮箱|邀请|停用|封禁|格式化|覆盖|\bformat\b|\boverwrite\b|\blog ?out\b|\bsign ?out\b|\bdeactivate\b|\bpassword\b|\bpasscode\b|\bcredential|\bapi[ _-]?key\b|\bsecret\b|\baccess token\b|\btwo-factor\b|\b2fa\b|security settings|change (?:your )?email|\bpayment\b|\bpay now\b|\bpurchase\b|\bbuy\b|\bcheckout\b|\bbilling\b|\bsubscribe\b|\bsubscription\b|\bcharge\b|\bbank\b|credit card|debit card|send money|transfer money|\binvite\b|share with|\brm\s+-|\bsudo\b|\bmkfs\b|\bdd\s+if=|[$€£¥]|\bRp\.?\s?\d|\b\d+(?:\.\d+)?\s?(?:usd|eur|idr)\b/i;
    // Sending to a PERSON stays manual in Filtered, even inside a
    // publish task description.
    const SEND_PERSON_RE = /发送邮件|发送消息|send (?:an? )?(?:email|message|sms|text message|dm|direct message)\b|\bemail to\b|\bmessage to\b|\bdirect message\b/i;
    // Messaging platforms: a card about them is manual unless it is
    // publishing/posting content there (channel post etc.).
    const PLATFORM_SEND_RE = /\bwhatsapp\b|\btelegram\b/i;
    const DELETE_RE = /删除|移除|清空|\bdelete\b|\bremove\b|\berase\b|\bwipe\b|\btrash\b|\bpurge\b|\bdestroy\b/i;
    // Content publishing is the job these accounts run; never danger.
    const PUBLISH_RE = /发布|上传|帖子|发帖|\bpublish(?:ing|ed)?\b|\bpost(?:ing|ed)?\b|\bposts\b|\bupload(?:ing|ed|s)?\b|\bschedul(?:e|ing|ed)\b|media[_ ]uploads?|posts[_ ]create/i;
    // Publish-action approval cards ("Allow Strider to post this photo
    // on Instagram?" [Post photo] [Don't post]) label the affirmative
    // with the action, not "Allow". A publish label is only clickable
    // when the card text AROUND the buttons (button-label lines are
    // stripped before testing, so a button can never supply its own
    // justification) is publish/post/share/upload context — PUBLISH_RE
    // above deliberately stays share-free for the danger check, so
    // this context test has its own regex including share/分享.
    const PUBLISH_CONTEXT_RE = /发布|发帖|上传|分享|帖子|\bpublish(?:ing|ed)?\b|\bpost(?:ing|ed|s)?\b|\bupload(?:ing|ed|s)?\b|\bshar(?:e|ing|ed)\b/i;
    const ALLOW_TO_PUBLISH_RE = /\ballow\s+.{0,40}?\bto\s+(?:post|publish|share|upload)\b/i;
    // Archive-action cards ("Allow X to archive these items?"
    // [Archive Items] [Don't archive]) get the same treatment with
    // archive context. The prompt is stricter than publish: mere
    // archive-question phrasing ("Archive this post?", 确认归档)
    // does NOT qualify, so a regular in-app archive confirmation
    // dialog (Archive/Cancel, no approval wording) stays manual.
    const ARCHIVE_CONTEXT_RE = /归档|封存|\barchiv(?:e|es|ed|ing)\b/i;
    const ARCHIVE_PROMPT_RE = /授权|审批|权限|批准|请求允许|请求执行|允许[^，。！？]{0,24}(?:归档|封存)|需要你的允许|需要您的允许|等待确认|待确认|待批准|是否(?:允许|批准|授权|同意)|要允许|你的助手想要|助手想要|approve|approval|authorize|permission|needs review|pending approval|wants to|would like to|needs approval|waiting for (?:your )?(?:approval|confirmation)|allow\s+.{0,32}\bto\b/i;
    // A card whose main purpose is deleting: the request itself says
    // "allow X to delete/remove ...", or the MCP tool name is a delete
    // tool (files_delete, delete_file, ...). A delete word buried in a
    // publish/upload task description matches neither.
    const DELETE_PRIMARY_RE = /\ballow\s+.{0,40}?\bto\s+(?:delete|remove|erase|wipe|trash|purge|destroy)\b|(?:^|[\s:：])(?:delete|remove|erase|wipe|trash|purge)_[a-z]|[a-z]_(?:delete|remove|erase|wipe|trash|purge)(?:\b|_)/i;
    const PROMPT_RE = /授权|审批|权限|批准|请求允许|请求执行|需要你的允许|需要您的允许|需要确认|等待确认|待确认|待批准|是否(?:允许|批准|授权|同意|继续)|要允许|你的助手想要|助手想要|approve|approval|authorize|permission|needs review|pending approval|wants to|would like to|needs approval|waiting for (?:your )?(?:approval|confirmation)|confirm|allow\s+.{0,32}\bto\b/i;
    // Publish cards use a stricter prompt: bare "confirm" does not
    // qualify, so a regular "Confirm share?" dialog stays manual.
    const PUBLISH_PROMPT_RE = /授权|审批|权限|批准|请求允许|请求执行|允许[^，。！？]{0,24}(?:发布|发帖|上传|分享)|需要你的允许|需要您的允许|需要确认(?:发布|分享|上传|发帖)|等待确认|待确认|待批准|是否(?:允许|批准|授权|同意|继续|发布|分享|上传|发帖)|确认(?:发布|分享|上传|发帖)|要允许|你的助手想要|助手想要|approve|approval|authorize|permission|needs review|pending approval|wants to|would like to|needs approval|waiting for (?:your )?(?:approval|confirmation)|allow\s+.{0,32}\bto\b/i;
    // Clickable labels, exact match only: one-time allow/approve, plus
    // publish actions (clickable ONLY inside a vetted publish-approval
    // card, see vetApprovalScope). "Always allow" is absent on purpose
    // and stays manual in Full too; "Send" is absent too.
    const SINGLE_APPROVE_BTN_RE = /^(?:allow|allow once|allow this time|approve|approve once|允许|允许一次|仅允许一次|本次允许|批准)$/i;
    // Closed verb x noun set, exact match: Post/Publish/Share/Upload
    // + carousel/story/reel/thread/tweet/photo(s)/video(s)/image(s),
    // plus the bare/now forms and Mandarin equivalents. No substring
    // or platform-suffix forms ("Post to Instagram" stays manual).
    const PUBLISH_BTN_RE = /^(?:post|post now|publish|publish now|publish post|share|share now|upload|upload now|(?:post|publish|share|upload) (?:carousel|story|reel|thread|tweet|photo|photos|video|videos|image|images)|发布|立即发布|发帖|上传|分享|(?:发布|上传|分享)(?:轮播图|轮播|快拍|故事|短视频|推文|图片|照片|视频)|发(?:推文|快拍|轮播图))$/i;
    // Archive labels, exact match only, clickable ONLY inside a
    // vetted archive-approval card (see vetApprovalScope); a bare
    // Archive button in the regular UI never qualifies.
    const ARCHIVE_BTN_RE = /^(?:archive(?: (?:item|items|post|posts|photo|photos|video|videos|story|stories|reel|reels|carousel|thread|tweet|image|images|media))?|(?:归档|封存)(?:帖子|图片|照片|视频|项目|内容|快拍|短视频|轮播图)?)$/i;
    // Detection-only labels (pending-approval badge): broader on purpose.
    // Nothing in this list is ever auto-clicked unless it also matches
    // SINGLE_APPROVE_BTN_RE above (publish labels are detected via
    // PUBLISH_BTN_RE + publish context instead, never via this list).
    const APPROVE_BTN_RE = /^(?:(?:允许|本次允许|仅允许一次|始终允许|总是允许|批准|始终批准|确认)[^，。！？]{0,18}|同意(?:并继续)?|确认授权|确认允许|继续执行|(?:allow|always\s+allow|approve|always\s+approve|authorize|grant|confirm)(?:\s+[\w\s'-]{1,28})?)$/i;
    // Paired negatives, including the publish-card forms ("Don't post"
    // and friends). A negative alone never clicks anything; it only
    // completes the approval-card shape vetApprovalScope requires.
    const REJECT_BTN_RE = /^(?:拒绝|不允许|不批准|取消|暂不|以后再说|不发布|不要发布|不发帖|不要发帖|不上传|不要上传|不分享|不要分享|不归档|不要归档|不封存|不要封存|deny|decline|reject|don['’]t allow|do not allow|don['’]t post|do not post|don['’]t publish|do not publish|don['’]t share|do not share|don['’]t upload|do not upload|don['’]t archive|do not archive|keep|keep item|keep items|keep post|keep posts|not now|cancel|never)$/i;
    const clickedAt = new WeakMap();
    const clickTimes = [];
    // Shared opener cooldown (Review sheet / Approvals panel /
    // last-chat fallback): at most one open per 15s per page.
    let lastPanelOpenAt = 0;
    // Sheet/panel WE opened and have not resolved yet:
    // {kind: 'review'|'panel', sig, at, clickedAt}. A sheet the user
    // opened themselves is never closed by the watcher.
    let weOpened = null;
    // Bar/panel signatures whose card was inspected and left manual
    // (or whose sheet was empty): do not reopen while the signature
    // (bar text incl. any task count, panel label/badge, path) and
    // the mode are unchanged. Cleared when the bar disappears (card
    // resolved -> a later identical bar is a new card), when the
    // signature changes (another task arrived), or on a mode flip.
    let suppressedReviewSig = null;
    let suppressedPanelSig = null;
    let suppressedFull = null;
    // Suppression is TIME-BOUNDED, like desktop (5-minute manual
    // suppress, then one recheck). It used to last while the bar
    // signature was unchanged — on a hidden iOS page whose sheet
    // rendered slowly (or not at all while occluded), one empty
    // sheet suppressed that task forever and outside-chat
    // auto-approve silently died until the user opened the chat.
    let suppressedReviewUntil = 0;
    let suppressedPanelUntil = 0;
    const MANUAL_SUPPRESS_MS = 300000;
    const EMPTY_SHEET_SUPPRESS_MS = 60000;
    // Fingerprints (hash only, never card text) of manual cards
    // already inspected, so the same card is recognised if its
    // sheet is seen again.
    const manualFingerprints = new Set();
    let lastSeenFull = null;
    let lastChatNavAt = 0;
    let rootNoPanelSince = 0;
    let noEntrySince = 0;
    let lastRootNavAt = 0;
    // Approvals panel opened but nothing actionable rendered in it:
    // after 2 such misses the panel route is dead for 10 minutes and
    // the last-chat fallback takes over (see maybeOpenLastChat).
    let panelMisses = 0;
    let panelDeadUntil = 0;
    // Hidden-page freshness: when this page became hidden (native
    // flag) and when it was last reloaded for staleness.
    let hiddenSince = 0;
    let lastHiddenRefreshAt = 0;
    const getLbl = (b) => ((b.innerText || b.textContent || b.getAttribute('aria-label') || '') + '').replace(/\s+/g, ' ').trim();
    // Publish context in the card text with button-label lines removed:
    // "Allow X to post this photo on Instagram?" qualifies from its
    // title, while a bare composer whose only publish words are its
    // own Post/Cancel buttons does not.
    const cardContext = (txt, btns) => {
      const labels = new Set((btns || []).map((b) => getLbl(b).toLowerCase()));
      return txt.split(/\n+/).map((line) => line.trim())
        .filter((line) => line && !labels.has(line.toLowerCase())).join('\n');
    };
    const hasPublishContext = (txt, btns) => {
      const ctx = cardContext(txt, btns);
      return PUBLISH_CONTEXT_RE.test(ctx) || ALLOW_TO_PUBLISH_RE.test(ctx);
    };
    const hasArchiveContext = (txt, btns) => ARCHIVE_CONTEXT_RE.test(cardContext(txt, btns));
    const isDanger = (txt, kind) => {
      // Full mode: no danger check at all (the exact-label, scope,
      // no-form, cooldown and rate-cap rules still apply).
      if (window.__museAutoApproveFull === true) return false;
      const extra = window.__museAutoApproveExtraDanger || '';
      if (extra && extra.split(/[,，\n]+/).map((w) => w.trim()).filter(Boolean)
          .some((w) => txt.toLowerCase().includes(w.toLowerCase()))) return true;
      if (HARD_DANGER_RE.test(txt)) return true;
      if (SEND_PERSON_RE.test(txt)) return true;
      if (kind === 'archive') {
        // Archiving hides content but is reversible (unarchive), so
        // it is Filtered-eligible like publishing, and a remove/移除
        // mention ("removed from your profile") is the hide mechanism
        // itself, not a veto. Any actual delete wording anywhere on
        // the card still blocks Filtered: pure-delete stays manual,
        // and an archive card that also deletes is not auto-clicked.
        if (/删除|清空|\bdelete[ds]?\b|\berase[ds]?\b|\bwipe[ds]?\b|\bpurge[ds]?\b|\bdestroy(?:s|ed)?\b|\btrash(?:es|ed)?\b/i.test(txt)) return true;
        if (PLATFORM_SEND_RE.test(txt)) return true;
        return false;
      }
      const publishing = PUBLISH_RE.test(txt);
      if (PLATFORM_SEND_RE.test(txt) && !publishing) return true;
      if (DELETE_RE.test(txt)) {
        if (DELETE_PRIMARY_RE.test(txt)) return true;
        // Delete word in the headline request (first sentence) with no
        // publish/upload in that same headline: deleting is the job.
        const head = txt.split(/[.!?。！？\n]/)[0].slice(0, 220);
        if (DELETE_RE.test(head) && !PUBLISH_RE.test(head)) return true;
        // Otherwise a delete/remove mention inside a publish/upload
        // task description does not block the card; with no publish
        // context at all it stays manual, as before.
        if (!publishing) return true;
      }
      return false;
    };
    const isNotHidden = (el) => {
      if (!el || !el.isConnected) return false;
      try {
        const st = getComputedStyle(el);
        if (st.display === 'none' || st.visibility === 'hidden' || st.opacity === '0') return false;
      } catch (_) {}
      return true;
    };
    // A detached / occluded watcher webview can have NO layout at
    // all (innerWidth 0, every rect 0x0): the geometry checks then
    // waive instead of vetoing every button on the page — style
    // visibility (display/visibility/opacity) is still enforced by
    // isNotHidden, and every label/scope/danger rule still applies.
    const hasLayout = () => {
      try { return (window.innerWidth || 0) > 0 && (window.innerHeight || 0) > 0; }
      catch (_) { return true; }
    };
    const isClickable = (b) => {
      if (!b || b.disabled || b.getAttribute('aria-disabled') === 'true' || !isNotHidden(b)) return false;
      if (!hasLayout()) return true;
      const r = b.getBoundingClientRect();
      return r.width >= 20 && r.height >= 14;
    };
    // Entry buttons (Review row/bar, Approvals panel entry) can be
    // small icon buttons in a collapsed sidebar; they only OPEN a
    // sheet/panel whose card is then vetted by the strict rules
    // above, so their geometry bar is lower. A 0x0 rect on a laid
    // out page is still a hidden duplicate and stays excluded.
    const isEntryClickable = (b) => {
      if (!b || b.disabled || b.getAttribute('aria-disabled') === 'true' || !isNotHidden(b)) return false;
      if (!hasLayout()) return true;
      const r = b.getBoundingClientRect();
      return r.width >= 8 && r.height >= 8;
    };
    // One approval scope -> the single vetted button, or null.
    const vetApprovalScope = (box, maxText) => {
      const txt = (box.innerText || box.textContent || '').trim();
      if (!txt || txt.length > maxText) return null;
      // A card with fields is a form (credentials, amounts, recipients),
      // never a plain tool approval — in Full mode too.
      if (box.querySelector('input, textarea, select, [contenteditable="true"]')) return null;
      const btns = Array.from(box.querySelectorAll('button, [role="button"]')).filter(isClickable);
      if (btns.length < 2 || btns.length > 8) return null;
      if (!btns.some((b) => REJECT_BTN_RE.test(getLbl(b)))) return null;
      const singles = btns.filter((b) => SINGLE_APPROVE_BTN_RE.test(getLbl(b)));
      const publishes = btns.filter((b) => PUBLISH_BTN_RE.test(getLbl(b)));
      const archives = btns.filter((b) => ARCHIVE_BTN_RE.test(getLbl(b)));
      // Exactly one affirmative in total: Allow/Approve XOR one publish
      // action XOR one archive action. Two affirmatives (Allow + Post
      // photo, Post + Share, Archive + Allow...) are ambiguous and
      // stay manual.
      if (singles.length + publishes.length + archives.length !== 1) return null;
      // An Allow/Approve card whose request is archiving gets the same
      // Filtered danger rules as an Archive-labelled card, so the
      // label form is never stricter/looser than the Allow form.
      const kind = publishes.length === 1 ? 'publish' : archives.length === 1 ? 'archive'
        : (ARCHIVE_CONTEXT_RE.test(txt) && /\ballow\s+.{0,40}?\bto\s+archive\b/i.test(txt) ? 'archive' : 'single');
      if (isDanger(txt, kind)) return null;
      // A publish label additionally needs BOTH approval wording and
      // publish context in the card text around the buttons — not in
      // button labels, so an unrelated "Approvals" nav button caught
      // in a wide ancestor scope can never turn a composer Post/Cancel
      // pair into an approval card. (Paired negative + no form fields
      // were already required above for every card.)
      if (publishes.length === 1) {
        const ctx = cardContext(txt, btns);
        if (!PUBLISH_PROMPT_RE.test(ctx)) return null;
        if (!PUBLISH_CONTEXT_RE.test(ctx) && !ALLOW_TO_PUBLISH_RE.test(ctx)) return null;
      } else if (archives.length === 1) {
        // Same guards as publish: approval wording AND archive
        // context in the card text around the buttons (paired
        // negative + no form fields were required above), so a bare
        // Archive/Cancel pair in the regular UI never qualifies.
        const ctx = cardContext(txt, btns);
        if (!ARCHIVE_PROMPT_RE.test(ctx)) return null;
        if (!ARCHIVE_CONTEXT_RE.test(ctx)) return null;
      } else if (!PROMPT_RE.test(txt)) return null;
      return singles[0] || publishes[0] || archives[0];
    };
    const findApprovalTarget = () => {
      const host = (location.hostname || '').toLowerCase();
      if (location.protocol !== 'https:' || window !== window.top) return null;
      if (host !== 'muse.ai' && !host.endsWith('.muse.ai')) return null;
      const scopes = Array.from(document.querySelectorAll('[role="dialog"], [role="alertdialog"], [aria-modal="true"], dialog, [class*="permission" i], [class*="approval" i], [data-testid*="approval" i], [data-testid*="permission" i]'));
      for (const box of scopes) {
        const r = box.getBoundingClientRect();
        if (hasLayout() && (r.width < 120 || r.height < 40)) continue;
        if (!isNotHidden(box)) continue;
        const hit = vetApprovalScope(box, 2500);
        if (hit) return hit;
      }
      // Inline tool-approval card or "Needs review" sheet: start from an
      // exact one-time Allow/Approve (or publish-action) button
      // anywhere in the document
      // (chat stream, global Approvals panel, portal sheet at the end
      // of body — the old scan only looked inside <main>, so a sheet
      // rendered outside it was never even seen) and walk up to the
      // smallest ancestor that also holds a reject button. The ancestor
      // must still pass every vetting rule above, text cap included, so
      // a whole message quoting an approval can never qualify.
      const affirmatives = Array.from(document.querySelectorAll('button, [role="button"]'))
        .filter((b) => isClickable(b)
          && (SINGLE_APPROVE_BTN_RE.test(getLbl(b)) || PUBLISH_BTN_RE.test(getLbl(b)) || ARCHIVE_BTN_RE.test(getLbl(b))));
      for (const btn of affirmatives) {
        let parent = btn.parentElement;
        for (let depth = 0; depth < 8 && parent && parent !== document.body; depth++) {
          const hit = vetApprovalScope(parent, 2500);
          if (hit === btn) return btn;
          if (hit) break;
          parent = parent.parentElement;
        }
      }
      return null;
    };
    const normText = (t) => (t || '').replace(/\s+/g, ' ').trim();
    // "A task needs review" / "2 tasks need review" bar (and the same
    // row inside the Approvals panel): an exact "Review" button whose
    // nearby container says a task needs review. The container must
    // be small and hold no Allow/Deny pair — that would be the sheet
    // itself, not the bar. A bare "Review" button elsewhere in the
    // UI (no needs-review context) never qualifies.
    const NEEDS_REVIEW_RE = /\bneeds? (?:your )?review\b|\bwaiting for (?:your )?(?:review|approval|confirmation)\b|\bawaiting (?:your )?(?:review|approval)\b|\bpending (?:approval|review)\b|\breview (?:needed|required)\b|需要审核|待审核|等待确认|待确认/i;
    const entryLabelsOf = (el) => [el.getAttribute('aria-label') || '', el.getAttribute('title') || '', getLbl(el)]
      .map((x) => (x + '').replace(/\s+/g, ' ').trim()).filter(Boolean);
    const REVIEW_BAR_LABEL_RE = /^(?:a task|this task|task) needs (?:your )?review(?:\s*\(?\d+\)?)?$/i;
    const findReviewBar = () => {
      const btns = Array.from(document.querySelectorAll('button, [role="button"]'))
        .filter((b) => isEntryClickable(b)
          && entryLabelsOf(b).some((l) => /^review(?:\s*\(?\d+\)?)?$/i.test(l)
            || REVIEW_BAR_LABEL_RE.test(l)));
      for (const btn of btns) {
        // The bar button itself can carry the whole label
        // ("A task needs review") with no separate Review text —
        // desktop matches this, mobile used to miss it entirely.
        if (entryLabelsOf(btn).some((l) => REVIEW_BAR_LABEL_RE.test(l))) {
          const sig = (location.pathname || '/') + '|'
            + entryLabelsOf(btn).join(' ').toLowerCase();
          return { btn, sig };
        }
        let parent = btn.parentElement;
        for (let depth = 0; depth < 6 && parent && parent !== document.body; depth++) {
          const txt = normText(parent.innerText || parent.textContent || '');
          if (txt.length > 600) break;
          // Context: the chat bar says a task needs review; a row
          // inside the Approvals panel / a sheet we opened may say
          // nothing of the sort (the panel title carries it, the
          // row is just the task) — being inside that panel, in a
          // small row with no Allow/Deny pair, is context enough.
          // A bare Review elsewhere in the UI still never qualifies.
          if (NEEDS_REVIEW_RE.test(txt) || isInSheet(parent)
              || (weOpened && weOpened.kind === 'panel')) {
            const inner = Array.from(parent.querySelectorAll('button, [role="button"]'))
              .filter(isClickable);
            const hasPair = inner.some((b) => SINGLE_APPROVE_BTN_RE.test(getLbl(b))
                || REJECT_BTN_RE.test(getLbl(b)));
            if (!hasPair) {
              // Signature: path + bar text (task title / count
              // included, the Review label itself stripped). A new
              // task changes the count or title; the same pending
              // manual card keeps the same signature.
              const sig = (location.pathname || '/') + '|'
                + txt.toLowerCase().replace(/\breview\b/g, '').replace(/\s+/g, ' ').trim();
              return { btn, sig };
            }
          }
          parent = parent.parentElement;
        }
      }
      return null;
    };
    // Fingerprint of an approval card: hash of its context text
    // (button-label lines stripped) plus its affirmative/reject
    // labels. Hash only — card text is never stored or logged.
    const cardFingerprint = (txt, btns) => {
      const labels = btns.map((b) => getLbl(b).toLowerCase()).sort().join(',');
      const raw = normText(cardContext(txt, btns)).toLowerCase().slice(0, 240) + '|' + labels;
      let h = 5381;
      for (let i = 0; i < raw.length; i++) h = ((h << 5) + h + raw.charCodeAt(i)) >>> 0;
      return h.toString(16) + ':' + raw.length;
    };
    // Approval cards that are present but NOT vetted for clicking in
    // the current mode: Filtered danger cards, "Always allow"-only
    // cards, forms, ambiguous cards. Recognising them is what stops
    // the Review sheet / Approvals panel being reopened for a card
    // the human has to decide. A vetted card is never in this list.
    const findManualCards = () => {
      const cards = [];
      const seen = new Set();
      const affirmatives = Array.from(document.querySelectorAll('button, [role="button"]'))
        .filter((b) => isClickable(b)
          && (APPROVE_BTN_RE.test(getLbl(b)) || PUBLISH_BTN_RE.test(getLbl(b))
            || ARCHIVE_BTN_RE.test(getLbl(b))));
      for (const btn of affirmatives) {
        let parent = btn.parentElement;
        for (let depth = 0; depth < 8 && parent && parent !== document.body; depth++) {
          const txt = (parent.innerText || parent.textContent || '').trim();
          if (txt.length > 2500) break;
          const btns = Array.from(parent.querySelectorAll('button, [role="button"]'))
            .filter(isClickable);
          if (btns.length >= 2 && btns.length <= 8
              && btns.some((b) => REJECT_BTN_RE.test(getLbl(b)))) {
            const lbl = getLbl(btn);
            const promptOk = ARCHIVE_BTN_RE.test(lbl) ? ARCHIVE_PROMPT_RE.test(txt)
              : PUBLISH_BTN_RE.test(lbl) ? PUBLISH_PROMPT_RE.test(txt) : PROMPT_RE.test(txt);
            const ctxOk = PUBLISH_BTN_RE.test(lbl) ? hasPublishContext(txt, btns)
              : ARCHIVE_BTN_RE.test(lbl) ? hasArchiveContext(txt, btns) : true;
            if (promptOk && ctxOk) {
              if (!vetApprovalScope(parent, 2500)) {
                const fp = cardFingerprint(txt, btns);
                if (!seen.has(fp)) { seen.add(fp); cards.push({ box: parent, fp }); }
              }
              break;
            }
          }
          parent = parent.parentElement;
        }
      }
      return cards;
    };
    // The open Review sheet / Approvals panel, if recognisable, and
    // its unambiguous close button. Only exact Close/Dismiss/× (or
    // an aria-label starting Close/Dismiss) counts — never Cancel,
    // which could mean denying the task.
    const findOpenSheet = () => {
      const scopes = Array.from(document.querySelectorAll('[role="dialog"], [role="alertdialog"], [aria-modal="true"], dialog, [class*="sheet" i], [class*="drawer" i], [class*="approval" i], [class*="permission" i]'));
      let fallback = null;
      for (const box of scopes) {
        const r = box.getBoundingClientRect();
        if (hasLayout() && (r.width < 120 || r.height < 40)) continue;
        if (!isNotHidden(box)) continue;
        if (findSheetCloseButton(box)) return box;
        if (!fallback) fallback = box;
      }
      return fallback;
    };
    const findSheetCloseButton = (box) => Array.from(
      box.querySelectorAll('button, [role="button"]')).filter(isClickable).find((b) => {
        const lbl = getLbl(b);
        if (/^(?:close|dismiss|×|✕|✖|x)$/i.test(lbl)) return true;
        const aria = b.getAttribute('aria-label') || '';
        return /^(?:close|dismiss)\b/i.test(aria)
          && !SINGLE_APPROVE_BTN_RE.test(lbl) && !REJECT_BTN_RE.test(lbl);
      }) || null;
    const closeOpenSheet = () => {
      const sheet = findOpenSheet();
      if (!sheet) return false;
      const btn = findSheetCloseButton(sheet);
      if (!btn) return false;
      btn.click();
      return true;
    };
    const isInSheet = (box) => {
      let el = box;
      for (let depth = 0; depth < 8 && el && el !== document.body; depth++) {
        const role = el.getAttribute ? (el.getAttribute('role') || '') : '';
        const cls = (el.className && typeof el.className === 'string') ? el.className : '';
        if (role === 'dialog' || role === 'alertdialog'
            || (el.getAttribute && el.getAttribute('aria-modal') === 'true')
            || /sheet|drawer|approval|permission|panel/i.test(cls)) return true;
        el = el.parentElement;
      }
      return false;
    };
    // Broader read-only detector for sidebar / macOS alerts: detects BOTH dialogs AND inline chat approval cards,
    // including sensitive/dangerous confirmations and background-hidden WebViews.
    const hasPendingApproval = () => {
      if (findApprovalTarget()) return true;
      const scopes = Array.from(document.querySelectorAll('[role="dialog"], [role="alertdialog"], [aria-modal="true"], dialog, [class*="permission" i], [class*="approval" i], [class*="confirm" i], [data-testid*="approval" i], [data-testid*="permission" i]'));
      for (const box of scopes) {
        if (!isNotHidden(box)) continue;
        const txt = (box.innerText || box.textContent || '').trim();
        if (!txt || txt.length > 3000 || !PROMPT_RE.test(txt)) continue;
        const btns = Array.from(box.querySelectorAll('button, [role="button"]')).filter((b) => !b.disabled && isNotHidden(b));
        // A waiting publish card counts as pending too (same publish-
        // context guard as clicking, so a composer Post/Cancel pair in
        // a dialog-shaped box is not mistaken for an approval).
          const isApprove = (b) => APPROVE_BTN_RE.test(getLbl(b))
            || (PUBLISH_BTN_RE.test(getLbl(b)) && hasPublishContext(txt, btns))
          || (ARCHIVE_BTN_RE.test(getLbl(b)) && hasArchiveContext(txt, btns));
        if (btns.some(isApprove) && btns.some((b) => REJECT_BTN_RE.test(getLbl(b)))) {
          return true;
        }
      }
      // Inline approval card fallback inside main chat stream (e.g. tool call Allow/Deny buttons)
      const mainEl = document.querySelector('main, [role="main"]');
      if (mainEl) {
        const approveBtns = Array.from(mainEl.querySelectorAll('button, [role="button"]'))
          .filter((b) => !b.disabled && isNotHidden(b)
            && (APPROVE_BTN_RE.test(getLbl(b)) || PUBLISH_BTN_RE.test(getLbl(b)) || ARCHIVE_BTN_RE.test(getLbl(b))));
        for (const ab of approveBtns) {
          let parent = ab.parentElement;
          for (let depth = 0; depth < 4 && parent && parent !== mainEl; depth++) {
            const siblingBtns = Array.from(parent.querySelectorAll('button, [role="button"]')).filter((b) => !b.disabled && isNotHidden(b));
            if (siblingBtns.length <= 8 && siblingBtns.some((b) => REJECT_BTN_RE.test(getLbl(b)))) {
              const ctxTxt = (parent.innerText || parent.textContent || '').trim();
              const abLbl = getLbl(ab);
              const promptOk = ARCHIVE_BTN_RE.test(abLbl) ? ARCHIVE_PROMPT_RE.test(ctxTxt) : PROMPT_RE.test(ctxTxt);
              const ctxOk = PUBLISH_BTN_RE.test(abLbl) ? hasPublishContext(ctxTxt, siblingBtns)
                : ARCHIVE_BTN_RE.test(abLbl) ? hasArchiveContext(ctxTxt, siblingBtns) : true;
              if (ctxTxt.length > 0 && ctxTxt.length <= 2200 && promptOk && ctxOk) {
                return true;
              }
            }
            parent = parent.parentElement;
          }
        }
      }
      // A task waiting behind the Review bar is pending too, even
      // though its card is not rendered until the sheet opens.
      if (findReviewBar()) return true;
      return false;
    };
    const openerCooldownOk = (now) => now - lastPanelOpenAt >= 15000;
    // Re-scan soon after opening a sheet / clicking Allow so the
    // card is clicked (or a manual sheet closed back) without
    // waiting for the next interval/native tick.
    const scheduleRescan = () => {
      try {
        setTimeout(() => {
          try {
            if (window.__museAutoApprove === true
                && typeof window.__museScanAutoApprove === 'function') {
              window.__museScanAutoApprove();
            }
          } catch (_) {}
        }, 700);
      } catch (_) {}
    };
    const manualFpsNow = () => new Set(findManualCards().map((c) => c.fp));
    const isSuppressed = (sig, suppressedSig, until) => sig !== null && sig === suppressedSig
      && Date.now() < (until || 0)
      && suppressedFull === (window.__museAutoApproveFull === true);
    // Open the Review sheet for the per-chat bar. Visible page
    // included: the account is ON, and without this the card behind
    // the sheet is never clicked at all. One open per 15s (shared
    // cooldown), and never for a bar signature already inspected
    // and left manual in this mode.
    const maybeOpenReviewBar = (now) => {
      const bar = findReviewBar();
      if (!bar) return false;
      if (isSuppressed(bar.sig, suppressedReviewSig, suppressedReviewUntil)) return false;
      if (!openerCooldownOk(now)) return false;
      lastPanelOpenAt = now;
      weOpened = { kind: 'review', sig: bar.sig, at: now, clickedAt: 0, manualBefore: manualFpsNow() };
      bar.btn.click();
      scheduleRescan();
      return true;
    };
    // Global Approvals / "Needs review" entry, exact-ish labels
    // (optional count badge) across text/aria-label/title, plus a
    // data-testid route — the same matcher desktop uses, so
    // "Approval settings" and friends never match.
    const PANEL_ENTRY_LABEL_RE = /^(?:open\s+)?(?:(?:pending\s+)?approvals?(?:\s*(?:requests?|queue|panel))?|needs (?:your )?review|waiting for review|pending review|review approvals?|approval requests?|pending approval requests?)(?:\s*\(?\d+\)?|\s*[,·-]?\s*\d+\s+pending(?:\s+approvals?)?)?$/i;
    const findApprovalsPanelEntry = () => {
      const cands = Array.from(document.querySelectorAll('button, [role="button"], a, [role="tab"], [role="menuitem"]'))
        .filter((b) => isEntryClickable(b));
      return cands.find((b) => {
        const lbl = getLbl(b);
        if (/^review(?:\s*\(?\d+\)?)?$/i.test(lbl)) return false;
        if (SINGLE_APPROVE_BTN_RE.test(lbl) || PUBLISH_BTN_RE.test(lbl) || ARCHIVE_BTN_RE.test(lbl) || REJECT_BTN_RE.test(lbl)) return false;
        const labels = [lbl, b.getAttribute('aria-label') || '', b.getAttribute('title') || '']
          .map((x) => x.replace(/\s+/g, ' ').trim()).filter(Boolean);
        if (labels.some((l) => l.length <= 40 && PANEL_ENTRY_LABEL_RE.test(l))) return true;
        const testid = b.getAttribute('data-testid') || '';
        return /(?:^|[-_])(?:approvals?|needs[-_]review)(?:$|[-_])/i.test(testid);
      }) || null;
    };
    const panelEntrySig = (target) => (location.pathname || '/') + '|'
      + getLbl(target).toLowerCase()
      + '|' + (target.getAttribute('aria-label') || '').toLowerCase();
    // Hidden watcher page only (native sets __museAutoApproveHidden):
    // when no vetted card is on screen and no (blocked/manual) card is
    // already showing, open the global Approvals panel / "Needs review"
    // entry so the pending card renders. At most once per 15s, and
    // never on a page the user is looking at. A panel whose card was
    // inspected and left manual is not reopened while its entry
    // signature (label incl. badge count) is unchanged.
    const maybeOpenApprovalsPanel = (now) => {
      if (window.__museAutoApproveHidden !== true) return false;
      if (!openerCooldownOk(now)) return false;
      // No blanket hasPendingApproval() block here: the scan only
      // reaches the openers when no vetted card and no manual sheet
      // card is showing, and a pending signal (a suppressed manual
      // bar, an inline manual card) must not stop the panel from
      // surfacing the NEXT queued task. A manual card found inside
      // the panel is fingerprinted and suppresses this entry.
      if (now < panelDeadUntil) return false;
      const target = findApprovalsPanelEntry();
      if (!target) return false;
      const sig = panelEntrySig(target);
      if (isSuppressed(sig, suppressedPanelSig, suppressedPanelUntil)) return false;
      lastPanelOpenAt = now;
      weOpened = { kind: 'panel', sig, at: now, clickedAt: 0, manualBefore: manualFpsNow() };
      target.click();
      scheduleRescan();
      return true;
    };
    // Outside-the-chat fallback, hidden page only: the watcher page
    // can be sitting on the muse.ai root (never-opened account, or
    // the Android background service, which loads root on purpose),
    // where there is no per-chat Review bar. The Approvals panel
    // above is the first route; only when root has neither a bar
    // nor a panel entry for a while does the watcher go to the
    // account's last chat — the URL native last saw on screen when
    // it provides one (__museAutoApproveLastChatUrl, Android
    // background service), else the first (most recent) chat link
    // in the sidebar — where the Review bar flow takes over. At
    // most once per 5 minutes, never on a visible page, and never
    // while a manual panel card is suppressed (that card is the
    // queue head; navigating around it helps nobody).
    const CHAT_PATH_RE = /^\/(?:chat|c|thread)\/[^/]+/;
    const maybeOpenLastChat = (now) => {
      if (window.__museAutoApproveHidden !== true) return false;
      const path = location.pathname || '/';
      if (path !== '/' && path !== '/home') { rootNoPanelSince = 0; return false; }
      // A panel entry that opened twice with nothing actionable in
      // it (panelDeadUntil) no longer blocks this fallback — that
      // entry existing was exactly what used to strand the watcher
      // on root reopening an empty/unrecognised panel forever.
      const panelEntry = findApprovalsPanelEntry();
      if (findReviewBar() || (panelEntry && now >= panelDeadUntil)) {
        rootNoPanelSince = 0; return false;
      }
      // A manual panel card suppresses navigation only while the
      // entry signature (label/badge) is unchanged; a changed
      // badge is a new task and must not be stranded either.
      if (panelEntry && isSuppressed(panelEntrySig(panelEntry), suppressedPanelSig, suppressedPanelUntil)) return false;
      if (!rootNoPanelSince) { rootNoPanelSince = now; return false; }
      if (now - rootNoPanelSince < 20000) return false;
      // sessionStorage survives the reload a last-chat navigation
      // can cause, so a chat that bounces back to root cannot loop
      // root -> chat -> root. Per-account profile, hash-free value.
      try {
        const stored = Number(sessionStorage.getItem('museAaLastChatNavAt')) || 0;
        if (stored > lastChatNavAt) lastChatNavAt = stored;
      } catch (_) {}
      if (now - lastChatNavAt < 300000) return false;
      if (!openerCooldownOk(now)) return false;
      let targetUrl = '';
      const lastChat = window.__museAutoApproveLastChatUrl || '';
      if (lastChat) {
        try {
          const u = new URL(lastChat);
          const h = (u.hostname || '').toLowerCase();
          if (u.protocol === 'https:' && (h === 'muse.ai' || h.endsWith('.muse.ai'))
              && CHAT_PATH_RE.test(u.pathname)) targetUrl = u.href;
        } catch (_) {}
      }
      let link = null;
      if (!targetUrl) {
        link = Array.from(document.querySelectorAll('a')).filter(isEntryClickable).find((a) => {
          try {
            const u = new URL(a.getAttribute('href') || '', location.href);
            const h = (u.hostname || '').toLowerCase();
            return u.protocol === 'https:' && (h === 'muse.ai' || h.endsWith('.muse.ai'))
              && CHAT_PATH_RE.test(u.pathname);
          } catch (_) { return false; }
        }) || null;
        if (!link) return false;
      }
      lastChatNavAt = now;
      try { sessionStorage.setItem('museAaLastChatNavAt', String(now)); } catch (_) {}
      lastPanelOpenAt = now;
      rootNoPanelSince = 0;
      if (targetUrl) location.assign(targetUrl);
      else link.click();
      return true;
    };
    // Hidden page left on a non-chat, non-root page (Settings,
    // Spaces, Library...) whose chrome has no Review bar and no
    // Approvals entry: return to root, where the panel lives.
    // Bounded: hidden + ON only, entry/bar absent continuously
    // 20s, at most once per 5 minutes (sessionStorage survives the
    // navigation), never with an unsent draft on the page. The
    // page the user is looking at is never navigated.
    const maybeReturnToRoot = (now) => {
      if (window.__museAutoApproveHidden !== true) { noEntrySince = 0; return false; }
      const path = location.pathname || '/';
      if (path === '/' || path === '/home' || CHAT_PATH_RE.test(path)) {
        noEntrySince = 0; return false;
      }
      if (findReviewBar() || findApprovalsPanelEntry()) { noEntrySince = 0; return false; }
      if (!noEntrySince) { noEntrySince = now; return false; }
      if (now - noEntrySince < 20000) return false;
      try {
        const stored = Number(sessionStorage.getItem('museAaRootNavAt')) || 0;
        if (stored > lastRootNavAt) lastRootNavAt = stored;
      } catch (_) {}
      if (now - lastRootNavAt < 300000) return false;
      if (!openerCooldownOk(now)) return false;
      const fields = Array.from(document.querySelectorAll('textarea, [contenteditable="true"]'));
      if (fields.some((f) => ((f.value || f.innerText || f.textContent || '') + '').trim())) return false;
      lastRootNavAt = now;
      try { sessionStorage.setItem('museAaRootNavAt', String(now)); } catch (_) {}
      lastPanelOpenAt = now;
      noEntrySince = 0;
      location.assign('https://muse.ai/');
      return true;
    };
    // Stale hidden page: live updates in a hidden/occluded webview
    // can be throttled, so a task created while the user is on the
    // dashboard may never render on the watcher page at all.
    // Reload a page that has been hidden continuously for 2+
    // minutes, at most every 2 minutes (sessionStorage timestamp,
    // so the reload itself cannot loop), and only when nothing is
    // waiting on it: no Review bar, no manual card, no sheet we or
    // the user opened, no suppressed manual signature, no draft.
    // A visible page is never reloaded.
    const maybeRefreshHidden = (now) => {
      if (window.__museAutoApproveHidden !== true) { hiddenSince = 0; return false; }
      if (!hiddenSince) { hiddenSince = now; return false; }
      if (now - hiddenSince < 120000) return false;
      try {
        const stored = Number(sessionStorage.getItem('museAaHiddenRefreshAt')) || 0;
        if (stored > lastHiddenRefreshAt) lastHiddenRefreshAt = stored;
      } catch (_) {}
      if (now - lastHiddenRefreshAt < 120000) return false;
      if (weOpened) return false;
      if ((suppressedReviewSig !== null && now < suppressedReviewUntil)
          || (suppressedPanelSig !== null && now < suppressedPanelUntil)) return false;
      if (findReviewBar() || findManualCards().length || findOpenSheet()) return false;
      const fields = Array.from(document.querySelectorAll('textarea, [contenteditable="true"]'));
      if (fields.some((f) => ((f.value || f.innerText || f.textContent || '') + '').trim())) return false;
      lastHiddenRefreshAt = now;
      try { sessionStorage.setItem('museAaHiddenRefreshAt', String(now)); } catch (_) {}
      location.reload();
      return true;
    };
    window.__museFindAuthPrompt = findApprovalTarget;
    window.__museHasPendingApproval = hasPendingApproval;
    if (!Array.isArray(window.__museAutoApproveLog)) window.__museAutoApproveLog = [];
    window.__museAutoApproveDrainLog = () => window.__museAutoApproveLog.splice(0, window.__museAutoApproveLog.length);
    window.__museScanAutoApprove = () => {
      if (window.__museAutoApprove !== true) return false;
      const now = Date.now();
      if (window.__museAutoApproveHidden !== true) hiddenSince = 0;
      const full = window.__museAutoApproveFull === true;
      // A mode flip re-decides manual cards (Filtered -> Full must
      // open the sheet again; the card may now be clickable).
      if (lastSeenFull !== null && lastSeenFull !== full) {
        suppressedReviewSig = null;
        suppressedPanelSig = null;
        suppressedFull = null;
        suppressedReviewUntil = 0;
        suppressedPanelUntil = 0;
      }
      lastSeenFull = full;
      const btn = findApprovalTarget();
      if (btn) {
        const cd = Math.max(1500, Number(window.__museAutoApproveCooldownMs) || 4000);
        if (now - (clickedAt.get(btn) || 0) < cd) return false;
        while (clickTimes.length && now - clickTimes[0] > 60000) clickTimes.shift();
        if (clickTimes.length >= 12) return false;
        clickedAt.set(btn, now);
        clickTimes.push(now);
        const viaReview = !!(weOpened && weOpened.kind === 'review'
          && now - weOpened.at < 120000);
        const viaPanel = !!(weOpened && weOpened.kind === 'panel'
          && now - weOpened.at < 120000);
        panelMisses = 0;
        btn.click();
        if (weOpened) { weOpened.clickedAt = now; scheduleRescan(); }
        window.__museAutoApproveLog.push({
          at: now,
          label: (viaReview ? 'Review: ' : viaPanel ? 'Approvals: ' : '') + getLbl(btn)
            + (full ? ' (Full)' : ' (Filtered)')
        });
        if (window.__museAutoApproveLog.length > 100) window.__museAutoApproveLog.splice(0, window.__museAutoApproveLog.length - 100);
        return true;
      }
      // No vetted card. A manual card inside a sheet/panel decides
      // what happens next: fingerprint it, close a sheet WE opened
      // back up (visible page included — do not leave the user
      // staring at a sheet the watcher opened for a card it will
      // not click), and suppress reopening the same bar/panel. A
      // sheet the user opened themselves is left alone; only the
      // suppression is recorded so it is not reopened after they
      // close it. An inline manual card with no sheet is simply
      // left for the human and suppresses nothing.
      const manual = findManualCards().filter((c) => isInSheet(c.box)
        || (weOpened && weOpened.manualBefore && !weOpened.manualBefore.has(c.fp)));
      if (manual.length) {
        manual.forEach((c) => manualFingerprints.add(c.fp));
        const bar = findReviewBar();
        if (weOpened && weOpened.kind === 'review') {
          suppressedReviewSig = weOpened.sig;
          suppressedReviewUntil = now + MANUAL_SUPPRESS_MS;
          suppressedFull = full;
        } else if (bar) {
          suppressedReviewSig = bar.sig;
          suppressedReviewUntil = now + MANUAL_SUPPRESS_MS;
          suppressedFull = full;
        }
        if (weOpened && weOpened.kind === 'panel') {
          suppressedPanelSig = weOpened.sig;
          suppressedPanelUntil = now + MANUAL_SUPPRESS_MS;
          suppressedFull = full;
        }
        if (weOpened && weOpened.kind === 'review' && weOpened.panelSig) {
          // Reached through the Approvals panel row: suppress the
          // panel entry too, or the panel reopens every cooldown
          // only to re-find this same manual card.
          suppressedPanelSig = weOpened.panelSig;
          suppressedPanelUntil = now + MANUAL_SUPPRESS_MS;
          suppressedFull = full;
        }
        panelMisses = 0;
        if (weOpened) {
          try { closeOpenSheet(); } catch (_) {}
          weOpened = null;
        }
        return false;
      }
      // Sheet/panel we opened, nothing (left) to click in it: after
      // an approval click, close it if it stayed open so it does
      // not block the chat; an empty sheet gets a render grace
      // period first, then is closed and its bar suppressed (the
      // card is gone or never rendered — reopening would flash).
      // A hidden panel is closed the same way but not suppressed:
      // reopening it later is invisible and catches new cards.
      if (weOpened) {
        // Panel we opened, and its row for the waiting task is a
        // bare "Review" button: click it NOW (continuation of the
        // same open, not a new opener — no shared-cooldown wait,
        // and never close the panel out from under the row, which
        // is what the old empty-sheet resolution did). The sheet
        // card is then vetted on the next scan like any other.
        if (weOpened.kind === 'panel' && !weOpened.clickedAt) {
          const rowBar = findReviewBar();
          if (rowBar && !isSuppressed(rowBar.sig, suppressedReviewSig, suppressedReviewUntil)) {
            const panelSig = weOpened.sig;
            weOpened = { kind: 'review', sig: rowBar.sig, panelSig,
              at: now, clickedAt: 0, manualBefore: manualFpsNow() };
            lastPanelOpenAt = now;
            panelMisses = 0;
            rowBar.btn.click();
            scheduleRescan();
            return false;
          }
        }
        const sheet = findOpenSheet();
        const waited = now - weOpened.at;
        if (weOpened.clickedAt) {
          if (!sheet) { weOpened = null; }
          else if (now - weOpened.clickedAt >= 600) {
            try { closeOpenSheet(); } catch (_) {}
            weOpened = null;
          }
          return false;
        }
        if (waited >= 12000) {
          if (sheet) { try { closeOpenSheet(); } catch (_) {} }
          if (sheet && weOpened.kind === 'review') {
            suppressedReviewSig = weOpened.sig;
            suppressedReviewUntil = now + EMPTY_SHEET_SUPPRESS_MS;
            suppressedFull = full;
          }
          if (weOpened.kind === 'panel') {
            // Panel opened, nothing actionable inside (no card, no
            // Review row, no manual card): count the miss. Two in
            // a row and the panel route is dead for 10 minutes —
            // maybeOpenLastChat then falls back to the last chat
            // instead of reopening this panel forever.
            panelMisses += 1;
            if (panelMisses >= 2) {
              panelDeadUntil = now + 600000;
              panelMisses = 0;
              rootNoPanelSince = 0;
            }
          }
          weOpened = null;
        }
        return false;
      }
      // Bar gone and nothing open: the pending card was resolved,
      // so a later identical bar is a new card — lift suppression.
      if (!findReviewBar()) { suppressedReviewSig = null; suppressedReviewUntil = 0; }
      // One opener per tick, specific before general: the chat's
      // own Review bar, then (hidden only) the Approvals panel,
      // then (hidden root only) the last-chat fallback. All share
      // the 15s opener cooldown, so they never double-open.
      try { if (maybeRefreshHidden(now)) return false; } catch (_) {}
      try { if (maybeOpenReviewBar(now)) return false; } catch (_) {}
      try { if (maybeOpenApprovalsPanel(now)) return false; } catch (_) {}
      try { if (maybeOpenLastChat(now)) return false; } catch (_) {}
      try { maybeReturnToRoot(now); } catch (_) {}
      return false;
    };
    setInterval(() => { try { if (window.__museAutoApprove === true) window.__museScanAutoApprove(); } catch (_) {} }, 1400);
    // Upstream v1.9.3 engine: fast MutationObserver scan (debounced);
    // all fork vetting/cooldown/rate-cap rules still decide.
    if (typeof MutationObserver === 'function' && !window.__museAutoApproveObserver) {
      let scanTimer = 0;
      window.__museAutoApproveObserver = new MutationObserver(() => {
        if (window.__museAutoApprove !== true || scanTimer) return;
        scanTimer = setTimeout(() => { scanTimer = 0; try { window.__museScanAutoApprove(); } catch (_) {} }, 250);
      });
      try { window.__museAutoApproveObserver.observe(document.documentElement, { childList: true, subtree: true }); } catch (_) {}
    }
  } catch (_) {}
})();
