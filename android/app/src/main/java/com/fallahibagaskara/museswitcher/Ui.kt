package com.fallahibagaskara.museswitcher

import android.app.Activity
import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * App language (English / Bahasa Indonesia), Android only for now.
 *
 * The choice lives in SharedPreferences under the key "appLanguage"
 * ("en" by default, "id" for Bahasa Indonesia) and is read once when
 * the first Ui is built; switching it rebuilds the current screen in
 * place (MainActivity.show) — no process restart, WebViews untouched.
 *
 * [tr] is applied in the Ui text funnels (title/label/button/...) and
 * in MainActivity's toast/alert/confirm funnels, so call sites keep
 * writing the English source string and this dictionary is the only
 * place Indonesian wording lives. Exact phrases first, then a small
 * set of templates for strings built with interpolation (counts,
 * versions, account names inside an otherwise fixed sentence — the
 * captured name/email/file name is passed through untouched).
 *
 * Callers that display user text (account/group/skill names, emails,
 * message content, quota labels from the page) pass translate=false
 * to the Ui funnels, so a name that happens to read like an English
 * UI phrase is never rewritten. Approval/quota matchers never see
 * this: they run on page text in the JS assets, not on UI strings.
 */
object L10n {
    private const val PREFS = "app_settings"
    private const val KEY = "appLanguage"

    var language: String = "en"
        private set

    val isIndonesian: Boolean get() = language == "id"

