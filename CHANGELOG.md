# CHANGELOG / 更新日志

本项目版本号**跟随上游 OpenCode 官方版本**。

---

## v2.6.7 (2026-12-28)

跟随上游 **v2.2.5 → v2.6.7**（跨度 2.3/2.4/2.5/2.6 系列）。这次是 v2 以来
**架构变化最大的一次升级**：Web UI 由 Solid.js 改为 Rust/WASM 的 **Rune Web**，
桌面端从 TypeScript 迁到 Rust，i18n 改为分层 locale JSON + dense web catalog。

### 💥 构建链路变化

- **bun 1.4.4**，引擎产物 295 MB（内嵌 Rune Web 资源，58.4 MB 解压体积）
- **Web UI 不再由 `bun run build` 产出**：上游要求 Rust + wasm-pack + PowerShell 构建
  Rune Web。本项目新增 `scripts/extract-web-ui.mjs`，从同版本官方 CLI 发布包中
  提取内嵌的 AppArchive，再用 `docs/i18n-zh-dense.json` 覆盖中文 dense catalog，
  经 `OPENCODE_WEB_DIR` 交给补丁后的引擎构建（CI 与本地 `build.sh --from-source`
  均已接入，无需安装 Rust 工具链）
- 上游 `authorization.ts` 移除了同源会话 Cookie 逻辑，改用签名会话 token；
  `fnos-session-cookie` 相应简化为读取 `request.cookies[opencode_auth_token]`，
  不再需要会话密钥绑定

### 🔧 补丁重做

| 补丁 | 变化 |
| :--- | :--- |
| `fnos-adaptation` | CSP 新增 `media-src blob:`，`frame-ancestors *` 续加 |
| `fnos-noauth` | 免密判定位置随上游代码移动，逻辑不变 |
| `fnos-session-cookie` | 适配 `queryParam()` / `request.cookies`；仍 `SameSite=None` |
| `fnos-custom-provider` | `Config.Patch` 新增 `agents` / `experimental`，`providers` 写入改走 `editConfigJson` |
| `fnos-i18n-zh` | 目标改为 `packages/desktop/crates/opencode-i18n/locales/fill/zh.json`；上游已内置 3739/3972 中文，补齐剩余 **238 条**（含 2 条旧译复用），达 **3972/3972** |

### 📋 实测记录

| 项目 | 结果 |
| :--- | :--- |
| 补丁应用 | ✅ 5 个补丁在纯净 v2.6.7 源码上按序零冲突，结果与手工补丁树完全一致 |
| 引擎构建 | ✅ bun 1.4.4，295 MB，内嵌 286 个 Rune Web 资源 |
| 鉴权 | ✅ 无凭据 401 / Basic 200 / `?auth_token=` 200 |
| 跨源 iframe | ✅ 下发 `SameSite=None` Cookie；跨源 Cookie 200；坏 Cookie 401 |
| 免密模式 | ✅ `OPENCODE_DISABLE_AUTH=1` 时无凭据 200 |
| 自定义供应商 | ✅ `PATCH /api/experimental/config` 204 并写入配置 |
| CSP / 中文 | ✅ `frame-ancestors *`；`/i18n/zh.json` 4303 条 dense 条目正常加载 |

---

## v2.2.5 (2026-11-03)

跟随上游 **v2.0.32 → v2.2.5**（跳过 2.1.x/2.2.0-2.2.4）。引擎与 Web UI 全部重建；
bun 要求 1.4.2 → **1.4.4**；产物增大到 259 MB（上游新增 Office 预览引擎）。

### 🔧 补丁变化（5 个补丁中 3 个重做、1 个瘦身、1 个不变）

- **`fnos-adaptation`**：上游 CSP 继续加码（`frame-src` / `object-src`），
  `frame-ancestors *` 在新串末尾续加
- **`fnos-custom-provider` 瘦身**：上游 **删除了「自定义供应商」UI 表单**
  （`credentials/dialog.tsx` 整个移除），只剩 schema + core 的 providers 写入支持。
  保留服务端补丁：飞牛用户仍可通过 `PATCH /api/experimental/config` 添加自定义供应商
  （UI 层可后续用配置文件方式补回）
