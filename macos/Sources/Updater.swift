import AppKit
import CryptoKit
import Foundation

private let GITHUB_LATEST_RELEASE_URL = "https://api.github.com/repos/fallahibagaskara/muse-switcher/releases/latest"

func cleanVersionString(_ raw: String) -> String {
  var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
  if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
  return s
}

func compareSemver(_ a: String, _ b: String) -> Int {
  let pa = cleanVersionString(a).split(separator: "-").first.map(String.init) ?? "0"
  let pb = cleanVersionString(b).split(separator: "-").first.map(String.init) ?? "0"
  let ca = pa.split(separator: ".").map { Int($0) ?? 0 }
  let cb = pb.split(separator: ".").map { Int($0) ?? 0 }
  let n = max(ca.count, cb.count)
  for i in 0..<n {
    let va = i < ca.count ? ca[i] : 0
    let vb = i < cb.count ? cb[i] : 0
    if va != vb { return va < vb ? -1 : 1 }
  }
  return 0
}

private final class TrustedMacUpdaterRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    guard let nextUrl = request.url, isTrustedMacUpdaterHop(nextUrl) else {
      completionHandler(nil)
      return
    }
    completionHandler(request)
  }
}

private func isTrustedMacUpdaterHop(_ url: URL) -> Bool {
  guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
  if host == "api.github.com" {
    return url.path.hasPrefix("/repos/fallahibagaskara/muse-switcher/")
  }
  if host == "github.com" {
    return url.path.hasPrefix("/fallahibagaskara/muse-switcher/releases/download/")
  }
  return host == "objects.githubusercontent.com"
    || host == "release-assets.githubusercontent.com"
}

private func makeUpdaterSession(timeout: TimeInterval) -> URLSession {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.timeoutIntervalForRequest = timeout
  cfg.timeoutIntervalForResource = max(timeout, 180)
  cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
  cfg.urlCache = nil
  return URLSession(configuration: cfg, delegate: TrustedMacUpdaterRedirectDelegate(), delegateQueue: nil)
}

private func curlFetchData(url: String, headers: [String: String], timeoutSec: Int = 20) throws -> Data {
  guard let parsed = URL(string: url), isTrustedMacUpdaterHop(parsed) else {
    throw AppError("Update request URL is not on the trusted allowlist")
  }
  let proc = Process()
  proc.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
  var args = ["-fsS", "--proto", "=https", "--proto-redir", "=https", "--max-redirs", "0", "--http1.1", "--retry", "2", "--retry-delay", "1", "--connect-timeout", "\(timeoutSec)", "--max-time", "\(timeoutSec + 15)"]
  for (k, v) in headers {
    args.append("-H")
    args.append("\(k): \(v)")
  }
  args.append("--")
  args.append(url)
  proc.arguments = args
  let outPipe = Pipe()
  let errPipe = Pipe()
  proc.standardOutput = outPipe
  proc.standardError = errPipe
  try proc.run()
  let data = outPipe.fileHandleForReading.readDataToEndOfFile()
  let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
  proc.waitUntilExit()
  guard proc.terminationStatus == 0 else {
    let errTxt = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    throw AppError(errTxt.isEmpty ? "curl request failed (exit code \(proc.terminationStatus))" : errTxt)
  }
  return data
}