    fun init(context: Context) {
        language = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, "en")?.takeIf { it == "id" } ?: "en"
    }

    fun setLanguage(context: Context, lang: String) {
        language = if (lang == "id") "id" else "en"
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, language).apply()
    }

    fun tr(s: String): String {
        if (!isIndonesian || s.isEmpty()) return s
        id[s]?.let { return it }
        for ((pattern, replace) in templates) {
            pattern.matchEntire(s)?.let { return replace(it) }
        }
        return s
    }

    private fun mode(m: MatchResult, group: Int = 1): String =
        if (m.groupValues[group] == "Full") "Penuh" else "Terfilter"

    private val templates: List<Pair<Regex, (MatchResult) -> String>> = listOf(
        Regex("""(\d+) photo\(s\) attached""") to { m -> "${m.groupValues[1]} foto terlampir" },
        Regex("""(\d+) photo\(s\)""") to { m -> "${m.groupValues[1]} foto" },
        Regex("""Template applied: (.+)""") to { m -> "Template diterapkan: ${m.groupValues[1]}" },
        Regex("""Round (\d+)/(\d+)""") to { m -> "Ronde ${m.groupValues[1]}/${m.groupValues[2]}" },
        Regex("""(\d+) accounts""") to { m -> "${m.groupValues[1]} akun" },
        Regex("""(\d+) logged in · (\d+) quota checked""") to
            { m -> "${m.groupValues[1]} sudah masuk · kuota ${m.groupValues[2]} akun dicek" },
        Regex("""(.+) — (\d+)% left""") to
            { m -> "${m.groupValues[1]} — sisa ${m.groupValues[2]}%" },
        Regex("""(\d+)% left""") to { m -> "Sisa ${m.groupValues[1]}%" },
        Regex("""(\d+)% left · (.+)""") to
            { m -> "sisa ${m.groupValues[1]}% · ${m.groupValues[2]}" },
        Regex("""(.+) · (\d+)% left""") to
            { m -> "${m.groupValues[1]} · sisa ${m.groupValues[2]}%" },
        Regex("""Open to check quota · last opened (.+)""") to
            { m -> "Buka untuk cek kuota · terakhir dibuka ${m.groupValues[1]}" },
        Regex("""◷ Refreshing… · Checked (.+)""") to
            { m -> "◷ Menyegarkan… · Dicek ${m.groupValues[1]}" },
        Regex("""◷ Checked (.+)""") to { m -> "◷ Dicek ${m.groupValues[1]}" },
        Regex("""(\d+) of (\d+)""") to
            { m -> "${m.groupValues[1]} dari ${m.groupValues[2]}" },
        Regex("""No accounts match "(.+)"\. Try a different name or email, or clear the search to see all (\d+) accounts\.""") to
            { m -> "Tidak ada akun yang cocok dengan \"${m.groupValues[1]}\". Coba nama atau email lain, atau hapus pencarian untuk melihat semua ${m.groupValues[2]} akun." },
        Regex("""🛡 Auto-approve (Filtered|Full) — tool Allow buttons are clicked automatically""") to
            { m -> "🛡 Auto-approve ${mode(m)} — tombol Allow alat diklik otomatis" },
        Regex("""🛡 Auto-approve (Filtered|Full)""") to
            { m -> "🛡 Auto-approve ${mode(m)}" },
        Regex("""Auto-approve (Filtered|Full) — change…""") to
            { m -> "Auto-approve ${mode(m)} — ubah…" },
        Regex("""Auto-approve (Filtered|Full) for (.+)\.""") to
            { m -> "Auto-approve ${mode(m)} untuk ${m.groupValues[2]}." },
        Regex("""Auto-approve for (.+)\?""") to
            { m -> "Auto-approve untuk ${m.groupValues[1]}?" },
        Regex("""Auto-approve off for (.+)\. Approvals wait for you again\.""") to
            { m -> "Auto-approve mati untuk ${m.groupValues[1]}. Persetujuan menunggu kamu lagi." },
        Regex("""Keeps the pages of auto-approve accounts alive in a foreground service \(persistent notification, Stop button included\), so approvals are clicked while you are away — even after closing the app from recents\. It loads the muse\.ai home page and opens the Approvals panel itself\. Accounts with an active proxy are skipped in background mode \(Android proxy is app-wide; their page is never fetched direct\)\. Max (\d+) accounts\. Uses some battery while on\.""") to
            { m -> "Menjaga halaman akun auto-approve tetap hidup di foreground service (notifikasi permanen, termasuk tombol Berhenti), jadi persetujuan tetap diklik saat kamu pergi — bahkan setelah aplikasi ditutup dari recents. Halaman utama muse.ai dimuat dan panel Approvals dibuka sendiri. Akun dengan proxy aktif dilewati di mode latar belakang (proxy Android berlaku untuk seluruh aplikasi; halamannya tidak pernah dimuat langsung). Maks ${m.groupValues[1]} akun. Memakai sedikit baterai saat aktif." },
        Regex("""⬇ Update v(.+) available""") to
            { m -> "⬇ Pembaruan v${m.groupValues[1]} tersedia" },
        Regex("""Update v(.+) available""") to
            { m -> "Pembaruan v${m.groupValues[1]} tersedia" },
        Regex("""Update v(.+) available — see the banner above\.""") to
            { m -> "Pembaruan v${m.groupValues[1]} tersedia — lihat banner di atas." },
        Regex("""You have v(.+)\. Tap Update to download the Android \.apk from GitHub Releases and install it over this copy — your accounts stay on this phone\.""") to
            { m -> "Kamu memakai v${m.groupValues[1]}. Ketuk Perbarui untuk mengunduh .apk Android dari GitHub Releases dan memasangnya menimpa salinan ini — akun kamu tetap di HP ini." },
        Regex("""You have v(.+)\. No \.apk was found in that release, so Update opens the release page instead\.""") to
            { m -> "Kamu memakai v${m.groupValues[1]}. Tidak ada .apk di rilis itu, jadi Perbarui membuka halaman rilisnya." },
        Regex("""Installed version v(.+)""") to
            { m -> "Versi terpasang v${m.groupValues[1]}" },
        Regex("""You're on the latest version \(v(.+)\)""") to
            { m -> "Kamu sudah memakai versi terbaru (v${m.groupValues[1]})" },
        Regex("""Update v(.+) hidden\. The next version will show again\.""") to
            { m -> "Pembaruan v${m.groupValues[1]} disembunyikan. Versi berikutnya akan tampil lagi." },
        Regex("""Update v(.+) is already downloading…""") to
            { m -> "Pembaruan v${m.groupValues[1]} sedang diunduh…" },
        Regex("""Muse Switcher update v(.+)""") to
            { m -> "Pembaruan Muse Switcher v${m.groupValues[1]}" },
        Regex("""Downloading update v(.+)…""") to
            { m -> "Mengunduh pembaruan v${m.groupValues[1]}…" },
        Regex("""No browser found\. Release page: (.+)""") to
            { m -> "Browser tidak ditemukan. Halaman rilis: ${m.groupValues[1]}" },
        Regex("""(\d+) account\(s\) skipped: open the account to refresh its quota through its own proxy\.""") to
            { m -> "${m.groupValues[1]} akun dilewati: buka akunnya untuk menyegarkan kuotanya lewat proxynya sendiri." },
        Regex("""Sign in · (.+)""") to { m -> "Masuk · ${m.groupValues[1]}" },
        Regex("""(.+) · direct""") to { m -> "${m.groupValues[1]} · langsung" },
        Regex("""Delete selected \((\d+)\)""") to
            { m -> "Hapus yang dipilih (${m.groupValues[1]})" },
        Regex("""Delete (\d+) account\(s\)\?""") to
            { m -> "Hapus ${m.groupValues[1]} akun?" },
        Regex("""(?s)(.+)\n\nTheir saved sessions on this phone are wiped\. The Muse accounts and chats themselves stay\. This cannot be undone\.""") to
            { m -> "${m.groupValues[1]}\n\nSesi tersimpan mereka di HP ini dihapus. Akun Muse dan chatnya sendiri tetap ada. Ini tidak bisa dibatalkan." },
        Regex("""Delete (.+)\?""") to { m -> "Hapus ${m.groupValues[1]}?" },
        Regex("""Dedicated proxy · (.+)""") to
            { m -> "Proxy khusus · ${m.groupValues[1]}" },
        Regex("""Proxy off · (.+)""") to { m -> "Proxy mati · ${m.groupValues[1]}" },
        Regex("""(\d+) member\(s\): (.+)""") to
            { m -> "${m.groupValues[1]} anggota: ${m.groupValues[2]}" },
        Regex("""(\d+) member\(s\)""") to { m -> "${m.groupValues[1]} anggota" },
        Regex("""(\d+) message\(s\) · round running…""") to
            { m -> "${m.groupValues[1]} pesan · ronde berjalan…" },
        Regex("""(\d+) message\(s\)""") to { m -> "${m.groupValues[1]} pesan" },
        Regex("""(Parallel|Review|A2A relay) · (\d+) members · max (\d+) at once""") to
            { m ->
                val modeName = if (m.groupValues[1] == "Parallel") "Paralel" else m.groupValues[1]
                "$modeName · ${m.groupValues[2]} anggota · maks ${m.groupValues[3]} sekaligus"
            },
        Regex("""One prompt to several accounts, answers side by side\. Prompts go into each account's chat that is already open, like the Mac app — a group does not start new muse\.ai chats\. At most (\d+) accounts run at once; the rest queue\.""") to
            { m -> "Satu prompt ke beberapa akun, jawaban berdampingan. Prompt masuk ke chat tiap akun yang sudah terbuka, seperti aplikasi Mac — grup tidak memulai chat muse.ai baru. Maks ${m.groupValues[1]} akun jalan sekaligus; sisanya antre." },
        Regex("""No upper limit — but every member is a full desktop muse\.ai, run in waves of (\d+), and every account spends its own quota\. Two to five is the sweet spot on a phone\.""") to
            { m -> "Tanpa batas atas — tapi tiap anggota adalah muse.ai desktop penuh, jalan bergelombang ${m.groupValues[1]} sekaligus, dan tiap akun memakai kuotanya sendiri. Dua sampai lima paling pas di HP." },
        Regex("""(\d+) cookies found in the file\.""") to
            { m -> "${m.groupValues[1]} cookies ditemukan di file." },
        Regex("""(\d+) account\(s\) added, (\d+) duplicate\(s\) skipped\. (\d+) cookies accepted, (\d+) already expired, (\d+) rejected by WebView\.""") to
            { m -> "${m.groupValues[1]} akun ditambahkan, ${m.groupValues[2]} duplikat dilewati. ${m.groupValues[3]} cookies diterima, ${m.groupValues[4]} sudah kedaluwarsa, ${m.groupValues[5]} ditolak WebView." },
        Regex("""(\d+) cookies accepted""") to
            { m -> "${m.groupValues[1]} cookies diterima" },
        Regex("""(\d+) already expired \((.+)\)""") to
            { m -> "${m.groupValues[1]} sudah kedaluwarsa (${m.groupValues[2]})" },
        Regex("""(\d+) rejected by WebView \((.+)\)""") to
            { m -> "${m.groupValues[1]} ditolak WebView (${m.groupValues[2]})" },
        Regex("""(?s)(.+)\n\nOpening the account now\.""") to
            { m -> "${m.groupValues[1]}\n\nMembuka akun sekarang." },
        Regex("""(?s)(.+)\n\nNothing usable was imported — the cookies may be expired\. Copy fresh ones or sign in here once\.""") to
            { m -> "${m.groupValues[1]}\n\nTidak ada yang bisa dipakai dari impor itu — cookies-nya mungkin kedaluwarsa. Salin yang baru atau masuk di sini sekali." },
        Regex("""Read live cookies for (\d+) account\(s\)\.""") to
            { m -> "Cookies langsung dibaca untuk ${m.groupValues[1]} akun." },
        Regex("""“(.+)” starts over: its messages here are cleared and every member is re-briefed on the next send\. Members, roles and skills stay\. Nothing is deleted inside the accounts' own muse\.ai chats\.""") to
            { m -> "“${m.groupValues[1]}” mulai dari awal: pesannya di sini dibersihkan dan tiap anggota diberi briefing ulang pada kiriman berikutnya. Anggota, peran, dan skill tetap ada. Tidak ada yang dihapus di dalam chat muse.ai akun itu sendiri." },
        Regex("""The group and its whole message history \((\d+) message\(s\)\), shared context and skills are removed from this phone\. The accounts themselves, and the chats inside muse\.ai, are untouched\. This cannot be undone\.""") to
            { m -> "Grup dan seluruh riwayat pesannya (${m.groupValues[1]} pesan), konteks bersama, dan skill dihapus dari HP ini. Akunnya sendiri, dan chat di dalam muse.ai, tidak disentuh. Ini tidak bisa dibatalkan." },
        Regex("""Proxy reachable · (\d+) ms \(HTTP (\d+)\)""") to
            { m -> "Proxy terjangkau · ${m.groupValues[1]} ms (HTTP ${m.groupValues[2]})" },
        Regex("""Proxy unavailable \((.+), took (\d+) ms\)""") to
            { m -> "Proxy tidak tersedia (${m.groupValues[1]}, ${m.groupValues[2]} ms)" },
        Regex(""""(.+)" does not look like a host\. Use only the address, without http://, a port, or a path — for example gate\.example\.com\.""") to
            { m -> "\"${m.groupValues[1]}\" tidak terlihat seperti host. Pakai alamatnya saja, tanpa http://, port, atau path — misalnya gate.example.com." },
        Regex("""Watching: (.+)""") to { m -> "Memantau: ${m.groupValues[1]}" },
        Regex("""A2A Handoff #(\d+)""") to
            { m -> "Serah terima A2A #${m.groupValues[1]}" },
        Regex("""Downloading (.+) via this account's proxy…""") to
            { m -> "Mengunduh ${m.groupValues[1]} lewat proxy akun ini…" },
        Regex("""Downloading (.+)…""") to { m -> "Mengunduh ${m.groupValues[1]}…" },
        Regex("""(?s)Download failed via this account's proxy: (.+)""") to
            { m -> "Unduhan gagal lewat proxy akun ini: ${m.groupValues[1]}" },
        Regex("""Download timed out: (.+)""") to
            { m -> "Unduhan kehabisan waktu: ${m.groupValues[1]}" },
        Regex("""Download incomplete: (.+) \((\d+) of (\d+) bytes\)""") to
            { m -> "Unduhan tidak lengkap: ${m.groupValues[1]} (${m.groupValues[2]} dari ${m.groupValues[3]} byte)" },
        Regex("""Saved (.+) in the Download folder""") to
            { m -> "${m.groupValues[1]} tersimpan di folder Download" },
        Regex("""Saved (.+) in Files › Android/data › Muse Switcher › Download""") to
            { m -> "${m.groupValues[1]} tersimpan di Files › Android/data › Muse Switcher › Download" },
        Regex("""Saved (.+) in the gallery \((.+)\)""") to
            { m -> "${m.groupValues[1]} tersimpan di galeri (${m.groupValues[2]})" },
        Regex("""(?s)Download failed: (.+)""") to
            { m -> "Unduhan gagal: ${m.groupValues[1]}" },
        Regex("""Online · (\d+) account\(s\)""") to
            { m -> "Online · ${m.groupValues[1]} akun" },
        Regex("""(\d+) of (\d+) accounts have auto-approve on""") to
            { m -> "${m.groupValues[1]} dari ${m.groupValues[2]} akun auto-approve-nya menyala" },
        Regex("""Last opened (.+)""") to
            { m -> "Terakhir dibuka ${m.groupValues[1]}" },
        Regex("""Online · (\d+) accounts""") to
            { m -> "Online · ${m.groupValues[1]} akun" },
        Regex("""All \((\d+)\)""") to { m -> "Semua (${m.groupValues[1]})" },
        Regex("""Active \((\d+)\)""") to { m -> "Aktif (${m.groupValues[1]})" },
        Regex("""All cards \((\d+)\)""") to { m -> "SEMUA KARTU (${m.groupValues[1]})" },
        Regex("""Update v(.+) available — see the Accounts tab\.""") to
            { m -> "Pembaruan v${m.groupValues[1]} tersedia — lihat tab Akun." },
        Regex("""(\d+) account\(s\) added, (\d+) updated, (\d+) duplicate\(s\) skipped, (\d+) group\(s\) added\. (\d+) cookies accepted, (\d+) already expired, (\d+) rejected by WebView\.""") to
            { m -> "${m.groupValues[1]} akun ditambahkan, ${m.groupValues[2]} diperbarui, ${m.groupValues[3]} duplikat dilewati, ${m.groupValues[4]} grup ditambahkan. ${m.groupValues[5]} cookies diterima, ${m.groupValues[6]} sudah kedaluwarsa, ${m.groupValues[7]} ditolak WebView." },
        Regex("""Muse Switcher v(.+) · Android""") to
            { m -> "Muse Switcher v${m.groupValues[1]} · Android" },
        Regex("""✓ AUTO-APPROVE · (Filtered|Full)""") to
            { m -> "✓ AUTO-APPROVE · ${mode(m)}" },
        Regex("""🛡 Auto-approve (Filtered|Full) — (.+)""") to
            { m -> "🛡 Auto-approve ${mode(m)} — ${m.groupValues[2]}" }
    )

    private val id: Map<String, String> = mapOf(
        "Search messages" to "Cari pesan",
        "Search" to "Cari",
        "Compare view" to "Tampilan banding",
        "Compare view — replies side by side" to "Tampilan banding — balasan berdampingan",
        "Swipe sideways to see every reply. Tap Adopt to make one the shared baseline for the next round." to "Geser menyamping untuk melihat semua balasan. Ketuk Adopsi untuk menjadikannya baseline bersama ronde berikutnya.",
        "No member replies yet. Send a question and replies will appear side by side here." to "Belum ada balasan anggota. Kirim pertanyaan dan balasan akan tampil berdampingan di sini.",
        "No replies match the search. Clear the search to see replies side by side." to "Tidak ada balasan yang cocok dengan pencarian. Hapus pencarian untuk melihat balasan berdampingan.",
        "Waiting for member replies…" to "Menunggu balasan anggota…",
        "Adopted" to "Teradopsi",
        "List view" to "Tampilan daftar",
        "Export as Markdown" to "Ekspor sebagai Markdown",
        "Adopt" to "Adopsi",
        "Adopted as next-round baseline." to "Diadopsi sebagai baseline ronde berikutnya.",
        "Share this proxy with another account?" to "Bagikan proxy ini dengan akun lain?",
        "Share anyway" to "Tetap bagikan",
        "No app found to share with." to "Tidak ada aplikasi untuk berbagi.",
        "Commander" to "Komandan",
        "Stopped" to "Dihentikan",
        "Quote" to "Kutip",
        "Photo" to "Foto",
        "Share" to "Bagikan",
        "1 round" to "1 ronde",
        "2 rounds" to "2 ronde",
        "3 rounds" to "3 ronde",
        "Quota multiplies." to "Kuota berlipat.",
        "Share latest round as PNG" to "Bagikan ronde terakhir sebagai PNG",
        "Share all as long PNG" to "Bagikan semua sebagai PNG panjang",
        "Apply scenario template" to "Terapkan template skenario",
        "Commander dispatch" to "Pembagian tugas komandan",
        "Commander task" to "Tugas dari komandan",
        "Commander synthesis" to "Kesimpulan komandan",
        "Diagram" to "Diagram",
        "Usage, last 24 hours" to "Penggunaan 24 jam terakhir",
        "Scheduled tasks" to "Tugas terjadwal",
        "None detected yet. Open an account — tasks the page itself loads are listed here, per account." to "Belum terdeteksi. Buka akun — tugas yang dimuat halaman itu sendiri akan terdaftar di sini, per akun.",
        "No photo picker available." to "Pemilih foto tidak tersedia.",
        "Share failed." to "Gagal membagikan.",
        "No messages yet." to "Belum ada pesan.",
        "Parallel: everyone answers the same prompt. Review: draft, cross-review, final synthesis. A2A relay: members can hand off to each other by @mention. Commander: first member assigns sub-tasks, others execute in parallel, commander synthesizes." to "Paralel: semua menjawab prompt yang sama. Review: draf, saling review, sintesis final. A2A relay: anggota bisa oper ke anggota lain lewat @mention. Komandan: anggota pertama membagi sub-tugas, yang lain eksekusi paralel, komandan menyusun kesimpulan.",
        // ---- General ----
        "Cancel" to "Batal",
        "Save" to "Simpan",
        "Delete" to "Hapus",
        "Remove" to "Hapus",
        "Clear" to "Bersihkan",
        "Close" to "Tutup",
        "‹ Back" to "‹ Kembali",
        "Open" to "Buka",
        "Later" to "Nanti",
        "Update" to "Perbarui",
        "Check" to "Cek",
        "Checking…" to "Mengecek…",
        "Downloading…" to "Mengunduh…",
        "Send" to "Kirim",
        "Retry" to "Coba lagi",
        "Edit" to "Ubah",
        "Import" to "Impor",
        "Export all" to "Ekspor semua",
        "Stop" to "Berhenti",
        "Settings" to "Pengaturan",
        "Manage" to "Kelola",
        "Accounts" to "Akun",
        "Group Chats" to "Chat Grup",
        "Group chats" to "Chat grup",
        "Group" to "Grup",
        "Backup" to "Cadangan",
        "Updates" to "Pembaruan",
        "Language" to "Bahasa",
        "App language. Applies immediately, no restart needed." to
            "Bahasa aplikasi. Langsung berlaku, tanpa perlu restart.",
        "Language set to Bahasa Indonesia" to "Bahasa diatur ke Bahasa Indonesia",
        "Sign in" to "Masuk",
        "Quota" to "Kuota",
        "Version" to "Versi",
        "Name" to "Nama",
        "Message" to "Pesan",
        "Skill" to "Skill",
        "Proxy" to "Proxy",
        "Filtered" to "Terfilter",
        "Full" to "Penuh",
        "Parallel" to "Paralel",

        // ---- Blocking screen (old WebView) ----
        "WebView update needed" to "Pembaruan WebView diperlukan",
        "Muse Switcher keeps every account in its own isolated browser profile, which needs the Multi-Profile API in a current Android System WebView. This device's WebView does not support it, and the app will not fall back to swapping cookies — that is exactly how logins get mixed up." to
            "Muse Switcher menyimpan tiap akun di profil browser terisolasi sendiri, yang butuh Multi-Profile API di Android System WebView terkini. WebView perangkat ini tidak mendukungnya, dan aplikasi tidak akan beralih ke tukar-menukar cookies — justru begitu login tercampur.",
        "Current WebView package" to "Paket WebView saat ini",
        "Update Android System WebView" to "Perbarui Android System WebView",
        "On some phones WebView comes from Chrome instead — update Chrome if the store says WebView is already current. Emulators need a recent Google APIs / Play system image; old images ship an old WebView. On HarmonyOS / Droitong-style environments the system WebView may not be updatable — use a device with Android System WebView 119+. Then reopen Muse Switcher." to
            "Di beberapa HP, WebView berasal dari Chrome — perbarui Chrome kalau store bilang WebView sudah terkini. Emulator butuh system image Google APIs / Play terbaru; image lama membawa WebView lama. Di lingkungan HarmonyOS / Droitong, WebView sistem mungkin tidak bisa diperbarui — pakai perangkat dengan Android System WebView 119+. Lalu buka lagi Muse Switcher.",
        "No store or browser found on this device." to
            "Store atau browser tidak ditemukan di perangkat ini.",
        "unknown" to "tidak diketahui",

        // ---- Dashboard ----
        "Your groups, with @mentions, roles, review and A2A relay." to
            "Grup kamu, dengan @mention, peran, review, dan relay A2A.",
        "No accounts yet" to "Belum ada akun",
        "No accounts yet." to "Belum ada akun.",
        "Add your first Muse account and switch between accounts without logging in again. Each one keeps its own isolated session, with the real desktop muse.ai." to
            "Tambahkan akun Muse pertamamu dan berpindah antar akun tanpa login lagi. Tiap akun menyimpan sesinya sendiri yang terisolasi, dengan muse.ai desktop asli.",
        "+ Add account" to "+ Tambah akun",
        "Import a backup instead" to "Impor cadangan saja",
        "1 account" to "1 akun",
        "↻ Quota" to "↻ Kuota",
        "↻ Refreshing…" to "↻ Menyegarkan…",
        "Most quota left" to "Sisa kuota terbanyak",
        "Open an account and its quota will show up here." to
            "Buka akun dan kuotanya akan tampil di sini.",
        "Search accounts by name or email" to "Cari akun berdasarkan nama atau email",
        "Logged in" to "Sudah masuk",
        "Not logged in" to "Belum masuk",
        "Checking quota…" to "Mengecek kuota…",
        "Open to check quota" to "Buka untuk cek kuota",
        "Refreshing…" to "Menyegarkan…",
        "That account's page was reclaimed by Android. Reopening it…" to
            "Halaman akun itu diambil kembali oleh Android. Membukanya lagi…",
        "Group round running" to "Ronde grup sedang berjalan",
        "A group chat round is running through a different proxy route. Android applies one proxy to the whole app at a time, so this account cannot open until the round finishes (or you cancel it) — opening it now would send it through the wrong proxy." to
            "Ronde chat grup sedang berjalan lewat rute proxy lain. Android menerapkan satu proxy untuk seluruh aplikasi sekaligus, jadi akun ini tidak bisa dibuka sampai rondenya selesai (atau kamu batalkan) — membukanya sekarang akan mengirimnya lewat proxy yang salah.",

        // ---- Auto-approve (dashboard card + background mode) ----
        "Off by default, per account (Manage accounts): Filtered clicks one-time “Allow” buttons but keeps payment, sending email/messages to people, delete-purpose, password/security and “Always allow” cards manual — publish/post/upload/schedule content is allowed. Full clicks every standard one-time “Allow”/“Approve” card whatever the task, payment/delete/password included; only “Always allow” is never clicked. While the app is in front, up to 4 auto-approve accounts are watched in hidden pages (rotating every 60 seconds when more are on), so you do not need to open each chat. The setting is local to this phone and is not included in cookie backups." to
            "Mati secara default, per akun (Kelola akun): Terfilter mengklik tombol “Allow” sekali pakai tapi kartu pembayaran, kirim email/pesan ke orang, yang bertujuan menghapus, password/keamanan, dan “Always allow” tetap manual — publish/post/upload/jadwalkan konten diizinkan. Penuh mengklik setiap kartu “Allow”/“Approve” sekali pakai standar apa pun tugasnya, termasuk pembayaran/hapus/password; hanya “Always allow” yang tidak pernah diklik. Saat aplikasi di depan, hingga 4 akun auto-approve dipantau di halaman tersembunyi (bergantian tiap 60 detik kalau lebih banyak yang aktif), jadi kamu tidak perlu membuka tiap chat. Pengaturan ini lokal di HP ini dan tidak ikut cadangan cookies.",
        "🌙 Background mode ON — approvals keep working with the app closed" to
            "🌙 Mode latar belakang AKTIF — persetujuan tetap jalan walau aplikasi ditutup",
        "🌙 Background mode OFF" to "🌙 Mode latar belakang MATI",
        "Turn off background mode" to "Matikan mode latar belakang",
        "Turn on background mode" to "Nyalakan mode latar belakang",
        "No account has auto-approve on yet — turn it on per account in Manage first." to
            "Belum ada akun dengan auto-approve aktif — nyalakan dulu per akun di Kelola.",
        "No auto-approvals logged yet." to "Belum ada auto-approve yang tercatat.",
        "Background auto-approve off." to "Auto-approve latar belakang mati.",
        "Background auto-approve on. A persistent notification shows it is running." to
            "Auto-approve latar belakang aktif. Notifikasi permanen menunjukkan ia berjalan.",
        "Turn on auto-approve for at least one account first (Manage accounts)." to
            "Nyalakan auto-approve untuk minimal satu akun dulu (Kelola akun).",
        "Allow unrestricted battery?" to "Izinkan baterai tanpa batas?",
        "Android may stop background auto-approve to save battery. Allow Muse Switcher to ignore battery optimisation so approvals keep working while you are away?" to
            "Android bisa menghentikan auto-approve latar belakang demi hemat baterai. Izinkan Muse Switcher mengabaikan optimasi baterai agar persetujuan tetap jalan saat kamu pergi?",
        "Open setting" to "Buka pengaturan",
        "Could not open the battery setting on this phone." to
            "Pengaturan baterai tidak bisa dibuka di HP ini.",
        "No account page is open yet. Open an account once and its quota fills in." to
            "Belum ada halaman akun yang terbuka. Buka akun sekali dan kuotanya akan terisi.",
        "Watching for approvals" to "Memantau persetujuan",
        "Muse Switcher — auto-approve active" to "Muse Switcher — auto-approve aktif",
        "Keeps auto-approve running in the background" to
            "Menjaga auto-approve tetap berjalan di latar belakang",

        // ---- Backup (dashboard card + dialog + files) ----
        "Export / Import backup" to "Ekspor / Impor cadangan",
        "Plain cookies backup (JSON)" to "Cadangan cookies biasa (JSON)",
        "The backup file is unprotected — treat it like a password. It uses the same format as the Mac app, so you can move accounts between devices. Proxy settings and passwords are not included." to
            "File cadangan tidak terlindungi — perlakukan seperti password. Formatnya sama dengan aplikasi Mac, jadi kamu bisa memindahkan akun antar perangkat. Pengaturan proxy dan password tidak ikut.",
        "The same format as the Mac and iOS apps. Treat the file like a password: whoever holds it is logged in. Proxy settings and passwords are not included." to
            "Format yang sama dengan aplikasi Mac dan iOS. Perlakukan file seperti password: siapa pun yang memegangnya sudah login. Pengaturan proxy dan password tidak ikut.",
        "Import file…" to "Impor file…",
        "No accounts to export yet." to "Belum ada akun untuk diekspor.",
        "WebView gave no live cookies; exporting the saved mirror." to
            "WebView tidak memberi cookies langsung; mengekspor salinan tersimpan.",
        "No file picker on this device." to "Pemilih file tidak ada di perangkat ini.",
        "Not a backup file" to "Bukan file cadangan",
        "That JSON has no accounts list. A Muse Switcher plain backup, or one account's cookies, works here. The encrypted .musebackup file does not." to
            "JSON itu tidak punya daftar akun. Cadangan biasa Muse Switcher, atau cookies satu akun, bisa dipakai di sini. File .musebackup terenkripsi tidak bisa.",
        "Backup imported" to "Cadangan diimpor",
        "That file did not contain cookies in JSON, Netscape, or raw header form." to
            "File itu tidak berisi cookies dalam bentuk JSON, Netscape, atau header mentah.",
        "Account name" to "Nama akun",
        "Name this account" to "Beri nama akun ini",
        "That name is empty or already used." to "Nama itu kosong atau sudah dipakai.",
        "That file could not be read." to "File itu tidak bisa dibaca.",
        "Backup saved. Keep it like a password, delete copies you do not need." to
            "Cadangan tersimpan. Simpan seperti password, hapus salinan yang tidak kamu butuhkan.",
        "The backup could not be written." to "Cadangan tidak bisa ditulis.",

        // ---- Update check ----
        "Check for updates" to "Cek pembaruan",
        "Couldn't check for updates. Check your connection and try again." to
            "Tidak bisa mengecek pembaruan. Periksa koneksimu dan coba lagi.",
        "A check is already in progress — try again in a moment." to
            "Pengecekan sedang berjalan — coba lagi sebentar.",
        "Allow installing updates?" to "Izinkan memasang pembaruan?",
        "Android asks once per app before it may install an update. On the next screen, allow Muse Switcher to install unknown apps, then come back — the update continues from here. Your accounts are not touched." to
            "Android bertanya sekali per aplikasi sebelum boleh memasang pembaruan. Di layar berikutnya, izinkan Muse Switcher memasang aplikasi tidak dikenal, lalu kembali — pembaruan dilanjutkan dari sini. Akun kamu tidak disentuh.",
        "Could not open that setting — opening the release page instead." to
            "Pengaturan itu tidak bisa dibuka — membuka halaman rilis saja.",
        "Update download could not start — opening the release page." to
            "Unduhan pembaruan tidak bisa dimulai — membuka halaman rilis.",
        "Update download failed — opening the release page." to
            "Unduhan pembaruan gagal — membuka halaman rilis.",
        "Downloaded update could not be opened — opening the release page." to
            "Pembaruan yang diunduh tidak bisa dibuka — membuka halaman rilis.",
        "Could not open the installer — opening the release page." to
            "Pemasang tidak bisa dibuka — membuka halaman rilis.",
        "Install permission not granted yet. Tap Update again when ready." to
            "Izin memasang belum diberikan. Ketuk Perbarui lagi saat siap.",

        // ---- Add account ----
        "Add account" to "Tambah akun",
        "Switch account" to "Ganti akun",
        "Account name (e.g. Main, Work 2)" to "Nama akun (mis. Utama, Kerja 2)",
        "Email (optional, only a label)" to "Email (opsional, hanya label)",
        "Proxy (optional) protocol://user:pass@host:port" to
            "Proxy (opsional) protocol://user:pass@host:port",
        "Paste cookies…" to "Tempel cookies…",
        "Optional dedicated proxy for this account only. Leave empty for your normal connection. Never use a free proxy for a logged-in account." to
            "Proxy khusus opsional untuk akun ini saja. Kosongkan untuk koneksi biasamu. Jangan pernah pakai proxy gratis untuk akun yang sudah login.",
        "How do I get a proxy?" to "Bagaimana cara dapat proxy?",
        "Sign in here" to "Masuk di sini",
        "After creating the account, muse.ai opens in its own isolated view. Sign in once — your session is saved automatically." to
            "Setelah akun dibuat, muse.ai terbuka di tampilan terisolasinya sendiri. Masuk sekali — sesimu tersimpan otomatis.",
        "Create and sign in" to "Buat dan masuk",
        "Or import cookies" to "Atau impor cookies",
        "JSON array, Netscape cookies.txt, or a raw name=value; header. Cookies are your login — never send them to anyone." to
            "Array JSON, Netscape cookies.txt, atau header mentah name=value;. Cookies adalah loginmu — jangan pernah kirim ke siapa pun.",
        "Import cookies" to "Impor cookies",
        "Choose a file…" to "Pilih file…",
        "How do I get cookies?" to "Bagaimana cara dapat cookies?",
        "A file can be a Muse Switcher plain backup (all accounts, duplicates skipped) or one account's cookies." to
            "File bisa berupa cadangan biasa Muse Switcher (semua akun, duplikat dilewati) atau cookies satu akun.",
        "Proxy address not recognised" to "Alamat proxy tidak dikenali",
        "Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — or clear the field to use your normal connection. The proxy tutorial shows examples." to
            "Pakai protocol://user:pass@host:port (protokolnya http atau socks5) atau host:port:user:pass — atau kosongkan kolomnya untuk memakai koneksi biasamu. Tutorial proxy menunjukkan contohnya.",
        "Use protocol://user:pass@host:port (protocol is http or socks5) or host:port:user:pass — the tutorial shows examples." to
            "Pakai protocol://user:pass@host:port (protokolnya http atau socks5) atau host:port:user:pass — tutorial menunjukkan contohnya.",
        "Give the account a name first." to "Beri nama akunnya dulu.",
        "An account with that name already exists." to "Akun dengan nama itu sudah ada.",
        "No cookies found" to "Cookies tidak ditemukan",
        "That text did not contain cookies in JSON, Netscape, or raw header form. The tutorial shows exactly what to copy." to
            "Teks itu tidak berisi cookies dalam bentuk JSON, Netscape, atau header mentah. Tutorial menunjukkan persis apa yang harus disalin.",
        "Account added" to "Akun ditambahkan",

        // ---- Manage accounts ----
        "Manage accounts" to "Kelola akun",
        "Rename, set a dedicated proxy, move accounts up or down, or tick several and delete them together. Deleting wipes that account's isolated profile on this phone; the Muse account itself is untouched." to
            "Ganti nama, atur proxy khusus, pindahkan akun ke atas atau bawah, atau centang beberapa dan hapus bersama. Menghapus membersihkan profil terisolasi akun itu di HP ini; akun Muse-nya sendiri tidak disentuh.",
        "Select none" to "Batalkan pilihan",
        "Select all" to "Pilih semua",
        "Tick at least one account first." to "Centang minimal satu akun dulu.",
        "Turn on auto-approve…" to "Nyalakan auto-approve…",
        "Rename" to "Ganti nama",
        "Its saved session on this phone is wiped. The Muse account itself stays." to
            "Sesi tersimpannya di HP ini dihapus. Akun Muse-nya sendiri tetap ada.",
        "Filtered — danger cards stay manual" to "Terfilter — kartu berbahaya tetap manual",
        "Full — allow everything" to "Penuh — izinkan semuanya",
        "Turn off" to "Matikan",
        "Filtered: one-time tool “Allow” buttons for this account are clicked automatically, including publish/post/upload/schedule content. Payment/purchase, sending email or messages to people, cards whose main purpose is deleting, password/credential/security changes, “Always allow”, and anything ambiguous stay manual.\n\nFull: EVERY standard one-time “Allow”/“Approve” card is clicked automatically, whatever the task — including payment, deleting and password cards. Only “Always allow” (permanent permission) is never clicked. Full is dangerous: only choose it for an account where that is really what you want. Detection is text-based and cannot be perfect in either mode." to
            "Terfilter: tombol “Allow” alat sekali pakai untuk akun ini diklik otomatis, termasuk publish/post/upload/jadwalkan konten. Pembayaran/pembelian, kirim email atau pesan ke orang, kartu yang tujuan utamanya menghapus, perubahan password/kredensial/keamanan, “Always allow”, dan apa pun yang ambigu tetap manual.\n\nPenuh: SETIAP kartu “Allow”/“Approve” sekali pakai standar diklik otomatis, apa pun tugasnya — termasuk kartu pembayaran, hapus, dan password. Hanya “Always allow” (izin permanen) yang tidak pernah diklik. Penuh itu berbahaya: pilih hanya untuk akun yang memang benar-benar kamu inginkan begitu. Deteksinya berbasis teks dan tidak bisa sempurna di mode mana pun.",
        "Rename account" to "Ganti nama akun",
        "Email (optional)" to "Email (opsional)",
        "Deleted. Profile data finishes clearing at next app start." to
            "Dihapus. Data profil selesai dibersihkan saat aplikasi dibuka berikutnya.",

        // ---- Proxy screen ----
        "Only this account uses this proxy — sign-in, chats, quota, downloads and group chats included. If the proxy is down, this account will not load instead of silently using your real IP." to
            "Hanya akun ini yang memakai proxy ini — termasuk masuk, chat, kuota, unduhan, dan chat grup. Kalau proxynya mati, akun ini tidak akan dimuat, bukan diam-diam memakai IP aslimu.",
        "Honest Android limit: Android applies one proxy to the whole app at a time, not per account profile. This app switches it to the account in use before that account loads or sends, reloads a page that was loaded under another route, and runs group turns with different proxies one at a time so no account ever sends through another's proxy. On iPhone and desktop each account truly has its own." to
            "Limit Android yang jujur: Android menerapkan satu proxy untuk seluruh aplikasi sekaligus, bukan per profil akun. Aplikasi ini menggantinya ke akun yang sedang dipakai sebelum akun itu dimuat atau mengirim, memuat ulang halaman yang dimuat lewat rute lain, dan menjalankan giliran grup dengan proxy berbeda satu per satu agar tidak ada akun yang mengirim lewat proxy akun lain. Di iPhone dan desktop tiap akun benar-benar punya sendiri.",
        "Use a dedicated proxy for this account" to "Pakai proxy khusus untuk akun ini",
        "Android note: HTTP and SOCKS5 proxies with a username/password are bridged through a local loopback relay inside the app, so both work per account. The proxy applies to the account in use and switches when you switch accounts." to
            "Catatan Android: proxy HTTP dan SOCKS5 dengan username/password dijembatani lewat relay loopback lokal di dalam aplikasi, jadi keduanya bisa per akun. Proxy berlaku untuk akun yang sedang dipakai dan berganti saat kamu pindah akun.",
        "Username (optional)" to "Username (opsional)",
        "Password (saved — leave blank to keep)" to
            "Password (tersimpan — kosongkan untuk mempertahankan)",
        "Password (optional)" to "Password (opsional)",
        "Leave username and password empty if your provider whitelists your IP. The password is stored encrypted with a key in this phone's keystore — never in the cookie backup." to
            "Kosongkan username dan password kalau provider me-whitelist IP kamu. Password disimpan terenkripsi dengan kunci di keystore HP ini — tidak pernah di cadangan cookies.",
        "Paste protocol://user:pass@host:port" to "Tempel protocol://user:pass@host:port",
        "Fill the fields from this" to "Isi kolom dari teks ini",
        "Filled in. Test the connection, then Save." to
            "Terisi. Tes koneksinya, lalu Simpan.",
        "Testing…" to "Menguji…",
        "Check the proxy" to "Periksa proxy",
        "The port must be a number between 1 and 65535, like 8080 or 1080." to
            "Port harus angka antara 1 dan 65535, seperti 8080 atau 1080.",
        "Enter the proxy host — the address your provider gave you, like gate.example.com or 203.0.113.10." to
            "Masukkan host proxy — alamat yang diberikan provider, seperti gate.example.com atau 203.0.113.10.",
        "The username cannot contain spaces. Copy it exactly as your provider gave it." to
            "Username tidak boleh mengandung spasi. Salin persis seperti yang diberikan provider.",
        "You typed a password but no username. Fill in both, or clear both if your provider whitelists your IP." to
            "Kamu mengisi password tapi tanpa username. Isi keduanya, atau kosongkan keduanya kalau provider me-whitelist IP kamu.",
        "You typed a username but no password. Fill in both, or clear both if your provider whitelists your IP." to
            "Kamu mengisi username tapi tanpa password. Isi keduanya, atau kosongkan keduanya kalau provider me-whitelist IP kamu.",
        "Test connection" to "Tes koneksi",
        "\nNote: this test can pass while the account page still fails — Android's WebView cannot send a SOCKS5 password. Use the provider's HTTP endpoint instead." to
            "\nCatatan: tes ini bisa lolos sementara halaman akun tetap gagal — WebView Android tidak bisa mengirim password SOCKS5. Pakai endpoint HTTP provider saja.",
        "\nWarning: this device's WebView does not support proxy override, so the account page cannot use any proxy here." to
            "\nPeringatan: WebView perangkat ini tidak mendukung proxy override, jadi halaman akun tidak bisa memakai proxy apa pun di sini.",
        "Wait for the group round to finish (or cancel it) before changing a proxy — Android's proxy is app-wide while it runs." to
            "Tunggu ronde grup selesai (atau batalkan) sebelum mengubah proxy — proxy Android berlaku untuk seluruh aplikasi saat ronde berjalan.",
        "Wait for the group round to finish (or cancel it) before changing a proxy." to
            "Tunggu ronde grup selesai (atau batalkan) sebelum mengubah proxy.",
        "Could not save" to "Tidak bisa menyimpan",
        "The password could not be encrypted with this phone's keystore, so nothing was changed." to
            "Password tidak bisa dienkripsi dengan keystore HP ini, jadi tidak ada yang diubah.",
        "Proxy saved. The account reloads under it next time it opens." to
            "Proxy tersimpan. Akun dimuat ulang di bawahnya saat berikutnya dibuka.",
        "Proxy saved but off. The account uses your normal connection." to
            "Proxy tersimpan tapi mati. Akun memakai koneksi biasamu.",
        "Proxy removed. The account uses your normal connection." to
            "Proxy dihapus. Akun memakai koneksi biasamu.",
        "Proxy removed." to "Proxy dihapus.",
        "Remove proxy from this account" to "Hapus proxy dari akun ini",
        "Remove this account's proxy?" to "Hapus proxy akun ini?",
        "The saved password is deleted too, and the account goes back to your normal connection." to
            "Password tersimpan juga dihapus, dan akun kembali ke koneksi biasamu.",
        "Saving reloads this account's page next time you open it, so the new route applies to everything. The login itself is kept." to
            "Menyimpan akan memuat ulang halaman akun ini saat berikutnya kamu buka, jadi rute baru berlaku untuk semuanya. Loginnya sendiri tetap dipertahankan.",

        // ---- Cookie tutorial ----
        "How to get cookies" to "Cara mendapatkan cookies",
        "Cookies are what keep you logged in. Copy them from a place where the account already works, paste them here once, and this phone is logged in too. Signing in directly in the app also works and needs none of this." to
            "Cookies adalah yang membuatmu tetap login. Salin dari tempat akun itu sudah jalan, tempel di sini sekali, dan HP ini ikut login. Masuk langsung di aplikasi juga bisa dan tidak butuh semua ini.",
        "Easiest: from Muse Switcher on your Mac" to
            "Paling gampang: dari Muse Switcher di Mac kamu",
        "Open Muse Switcher on your Mac. Click the account you want, so it opens and its card expands. Check that it is logged in — you can see its chats." to
            "Buka Muse Switcher di Mac kamu. Klik akun yang kamu mau, sampai terbuka dan kartunya melebar. Pastikan sudah login — chatnya terlihat.",
        "On that account's card, click the small cookie icon in the bottom row. When you hover over it, it says “Copy Cookie (Netscape)”. The cookies are now copied — you will not see them yet." to
            "Di kartu akun itu, klik ikon cookie kecil di baris bawah. Saat kursor di atasnya, tulisannya “Copy Cookie (Netscape)”. Cookies sekarang tersalin — kamu belum akan melihatnya.",
        "Get the copy to your phone in a way only you control: paste it into a text file and move that file to your own phone (USB, or your own private storage), then open it and copy everything. Do not send cookies through chats or websites." to
            "Pindahkan salinannya ke HP kamu dengan cara yang hanya kamu kendalikan: tempel ke file teks dan pindahkan file itu ke HP kamu sendiri (USB, atau penyimpanan pribadimu), lalu buka dan salin semuanya. Jangan kirim cookies lewat chat atau website.",
        "Back here: type a name for the account, tap the “Paste cookies” box, and paste. Long lines of gibberish are normal. Do not edit or shorten them." to
            "Kembali ke sini: ketik nama untuk akunnya, ketuk kotak “Tempel cookies”, dan tempel. Baris panjang yang terlihat acak itu normal. Jangan diubah atau dipendekkan.",
        "Tap “Import cookies”. The account is added and opened." to
            "Ketuk “Impor cookies”. Akun ditambahkan dan dibuka.",
        "The cookie icon only shows on the account that is currently open, so always click the right account first." to
            "Ikon cookie hanya tampil di akun yang sedang terbuka, jadi selalu klik akun yang benar dulu.",
        "All accounts at once: the backup file" to
            "Semua akun sekaligus: file cadangan",
        "In Muse Switcher on your Mac, click the cloud icon at the top (“Encrypted backup & WebDAV sync”)." to
            "Di Muse Switcher di Mac kamu, klik ikon awan di atas (“Encrypted backup & WebDAV sync”).",
        "Find “Plain cookies backup (JSON)” and click “Export all cookies”. Save the file." to
            "Cari “Plain cookies backup (JSON)” dan klik “Export all cookies”. Simpan filenya.",
        "Move that file to your own phone." to "Pindahkan file itu ke HP kamu sendiri.",
        "Back here, tap “Choose a file…” and pick it. Every account in the file is added, and accounts you already have are skipped." to
            "Kembali ke sini, ketuk “Pilih file…” dan pilih filenya. Setiap akun di file ditambahkan, dan akun yang sudah kamu punya dilewati.",
        "Do not paste a backup file into the text box — always use “Choose a file…”. The encrypted .musebackup file does not work in this app; you need the plain JSON one, so treat the file like a password and delete it when you are done." to
            "Jangan tempel file cadangan ke kotak teks — selalu pakai “Pilih file…”. File .musebackup terenkripsi tidak jalan di aplikasi ini; kamu butuh yang JSON biasa, jadi perlakukan file seperti password dan hapus setelah selesai.",
        "From a desktop browser" to "Dari browser desktop",
        "On your computer, open muse.ai in your browser and log in. Check that your chats load. Make sure it is the account you want." to
            "Di komputermu, buka muse.ai di browser dan login. Pastikan chatmu termuat. Pastikan itu akun yang kamu mau.",
        "Install a cookie exporter extension, for example Cookie Editor. Only get it from your browser's official extension store." to
            "Pasang ekstensi pengekspor cookie, misalnya Cookie Editor. Ambil hanya dari store ekstensi resmi browsermu.",
        "Keep the muse.ai tab open and in front, then open the extension. Export or copy ALL cookies for this site, as JSON." to
            "Biarkan tab muse.ai terbuka dan di depan, lalu buka ekstensinya. Ekspor atau salin SEMUA cookies untuk situs ini, sebagai JSON.",
        "Move the text or file to your own phone, then paste it into the “Paste cookies” box here — or, if it is a .json file, use “Choose a file…”." to
            "Pindahkan teks atau filenya ke HP kamu sendiri, lalu tempel ke kotak “Tempel cookies” di sini — atau, kalau file .json, pakai “Pilih file…”.",
        "Type a name and tap “Import cookies”." to "Ketik nama dan ketuk “Impor cookies”.",
        "Export while you are on muse.ai, not on another site. One browser profile holds one Muse account, so repeat this per account." to
            "Ekspor saat kamu di muse.ai, bukan di situs lain. Satu profil browser memegang satu akun Muse, jadi ulangi per akun.",
        "What the paste box accepts" to "Yang diterima kotak tempel",
        "A JSON array — text that starts with [ — like a browser extension export." to
            "Array JSON — teks yang diawali [ — seperti ekspor ekstensi browser.",
        "Netscape cookies.txt — lines separated by tabs. This is what the Mac app's cookie icon copies." to
            "Netscape cookies.txt — baris dipisah tab. Ini yang disalin ikon cookie aplikasi Mac.",
        "A raw cookie header, like name=value; name2=value2. This works, but it leaves out details, so JSON or Netscape is better." to
            "Header cookie mentah, seperti name=value; name2=value2. Ini jalan, tapi detailnya hilang, jadi JSON atau Netscape lebih baik.",
        "If it still asks you to log in" to "Kalau tetap diminta login",
        "The cookies were expired or cut off in the middle — copy fresh ones, or just sign in once in this app." to
            "Cookies-nya kedaluwarsa atau terpotong di tengah — salin yang baru, atau masuk saja sekali di aplikasi ini.",
        "The cookies came from a different account or browser profile. On the Mac, click the right account before the cookie icon." to
            "Cookies-nya berasal dari akun atau profil browser lain. Di Mac, klik akun yang benar sebelum ikon cookie.",
        "The import report tells you how many cookies were accepted, expired, or rejected — if the login cookie expired, fresh cookies are the only fix." to
            "Laporan impor memberi tahu berapa cookies diterima, kedaluwarsa, atau ditolak — kalau cookie login kedaluwarsa, cookies baru satu-satunya perbaikan.",
        "Important: cookies are your login. Anyone who has them can enter your account without a password, so never send them to anyone and never paste them into a website or chat." to
            "Penting: cookies adalah loginmu. Siapa pun yang memilikinya bisa masuk akunmu tanpa password, jadi jangan pernah kirim ke siapa pun dan jangan tempel ke website atau chat.",

        // ---- Proxy tutorial ----
        "How to get a proxy" to "Cara mendapatkan proxy",
        "A dedicated proxy is a go-between server for one account: that account's traffic leaves through the proxy's address (its IP) instead of your phone's, like the account is sitting in another city or country. Give each account its own proxy and they no longer share one IP. Accounts without a proxy keep using your normal connection." to
            "Proxy khusus adalah server perantara untuk satu akun: trafik akun itu keluar lewat alamat proxy (IP-nya), bukan IP HP kamu, seperti akun itu berada di kota atau negara lain. Beri tiap akun proxynya sendiri dan mereka tidak lagi berbagi satu IP. Akun tanpa proxy tetap memakai koneksi biasamu.",
        "Never use a free proxy for a logged-in account. Whoever runs it can see which sites the account connects to and when, a dishonest one can tamper with unencrypted traffic or harvest sessions, and free IPs are shared by thousands of strangers so they are usually already flagged, slow, or banned." to
            "Jangan pernah pakai proxy gratis untuk akun yang sudah login. Siapa pun yang menjalankannya bisa melihat situs apa yang dihubungi akun itu dan kapan, yang tidak jujur bisa mengutak-atik trafik tak terenkripsi atau memanen sesi, dan IP gratis dipakai bersama ribuan orang asing jadi biasanya sudah kena flag, lambat, atau banned.",
        "Buying one (residential is the usual choice)" to
            "Membeli satu (residential pilihan biasanya)",
        "Pick a proxy provider and a plan. For Muse accounts most people buy residential proxies — addresses that look like normal home internet — ideally static (the same IP every day) rather than rotating, so the account's location does not jump around." to
            "Pilih provider proxy dan paketnya. Untuk akun Muse kebanyakan orang membeli proxy residential — alamat yang terlihat seperti internet rumah biasa — idealnya static (IP sama tiap hari) daripada rotating, agar lokasi akun tidak berpindah-pindah.",
        "Choose the country or city you want the account to appear from, and how many proxies you need — one per account you want to separate." to
            "Pilih negara atau kota asal akun itu ingin terlihat, dan berapa proxy yang kamu butuhkan — satu per akun yang ingin kamu pisahkan.",
        "The provider gives you a host, a port, and usually a username and password, often as one line:" to
            "Provider memberimu host, port, dan biasanya username dan password, sering dalam satu baris:",
        "On Android, HTTP and SOCKS5 proxies with a username/password both work: the app bridges them through a local loopback relay, per account." to
            "Di Android, proxy HTTP dan SOCKS5 dengan username/password keduanya bisa: aplikasi menjembataninya lewat relay loopback lokal, per akun.",
        "Some providers authenticate by IP whitelist instead of a password: you register your own IP with them and leave username and password empty here. That breaks when your IP changes (mobile data changes it often), so username + password over HTTP is easier on a phone." to
            "Beberapa provider mengautentikasi lewat whitelist IP, bukan password: kamu mendaftarkan IP kamu ke mereka dan mengosongkan username dan password di sini. Itu rusak saat IP kamu berubah (data seluler sering mengubahnya), jadi username + password lewat HTTP lebih gampang di HP.",
        "Putting it on an account" to "Memasangnya di akun",
        "Tap Manage on the dashboard, then Proxy on the account's row. You can also paste a proxy address while adding a new account, so even the first sign-in uses it." to
            "Ketuk Kelola di dashboard, lalu Proxy di baris akun. Kamu juga bisa menempel alamat proxy saat menambah akun baru, jadi bahkan login pertama memakainya.",
        "Paste the whole line from your provider into the paste box and tap “Fill the fields from this”. Check the filled host, port, type and username look right." to
            "Tempel seluruh baris dari provider ke kotak tempel dan ketuk “Isi kolom dari teks ini”. Periksa host, port, tipe, dan username yang terisi sudah benar.",
        "Tap “Test connection”. “Proxy reachable” with a time in ms means the address and password work. Anything else, fix the fields before saving." to
            "Ketuk “Tes koneksi”. “Proxy terjangkau” dengan waktu dalam ms berarti alamat dan password jalan. Selain itu, perbaiki kolomnya sebelum menyimpan.",
        "Make sure the switch at the top is ticked, then Save. The account's card now shows a “Dedicated proxy” badge with the endpoint." to
            "Pastikan sakelar di atas tercentang, lalu Simpan. Kartu akun sekarang menunjukkan badge “Proxy khusus” dengan endpoint-nya.",
        "Open the account. Its page reloads once so everything — sign-in, chats, quota, downloads, group chats — goes through the proxy from then on. Your login is kept." to
            "Buka akunnya. Halamannya dimuat ulang sekali agar semuanya — masuk, chat, kuota, unduhan, chat grup — lewat proxy sejak itu. Loginmu tetap dipertahankan.",
        "The password is stored encrypted with a key in this phone's keystore. It is not in the cookie backup file, so after moving accounts to another device you type the proxy password there once more." to
            "Password disimpan terenkripsi dengan kunci di keystore HP ini. Ia tidak ada di file cadangan cookies, jadi setelah memindahkan akun ke perangkat lain kamu mengetik password proxy di sana sekali lagi.",
        "The Android limit, honestly" to "Limit Android, sejujurnya",
        "Android applies one proxy to the whole app at a time; there is no per-account-profile proxy like on iPhone or desktop." to
            "Android menerapkan satu proxy untuk seluruh aplikasi sekaligus; tidak ada proxy per profil akun seperti di iPhone atau desktop.",
        "This app switches the proxy to the account in use before that account loads or sends, and reloads a page that was loaded under another route — so switching accounts with different proxies can take a reload." to
            "Aplikasi ini mengganti proxy ke akun yang sedang dipakai sebelum akun itu dimuat atau mengirim, dan memuat ulang halaman yang dimuat lewat rute lain — jadi berpindah akun dengan proxy berbeda bisa butuh muat ulang.",
        "Group chats still work: members whose proxies differ take their turns one at a time (the rest show Queued) so nobody sends through another account's proxy. Members on the same proxy, or all direct, still run in parallel." to
            "Chat grup tetap jalan: anggota yang proxynya berbeda mengambil giliran satu per satu (sisanya tampil Antre) agar tidak ada yang mengirim lewat proxy akun lain. Anggota dengan proxy sama, atau semua langsung, tetap jalan paralel.",
        "While a group round runs, opening an account on a different route waits until the round finishes." to
            "Saat ronde grup berjalan, membuka akun dengan rute berbeda menunggu sampai rondenya selesai.",
        "If something goes wrong" to "Kalau ada yang salah",
        "Test says “Proxy unavailable”: the host, port, username or password is wrong, the plan expired, or the provider only allows whitelisted IPs. Copy the line again exactly and check the type matches the port." to
            "Tes bilang “Proxy tidak tersedia”: host, port, username, atau password salah, paket kedaluwarsa, atau provider hanya mengizinkan IP whitelist. Salin barisnya lagi persis dan periksa tipenya cocok dengan port.",
        "The account page will not load at all: the app refuses to fall back to your real IP when the proxy is down, by design. Fix the proxy, or untick its switch to use your normal connection." to
            "Halaman akun tidak mau dimuat sama sekali: aplikasi menolak beralih ke IP aslimu saat proxy mati, memang begitu desainnya. Perbaiki proxynya, atau hilangkan centang sakelarnya untuk memakai koneksi biasamu.",
        "SOCKS5 with a password tests OK but the page fails: that is the Android WebView limit above. Switch to the provider's HTTP host/port." to
            "SOCKS5 dengan password tesnya OK tapi halaman gagal: itu limit WebView Android di atas. Beralih ke host/port HTTP provider.",
        "It asks you to sign in again: a new IP can look like a new location, so one fresh sign-in or security check is normal. Avoid switching one account between many IPs." to
            "Diminta masuk lagi: IP baru bisa terlihat seperti lokasi baru, jadi satu login baru atau pemeriksaan keamanan itu normal. Hindari memindah satu akun di antara banyak IP.",
        "Everything is slow: pick a proxy city closer to you, or static residential instead of rotating. The test button's ms number compares quickly." to
            "Semuanya lambat: pilih kota proxy yang lebih dekat denganmu, atau residential static daripada rotating. Angka ms tombol tes membandingkan dengan cepat.",

        // ---- Group chats ----
        "+ New group" to "+ Grup baru",
        "Add at least one account first." to "Tambahkan minimal satu akun dulu.",
        "No groups yet." to "Belum ada grup.",
        "Message…  @all, @name, or @Muse" to "Pesan…  @all, @name, atau @Muse",
        "No rounds yet. Write a prompt below. No mention sends to everyone; @name picks members, @Muse picks the account with the healthiest quota." to
            "Belum ada ronde. Tulis prompt di bawah. Tanpa mention terkirim ke semua; @name memilih anggota, @Muse memilih akun dengan kuota paling sehat.",
        "Cancel round" to "Batalkan ronde",
        "Me" to "Saya",
        "Queued" to "Antre",
        "Preparing" to "Menyiapkan",
        "Sending" to "Mengirim",
        "Waiting for reply" to "Menunggu balasan",
        "Done" to "Selesai",
        "Failed" to "Gagal",
        "Needs sign-in" to "Perlu masuk",
        "Timed out" to "Kehabisan waktu",
        "Cancelled" to "Dibatalkan",
        "Queued — starts when a slot frees up." to "Antre — mulai saat slot kosong.",
        "Working…" to "Bekerja…",
        "Open account" to "Buka akun",
        "Not sent" to "Tidak terkirim",
        "Not retried" to "Tidak dicoba lagi",
        "Copy text" to "Salin teks",
        "Continue in account" to "Lanjut di akun",
        "Copied." to "Tersalin.",
        "Mention" to "Sebut akun",
        "@all — everyone" to "@all — semua",
        "@Muse — healthiest quota" to "@Muse — kuota paling sehat",
        "Group settings" to "Pengaturan grup",
        "New group" to "Grup baru",
        "Group name" to "Nama grup",
        "Workflow" to "Alur kerja",
        "Parallel: everyone answers the same prompt. Review: draft, cross-review, final synthesis. A2A relay: members can hand off to each other by @mention." to
            "Paralel: semua menjawab prompt yang sama. Review: draf, saling meninjau, sintesis akhir. Relay A2A: anggota bisa saling menyerahkan lewat @mention.",
        "A2A hops:  " to "Lompatan A2A:  ",
        "Members" to "Anggota",
        "Role (optional, e.g. skeptical reviewer)" to
            "Peran (opsional, mis. peninjau skeptis)",
        "Shared context" to "Konteks bersama",
        "Sent with a member's first turn (and again when it changes). Up to 8000 characters." to
            "Dikirim bersama giliran pertama anggota (dan lagi saat berubah). Hingga 8000 karakter.",
        "What this group should know…" to "Yang perlu diketahui grup ini…",
        "Skills (this group)" to "Skill (grup ini)",
        "Manual snippets shared with the group, like iOS — there is no skill library on the phone yet." to
            "Cuplikan manual yang dibagikan ke grup, seperti iOS — belum ada pustaka skill di HP.",
        "No skills yet." to "Belum ada skill.",
        "+ Add skill" to "+ Tambah skill",
        "Create group" to "Buat grup",
        "Pick at least one member." to "Pilih minimal satu anggota.",
        "Add last round summary to shared context" to
            "Tambahkan ringkasan ronde terakhir ke konteks bersama",
        "No finished round to summarize yet." to "Belum ada ronde selesai untuk diringkas.",
        "Summary added. Members get it on the next round." to
            "Ringkasan ditambahkan. Anggota menerimanya di ronde berikutnya.",
        "New topic (clear messages)" to "Topik baru (hapus pesan)",
        "Clear this group's messages?" to "Hapus pesan grup ini?",
        "Delete group" to "Hapus grup",
        "Skill name" to "Nama skill",
        "Description (optional)" to "Deskripsi (opsional)",
        "Skill content…" to "Isi skill…",
        "Another group chat round is still running. Wait for it to finish, or cancel it first." to
            "Ronde chat grup lain masih berjalan. Tunggu selesai, atau batalkan dulu.",
        "The message is empty." to "Pesannya kosong.",
        "This group no longer exists." to "Grup ini sudah tidak ada.",
        "This group has no members whose accounts still exist." to
            "Grup ini tidak punya anggota yang akunnya masih ada.",
        "All Muse accounts in this group have exhausted their quota, based on the last quota reading, so @Muse has nobody to route to." to
            "Semua akun Muse di grup ini kuotanya habis, berdasarkan pembacaan kuota terakhir, jadi @Muse tidak punya siapa pun untuk diarahkan.",
        "That message no longer exists." to "Pesan itu sudah tidak ada.",
        "Only a failed reply can be retried." to "Hanya balasan gagal yang bisa dicoba lagi.",
        "That account no longer exists, so the reply cannot be retried." to
            "Akun itu sudah tidak ada, jadi balasannya tidak bisa dicoba lagi.",
        "The original question could not be found." to "Pertanyaan aslinya tidak ditemukan.",
        "Draft failed, review skipped" to "Draf gagal, review dilewati",
        "Stopped watching. The prompt was already sent, so Muse may still answer in that chat." to
            "Berhenti memantau. Prompt sudah terkirim, jadi Muse mungkin tetap menjawab di chat itu.",
        "Cancelled while sending, so the prompt may or may not have been delivered. Open the account to check the chat." to
            "Dibatalkan saat mengirim, jadi prompt mungkin terkirim atau tidak. Buka akun untuk memeriksa chatnya.",
        "Cancelled before this prompt was sent." to "Dibatalkan sebelum prompt ini terkirim.",
        "This account's page stopped responding (Android may have reclaimed its renderer for memory). The prompt was sent — open the account to see the chat itself." to
            "Halaman akun ini berhenti merespons (Android mungkin mengambil kembali renderer-nya demi memori). Prompt sudah terkirim — buka akun untuk melihat chatnya sendiri.",
        "The message looks stuck in \"sending\" on this account. It was not resent automatically, to avoid sending it twice — open the account to check the chat." to
            "Pesan terlihat macet di \"mengirim\" pada akun ini. Tidak dikirim ulang otomatis, agar tidak terkirim dua kali — buka akun untuk memeriksa chatnya.",
        "This account needs attention on its own page." to
            "Akun ini butuh perhatian di halamannya sendiri.",
        "Reply error." to "Kesalahan balasan.",
        "No reply after 5 minutes. The prompt was sent — open the account to check the chat." to
            "Tidak ada balasan setelah 5 menit. Prompt sudah terkirim — buka akun untuk memeriksa chatnya.",
        "Still working after 5 minutes, so this may be a partial reply. Open the account to see the rest." to
            "Masih bekerja setelah 5 menit, jadi ini mungkin balasan sebagian. Buka akun untuk melihat sisanya.",
        "The app closed while this round was running. The prompt may already have been sent — open the account to check the chat." to
            "Aplikasi tertutup saat ronde ini berjalan. Prompt mungkin sudah terkirim — buka akun untuk memeriksa chatnya.",
        "No chat box on that page — opening muse.ai home…" to
            "Tidak ada kotak chat di halaman itu — membuka beranda muse.ai…",
        "This account was deleted before the prompt could be sent." to
            "Akun ini dihapus sebelum prompt bisa terkirim.",
        "This account's proxy could not be applied on this device, so nothing was sent. Check its proxy settings, or turn the proxy off for this account." to
            "Proxy akun ini tidak bisa diterapkan di perangkat ini, jadi tidak ada yang terkirim. Periksa pengaturan proxynya, atau matikan proxy untuk akun ini.",
        "This account has an unsent draft in its chat box, so nothing was sent — sending would have replaced it. Open the account, send or clear the draft, then try again." to
            "Akun ini punya draf belum terkirim di kotak chatnya, jadi tidak ada yang terkirim — mengirim akan menggantikannya. Buka akun, kirim atau bersihkan drafnya, lalu coba lagi.",
        "No chat input found on the current page. Please switch to that account's page to check its sign-in status." to
            "Input chat tidak ditemukan di halaman saat ini. Beralih ke halaman akun itu untuk memeriksa status loginnya.",

        // ---- Downloads / save image (WebViews toasts) ----
        "Save image?" to "Simpan gambar?",
        "Save this image to the gallery (Pictures/Muse Switcher)?" to
            "Simpan gambar ini ke galeri (Pictures/Muse Switcher)?",
        "Could not show the save dialog" to "Dialog simpan tidak bisa ditampilkan",
        "Download failed: empty URL" to "Unduhan gagal: URL kosong",
        "Download failed: unsupported link" to "Unduhan gagal: tautan tidak didukung",
        "File is too large to download in-app. Open the chat on desktop to save it." to
            "File terlalu besar untuk diunduh di aplikasi. Buka chat di desktop untuk menyimpannya.",
        "This account's proxy could not be applied on this device, so its page was not loaded. Check the proxy settings." to
            "Proxy akun ini tidak bisa diterapkan di perangkat ini, jadi halamannya tidak dimuat. Periksa pengaturan proxy.",
        // ---- Tab shell redesign (Akun/Monitor/+/Sesi/Pengaturan) ----
        "Monitor" to "Monitor",
        "Sessions" to "Sesi",
        "All" to "Semua",
        "Active" to "Aktif",
        "All cards" to "Semua Kartu",
        "Details" to "Detail",
        "Never opened on this phone" to "Belum pernah dibuka di HP ini",
        "Clear search" to "Hapus pencarian",
        "Auto-approve status" to "Status auto-approve",
        "Back" to "Kembali",
        "Account detail" to "Detail akun",
        "Online · 1 account" to "Online · 1 akun",
        "Tap to open · long-press for details" to "Ketuk untuk membuka · tahan lama untuk detail",
        "Search accounts…" to "Cari akun…",
        "Account details" to "Detail akun",
        "Free plan" to "Free plan",
        "Additional tokens" to "Additional tokens",
        "Not checked yet" to "Belum dicek",
        "Appearance" to "Tampilan",
        "Light" to "Terang",
        "Dark" to "Gelap",
        "System" to "Sistem",
        "Follow the phone's light/dark setting, or force one. Applies immediately and is saved on this phone." to
            "Ikuti pengaturan terang/gelap HP, atau paksa salah satu. Langsung berlaku dan tersimpan di HP ini.",
        "Preview" to "Pratinjau",
        "Encrypted backup" to "Backup terenkripsi",
        "Export .musebackup…" to "Export .musebackup…",
        "Import .musebackup…" to "Import .musebackup…",
        "Password-protected backup, same format as Mac/Windows. Auto-approve and proxy settings stay on this phone and are not included." to
            "Backup berpassword, format sama seperti Mac/Windows. Pengaturan auto-approve dan proxy tetap di HP ini dan tidak ikut backup.",
        "Backup cookies (JSON)" to "Backup cookies (JSON)",
        "Plain, unprotected backup. Treat the file like a password." to
            "Backup plain tanpa proteksi. Anggap file-nya seperti password.",
        "Sort, select, delete accounts" to "Urutkan, pilih, hapus akun",
        "About & licence" to "Tentang & lisensi",
        "Open-source fork · MIT · upstream credited" to
            "Fork open source · MIT · kredit upstream",
        "Muse Switcher is an open-source fork of lucaisgrowing/muse-switcher (MIT licence, original copyright kept). This fork adds per-account proxy, auto-approve modes, Bahasa Indonesia, and the Android/iOS apps." to
            "Muse Switcher adalah fork open source dari lucaisgrowing/muse-switcher (lisensi MIT, copyright asli dipertahankan). Fork ini menambah proxy per akun, mode auto-approve, Bahasa Indonesia, dan aplikasi Android/iOS.",
        "Open GitHub repository" to "Buka repo GitHub",
        "Sorted by Free plan remaining. Additional tokens are shown separately per account, never merged into one number." to
            "Diurutkan dari sisa Free plan terbanyak. Additional tokens ditampilkan terpisah per akun, tidak pernah digabung jadi satu angka.",
        "No quota checked yet. Open an account once and its quota fills in here." to
            "Belum ada quota yang dicek. Buka akun sekali dan quotanya terisi di sini.",
        "Refresh quota" to "Perbarui kuota",
        "Include group chats" to "Sertakan group chats",
        "Backup password" to "Password backup",
        "Repeat password" to "Ulangi password",
        "Passwords do not match." to "Password tidak sama.",
        "Export encrypted backup" to "Export backup terenkripsi",
        "Import encrypted backup" to "Import backup terenkripsi",
        "Enter the backup password. Accounts already on this phone (same name or email) are skipped; auto-approve and proxy stay as set on this phone." to
            "Masukkan password backup. Akun yang sudah ada di HP ini (nama atau email sama) dilewati; auto-approve dan proxy tetap seperti pengaturan di HP ini.",
        "Encryption passphrase must be at least 4 characters" to
            "Password enkripsi minimal 4 karakter",
        "Please enter a decryption passphrase of at least 4 characters" to
            "Masukkan password dekripsi minimal 4 karakter",
        "Unsupported backup file format (a .musebackup file is required)" to
            "Format file backup tidak didukung (harus file .musebackup)",
        "Backup file data is corrupted" to "Data file backup rusak",
        "Decryption failed: incorrect passphrase or corrupted file" to
            "Dekripsi gagal: password salah atau file rusak",
        "Encrypted backup saved. Keep the password safe — without it the file cannot be opened." to
            "Backup terenkripsi tersimpan. Jaga passwordnya — tanpa itu file tidak bisa dibuka.",
        "Import a backup file…" to "Import file backup…",
        "A file can be an encrypted .musebackup (Mac/Windows/Android), a plain Muse Switcher backup (all accounts, duplicates skipped), or one account's cookies." to
            "File bisa berupa .musebackup terenkripsi (Mac/Windows/Android), backup plain Muse Switcher (semua akun, duplikat dilewati), atau cookies satu akun.",
        "That JSON has no accounts list. A Muse Switcher plain backup, an encrypted .musebackup, or one account's cookies works here." to
            "JSON itu tidak punya daftar akun. Backup plain Muse Switcher, .musebackup terenkripsi, atau cookies satu akun bisa dipakai di sini.",
        "Mention @all for everyone, @Name for one member, or @Muse to let the app pick the account with the most quota left." to
            "Mention @all untuk semua, @Nama untuk satu member, atau @Muse biar aplikasi memilih akun dengan sisa quota terbanyak.",
        "No active accounts yet. Open an account and sign in, or switch to All." to
            "Belum ada akun aktif. Buka akun dan masuk, atau pindah ke Semua.",
        "No browser found on this device." to "Tidak ada browser di perangkat ini.",
        "↗ Open" to "↗ Buka",
        "Note: the encrypted .musebackup file also works here — use “Choose a file…” and enter its password. The plain JSON file is unprotected, so treat it like a password and delete it when you are done." to
            "Catatan: file .musebackup terenkripsi juga bisa di sini — pakai “Choose a file…” lalu masukkan passwordnya. File JSON plain tidak terproteksi, jadi anggap seperti password dan hapus setelah selesai."

    )
}