- **`fnos-i18n-zh` 重做**：上游文案键 946 → **1206**（新增 336、删除 76），
  zh 文案按新键序重建，**1206/1206 全覆盖**
  - 上游仍只译了 796 条；我们补齐其余 410 条（语音通话、用量/预算面板、
    收件箱侧栏、服务器连接、Claude Code 登录、第三方声明等）
- `fnos-noauth` / `fnos-session-cookie`：上游鉴权代码未变，补丁内容不变
  （仅 hunk 位置随代码移动）

### ⚠️ 升级注意

- 上游 v2.1+ 的**「添加自定义供应商」按钮已移除**（官方 Console 流程替代）。
  飞牛版依赖此功能的话，暂用 `opencode.json` 手工配置或 API 写入；
- 引擎体积 225 → 259 MB（Office 文档预览的 wasm 引擎内嵌）。

### 📋 实测记录

| 项目 | 结果 |
| :--- | :--- |
| 引擎构建 | ✅ bun 1.4.4，产物 259 MB（`cli-linux-x64`） |
| 补丁应用 | ✅ 5 个补丁在纯净 v2.2.5 源码上零 fuzz、零 offset |
| 鉴权 | ✅ 无凭据 401 / Basic 200 / `?auth_token=` 200 |
| 跨源 iframe | ✅ Cookie 单独可用（SameSite=None）；坏 Cookie 401 |
| 免密模式 | ✅ `OPENCODE_DISABLE_AUTH=1` 时无凭据 200 |
| 自定义供应商 | ✅ `PATCH /api/experimental/config` 204 并写入配置 |
| 中文界面 | ✅ zh 1206/1206 键全覆盖，已打进 Web UI 产物 |

---

## v2.0.32 (2026-10-17)

跟随上游 **v2.0.12 → v2.0.32**（跨 20 个上游版本）。引擎与 Web UI 全部重建，
5 个飞牛补丁按新上游代码重做。

### 🔧 上游变化带来的补丁重做

- **鉴权中间件重写**：上游新增 `credentialFromRequest` / `authorizedSessionCookie` /
  `challengeRequest`，并把 `dispatch()` 提前到 `authorizationLayer` 之前直接鉴权
  - `fnos-noauth` 的「免密放行」改为在 `authorizedRequest()` 里判定
    `ServerAuth.required(config)`。上游 `dispatch()` 会绕过 layer 直接调它，
    只改 layer 会导致免密模式下依然 401
  - `fnos-session-cookie` 的 `?auth_token=` Cookie 改为从 `request.cookies` 读取
    （上游已把 Cookie 解析成对象，不再手写 `parseCookies`）
- **上游自带会话 Cookie**：v2.0.32 会下发签名 Cookie `opencode_session_<port>`，
  但**只接受同源请求**（防止同主机其他端口复用）。飞牛桌面是**跨源 iframe**，
  同源判断会直接失效。补丁保留「会话本身仍受密码保护」：
  校验时把会话密钥绑定到本机密码的 SHA-256，密码不同（即另一个应用）的实例签名对不上。
- **Cookie 属性 `SameSite=Lax` → `None`**：跨站 iframe 里只有 `SameSite=None`
  的 Cookie 才会被发送，`Lax` 会让 iframe 内刷新回到 401。Cookie 值仍是浏览器
  地址栏里已有的 token，且 `HttpOnly`，不额外泄露凭据。
- **CSP 增加 `frame-ancestors *`**：上游 CSP 新增 `worker-src`，补丁在新串上续加。
- **自定义供应商**：`Config.Patch` 从「必填 shell」改为 `optional` 的
  `shell` + `providers`；前端改用上游新 hook `useServerSDK()`。
- **中文翻译重做**：上游 947 个文案键中，本项目补齐 **946 个**
  （仅 `command.category.mcp` 保持原文缩写）。v2.0.12 的 418 条手写译文全部保留，
  新增 155 条翻译（OpenCode Console / Go 登录、ChatGPT 套餐、SSH 服务器、
  三方声明、账号管理等）。

### 📋 实测记录