func fetchLatestGithubRelease(currentVersion: String) async -> UpdateState {
  var state = UpdateState.initial(currentVersion: currentVersion)
  state.checkedAtMs = nowMs()

  guard let url = URL(string: GITHUB_LATEST_RELEASE_URL) else {
    state.status = "error"
    state.message = "Invalid update URL"
    return state
  }

  var req = URLRequest(url: url, timeoutInterval: 15)
  req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
  req.setValue("MuseSwitcher/\(currentVersion)", forHTTPHeaderField: "User-Agent")

  var releaseData: Data?
  var lastErrMsg: String?

  let session = makeUpdaterSession(timeout: 15)
  defer { session.invalidateAndCancel() }
  for attempt in 1...2 {
    do {
      let (data, resp) = try await session.data(for: req)
      let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
      if (200..<300).contains(code) {
        releaseData = data
        break
      }
      lastErrMsg = code == 404 ? "No releases have been published for this repo yet" : "Failed to check for updates (HTTP \(code))"
      if code == 404 { break }
    } catch {
      lastErrMsg = error.localizedDescription
    }
    if attempt < 2 {
      try? await Task.sleep(nanoseconds: 500_000_000)
    }
  }

  if releaseData == nil {
    do {
      releaseData = try await Task.detached(priority: .utility) {
        try curlFetchData(
          url: GITHUB_LATEST_RELEASE_URL,
          headers: [
            "Accept": "application/vnd.github+json",
            "User-Agent": "MuseSwitcher/\(currentVersion)",
          ],
          timeoutSec: 15
        )
      }.value
    } catch {
      if lastErrMsg == nil { lastErrMsg = error.localizedDescription }
    }
  }

  guard let data = releaseData else {
    state.status = "error"
    state.message = "Network error while checking for updates: \(lastErrMsg ?? "Unknown error")"
    return state
  }

  do {
    guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let tagName = obj["tag_name"] as? String else {
      state.status = "error"
      state.message = "Could not parse release data"
      return state
    }

    let latest = cleanVersionString(tagName)
    let releaseTitle = (obj["name"] as? String) ?? tagName
    let releaseNotes = (obj["body"] as? String) ?? ""
    let releaseUrl = (obj["html_url"] as? String) ?? "https://github.com/fallahibagaskara/muse-switcher/releases"
    let publishedAt = obj["published_at"] as? String

    var downloadUrl: String? = nil
    var assetName: String? = nil
    var assetSize: Int64? = nil
    var assetSha256: String? = nil

    if let assets = obj["assets"] as? [[String: Any]] {
      // Prefer macOS arm64 .zip for seamless in-place ditto auto-update
      let zipAsset = assets.first(where: {
        let n = (($0["name"] as? String) ?? "").lowercased()
        return n.hasSuffix(".zip") && (n.contains("arm64") || n.contains("macos"))
      }) ?? assets.first(where: {
        (($0["name"] as? String) ?? "").lowercased().hasSuffix(".zip")
      })

      let chosen = zipAsset ?? assets.first(where: {
        (($0["name"] as? String) ?? "").lowercased().hasSuffix(".dmg")
      })

      if let c = chosen {
        downloadUrl = c["browser_download_url"] as? String
        assetName = c["name"] as? String
        if let sz = c["size"] as? Int64 { assetSize = sz }
        else if let sz = c["size"] as? Int { assetSize = Int64(sz) }
        assetSha256 = parseGithubSha256Digest(c["digest"] as? String)
      }
    }

    let hasUpdate = compareSemver(currentVersion, latest) < 0
    state.latestVersion = latest
    state.hasUpdate = hasUpdate
    state.releaseTitle = releaseTitle
    state.releaseNotes = releaseNotes
    state.releaseUrl = releaseUrl
    state.downloadUrl = downloadUrl
    state.assetName = assetName
    state.assetSize = assetSize
    state.assetSha256 = assetSha256
    state.publishedAt = publishedAt
    state.status = hasUpdate ? "available" : "up_to_date"
    state.message = hasUpdate ? "New version available: v\(latest)" : "You are on the latest version (v\(currentVersion))"
    return state
  } catch {
    state.status = "error"
    state.message = "Failed to parse update info: \(error.localizedDescription)"
    return state
  }
}

private func downloadViaURLSession(
  url: URL,
  zipFile: URL,
  expectedSize: Int64?,
  currentVersion: String,
  onProgress: @escaping @Sendable (String, Double, String) -> Void
) async throws -> Int64 {
  let session = makeUpdaterSession(timeout: 45)
  defer { session.invalidateAndCancel() }
  var req = URLRequest(url: url, timeoutInterval: 180)
  req.setValue("MuseSwitcher/\(currentVersion)", forHTTPHeaderField: "User-Agent")

  let (bytes, resp) = try await session.bytes(for: req)
  let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
  guard (200..<300).contains(code) else {
    throw AppError("Failed to download the update package (HTTP \(code))")
  }

  let totalBytes = max(expectedSize ?? 0, resp.expectedContentLength)
  try? FileManager.default.removeItem(at: zipFile)
  FileManager.default.createFile(atPath: zipFile.path, contents: nil)
  let fh = try FileHandle(forWritingTo: zipFile)
  var received: Int64 = 0
  var chunk = Data()
  chunk.reserveCapacity(65536)
  var lastEmitMs = nowMs()

  do {
    for try await byte in bytes {
      chunk.append(byte)
      if chunk.count >= 65536 {
        try fh.write(contentsOf: chunk)
        received += Int64(chunk.count)
        chunk.removeAll(keepingCapacity: true)
        let now = nowMs()
        if now - lastEmitMs > 180 {
          lastEmitMs = now
          let frac = totalBytes > 0 ? min(0.82, Double(received) / Double(totalBytes) * 0.82) : 0.4
          let mb = String(format: "%.1f MB", Double(received) / 1_048_576.0)
          onProgress("downloading", frac, "Downloading update package (\(mb))…")
        }
      }
    }
    if !chunk.isEmpty {
      try fh.write(contentsOf: chunk)
      received += Int64(chunk.count)
    }
    try fh.close()
  } catch {
    try? fh.close()
    throw error
  }
  return received
}