/**
 * Appearance (Light / Dark / System), stored per device in
 * SharedPreferences under "appAppearance" ("system" by default).
 * Switching rebuilds the current screen with a fresh Ui palette in
 * place (MainActivity.setAppearance) — no process restart, account
 * WebViews untouched. The manifest already handles uiMode config
 * changes without recreating the activity, so a system dark-mode
 * flip while the app is open is picked up on the next screen build
 * (and immediately when the user picks a mode in Settings).
 */
object Appearance {
    private const val PREFS = "app_settings"
    private const val KEY = "appAppearance"

    /** "light" | "dark" | "system" */
    var mode: String = "system"
        private set

    fun init(context: Context) {
        mode = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, "system")?.takeIf { it == "light" || it == "dark" }
            ?: "system"
    }

    fun setMode(context: Context, newMode: String) {
        mode = if (newMode == "light" || newMode == "dark") newMode else "system"
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, mode).apply()
    }

    fun isDark(context: Context): Boolean = when (mode) {
        "light" -> false
        "dark" -> true
        else -> (context.resources.configuration.uiMode and
            Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    }
}

/**
 * Programmatic Views UI — no XML layouts, so there are no resource
 * references to get wrong, and dark mode is one palette switch.
 *
 * Visual parity with iOS (Theme.swift / DashboardView.swift): the
 * palette is the iOS semantic system colors (systemGroupedBackground,
 * secondarySystemGroupedBackground, label / secondaryLabel, separator,
 * systemBlue/indigo/orange/green/red), sizes are the SwiftUI point
 * sizes read as dp (card radius 20, headline 17, subheadline 15,
 * caption 12, caption2 11), and semibold is sans-serif-medium where
 * iOS uses SF semibold. What cannot match: the SF typeface itself,
 * SF Symbols (glyphs stand in), and the iOS glass tab bar material.
 */
