#!/usr/bin/env bash
# check-release.sh — cek folder aset rilis Muse Switcher sebelum upload.
#
# Kenapa ada: di rilis v1.6.8 (2026-12-09) ada file sisa
# Muse-Switcher-1.6.6-macOS-arm64.zip ikut ter-upload. Updater mengambil
# .zip arm64/macos PERTAMA yang cocok, jadi file sisa itu bisa bikin
# auto-update download build lama. Script ini menangkap itu SEBELUM upload.
#
# Pemakaian:
#   bash scripts/check-release.sh [folder-aset] [versi]
#   bash scripts/check-release.sh dist-release
#   bash scripts/check-release.sh dist-release 1.6.9
#
# Versi default dibaca dari package.json di root repo (atau folder ini).
# Script ini hanya membaca — tidak menghapus, tidak upload apa pun.
# Exit 0 = bersih, exit 1 = ada masalah.

set -uo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ASSET_DIR="${1:-$ROOT_DIR/dist-release}"
VER="${2:-}"

if [ -z "$VER" ]; then
  if [ -f "$ROOT_DIR/package.json" ]; then
    VER="$(node -p "require('$ROOT_DIR/package.json').version" 2>/dev/null || true)"
  fi
fi
if [ -z "$VER" ]; then
  echo "❌ Versi tidak ketemu. Kasih manual: bash scripts/check-release.sh <folder> <versi>" >&2
  exit 1
fi

if [ ! -d "$ASSET_DIR" ]; then
  echo "❌ Folder aset tidak ada: $ASSET_DIR" >&2
  exit 1
fi

echo "Cek aset rilis v$VER di: $ASSET_DIR"
echo

problems=0
found=0

# 1. Setiap file Muse-Switcher-* / SHA256SUMS-* harus versi ini.
for f in "$ASSET_DIR"/*; do
  [ -f "$f" ] || continue
  name="$(basename "$f")"
  case "$name" in
    Muse-Switcher-*|SHA256SUMS-*)
      found=$((found + 1))
      file_ver="$(printf '%s' "$name" | sed -nE 's/.*-([0-9]+\.[0-9]+\.[0-9]+).*/\1/p')"
      if [ "$file_ver" != "$VER" ]; then
        echo "❌ VERSI SALAH: $name (versi $file_ver, harusnya $VER) — hapus dari folder sebelum upload"
        problems=$((problems + 1))
      else
        echo "✅ $name"
      fi
      ;;
    *)
      echo "⚠️  File lain ikut di folder: $name (pastikan memang mau di-upload)"
      ;;
  esac
done

if [ "$found" -eq 0 ]; then
  echo "❌ Tidak ada file Muse-Switcher-* / SHA256SUMS-* di folder itu."
  problems=$((problems + 1))
fi

# 2. Simulasi picker updater: .zip pertama yang mengandung arm64/macos
#    harus versi ini. Ini persis yang hampir kejadian di v1.6.8.
first_zip=""
for f in "$ASSET_DIR"/*.zip; do
  [ -f "$f" ] || continue
  lower="$(basename "$f" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    *arm64*|*macos*) first_zip="$(basename "$f")"; break ;;
  esac
done
if [ -n "$first_zip" ]; then
  case "$first_zip" in
    *"$VER"*) echo "✅ .zip arm64/macos pertama di folder: $first_zip" ;;
    *)
      echo "❌ BAHAYA UPDATER: .zip arm64/macos pertama di folder adalah $first_zip, bukan v$VER — kalau ini ter-upload duluan, updater ambil yang ini"
      problems=$((problems + 1))
      ;;
  esac
fi

# 3. Kalau SHA256SUMS ada dan tidak kosong, verifikasi isinya.
sums="$ASSET_DIR/SHA256SUMS-$VER.txt"
if [ -s "$sums" ]; then
  if (cd "$ASSET_DIR" && shasum -a 256 -c "SHA256SUMS-$VER.txt" >/dev/null 2>&1); then
    echo "✅ SHA256SUMS-$VER.txt cocok dengan file di folder"
  else
    echo "⚠️  SHA256SUMS-$VER.txt tidak cocok / file yang disebut tidak ada di folder ini (wajar kalau sums dibuat untuk aset dari CI)"
  fi
fi

echo
if [ "$problems" -gt 0 ]; then
  echo "⛔ $problems masalah — JANGAN upload dulu."
  exit 1
fi
echo "🎉 Bersih. Aman upload aset v$VER dari folder ini."
exit 0