private func downloadViaCurlFallback(
  downloadUrl: String,
  zipFile: URL,
  expectedSize: Int64?,
  currentVersion: String,
  onProgress: @escaping @Sendable (String, Double, String) -> Void
) async throws -> Int64 {
  guard let parsed = URL(string: downloadUrl), isTrustedMacReleaseUrl(parsed) else {
    throw AppError("Update download URL is not on the official trusted allowlist")
  }
  try? FileManager.default.removeItem(at: zipFile)
  let totalBytes = expectedSize ?? 0
  return try await Task.detached(priority: .userInitiated) {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    proc.arguments = [
      "-fL",
      "--proto", "=https",
      "--proto-redir", "=https",
      "--max-redirs", "5",
      "--http1.1",
      "--retry", "3",
      "--retry-delay", "1",
      "--connect-timeout", "20",
      "--max-time", "240",
      "-A", "MuseSwitcher/\(currentVersion)",
      "-o", zipFile.path,
      "--",
      downloadUrl,
    ]
    let errPipe = Pipe()
    proc.standardOutput = FileHandle.nullDevice
    proc.standardError = errPipe
    try proc.run()

    while proc.isRunning {
      try? await Task.sleep(nanoseconds: 220_000_000)
      if let attrs = try? FileManager.default.attributesOfItem(atPath: zipFile.path),
         let sz = (attrs[.size] as? NSNumber)?.int64Value, sz > 0 {
        let frac = totalBytes > 0 ? min(0.82, Double(sz) / Double(totalBytes) * 0.82) : 0.45
        let mb = String(format: "%.1f MB", Double(sz) / 1_048_576.0)
        onProgress("downloading", frac, "Downloading update package via compatibility channel (\(mb))…")
      }
    }
    proc.waitUntilExit()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    guard proc.terminationStatus == 0 else {
      let errTxt = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let lastLine = errTxt.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
      throw AppError(lastLine.isEmpty ? "Compatibility channel download failed (exit code \(proc.terminationStatus))" : "Compatibility channel download failed: \(lastLine)")
    }
    let attrs = try FileManager.default.attributesOfItem(atPath: zipFile.path)
    return (attrs[.size] as? NSNumber)?.int64Value ?? 0
  }.value
}

private func parseGithubSha256Digest(_ raw: String?) -> String? {
  guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !s.isEmpty else { return nil }
  let hex = s.hasPrefix("sha256:") ? String(s.dropFirst("sha256:".count)) : s
  let hexSet = CharacterSet(charactersIn: "0123456789abcdef")
  guard hex.count == 64 && hex.unicodeScalars.allSatisfy({ hexSet.contains($0) }) else { return nil }
  return hex
}

private func isTrustedMacReleaseUrl(_ url: URL) -> Bool {
  guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
  if host == "github.com" {
    return url.path.hasPrefix("/fallahibagaskara/muse-switcher/releases/download/")
  }
  return host == "objects.githubusercontent.com"
    || host == "release-assets.githubusercontent.com"
}

private func fetchExpectedZipSha256(downloadUrl: String, currentVersion: String) async throws -> String {
  guard let shaUrl = URL(string: "\(downloadUrl).sha256"), isTrustedMacReleaseUrl(shaUrl) else {
    throw AppError("Invalid SHA-256 checksum file URL")
  }
  var req = URLRequest(url: shaUrl)
  req.timeoutInterval = 20
  req.setValue("MuseSwitcher/\(currentVersion)", forHTTPHeaderField: "User-Agent")
  let session = makeUpdaterSession(timeout: 20)
  defer { session.finishTasksAndInvalidate() }
  let (data, resp) = try await session.data(for: req)
  let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
  guard code == 200 else {
    throw AppError("This release has no official .sha256 checksum file (HTTP \(code)); auto-update stopped for safety, download manually from GitHub")
  }
  let text = String(data: data, encoding: .utf8) ?? ""
  let first = text.split(whereSeparator: { $0.isWhitespace }).first.map { String($0).lowercased() } ?? ""
  let hexSet = CharacterSet(charactersIn: "0123456789abcdef")
  guard first.count == 64 && first.unicodeScalars.allSatisfy({ hexSet.contains($0) }) else {
    throw AppError("Official .sha256 checksum file is malformed; auto-update stopped")
  }
  return first
}