class Ui(val activity: Activity) {
    init { L10n.init(activity); Appearance.init(activity) }

    val dark: Boolean = Appearance.isDark(activity)

    // iOS semantic colors, light / dark.
    val bg = if (dark) Color.parseColor("#000000") else Color.parseColor("#F2F2F7")
    val card = if (dark) Color.parseColor("#1C1C1E") else Color.WHITE
    val text = if (dark) Color.WHITE else Color.BLACK
    /** secondaryLabel: rgba(60,60,67,.6) light, rgba(235,235,245,.6) dark. */
    val muted = if (dark) Color.argb(153, 235, 235, 245)
        else Color.argb(153, 60, 60, 67)
    /** separator: rgba(60,60,67,.29) light, rgba(84,84,88,.65) dark. */
    val line = if (dark) Color.argb(166, 84, 84, 88)
        else Color.argb(74, 60, 60, 67)
    /** secondarySystemFill, for count pills and filled buttons. */
    val fill = if (dark) Color.argb(82, 120, 120, 128)
        else Color.argb(41, 120, 120, 128)
    /** Quota track: Color.primary at 8% (iOS QuotaBar). */
    val track = if (dark) Color.argb(20, 255, 255, 255)
        else Color.argb(20, 0, 0, 0)
    val accent = if (dark) Color.parseColor("#0A84FF") else Color.parseColor("#007AFF")
    val danger = if (dark) Color.parseColor("#FF453A") else Color.parseColor("#FF3B30")
    val warn = if (dark) Color.parseColor("#FF9F0A") else Color.parseColor("#FF9500")
    val green = if (dark) Color.parseColor("#30D158") else Color.parseColor("#34C759")

