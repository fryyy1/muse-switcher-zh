# Install Muse Switcher on your iPhone without a Mac

**Bahasa Indonesia ada di bawah — [lompat ke versi Indonesia](#pasang-muse-switcher-di-iphone-tanpa-mac).**

This guide is for you if you have an **iPhone and a Windows PC, but no Mac**.
You do not need Xcode, you do not need to pay anything, and you do not need a
jailbreak.

How it works, in one sentence: GitHub's computers build the app into an
`.ipa` file, and a free tool on your Windows PC signs that file with **your
own free Apple ID** and puts it on your iPhone.

> **The one catch:** Apple only lets a free Apple ID sign an app for
> **7 days**. After that the app stops opening until you refresh it, which
> takes about a minute and does **not** delete your accounts. This is
> Apple's rule for every app installed this way, not a limit of this app.
> [How to refresh](#the-7-day-rule-and-how-to-refresh).

## What you need

- An iPhone with **iOS 17 or later**
- A Windows PC
- A USB cable that can transfer data (the cable that came with the iPhone is
  fine; some cheap charge-only cables are not)
- An Apple ID — the normal free one you already have is enough
- About 10 minutes the first time

## Step 1 — Download the app file (.ipa)

1. Open this project's **Releases** page on GitHub:
   <https://github.com/fallahibagaskara/muse-switcher/releases>
2. Open the newest release and download the file that ends in
   **`-unsigned.ipa`**, for example `MuseSwitcher-1.7.4-unsigned.ipa`.
3. Keep the file somewhere you can find it again, like your Desktop. You
   will use the same file every week to refresh the app.

"Unsigned" is normal and on purpose: the file has no signature yet because
*your* Apple ID will sign it in the next step. Nobody else's certificate is
involved.

## Step 2 — Install the helper software on Windows (one time)

You need two things:

1. **iTunes and iCloud from Apple** — Sideloadly needs Apple's own iPhone
   driver. Important: use the versions downloaded from Apple's website,
   **not** the Microsoft Store versions. If you have the Microsoft Store
   versions, uninstall them first, because with those your iPhone often
   does not show up at all. The Sideloadly download page links to the right
   Apple installers.
2. **Sideloadly** — download it only from its official site:
   <https://sideloadly.io>. There are many look-alike sites; do not use them.

## Step 3 — Put the app on your iPhone

1. Plug your iPhone into the PC with the cable. Unlock the iPhone. If it asks
   **"Trust This Computer?"**, tap **Trust** and enter your passcode.
2. Open **Sideloadly**. Your iPhone should appear at the top. If it does not,
   see [troubleshooting](#troubleshooting).
3. Drag the `.ipa` file you downloaded into the Sideloadly window.
4. Type your Apple ID email. Click **Start**. Sideloadly will ask for your
   Apple ID password, and probably a 6-digit code that appears on your
   iPhone (two-factor authentication). This is Apple checking that the
   Apple ID is really yours.
5. Wait until Sideloadly says it is done. The app icon is now on your
   iPhone's home screen — but it will not open yet. Two small switches on
   the iPhone first (next step).

**If Sideloadly complains that the bundle ID / App ID is not available:**
the app's internal name is already registered to the developer's Apple ID,
and Apple wants yours to be unique. In Sideloadly's advanced options, set a
custom bundle ID like `com.yourname.muse-switcher` (use your own name), then
start again. **Write down exactly what you used** and use the same one every
time you refresh or update — a different bundle ID looks like a different
app to the iPhone, with empty data.

## Step 4 — Two switches on the iPhone (one time)

1. **Developer Mode:** open **Settings → Privacy & Security**, scroll down
   to **Developer Mode**, turn it on, and restart the iPhone when it asks.
   After the restart, confirm **Turn On** and enter your passcode.
   (If Developer Mode is not in the list yet, see troubleshooting — it
   usually appears after the first install attempt.)
2. **Trust your Apple ID:** open **Settings → General → VPN & Device
   Management**, tap your Apple ID, then tap **Trust**.

Now open Muse Switcher from the home screen. Add your accounts by logging
in inside the app, or import a cookies backup from the desktop app — there
is a "How do I get my cookies?" tutorial inside the app too.

## The 7-day rule, and how to refresh

With a free Apple ID, Apple signs the app for **7 days**. On day 8 the app
simply refuses to open. Nothing is deleted — your accounts and logins are
still on the phone.

To refresh, **do not delete the app**. Just repeat Step 3 with the same
`.ipa` file, the same Apple ID, and the same bundle ID if you set a custom
one. The new copy installs over the old one, the 7 days start again, and
your accounts are still there.

Two more free-Apple-ID limits to know about:

- You can have at most **3 sideloaded apps** on the iPhone at the same time.
- If you update to a newer version of Muse Switcher, install the new `.ipa`
  over the old app the same way. Do not delete the old app first.

## Alternative: AltStore (refresh over Wi-Fi)

If plugging in a cable every week sounds annoying, use **AltStore** instead.
It takes a little longer to set up, but after that it can refresh the app
over Wi-Fi while your PC is on.

1. Install iTunes and iCloud from Apple (again: not the Microsoft Store
   versions), then install **AltServer** for Windows from the official site:
   <https://altstore.io>.
2. Plug in your iPhone, open iTunes, and turn on **"Sync with this iPhone
   over Wi-Fi"** for your iPhone. This is what lets refreshes happen without
   the cable later.
3. Click the AltServer icon in the Windows system tray (near the clock),
   choose **Install AltStore**, and pick your iPhone. Sign in with your
   Apple ID when asked.
4. On the iPhone, do the same two switches as Step 4 above (Developer Mode
   and Trust), then open AltStore and sign in with the same Apple ID.
5. Get the `.ipa` onto the iPhone (download it in Safari from the Releases
   page, or send it to yourself), then in AltStore go to **My Apps → +** and
   pick the `.ipa` file.

AltStore counts as one of your 3 free sideloaded apps. It also renames the
app's internal ID automatically, so the bundle ID problem from Step 3 does
not happen here. Keep AltServer running on the PC and the iPhone on the same
Wi-Fi, and refresh from AltStore's My Apps tab before the 7 days run out.

## Staying safe

- You are typing your Apple ID password into a third-party tool. That is how
  all sideloading works — the tool asks Apple for a certificate in your
  name — but be sensible about it: download Sideloadly and AltStore **only**
  from the official sites linked above, never from a random download site,
  Telegram channel or "tweaked app store".
- If typing your main Apple ID into another program makes you uncomfortable,
  making a **second, spare Apple ID** just for sideloading is a perfectly
  good idea. The app does not care which Apple ID signed it.
- Stay away from paid "instant signing" services and shared certificates.
  Apple revokes those certificates regularly, your app dies without warning,
  and you have no idea who else holds the keys. Your own free Apple ID is
  slower by one refresh a week and much safer.
- Your Muse logins and cookies stay **on your iPhone**, inside the app.
  Sideloading only signs and installs the app file; it never sees your Muse
  accounts. And as always: cookies are the same as your login — never send
  them to anyone.

## Troubleshooting

**My iPhone does not show up in Sideloadly.**
Almost always one of four things: the Microsoft Store version of iTunes is
installed (replace it with Apple's website version), the cable is
charge-only (try another cable), the iPhone is locked (unlock it), or you
did not tap **Trust** on the iPhone when it asked. Unplug, plug back in, and
watch the iPhone screen.

**"Untrusted Developer" when I open the app.**
You skipped a switch: **Settings → General → VPN & Device Management** →
your Apple ID → **Trust**.

**Developer Mode is not in Settings.**
On a fresh iPhone it sometimes only appears after a computer has tried to
install a development app once. Do Step 3 first (even if the app will not
open yet), then look again in **Settings → Privacy & Security**, near the
bottom.

**The app worked, but after about a week it will not open.**
That is the 7-day free signature expiring, not a bug and not lost data.
Refresh it: repeat Step 3 with the same file, Apple ID and bundle ID, and
do not delete the app first.

**Sideloadly says the bundle ID / App ID is not available.**
Set a custom bundle ID in Sideloadly's advanced options, like
`com.yourname.muse-switcher`, and use that exact ID every time from now on.
See Step 3.

**"You have reached the limit of 3 apps" or similar.**
A free Apple ID can only have 3 sideloaded apps installed at once (AltStore
itself counts as one). Delete a sideloaded app you no longer use, then try
again. Note Apple also remembers recently used app IDs for about a week, so
constantly changing bundle IDs makes this worse — pick one and keep it.

**I have no computer at all, only an iPhone.**
Honest answer: the first setup of every sideloading tool realistically
needs a computer once. Borrow a Windows PC for ten minutes for Step 1–4,
and consider AltStore so weekly refreshes at least happen over Wi-Fi.

---

# Pasang Muse Switcher di iPhone tanpa Mac

Panduan ini buat kamu yang punya **iPhone dan PC Windows, tapi nggak punya
Mac**. Nggak perlu Xcode, nggak perlu bayar apa pun, dan nggak perlu
jailbreak.

Cara kerjanya, satu kalimat: komputer GitHub yang nge-build app-nya jadi
file `.ipa`, lalu tool gratis di PC Windows kamu menandatangani file itu
pakai **Apple ID gratis kamu sendiri** dan memasangnya ke iPhone.

> **Satu-satunya kekurangannya:** Apple cuma mengizinkan Apple ID gratis
> menandatangani app selama **7 hari**. Setelah itu app-nya nggak bisa
> dibuka sampai kamu refresh, yang makan waktu sekitar semenit dan
> **nggak** menghapus akun-akun kamu. Ini aturan Apple buat semua app yang
> dipasang dengan cara ini, bukan batasan app ini.
> [Cara refresh-nya](#aturan-7-hari-dan-cara-refresh).

## Yang kamu butuhkan

- iPhone dengan **iOS 17 atau lebih baru**
- PC Windows
- Kabel USB yang bisa transfer data (kabel bawaan iPhone aman; kabel murah
  yang cuma bisa ngecas nggak bisa)
- Apple ID — yang gratisan yang sudah kamu punya itu cukup
- Sekitar 10 menit buat pertama kali

## Langkah 1 — Download file app-nya (.ipa)

1. Buka halaman **Releases** proyek ini di GitHub:
   <https://github.com/fallahibagaskara/muse-switcher/releases>
2. Buka rilis terbaru dan download file yang berakhiran
   **`-unsigned.ipa`**, contohnya `MuseSwitcher-1.7.4-unsigned.ipa`.
3. Simpan file-nya di tempat yang gampang ditemukan lagi, misalnya Desktop.
   File yang sama akan kamu pakai tiap minggu buat refresh.

"Unsigned" itu normal dan memang disengaja: file-nya belum punya tanda
tangan karena Apple ID *kamu* yang akan menandatanganinya di langkah
berikutnya. Nggak ada sertifikat orang lain yang terlibat.

## Langkah 2 — Pasang software pembantu di Windows (sekali saja)

Kamu butuh dua hal:

1. **iTunes dan iCloud dari Apple** — Sideloadly butuh driver iPhone resmi
   dari Apple. Penting: pakai versi yang di-download dari situs Apple,
   **bukan** versi Microsoft Store. Kalau kamu punya versi Microsoft Store,
   uninstall dulu, karena dengan versi itu iPhone kamu sering nggak muncul
   sama sekali. Halaman download Sideloadly menautkan installer Apple yang
   benar.
2. **Sideloadly** — download hanya dari situs resminya:
   <https://sideloadly.io>. Situs tiruannya banyak; jangan dipakai.

## Langkah 3 — Masukkan app-nya ke iPhone

1. Colok iPhone ke PC pakai kabel. Buka kunci iPhone-nya. Kalau dia nanya
   **"Trust This Computer?"**, ketuk **Trust** dan masukkan passcode.
2. Buka **Sideloadly**. iPhone kamu harusnya muncul di bagian atas. Kalau
   nggak muncul, lihat [troubleshooting](#troubleshooting-1).
3. Seret file `.ipa` yang tadi di-download ke jendela Sideloadly.
4. Ketik email Apple ID kamu. Klik **Start**. Sideloadly akan minta password
   Apple ID kamu, dan kemungkinan kode 6 angka yang muncul di iPhone
   (autentikasi dua faktor). Itu Apple lagi ngecek Apple ID-nya beneran
   punya kamu.
5. Tunggu sampai Sideloadly bilang selesai. Ikon app-nya sekarang ada di
   home screen iPhone — tapi belum bisa dibuka. Dua saklar kecil di iPhone
   dulu (langkah berikutnya).

**Kalau Sideloadly protes bundle ID / App ID-nya nggak tersedia:** nama
internal app ini sudah terdaftar di Apple ID developer-nya, dan Apple mau
punya kamu unik. Di advanced options Sideloadly, isi bundle ID custom
seperti `com.namakamu.muse-switcher` (pakai namamu sendiri), lalu mulai
lagi. **Catat persis yang kamu pakai** dan pakai yang sama setiap refresh
atau update — bundle ID yang beda kelihatan seperti app yang berbeda buat
iPhone, dengan data kosong.

## Langkah 4 — Dua saklar di iPhone (sekali saja)

1. **Developer Mode:** buka **Settings → Privacy & Security**, scroll ke
   bawah ke **Developer Mode**, nyalakan, dan restart iPhone kalau diminta.
   Setelah restart, konfirmasi **Turn On** dan masukkan passcode.
   (Kalau Developer Mode belum ada di daftar, lihat troubleshooting —
   biasanya dia muncul setelah percobaan install pertama.)
2. **Trust Apple ID kamu:** buka **Settings → General → VPN & Device
   Management**, ketuk Apple ID kamu, lalu ketuk **Trust**.

Sekarang buka Muse Switcher dari home screen. Tambahkan akun dengan login
langsung di dalam app, atau import backup cookies dari app desktop — di
dalam app juga ada tutorial "How do I get my cookies?".

## Aturan 7 hari, dan cara refresh

Dengan Apple ID gratis, Apple menandatangani app selama **7 hari**. Di hari
ke-8 app-nya simpelnya nolak dibuka. Nggak ada yang terhapus — akun dan
login kamu masih ada di HP.

Buat refresh, **jangan hapus app-nya**. Ulangi saja Langkah 3 dengan file
`.ipa` yang sama, Apple ID yang sama, dan bundle ID yang sama kalau kamu
sempat isi custom. Kopi barunya terpasang menimpa yang lama, hitungan 7 hari
mulai lagi, dan akun-akun kamu tetap ada.

Dua batas Apple ID gratis lain yang perlu tahu:

- Kamu cuma bisa punya maksimal **3 app sideload** di iPhone dalam waktu
  yang sama.
- Kalau update ke versi Muse Switcher yang lebih baru, pasang `.ipa` baru
  menimpa app lama dengan cara yang sama. Jangan hapus app lamanya dulu.

## Alternatif: AltStore (refresh lewat Wi-Fi)

Kalau colok kabel tiap minggu kedengaran ngeselin, pakai **AltStore**.
Setup-nya sedikit lebih lama, tapi setelah itu dia bisa refresh app lewat
Wi-Fi selama PC kamu nyala.

1. Pasang iTunes dan iCloud dari Apple (lagi: bukan versi Microsoft Store),
   lalu pasang **AltServer** buat Windows dari situs resminya:
   <https://altstore.io>.
2. Colok iPhone, buka iTunes, dan nyalakan **"Sync with this iPhone over
   Wi-Fi"** buat iPhone kamu. Ini yang bikin refresh berikutnya bisa tanpa
   kabel.
3. Klik ikon AltServer di system tray Windows (dekat jam), pilih **Install
   AltStore**, dan pilih iPhone kamu. Login pakai Apple ID kalau diminta.
4. Di iPhone, lakukan dua saklar yang sama kayak Langkah 4 di atas
   (Developer Mode dan Trust), lalu buka AltStore dan login dengan Apple ID
   yang sama.
5. Masukkan `.ipa`-nya ke iPhone (download di Safari dari halaman Releases,
   atau kirim ke diri sendiri), lalu di AltStore buka **My Apps → +** dan
   pilih file `.ipa`-nya.

AltStore sendiri kehitung satu dari 3 app sideload gratis kamu. Dia juga
mengganti ID internal app-nya otomatis, jadi masalah bundle ID dari Langkah
3 nggak kejadian di sini. Biarkan AltServer jalan di PC dan iPhone di Wi-Fi
yang sama, dan refresh dari tab My Apps AltStore sebelum 7 harinya habis.

## Tetap aman

- Kamu memang mengetik password Apple ID ke tool pihak ketiga. Begitulah
  semua sideloading bekerja — tool-nya minta sertifikat ke Apple atas nama
  kamu — tapi pakai akal sehat: download Sideloadly dan AltStore **hanya**
  dari situs resmi yang ditautkan di atas, jangan pernah dari situs download
  acak, channel Telegram, atau "tweaked app store".
- Kalau mengetik Apple ID utama ke program lain bikin kamu nggak nyaman,
  bikin **Apple ID kedua khusus buat sideloading** itu ide yang bagus banget.
  App-nya nggak peduli Apple ID mana yang menandatanganinya.
- Jauhi jasa "signing instan" berbayar dan sertifikat bersama. Apple rutin
  mencabut sertifikat kayak gitu, app kamu mati tanpa peringatan, dan kamu
  nggak tahu siapa lagi yang megang kuncinya. Apple ID gratis kamu sendiri
  cuma lebih lambat satu refresh seminggu dan jauh lebih aman.
- Login dan cookies Muse kamu tetap **di iPhone kamu**, di dalam app.
  Sideloading cuma menandatangani dan memasang file app-nya; dia nggak
  pernah lihat akun Muse kamu. Dan seperti biasa: cookies itu sama dengan
  login kamu — jangan pernah kirim ke siapa pun.

## Troubleshooting

**iPhone saya nggak muncul di Sideloadly.**
Hampir selalu salah satu dari empat ini: iTunes versi Microsoft Store yang
terpasang (ganti dengan versi situs Apple), kabelnya cuma bisa ngecas (coba
kabel lain), iPhone-nya terkunci (buka kuncinya), atau kamu nggak ketuk
**Trust** di iPhone pas dia nanya. Cabut, colok lagi, dan perhatikan layar
iPhone-nya.

**"Untrusted Developer" pas saya buka app-nya.**
Ada saklar yang kelewat: **Settings → General → VPN & Device Management** →
Apple ID kamu → **Trust**.

**Developer Mode nggak ada di Settings.**
Di iPhone yang masih fresh, dia kadang baru muncul setelah ada komputer yang
nyoba masang app development sekali. Lakukan Langkah 3 dulu (walaupun
app-nya belum bisa dibuka), lalu lihat lagi di **Settings → Privacy &
Security**, dekat bagian bawah.

**App-nya jalan, tapi setelah sekitar seminggu nggak bisa dibuka.**
Itu tanda tangan gratis 7 hari yang expired, bukan bug dan bukan data
hilang. Refresh saja: ulangi Langkah 3 dengan file, Apple ID, dan bundle ID
yang sama, dan jangan hapus app-nya dulu.

**Sideloadly bilang bundle ID / App ID nggak tersedia.**
Isi bundle ID custom di advanced options Sideloadly, seperti
`com.namakamu.muse-switcher`, dan pakai ID persis itu setiap kali mulai
sekarang. Lihat Langkah 3.

**"You have reached the limit of 3 apps" atau sejenisnya.**
Apple ID gratis cuma bisa punya 3 app sideload terpasang sekaligus
(AltStore sendiri kehitung satu). Hapus app sideload yang sudah nggak kamu
pakai, lalu coba lagi. Catatan: Apple juga mengingat app ID yang baru
dipakai selama sekitar seminggu, jadi gonta-ganti bundle ID malah bikin ini
lebih parah — pilih satu dan pegang terus.

**Saya nggak punya komputer sama sekali, cuma iPhone.**
Jawaban jujurnya: setup pertama semua tool sideloading realistisnya tetap
butuh komputer sekali. Pinjam PC Windows sepuluh menit buat Langkah 1–4,
dan pertimbangkan AltStore biar refresh mingguan setidaknya lewat Wi-Fi.