func downloadAndPrepareAutoUpdate(
  downloadUrl: String,
  expectedSize: Int64?,
  expectedSha256 expectedSha256Hint: String? = nil,
  currentVersion: String,
  onProgress: @escaping @Sendable (String, Double, String) -> Void
) async throws -> (scriptArgs: [String], targetAppPath: String) {
  guard let url = URL(string: downloadUrl), isTrustedMacReleaseUrl(url) else {
    throw AppError("Update download URL is not a trusted GitHub release URL; blocked")
  }
  guard downloadUrl.lowercased().hasSuffix(".zip") else {
    throw AppError("This release only provides a non-ZIP package. Click \"Go to GitHub\" to install it manually")
  }

  let expectedSha256: String
  if let validHint = parseGithubSha256Digest(expectedSha256Hint) {
    expectedSha256 = validHint
  } else {
    onProgress("downloading", 0.03, "Fetching official SHA-256 checksum…")
    expectedSha256 = try await fetchExpectedZipSha256(downloadUrl: downloadUrl, currentVersion: currentVersion)
  }

  let workDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("muse-switcher-update-\(UUID().uuidString.prefix(8))", isDirectory: true)
  try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
  let zipFile = workDir.appendingPathComponent("update.zip")
  let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
  try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

  onProgress("downloading", 0.05, "Connecting to GitHub to download the update…")

  var downloadedBytes: Int64 = 0
  var lastDownloadErr: Error?

  for attempt in 1...2 {
    do {
      if attempt > 1 {
        onProgress("downloading", 0.08, "Network unstable, retrying download (attempt \(attempt))…")
      }
      let sz = try await downloadViaURLSession(
        url: url,
        zipFile: zipFile,
        expectedSize: expectedSize,
        currentVersion: currentVersion,
        onProgress: onProgress
      )
      if sz >= 100_000 {
        downloadedBytes = sz
        break
      }
      lastDownloadErr = AppError("Downloaded file is incomplete (only \(sz) bytes)")
    } catch {
      lastDownloadErr = error
      try? await Task.sleep(nanoseconds: 700_000_000)
    }
  }

  // Fallback to macOS /usr/bin/curl (--http1.1 + auto-retry) when URLSession hits proxy/TLS issues
  if downloadedBytes < 100_000 {
    onProgress("downloading", 0.12, "TLS direct connection unstable, switching to HTTP/1.1 compatibility channel…")
    do {
      let sz = try await downloadViaCurlFallback(
        downloadUrl: downloadUrl,
        zipFile: zipFile,
        expectedSize: expectedSize,
        currentVersion: currentVersion,
        onProgress: onProgress
      )
      if sz >= 100_000 {
        downloadedBytes = sz
      } else {
        throw AppError("Compatibility channel download incomplete (only \(sz) bytes)")
      }
    } catch {
      try? FileManager.default.removeItem(at: workDir)
      let firstMsg = lastDownloadErr?.localizedDescription ?? ""
      let msg = firstMsg.isEmpty ? error.localizedDescription : "\(firstMsg) (compatibility channel: \(error.localizedDescription))"
      throw AppError(msg)
    }
  }

  onProgress("installing", 0.84, "Verifying update package SHA-256…")
  let zipData = try Data(contentsOf: zipFile, options: .mappedIfSafe)
  let actualSha256 = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
  guard actualSha256 == expectedSha256 else {
    try? FileManager.default.removeItem(at: workDir)
    throw AppError("Update package SHA-256 check failed (expected  \(expectedSha256.prefix(12))…, got  \(actualSha256.prefix(12))…); the file may be damaged or tampered with")
  }

  onProgress("installing", 0.86, "SHA-256 verified, extracting update package…")
  let ditto = Process()
  ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
  ditto.arguments = ["-xk", zipFile.path, extractDir.path]
  try ditto.run()
  ditto.waitUntilExit()
  guard ditto.terminationStatus == 0 else {
    try? FileManager.default.removeItem(at: workDir)
    throw AppError("Failed to extract the update package (exit code \(ditto.terminationStatus))")
  }

  let items = (try? FileManager.default.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: nil)) ?? []
  guard let newApp = items.first(where: { $0.pathExtension == "app" }) else {
    try? FileManager.default.removeItem(at: workDir)
    throw AppError("No .app found in the update package")
  }

  let binPath = newApp.appendingPathComponent("Contents/MacOS/MuseSwitcher").path
  guard FileManager.default.isExecutableFile(atPath: binPath) else {
    try? FileManager.default.removeItem(at: workDir)
    throw AppError("Update package verification failed: missing executable")
  }

  let xattrProc = Process()
  xattrProc.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
  xattrProc.arguments = ["-dr", "com.apple.quarantine", newApp.path]
  try? xattrProc.run()
  xattrProc.waitUntilExit()

  let currentBundle = Bundle.main.bundleURL
  let currentPath = currentBundle.path
  let currentParent = currentBundle.deletingLastPathComponent().path
  let targetAppPath: String
  if currentPath.hasSuffix(".app") && !currentPath.hasPrefix("/Volumes/") && FileManager.default.isWritableFile(atPath: currentParent) {
    targetAppPath = currentPath
  } else if FileManager.default.isWritableFile(atPath: "/Applications") {
    targetAppPath = "/Applications/Muse Switcher.app"
  } else {
    try? FileManager.default.removeItem(at: workDir)
    throw AppError("No write permission for the current directory. Click \"Go to GitHub\" to install manually by overwriting it")
  }

  onProgress("installing", 0.96, "Update verified. Replacing and restarting automatically…")
  let pid = "\(ProcessInfo.processInfo.processIdentifier)"
  return (scriptArgs: [pid, newApp.path, targetAppPath, workDir.path], targetAppPath: targetAppPath)
}