    // iOS AppTheme.heroGradient: SwiftUI .indigo -> .blue, top-leading to
    // bottom-trailing. Used for the selected chip and the Monitor hero.
    val heroStart = if (dark) Color.parseColor("#5E5CE6") else Color.parseColor("#5856D6")
    val heroEnd = accent
    val indigo = heroStart

    /** Quota color by how much is LEFT (iOS AppTheme.quotaColor):
     *  systemRed <= 10, systemOrange <= 30, else systemGreen. */
    fun quotaColor(remainingPercent: Int): Int = when {
        remainingPercent <= 10 -> danger
        remainingPercent <= 30 -> warn
        else -> green
    }

    /** "5 min ago", "2 hr ago", "yesterday" — Android mirror of iOS
     *  AppTheme.relativeText (RelativeDateTimeFormatter, short style). */
    fun relativeTime(millis: Long): String {
        val diff = System.currentTimeMillis() - millis
        if (diff < 60_000) return if (L10n.isIndonesian) "baru saja" else "just now"
        val min = diff / 60_000
        if (min < 60) return if (L10n.isIndonesian) "$min mnt lalu" else "$min min ago"
        val hr = min / 60
        if (hr < 24) return if (L10n.isIndonesian) "$hr jam lalu" else "$hr hr ago"
        val days = hr / 24
        if (days == 1L) return if (L10n.isIndonesian) "kemarin" else "yesterday"
        return if (L10n.isIndonesian) "$days hari lalu" else "$days days ago"
    }

