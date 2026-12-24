# Install Muse Switcher on Android

**Bahasa Indonesia (lengkap) ada di bawah — [lompat ke versi Indonesia](#pasang-muse-switcher-di-android-bahasa-indonesia).**

Muse Switcher for Android is not on the Play Store. You download one `.apk`
file from this project's Releases and install it directly. No account, no
payment, about two minutes. The `.apk` is **universal** — the same file works
on normal arm64 phones and on x86_64 emulators; there is no separate download
to pick.

## English, short version

**You need:** an Android phone with **Android 8.0 or later** and an
**up-to-date Android System WebView** (see below).

1. **Download.** Open <https://github.com/fallahibagaskara/muse-switcher/releases>,
   open the newest release, and download **`MuseSwitcher-<version>.apk`**
   (for example `MuseSwitcher-1.7.5.apk`). Only ever download it from that
   page. The matching `.apk.sha256` file lets you check the download was not
   corrupted or swapped, if you want to.
2. **Open the file.** Tap the finished download, or find it in your file
   manager. The first time, Android asks whether that browser or file manager
   is allowed to install apps: tap **Settings** in that prompt, turn on
   **Allow from this source**, go back, and tap the file again. This
   permission is per app — you are trusting your browser/file manager to hand
   you files, so only allow it for an app you actually use, and you can turn
   it off again afterwards in **Settings → Apps → Special app access →
   Install unknown apps** (wording varies by brand).
3. **Play Protect may warn you.** A screen like "Blocked by Play Protect" or
   "unknown developer" is expected: Play Protect says this about apps
   installed outside the Play Store that it has not seen before. It is not
   proof the file is bad, and it is also not something to tap through
   blindly — the reason it is safe to continue here is that *you* downloaded
   this exact file from the project's own Releases page, and the source code
   it was built from is public in this repository. Tap **More details →
   Install anyway** (on some phones: **Install anyway** directly, or
   **More options**). If you got the `.apk` from anywhere else — a chat, a
   mirror site, a "mod APK" page — stop and download it from Releases
   instead.
4. **If the app opens to a "WebView too old" screen,** update WebView (next
   section) and open the app again. Nothing is broken and no account was
   touched.
5. **Add your accounts** by logging in inside the app, or import a cookies
   backup exported from the Mac or iOS app — the format is the same.

### Update Android System WebView

Muse Switcher uses the phone's own WebView and keeps every account's login in
its own isolated profile. That isolation needs a fairly new WebView, so the
app checks first and shows a blocking screen rather than risk mixing your
accounts together.

To update: open the **Play Store → your profile picture → Manage apps and
device → Updates available**, and update **Android System WebView** if it is
listed. On many phones WebView is actually provided by **Chrome**, so update
Chrome too. If neither shows an update and the app still complains, restart
the phone once and check again; on very old phones whose WebView no longer
receives updates, this app honestly cannot run safely.

### Updating Muse Switcher later

Download the newest `.apk` from Releases and install it over the old one —
your accounts stay. One honest exception: Android only updates an app in
place when the new file is signed with the **same key** as the installed one.
If the signature ever changes (for example an early test build signed with a
temporary key, then a properly signed release), Android refuses with a
message like "App not installed" or "package conflicts with an existing
package". Then, **in this order**:

1. Open the still-installed old app and **export a cookies backup**. Keep the
   file somewhere private.
2. Uninstall Muse Switcher. (Uninstalling deletes its logins — that is what
   the backup is for.)
3. Install the new `.apk`, open it, and **import the backup**.

### Your cookies are your login

A cookies backup, or cookies copied out of a browser, can open your Muse
accounts **without your password**. Never send one to anyone — not to a
friend "just to test", not in a screenshot, not to anyone claiming to be
support. Nobody from this project will ever ask for it. Keep backups in a
private place, and delete copies you no longer need.

### Testing in an emulator

The same universal `.apk` installs in an Android emulator — handy for a first
look before touching a real phone.

- **Suggested image:** a recent Android (**14 or newer**) **Google Play**
  system image (a Google APIs image also works if its WebView is new enough).
  Prefer Google Play because you can update **Android System WebView / Chrome**
  from the Play Store inside the emulator; an old image with an old WebView
  will — correctly — hit the app's "WebView too old" blocking screen, because
  multi-profile isolation needs a current WebView. Avoid very old images even
  though the app's minimum is Android 8.0: you would mostly be testing an
  outdated WebView.
- **Install:** drag the `.apk` file onto the running emulator window, or from
  a terminal:

  ```bash
  adb install -r MuseSwitcher-1.7.5.apk
  ```

  `-r` reinstalls over an existing copy and keeps its data. If adb answers
  `INSTALL_FAILED_UPDATE_INCOMPATIBLE`, the signature changed (see updating,
  above): export a backup from inside the app first if you care about its
  logins, then `adb uninstall com.fallahibagaskara.museswitcher` and install
  again. To see which WebView the emulator actually has:
  `adb shell dumpsys package com.google.android.webview | grep versionName`.
- **Cleanest test path:** import a cookies backup. Signing in to Google
  inside an emulator is often fussy (extra verification, "this device isn't
  recognized"), and that friction says nothing about this app. Remember the
  imported cookies are still a real login sitting in the emulator's disk
  image — wipe the emulator's data when you are done testing with real
  accounts.
- **What an emulator does not prove:** its WebView version can differ from any
  real phone's (so the blocking screen and the desktop UI still need one real
  phone check), and its memory and speed say nothing about a mid-range phone —
  an emulator on a fast computer can feel smooth where a real phone struggles,
  and the other way around. Treat the emulator as "does it install, open,
  isolate accounts, and make sense", and a real phone as the actual proof.

---

## Pasang Muse Switcher di Android (Bahasa Indonesia)

Muse Switcher versi Android **tidak ada di Play Store**. Cara pasangnya:
unduh satu file `.apk` dari halaman Releases proyek ini, lalu pasang langsung
di HP. Tidak perlu akun, tidak perlu bayar, tidak perlu root. Kira-kira dua
menit.

File `.apk`-nya **universal**: file yang sama bisa dipasang di HP biasa
(arm64) maupun emulator (x86_64). Jadi tidak ada pilihan unduhan yang bisa
salah pilih.

### Yang kamu butuhkan

- HP Android dengan **Android 8.0 atau lebih baru**
- **Android System WebView yang ter-update** — ini penting, dijelaskan di
  bawah dengan bahasa sederhana
- Koneksi internet buat unduh file-nya

### Langkah 1 — Unduh file aplikasinya (.apk)

1. Buka halaman **Releases** proyek ini:
   <https://github.com/fallahibagaskara/muse-switcher/releases>
2. Buka rilis paling baru, lalu unduh file **`MuseSwitcher-<versi>.apk`**,
   contohnya `MuseSwitcher-1.7.5.apk`.
3. **Hanya unduh dari halaman itu.** Jangan ambil `.apk` Muse Switcher dari
   grup chat, situs "APK mod", atau situs cermin mana pun. File di Releases
   dibangun otomatis dari kode yang terbuka di repo ini; file dari tempat
   lain tidak ada yang bisa menjamin isinya.

Di sebelah file `.apk` ada file `.apk.sha256`. Itu sidik jari file-nya: kalau
kamu mau, kamu bisa mencocokkan sidik jari hasil unduhanmu dengan isi file itu
buat memastikan unduhannya tidak rusak dan tidak ditukar di jalan. Tidak
wajib, tapi tersedia.

### Langkah 2 — Izinkan pemasangan, lalu pasang

1. Ketuk file `.apk` yang baru selesai diunduh (dari notifikasi unduhan, atau
   cari di aplikasi File Manager, biasanya di folder **Download**).
2. Pertama kali, Android akan bertanya kurang lebih: *"browser/file manager
   ini tidak diizinkan memasang aplikasi"*. Ini normal. Ketuk **Settings /
   Pengaturan** di pertanyaan itu, nyalakan **Allow from this source /
   Izinkan dari sumber ini**, lalu kembali dan ketuk file-nya lagi.
3. Ketuk **Install / Pasang**, tunggu sebentar, selesai.

Izin tadi berlaku **per aplikasi**: kamu sedang mengizinkan browser atau file
manager itu memasang file yang kamu ketuk. Jadi izinkan hanya aplikasi yang
memang kamu pakai, dan kalau mau rapi, matikan lagi sesudahnya di
**Settings → Apps → Special app access → Install unknown apps** (kata-katanya
bisa beda sedikit tergantung merek HP). Aplikasinya tetap terpasang dan tetap
bisa dibuka; izin itu hanya soal memasang file baru.

### Langkah 3 — Kalau muncul peringatan Play Protect

Mungkin muncul layar seperti **"Blocked by Play Protect"**, "aplikasi ini
dari pengembang yang tidak dikenal", atau "tetap pasang?". Jangan panik, tapi
jangan juga asal ketuk — pahami dulu kenapa layar ini muncul:

- Play Protect adalah penjaga bawaan Google. Aplikasi dari Play Store sudah
  dia kenal; aplikasi yang dipasang dari file `.apk` di luar Play Store,
  apalagi yang belum pernah dia lihat, hampir selalu dia beri peringatan
  seperti ini. Jadi peringatan ini muncul karena **cara pasangnya**, bukan
  karena dia menemukan sesuatu yang jahat di aplikasi ini.
- Alasan aman melanjutkan di sini spesifik: **kamu sendiri** yang mengunduh
  file ini dari halaman Releases resmi proyeknya, dan kode sumbernya terbuka
  untuk diperiksa siapa pun di repo yang sama. Kalau file-nya kamu dapat dari
  tempat lain, berhenti, hapus, dan unduh ulang dari Releases.

Kalau sudah yakin sumbernya benar: ketuk **More details / Detail lainnya**,
lalu **Install anyway / Tetap pasang**. Di sebagian HP tombolnya langsung
terlihat, atau tersembunyi di **More options**. Sesudah terpasang, peringatan
ini tidak muncul lagi setiap aplikasi dibuka.

### Langkah 4 — Kalau aplikasi bilang WebView terlalu lama

Penjelasan sederhananya: Muse Switcher tidak membawa browser sendiri. Dia
memakai "mesin browser" bawaan HP yang namanya **Android System WebView**.
Supaya login tiap akun Muse benar-benar terpisah — akun A tidak nyampur
dengan akun B — mesin itu harus cukup baru. Kalau WebView di HP-mu terlalu
lama, aplikasi akan menampilkan layar pemblokir yang bilang begitu, dan
menolak jalan. Itu disengaja: lebih baik berhenti dengan jujur daripada
pura-pura jalan tapi akunmu tercampur.

Cara memperbaikinya, kira-kira satu menit:

1. Buka **Play Store**.
2. Ketuk foto profilmu → **Manage apps and device / Kelola aplikasi dan
   perangkat** → **Updates available / Update tersedia**.
3. Kalau ada **Android System WebView** di daftar, update. Di banyak HP,
   WebView sebenarnya disediakan oleh **Chrome**, jadi update Chrome juga
   sekalian.
4. Buka lagi Muse Switcher.

Kalau tidak ada update yang tersedia tapi aplikasi masih mengeluh: restart HP
sekali, lalu cek lagi daftar update-nya. Dan jujur saja: di HP yang sangat
tua, yang WebView-nya sudah tidak pernah dapat update lagi, aplikasi ini
memang tidak bisa jalan dengan aman. Itu batas HP-nya, bukan sesuatu yang
bisa diakali dari sisi aplikasi.

### Langkah 5 — Masukkan akunmu

- **Login langsung** di dalam aplikasi, satu per satu; atau
- **Impor backup cookies** yang diekspor dari aplikasi Mac atau iPhone —
  formatnya sama persis, jadi semua akun pindah sekaligus.

Sesudah itu dashboard menampilkan akun-akunmu beserta sisa quota-nya, dan
mengetuk akun membuka tampilan muse.ai versi desktop yang asli (Spaces,
Library, dan seterusnya), bukan tampilan mobile yang dipangkas.

### Update ke versi berikutnya

Caranya sama seperti memasang pertama kali: unduh `.apk` paling baru dari
Releases, ketuk file-nya, pasang menimpa yang lama. Akun dan loginmu tetap
ada. Tidak ada update otomatis dari dalam aplikasi seperti versi desktop,
jadi sesekali cek halaman Releases.

**Satu pengecualian, dijelaskan jujur.** Android hanya mau menimpa aplikasi
kalau file baru ditandatangani dengan **kunci yang sama** seperti yang sudah
terpasang. Kalau tanda tangannya suatu saat berubah — contohnya build tes
awal yang ditandatangani kunci sementara, lalu rilis berikutnya dengan kunci
yang benar — Android akan menolak, bunyinya kira-kira "App not installed /
Aplikasi tidak terpasang" atau "package conflicts with an existing package".
Aplikasi lamamu tidak rusak; Android cuma menolak menimpanya. Kalau itu
terjadi, lakukan **dengan urutan ini, jangan dibalik**:

1. Buka aplikasi lama yang masih terpasang, lalu **ekspor backup cookies**
   dulu. Simpan file-nya di tempat pribadi.
2. Baru **uninstall** Muse Switcher. Uninstall menghapus semua login di
   aplikasi — justru karena itu backup-nya dibuat duluan.
3. Pasang `.apk` yang baru, buka, lalu **impor backup** tadi. Akunmu kembali
   seperti semula.

Kalau kamu uninstall duluan tanpa backup, tidak ada yang bisa mengembalikan
login itu; kamu harus login ulang satu per satu. Jadi: **backup dulu, selalu.**

### Cookies itu login-mu — jaga baik-baik

Ini bagian paling penting dari panduan ini. File backup cookies, atau cookies
yang disalin dari browser, bisa membuka akun Muse-mu **tanpa password**.
Siapa pun yang memegang file itu pada dasarnya memegang akunmu.

- **Jangan kirim ke siapa pun.** Bukan ke teman "buat ngetes doang", bukan di
  screenshot, bukan ke orang yang mengaku support/admin. Tidak ada orang dari
  proyek ini yang akan pernah memintanya.
- Simpan backup di tempat pribadi, bukan di folder unduhan yang gampang
  terkirim, bukan di chat.
- Hapus salinan yang sudah tidak dibutuhkan.
- Kalau kamu merasa file backup-mu pernah bocor, anggap akunnya bocor: ganti
  password akun terkait dan keluar dari semua sesi, lalu login ulang.

### Ngetes di emulator

Punya emulator Android? File `.apk` universal yang sama bisa dipasang di
sana — enak buat lihat-lihat dulu sebelum menyentuh HP asli.

**System image yang disarankan:** Android yang masih baru (**14 atau lebih
baru**) dengan image **Google Play** (image Google APIs juga bisa, selama
WebView-nya cukup baru). Google Play lebih disarankan karena di dalam emulator
kamu bisa meng-update **Android System WebView / Chrome** dari Play Store,
persis seperti di HP asli. Image lama dengan WebView lama akan — dengan benar
— kena layar pemblokir "WebView terlalu lama", karena isolasi multi-profile
antar-akun butuh WebView yang masih baru. Hindari image yang sangat tua
meskipun syarat minimum aplikasinya Android 8.0: yang kamu tes nanti
kebanyakan cuma WebView usangnya, bukan aplikasinya.

**Cara pasang**, pilih salah satu:

- **Seret file `.apk`** ke jendela emulator yang sedang jalan, lalu tunggu
  sampai ikonnya muncul; atau
- Dari terminal:

  ```bash
  adb install -r MuseSwitcher-1.7.5.apk
  ```

  `-r` artinya pasang menimpa salinan yang sudah ada dan datanya dipertahankan.
  Kalau adb menjawab `INSTALL_FAILED_UPDATE_INCOMPATIBLE`, itu kasus tanda
  tangan berubah seperti di bagian update di atas: ekspor backup dari dalam
  aplikasi dulu kalau login di emulator itu masih kamu perlukan, lalu:

  ```bash
  adb uninstall com.fallahibagaskara.museswitcher
  adb install MuseSwitcher-1.7.5.apk
  ```

  Buat mengecek WebView emulator-mu sebenarnya versi berapa:

  ```bash
  adb shell dumpsys package com.google.android.webview | grep versionName
  ```

**Jalur tes paling bersih: impor backup cookies.** Login Google di dalam
emulator itu kadang rewel — verifikasi tambahan, "perangkat ini tidak
dikenali", dan semacamnya — dan kerewelan itu tidak mengatakan apa-apa soal
aplikasi ini. Impor backup melewati semua itu dan langsung menguji hal yang
penting: akun terpisah, dashboard, quota, group chat. Tapi ingat, cookies
yang diimpor itu tetap login asli yang tersimpan di disk image emulator.
Selesai ngetes pakai akun asli, wipe data emulator-nya.

**Batas buktinya — emulator bukan HP asli:**

- **Versi WebView bisa beda** dari HP mana pun. Emulator yang WebView-nya baru
  bisa jalan mulus sementara HP dengan WebView lama kena layar pemblokir, dan
  sebaliknya. Layar pemblokir dan tampilan desktop-nya tetap perlu dicek
  sekali di HP asli.
- **Login Google di emulator kadang rewel** (di atas), jadi gagal login di
  emulator bukan bukti aplikasinya rusak — dan berhasil di emulator juga
  bukan jaminan pengalaman login di HP.
- **Memori dan performa emulator bukan bukti HP kelas menengah.** Emulator di
  komputer kencang bisa terasa mulus padahal HP asli megap-megap; emulator
  yang berat juga bisa membuat aplikasi yang sebenarnya ringan terasa lemot.

Jadi perlakukan emulator sebagai bukti "bisa dipasang, bisa dibuka, akun
terpisah, alurnya masuk akal" — dan HP asli sebagai bukti yang sebenarnya,
terutama sebelum rilis dinyatakan beres.

### Kalau ada masalah

- **"App not installed" saat update** → hampir pasti tanda tangan berubah.
  Ikuti urutan backup → uninstall → pasang → impor di bagian update.
- **Layar WebView terlalu lama** → update Android System WebView dan Chrome
  (Langkah 4), restart kalau perlu.
- **File .apk tidak bisa dibuka / tidak dikenali** → unduhannya mungkin belum
  selesai atau rusak. Unduh ulang dari Releases, dan cocokkan `.sha256`-nya
  kalau masih ragu.
- **Akun minta login lagi** → cek dulu apakah akun yang sama masih login di
  desktop. Kalau di desktop juga keluar, itu sesinya yang memang habis, bukan
  aplikasinya.
- Masih buntu? Buka issue di
  <https://github.com/fallahibagaskara/muse-switcher/issues> dengan merek/tipe
  HP, versi Android, versi WebView, dan versi Muse Switcher-nya — **tanpa**
  melampirkan backup cookies atau screenshot yang memuat cookies.
