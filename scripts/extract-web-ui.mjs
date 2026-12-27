#!/usr/bin/env node
// 从上游官方发布的 CLI 二进制中提取内嵌的 Rune Web 资源包，供本项目的补丁引擎复用。
//
// 上游 v2.3+ 将 Web UI 从 Solid.js 改为 Rust/WASM 的 Rune Web，源码构建需要
// Rust + wasm-pack + PowerShell；而 fnOS 只需固定版本的官方 Web 资源 + 我们自己的
// 服务端/鉴权补丁，因此直接提取官方二进制中的 AppArchive 既快又一致。
//
// 随后用 docs/i18n-zh-dense.json（由 fnos-i18n-zh 补丁后的 locale 分层生成）
// 覆盖官方 zh.json，保证补齐的中文译文进入最终包；schema 哈希必须一致。
//
// 用法：node scripts/extract-web-ui.mjs <outDir> <version> <x86|arm>
import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs"
import { brotliDecompressSync } from "node:zlib"
import { execFileSync } from "node:child_process"
import os from "node:os"
import path from "node:path"
import { fileURLToPath } from "node:url"

const [outDir, version, arch] = process.argv.slice(2)
if (!outDir || !version || !arch) {
  console.error("usage: node scripts/extract-web-ui.mjs <outDir> <version> <x86|arm>")
  process.exit(1)
}
const binArch = arch === "arm" ? "arm64" : "x64"
const url = `https://github.com/anomalyco/opencode/releases/download/v${version}/opencode-linux-${binArch}.tar.gz`
const root = path.resolve(fileURLToPath(new URL("..", import.meta.url)))
const tmp = mkdtempSync(path.join(os.tmpdir(), "opencode-web-"))
const tarball = path.join(tmp, "opencode.tar.gz")

console.log(`下载官方 Rune Web 资源：${url}`)
execFileSync("curl", ["-fSL", "--retry", "3", "--max-time", "600", "-o", tarball, url], { stdio: "inherit" })
execFileSync("tar", ["-xzf", tarball, "-C", tmp], { stdio: "inherit" })
const bin = readFileSync(path.join(tmp, "opencode"))

// AppArchive 格式（packages/cli/src/app-archive.ts）：
//   [u32 LE: JSON 索引长度] + JSON 索引 {key: [offset, size]} + 各条目的 brotli 字节拼接
const needle = Buffer.from('"index.html":[')
let index = null
let start = -1
let indexLen = 0
let pos = 0
while ((pos = bin.indexOf(needle, pos)) !== -1) {
  let s = pos
  while (s > pos - 100000 && s > 4 && bin[s] !== 0x7b) s--
  if (s <= 4) { pos += 1; continue }
  const len = bin.readUInt32LE(s - 4)
  if (len < 100 || len > 200000 || s + len > bin.length) { pos += 1; continue }
  try {
    const parsed = JSON.parse(bin.subarray(s, s + len).toString("utf8"))
    if (parsed["index.html"] && parsed["app.js"] && parsed["app_bg.wasm"]) {
      start = s; indexLen = len; index = parsed; break
    }
  } catch { /* 不是 AppArchive 索引，继续 */ }
  pos += 1
}
if (!index) throw new Error("未在官方二进制中找到 Rune Web 资源索引")
const body = start + indexLen

mkdirSync(outDir, { recursive: true })
let total = 0
for (const [key, [offset, size]] of Object.entries(index)) {
  const target = path.join(outDir, key)
  mkdirSync(path.dirname(target), { recursive: true })
  const decoded = brotliDecompressSync(bin.subarray(body + offset, body + offset + size))
  writeFileSync(target, decoded)
  total += decoded.length
}
for (const required of ["index.html", "boot.js", "app.js", "app_bg.wasm"]) {
  if (!existsSync(path.join(outDir, required))) throw new Error(`缺少必需资源 ${required}`)
}

// 覆盖中文 dense 目录（含 fnos-i18n-zh 补丁补齐的译文）
const officialZh = JSON.parse(readFileSync(path.join(outDir, "i18n/zh.json"), "utf8"))
const patchedZh = JSON.parse(readFileSync(path.join(root, "docs/i18n-zh-dense.json"), "utf8"))
if (officialZh[0] !== patchedZh[0]) {
  throw new Error(`中文资源 schema 哈希不匹配：官方 ${officialZh[0]} vs 补丁 ${patchedZh[0]}`)
}
writeFileSync(path.join(outDir, "i18n/zh.json"), JSON.stringify(patchedZh))
console.log(`✓ Rune Web 资源就绪：${Object.keys(index).length} 个文件，${(total / 1024 / 1024).toFixed(1)} MB`)
process.exit(0)