| 项目 | 结果 |
| :--- | :--- |
| 引擎构建 | ✅ bun 1.4.3，产物 225 MB（`cli-linux-x64`） |
| 补丁应用 | ✅ 5 个补丁在纯净 v2.0.32 源码上**零 fuzz、零 offset** |
| 类型生成 | ✅ `packages/client generate` 产出 `providers` 字段 |
| 鉴权 | ✅ 无凭据 401 / Basic 200 / `?auth_token=` 200 |
| 跨源 iframe | ✅ 带外站 `Origin` 的已认证请求 200；Cookie 单独可用，坏 Cookie 401 |
| 免密模式 | ✅ `OPENCODE_DISABLE_AUTH=1` 时无凭据 200 |
| 自定义供应商 | ✅ `PATCH /api/experimental/config` 写入 `provider.<id>` 并保留其余配置 |
| 中文界面 | ✅ zh 文案已打进 Web UI 产物 |

---

## v2.0.12 (2026-09-21)

对应官方 OpenCode **v2.0.12**。**架构重构：改用官方原生 Web UI，不再需要 ttyd。**

### 💥 破坏性变更

- **界面方案重写**：从「TUI + ttyd 网页终端」改为**官方原生 Web UI**
  - 引擎新增的 `opencode serve` 直接提供 Solid.js SPA（含 PWA）
  - **移除 ttyd 依赖**（可选二进制与手写的 748 KB 页面一并删除）
  - 界面由上游构建产出，**跟随上游自动升级**，本项目不再维护页面
- **对上游的补丁从 3 处减到 1 处**：
  - ❌ 移除「放宽 bun 版本约束」（v2 直接用 bun 1.4.2）
  - ❌ 移除「静态资源免鉴权」（改用上游自带的 `?auth_token=`）
  - ✅ 仅保留「CSP 增加 `frame-ancestors *`」（跨源 iframe 必需）
- **鉴权模型变化**：v2 默认强制鉴权（未设密码也会随机生成）
  - 密码在**安装向导**中填写（用户名固定 `opencode`，引擎硬编码；留空自动生成）
  - 存于 `/vol4/@appdata/opencode/credentials`，由 `cmd/install_callback` 自动同步到
    `app/ui/config` 的 `?auth_token=`，桌面图标点开即自动登录
  - 构建脚本与 CI 强制校验整条凭据链路完整
  - **会话 Cookie**：首次带 `?auth_token=` 访问时下发 HttpOnly Cookie。
    因为页面加载后会把 token 从地址栏抹掉，iframe 内刷新/跳转会丢鉴权，
    表现为「登录不进去」。现在后续请求凭 Cookie 自动认证。
  - **密码二次确认**：安装向导新增「确认密码」，两次不一致会中止安装。
  - **免费模型登录**：新增 `cmd/login`，一键登录 OpenCode 账号解锁官方免费模型。
    没登录时引擎会发 `apiKey="public"`，服务端拒绝并报
    「free tier can only be used from within OpenCode」。
    （不用 `opencode auth login`：它的 TUI 输出被缓冲，管道里读不到验证码；
    改为直接调 API + 按引擎 schema 写 SQLite。）
  - **免密模式**：安装向导新增「不设置密码（免密访问）」开关。
    开启后引擎完全不鉴权（`OPENCODE_DISABLE_AUTH=1` -> `ServerAuth.Config.layer`），
    桌面点开图标直接进，不弹登录框。
  - 免密开关用 `switch` 类型；注意 fnpack 不接受布尔值的 `initValue`，
    否则整个包会以 `install is not valid` 失败（CI 已加校验拦住）。

### ✨ 功能

- 🖥️ **官方原生 Web UI**：Solid.js SPA，非重制界面
- 🖱️ **飞牛桌面集成**：桌面图标一键打开，`appname=opencode`
- 🌐 **短地址访问**：<http://opencode.techysy.fnos.net/> 直达
- 📡 **实时通道用 SSE**：事件流为 Server-Sent Events（带心跳、`X-Accel-Buffering: no`），
  对 iframe 与反向代理比 WebSocket 更友好