func spawnSwapAndRelaunchHelper(scriptArgs: [String]) throws {
  let innerScript = """
  PID="$1"
  NEW_APP="$2"
  TARGET_APP="$3"
  WORK_DIR="$4"
  echo "[updater] start pid=$PID target=$TARGET_APP"
  for _ in $(seq 1 120); do
    if ! kill -0 "$PID" 2>/dev/null; then break; fi
    sleep 0.15
  done
  sleep 0.25
  BACKUP="${TARGET_APP}.old.$$"
  if [ -e "$TARGET_APP" ]; then
    mv "$TARGET_APP" "$BACKUP" || { echo "[updater] mv target->backup failed"; exit 1; }
  fi
  if mv "$NEW_APP" "$TARGET_APP"; then
    rm -rf "$BACKUP"
  else
    echo "[updater] mv new->target failed, restoring"
    if [ -e "$BACKUP" ]; then mv "$BACKUP" "$TARGET_APP"; fi
    exit 1
  fi
  /usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
  rm -rf "$WORK_DIR"
  sleep 0.35
  /usr/bin/open -n "$TARGET_APP" || /usr/bin/open "$TARGET_APP"
  echo "[updater] relaunched $TARGET_APP"
  rm -f "$0"
  """
  let helperScript = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("muse-updater-\(UUID().uuidString.prefix(8)).sh")
  try innerScript.write(to: helperScript, atomically: true, encoding: .utf8)
  try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helperScript.path)

  // Write updater log to user-private ~/Library/Logs/MuseSwitcher instead of world-writable /tmp
  let logDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/MuseSwitcher", isDirectory: true)
  try? FileManager.default.createDirectory(
    at: logDir,
    withIntermediateDirectories: true,
    attributes: [.posixPermissions: 0o700]
  )
  let logFile = logDir.appendingPathComponent("updater.log")

  // Launch truly detached via nohup so parent app termination never interrupts the swap/relaunch
  let launcher = Process()
  launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
  launcher.arguments = [
    "-c",
    "nohup /bin/sh \"$1\" \"$2\" \"$3\" \"$4\" \"$5\" </dev/null >>\"$6\" 2>&1 &",
    "muse-updater-launcher",
    helperScript.path,
  ] + scriptArgs + [logFile.path]
  launcher.standardInput = FileHandle.nullDevice
  launcher.standardOutput = FileHandle.nullDevice
  launcher.standardError = FileHandle.nullDevice
  try launcher.run()
  launcher.waitUntilExit()
}