    fun dp(v: Int): Int = (v * activity.resources.displayMetrics.density).toInt()

    /** SF semibold stand-in; bold stays the platform bold. */
    val semibold: Typeface get() = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    val boldFace: Typeface get() = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)

    fun parseColorOr(colorHex: String, fallback: Int = accent): Int =
        try { Color.parseColor(colorHex) } catch (e: Exception) { fallback }

    /** iOS Color(hex:brightness:) — each channel scaled by [factor]. */
    fun scaledColor(colorHex: String, factor: Double): Int {
        val c = parseColorOr(colorHex)
        return Color.rgb(
            (Color.red(c) * factor).toInt().coerceIn(0, 255),
            (Color.green(c) * factor).toInt().coerceIn(0, 255),
            (Color.blue(c) * factor).toInt().coerceIn(0, 255)
        )
    }

    fun rounded(fill: Int, radiusDp: Int = 20, stroke: Int? = null): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(fill)
            cornerRadius = dp(radiusDp).toFloat()
            if (stroke != null) setStroke(maxOf(1, dp(1) / 2), stroke)
        }

    /** Diagonal two-color gradient, top-leading to bottom-trailing. */
    fun gradient(start: Int, end: Int, radiusDp: Int): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            colors = intArrayOf(start, end)
            orientation = GradientDrawable.Orientation.TL_BR
            cornerRadius = dp(radiusDp).toFloat()
        }

    fun column(vararg children: View): LinearLayout = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        children.forEach { addView(it) }
    }

    fun row(vararg children: View): LinearLayout = LinearLayout(activity).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        children.forEach { addView(it) }
    }

    fun lp(
        width: Int = ViewGroup.LayoutParams.MATCH_PARENT,
        height: Int = ViewGroup.LayoutParams.WRAP_CONTENT,
        weight: Float = 0f, top: Int = 0, bottom: Int = 0, start: Int = 0, end: Int = 0
    ): LinearLayout.LayoutParams = LinearLayout.LayoutParams(width, height, weight).apply {
        topMargin = dp(top); bottomMargin = dp(bottom)
        marginStart = dp(start); marginEnd = dp(end)
    }

    val wrap: Int get() = ViewGroup.LayoutParams.WRAP_CONTENT
    val match: Int get() = ViewGroup.LayoutParams.MATCH_PARENT

    fun title(s: String, size: Float = 24f): TextView = TextView(activity).apply {
        text = L10n.tr(s); textSize = size; setTextColor(this@Ui.text)
        typeface = boldFace
        includeFontPadding = false
    }

    /** [translate] false = user text (names, emails, message content,
     *  page quota labels): shown exactly as given, never via L10n.
     *  [semibold] is the SF semibold weight (sans-serif-medium). */
    fun label(
        s: String, size: Float = 15f, color: Int = text, bold: Boolean = false,
        translate: Boolean = true, semibold: Boolean = false
    ): TextView =
        TextView(activity).apply {
            text = if (translate) L10n.tr(s) else s; textSize = size; setTextColor(color)
            if (bold) typeface = boldFace else if (semibold) typeface = this@Ui.semibold
            setLineSpacing(0f, 1.15f)
            includeFontPadding = false
        }

    fun mutedLabel(s: String, size: Float = 13f, translate: Boolean = true): TextView =
        label(s, size, muted, translate = translate)

    /** iOS appCard(): secondarySystemGroupedBackground, radius 20,
     *  hairline separator stroke, soft shadow (elevation 1). */
    fun cardView(content: View, onClick: (() -> Unit)? = null): LinearLayout =
        LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            background = rounded(card, 20, line)
            setPadding(dp(16), dp(16), dp(16), dp(16))
            elevation = dp(1).toFloat()
            addView(content)
            if (onClick != null) { isClickable = true; setOnClickListener { onClick() } }
        }

    /** iOS bordered / borderedProminent button: radius 14, body
     *  semibold, filled secondarySystemFill with accent text when
     *  not primary. */
    fun button(s: String, primary: Boolean = false, dangerBtn: Boolean = false, onClick: () -> Unit): Button =
        Button(activity).apply {
            text = L10n.tr(s); isAllCaps = false; textSize = 15f
            typeface = semibold
            includeFontPadding = false
            minWidth = 0; minimumWidth = 0
            when {
                primary -> { background = rounded(accent, 14); setTextColor(Color.WHITE) }
                dangerBtn -> { background = rounded(fill, 14); setTextColor(danger) }
                else -> { background = rounded(fill, 14); setTextColor(accent) }
            }
            setPadding(dp(16), dp(10), dp(16), dp(10))
            minHeight = dp(44); minimumHeight = dp(44)
            setOnClickListener { onClick() }
        }

    /** iOS filter chip: capsule, subheadline semibold, padding
     *  16x8; selected is the hero gradient, unselected the card
     *  surface with a hairline so it also reads inside a card. */
    fun chip(
        s: String, selected: Boolean, translate: Boolean = true, onClick: () -> Unit
    ): Button = Button(activity).apply {
        text = if (translate) L10n.tr(s) else s; isAllCaps = false; textSize = 15f
        typeface = semibold
        includeFontPadding = false
        minWidth = 0; minimumWidth = 0
        background = if (selected) gradient(heroStart, heroEnd, 100)
            else rounded(card, 100, line)
        setTextColor(if (selected) Color.WHITE else this@Ui.text)
        setPadding(dp(16), dp(8), dp(16), dp(8))
        minHeight = 0; minimumHeight = 0
        setOnClickListener { onClick() }
    }

    fun input(hintText: String, value: String = "", multiline: Boolean = false, minLines: Int = 1): EditText =
        EditText(activity).apply {
            hint = L10n.tr(hintText); setText(value) // value is user text: never translated
            textSize = 17f; setTextColor(this@Ui.text); setHintTextColor(muted)
            background = rounded(card, 12, line)
            setPadding(dp(12), dp(10), dp(12), dp(10))
            if (multiline) {
                inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
                gravity = Gravity.TOP or Gravity.START
                this.minLines = minLines
            } else {
                inputType = InputType.TYPE_CLASS_TEXT
                isSingleLine = true
            }
        }

    /** Password field: masked, no suggestions/autocorrect. */
    fun passwordInput(hintText: String): EditText = input(hintText).apply {
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
    }

    /** iOS AccountBadgesView capsule: caption2 bold, padding 8x4,
     *  tint at 14% with tint text; on the coloured big card it is
     *  white at 25% with white text. */
    fun accountBadge(s: String, tint: Int, onDark: Boolean = false): TextView =
        TextView(activity).apply {
            text = L10n.tr(s); textSize = 11f
            typeface = boldFace
            includeFontPadding = false
            setTextColor(if (onDark) Color.WHITE else tint)
            background = rounded(
                if (onDark) Color.argb(64, 255, 255, 255)
                else Color.argb(36, Color.red(tint), Color.green(tint), Color.blue(tint)),
                100)
            setPadding(dp(8), dp(4), dp(8), dp(4))
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }

    /** Small capsule badge (proxy state on detail/manage rows). */
    fun badge(s: String, active: Boolean): TextView =
        accountBadge(s, if (active) indigo else muted)

    fun check(s: String, checked: Boolean, translate: Boolean = true): CheckBox =
        CheckBox(activity).apply {
            text = if (translate) L10n.tr(s) else s
            isChecked = checked; textSize = 15f; setTextColor(this@Ui.text)
        }

    /** iOS AccountAvatar: initial over a diagonal gradient of the
     *  account colour to its 0.68-brightness deep end, semibold at
     *  42% of the size. */
    fun avatar(name: String, colorHex: String, sizeDp: Int = 44): TextView =
        TextView(activity).apply {
            text = name.trim().take(1).uppercase().ifEmpty { "?" }
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            textSize = sizeDp * 0.42f
            typeface = semibold
            includeFontPadding = false
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                colors = intArrayOf(parseColorOr(colorHex), scaledColor(colorHex, 0.68))
                orientation = GradientDrawable.Orientation.TL_BR
            }
            layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
        }

    /** Avatar plus the iOS status dot (green = session saved, gray
     *  = none) ringed in the surface colour, bottom-trailing. */
    fun avatarWithStatus(
        name: String, colorHex: String, sizeDp: Int, loggedIn: Boolean,
        ringColor: Int = card
    ): FrameLayout {
        val frame = FrameLayout(activity)
        frame.layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
        frame.addView(avatar(name, colorHex, sizeDp),
            FrameLayout.LayoutParams(dp(sizeDp), dp(sizeDp)))
        val dotSize = maxOf((sizeDp * 0.28f).toInt(), 9)
        val dot = View(activity).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(if (loggedIn) green
                    else if (dark) Color.parseColor("#48484A")
                    else Color.parseColor("#C7C7CC"))
                setStroke(dp(2), ringColor)
            }
        }
        frame.addView(dot, FrameLayout.LayoutParams(dp(dotSize), dp(dotSize)).apply {
            gravity = Gravity.BOTTOM or Gravity.END
        })
        return frame
    }

    fun spacer(h: Int): View = View(activity).apply {
        layoutParams = LinearLayout.LayoutParams(match, dp(h))
    }

    fun scroll(content: View): ScrollView = ScrollView(activity).apply {
        setBackgroundColor(bg)
        isFillViewport = true
        addView(content)
    }

    fun page(vararg children: View): ScrollView {
        val col = column(*children)
        col.setPadding(dp(16), dp(16), dp(16), dp(32))
        return scroll(col)
    }

    /** Quota bar: remaining percent, filled with what is LEFT,
     *  coloured like iOS; track is primary at 8%. */
    fun quotaBar(remainingPercent: Int, heightDp: Int = 8): View =
        quotaBarView(remainingPercent, heightDp, track) { quotaColor(it) }

    /** Quota bar on a coloured account card: white fill on a
     *  white-30% track (iOS QuotaBar onDark). */
    fun quotaBarOnColor(remainingPercent: Int, heightDp: Int = 8): View =
        quotaBarView(remainingPercent, heightDp, Color.argb(77, 255, 255, 255)) { Color.WHITE }

    private fun quotaBarView(
        remainingPercent: Int, heightDp: Int, trackColor: Int, fillColor: (Int) -> Int
    ): View = object : View(activity) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        override fun onDraw(canvas: Canvas) {
            val r = height / 2f
            paint.color = trackColor
            canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), r, r, paint)
            val pct = remainingPercent.coerceIn(0, 100)
            if (pct == 0) return
            paint.color = fillColor(pct)
            val w = maxOf(height.toFloat(), width * pct / 100f)
            canvas.drawRoundRect(RectF(0f, 0f, w, height.toFloat()), r, r, paint)
        }
    }.apply { layoutParams = LinearLayout.LayoutParams(match, dp(heightDp)) }

    /** The iOS hero gradient (indigo -> blue, diagonal), radius 20. */
    fun heroDrawable(): Drawable = gradient(heroStart, heroEnd, 20)

    /** White label for use on the hero gradient (alpha 217 = iOS white 85%). */
    fun whiteLabel(s: String, size: Float = 15f, alpha: Int = 255, bold: Boolean = false): TextView =
        TextView(activity).apply {
            text = L10n.tr(s); textSize = size
            setTextColor(Color.argb(alpha, 255, 255, 255))
            if (bold) typeface = boldFace
            setLineSpacing(0f, 1.15f)
            includeFontPadding = false
        }

    /** White capsule button — the "Open" pill on the iOS big card
     *  (subheadline bold, padding 18x8, text in the account colour
     *  darkened to 0.75; indigo on the Monitor hero). */
    fun whitePillButton(
        s: String, textColor: Int = indigo, padH: Int = 18, padV: Int = 8,
        onClick: () -> Unit
    ): TextView = TextView(activity).apply {
        text = L10n.tr(s); textSize = 15f; gravity = Gravity.CENTER
        setTextColor(textColor)
        typeface = boldFace
        includeFontPadding = false
        background = rounded(Color.WHITE, 100)
        setPadding(dp(padH), dp(padV), dp(padH), dp(padV))
        isClickable = true; setOnClickListener { onClick() }
    }

    /** White-25% capsule with white text — the "Details" pill on
     *  the iOS big card (subheadline semibold, padding 16x8). */
    fun ghostPillButton(
        s: String, darkText: Boolean = false, onClick: () -> Unit
    ): TextView = TextView(activity).apply {
        text = L10n.tr(s); textSize = 15f; gravity = Gravity.CENTER
        setTextColor(if (darkText) Color.BLACK else Color.WHITE)
        typeface = semibold
        includeFontPadding = false
        background = rounded(
            if (darkText) Color.argb(31, 0, 0, 0)
            else Color.argb(64, 255, 255, 255), 100)
        setPadding(dp(16), dp(8), dp(16), dp(8))
        isClickable = true; setOnClickListener { onClick() }
    }

    /** Translucent-white circle icon, like the bolt badge on the
     *  iOS Monitor hero (white 20%). */
    fun ghostCircle(glyph: String, sizeDp: Int = 36, glyphSize: Float = 16f): TextView =
        TextView(activity).apply {
            text = glyph; gravity = Gravity.CENTER
            setTextColor(Color.WHITE); textSize = glyphSize
            typeface = boldFace
            includeFontPadding = false
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.argb(51, 255, 255, 255))
            }
            layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
        }

    /** Plain glyph button with a comfortable touch target and no
     *  box — the iOS toolbar/header icon buttons (refresh). */
    fun iconButton(
        glyph: String, sizeDp: Int = 40, glyphSize: Float = 20f,
        color: Int = accent, onClick: () -> Unit
    ): TextView = TextView(activity).apply {
        text = glyph; gravity = Gravity.CENTER
        setTextColor(color); textSize = glyphSize
        typeface = semibold
        includeFontPadding = false
        layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
        isClickable = true; setOnClickListener { onClick() }
    }

    /** Square tile with the hero gradient (empty-state / group icon). */
    fun gradientTile(glyph: String, sizeDp: Int = 52, glyphSize: Float = 22f, radiusDp: Int = 15): TextView =
        TextView(activity).apply {
            text = glyph; gravity = Gravity.CENTER
            setTextColor(Color.WHITE); textSize = glyphSize
            includeFontPadding = false
            background = gradient(heroStart, heroEnd, radiusDp)
            layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
        }

    /** Square tile with one solid color, like the tinted icons on
     *  the iOS settings rows. */
    fun colorTile(glyph: String, colorHex: String, sizeDp: Int = 36, glyphSize: Float = 18f, radiusDp: Int = 9): TextView =
        TextView(activity).apply {
            text = glyph; gravity = Gravity.CENTER
            setTextColor(Color.WHITE); textSize = glyphSize
            includeFontPadding = false
            background = rounded(parseColorOr(colorHex), radiusDp)
            layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
        }

    /** Small fill capsule with a count in it — the "All cards" count
     *  pill on iOS (caption bold, secondary text, padding 8x3). */
    fun countPill(s: String): TextView = TextView(activity).apply {
        text = L10n.tr(s); textSize = 12f; gravity = Gravity.CENTER
        setTextColor(muted)
        typeface = boldFace
        includeFontPadding = false
        background = rounded(fill, 100)
        setPadding(dp(8), dp(3), dp(8), dp(3))
    }

    /** Borderless accent text button, like iOS "Manage" / "Later"
     *  (subheadline semibold). */
    fun textButton(s: String, onClick: () -> Unit): TextView = TextView(activity).apply {
        text = L10n.tr(s); textSize = 15f
        setTextColor(accent)
        typeface = semibold
        includeFontPadding = false
        setPadding(dp(4), dp(4), dp(4), dp(4))
        isClickable = true; setOnClickListener { onClick() }
    }

    /** Drawn magnifying glass for the search bar (SF
     *  magnifyingglass stand-in; a glyph may not exist in the
     *  device font). */
    fun searchIcon(sizeDp: Int = 18): View = object : View(activity) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = dp(2).toFloat()
            strokeCap = Paint.Cap.ROUND
        }
        override fun onDraw(canvas: Canvas) {
            paint.color = muted
            val r = width * 0.32f
            val cx = width * 0.42f
            val cy = height * 0.42f
            canvas.drawCircle(cx, cy, r, paint)
            canvas.drawLine(cx + r * 0.75f, cy + r * 0.75f,
                width * 0.88f, height * 0.88f, paint)
        }
    }.apply { layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp)) }

    fun hairline(color: Int): View = View(activity).apply {
        setBackgroundColor(color)
        layoutParams = LinearLayout.LayoutParams(match, maxOf(1, dp(1) / 2))
    }

    /** The white 25% divider inside the hero card on iOS. */
    fun dividerWhite(): View = hairline(Color.argb(64, 255, 255, 255))

    /** Hero-gradient card (iOS Monitor most-quota card): padding 18,
     *  radius 20, indigo shadow approximated by elevation. */
    fun heroCard(content: View): LinearLayout = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        background = heroDrawable()
        setPadding(dp(18), dp(18), dp(18), dp(18))
        elevation = dp(3).toFloat()
        addView(content)
    }

    /** Account-colour card (big deck card): diagonal gradient from
     *  the account colour to its 0.62-brightness deep end, radius
     *  20, padding 18 — iOS AccountsDeckView.bigCard. A very light
     *  account colour still gets dark text from the caller so the
     *  quota stays readable (iOS keeps white; noted difference). */
    fun colorCard(content: View, colorHex: String, onClick: (() -> Unit)? = null): LinearLayout =
        LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            background = gradient(parseColorOr(colorHex), scaledColor(colorHex, 0.62), 20)
            setPadding(dp(18), dp(18), dp(18), dp(18))
            elevation = dp(3).toFloat()
            addView(content)
            if (onClick != null) { isClickable = true; setOnClickListener { onClick() } }
        }

    /** True when white text would be unreadable on this colour. */
    fun isLightColor(colorHex: String): Boolean {
        val c = try { Color.parseColor(colorHex) } catch (e: Exception) { return false }
        val luminance = (0.299 * Color.red(c) + 0.587 * Color.green(c) +
            0.114 * Color.blue(c)) / 255.0
        return luminance > 0.72
    }
}
