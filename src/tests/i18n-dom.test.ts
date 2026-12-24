import assert from "node:assert/strict";
import test from "node:test";
import { pickLocalizedReleaseNotes, translateEnToId, translateZhToEn } from "../renderer/i18n-dom";

test("translateZhToEn translates core Settings, Sidebar, and dynamic quota strings", () => {
  assert.equal(translateZhToEn("软件更新与自动升级"), "Software Updates");
  assert.equal(translateZhToEn("检查更新"), "Check for Updates");
  assert.equal(translateZhToEn("常规与保活"), "General & Memory");
  assert.equal(translateZhToEn("释放内存"), "Free RAM");
  assert.equal(translateZhToEn("剩余 77 天"), "77d left");
  assert.equal(translateZhToEn("已使用 100%"), "100% used");
  assert.equal(translateZhToEn("3 账号 · 2 已预热"), "3 accounts · 2 warm");
  assert.equal(translateZhToEn("已释放 2 个后台容器内存"), "Freed 2 background WebView(s)");
  // Fork: native error strings
  assert.equal(translateZhToEn("账号不存在"), "Account not found");
  assert.equal(translateZhToEn("注入失败"), "Injection failed");
  // Never corrupt user names or already-English text
  assert.equal(translateZhToEn("Jenny"), "Jenny");
  assert.equal(translateZhToEn("Muse Switcher"), "Muse Switcher");
});

test("translateEnToId translates core UI, badges, proxy/auto-approve and dynamic strings", () => {
  assert.equal(translateEnToId("Dashboard"), "Dasbor");
  assert.equal(translateEnToId("Check for updates"), "Cek update");
  assert.equal(translateEnToId("General & keep-alive"), "Umum & keep-alive");
  assert.equal(translateEnToId("Free RAM"), "Bebaskan RAM");
  assert.equal(translateEnToId("Auto-approve: Filtered"), "Auto-approve: Terfilter");
  assert.equal(translateEnToId("Proxy active · socks5://host:1080"), "Proxy aktif · socks5://host:1080");
  assert.equal(translateEnToId("3 accounts · 2 warm"), "3 akun · 2 aktif");
  assert.equal(translateEnToId("2 account(s) awaiting approval"), "2 akun menunggu persetujuan");
  assert.equal(translateEnToId("77d left"), "sisa 77 hari");
  // Leftover hardcoded Chinese goes zh -> en -> id
  assert.equal(translateEnToId("检查更新"), "Cek Update");
  assert.equal(translateEnToId("账号不存在"), "Akun tidak ditemukan");
  // Never corrupt user names or already-Indonesian text
  assert.equal(translateEnToId("Jenny"), "Jenny");
  assert.equal(translateEnToId("Bahasa Indonesia"), "Bahasa Indonesia");
});

test("pickLocalizedReleaseNotes prefers Indonesian, falls back to English", () => {
  const notes = "## English\nHello\n## Bahasa Indonesia\nHalo\n## 中文\n你好";
  assert.equal(pickLocalizedReleaseNotes(notes, "id-ID"), "Halo");
  assert.equal(pickLocalizedReleaseNotes("## English\nHello", "id-ID"), "Hello");
  assert.equal(pickLocalizedReleaseNotes(notes, "en-US"), "Hello");
});