- 🔒 **数据隔离**：独立系统用户 `opencode`，数据存于 `/vol4/@appdata/opencode/`
- 🗂️ **XDG 目录隔离**：config/data/cache/state 全部指向应用数据目录
- 🤝 **可与其他版本共存**：端口 **19282**，与 mimocode(19280/19281) 互不冲突
- 📜 **安装协议授权向导**：首次安装需勾选同意 7 项条款
- 🎨 **品牌化**：OpenCode 图标（64/128/256 三档）
- 🧭 **不写死卷路径**：`cmd/_lib.sh` 自动推导，兼容不同 fnOS 部署布局

### 🔧 其他

- **构建链路更新**：构建入口从 `packages/opencode` 移到 `packages/cli`；
  bun 要求 1.3.14 → **1.4.2**；产物 `dist/cli-linux-x64/bin/opencode`（214 MB）
- **CI 更新**：bun 固定 1.4.2；新增凭据链路完整性校验；
  移除 ttyd 与页面语法校验；新增「不应包含 bin/ttyd」的负向校验
- **`check-upstream.sh` 修复**：v2 上游**只打 tag、不建 release**，
  旧脚本查 releases API 会漏检；现同时查询 releases 与 tags

### 📋 实测记录

| 项目 | 结果 |
| :--- | :--- |
| 构建 | ✅ `packages/cli` 构建通过，产物 214 MB |
| 启动 | ✅ `cmd/main start/stop/status/restart` 全通过 |
| 鉴权 | ✅ 无凭据 401 / 正确凭据 200 / 错误凭据 401 |
| iframe | ✅ `?auth_token=` 返回 200，`<title>OpenCode</title>` |
| SSE | ✅ 收到 `server.connected` 与心跳 |
| CSP | ✅ 响应头含 `frame-ancestors *` |
| 包内容 | ✅ 仅 `bin/opencode`（无 ttyd）、无 v1 遗留 `web/` |

> 详见 [`docs/v2-migration-feasibility.md`](docs/v2-migration-feasibility.md)

### 🐛 修复：fpk 文件名必须等于 appname

原先文件名保持 `opencode-tui-*` 而 `appname = opencode`，导致 fnOS 应用中心
报 **「不符合系统要求」** 拒绝安装（与架构、代码均无关）。

fnOS 硬性要求 **fpk 文件名前缀 = manifest 的 appname**，因此文件名改回
以 appname 开头：`opencode-2.0.12-x86.fpk` / `opencode-2.0.12-arm.fpk`。

- 构建脚本与 CI 均改为从 `appname` 派生文件名
- CI 新增校验：文件名前缀必须与 appname 一致（不一致直接失败）
- `deliver-fpk.sh` 同步适配

> 短地址 <http://opencode.techysy.fnos.net/> 不受影响（由 appname 决定）。

### ⚠️ 升级说明

v1 与 v2 实现不同，需**卸载重装**：

1. 应用中心卸载旧版（1.18.x）
2. 安装 `opencode-2.0.12-*.fpk`
3. 应用标识 `oc` 与端口 19282 不变，数据目录 `/vol4/@appdata/opencode/` 保留

---

## v1.18.31 (2026-09-14) — 已废弃

> ⚠️ **此版本已废弃**。v2 起改用官方原生 Web UI，v1 的「TUI + ttyd」方案不再维护。

首个飞牛（fnOS）发布版，对应官方 OpenCode **v1.18.31**。

### ✨ 功能

- 🖥️ **官方原版 TUI**：直接使用官方 `opencode` 二进制的 TUI（终端界面）
- 🌐 **网页终端接入**：通过 ttyd 1.7.7 把 TUI 包装为网页终端
- 🖱️ **飞牛桌面集成**：桌面图标一键打开，`appname=oc`
- 🔒 **数据隔离**：独立系统用户 `oc`，数据存于 `/vol4/@appdata/opencode/`
- 🗂️ **XDG 目录隔离**
- 🤝 **可与其他版本共存**：端口 **19282**
- 📜 **安装协议授权向导**
- 📋 **iframe 剪贴板修复**：三级降级 + 右键复制
- 🎨 **品牌化**：OpenCode 图标 + 固定页面标题
- 🧭 **不写死卷路径**

### 🔧 对上游的适配（3 处）

见 [`docs/patches/fnos-adaptation.patch`](docs/patches/fnos-adaptation.patch)
（v2 已精简为 1 处）。
