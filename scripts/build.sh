#!/usr/bin/env bash
# OpenCode 飞牛打包脚本 — fnpack build + 交付
#
# 用法（在项目根目录运行）：
#   bash scripts/build.sh                          # 用当前 app/bin 二进制直接打包
#   BUILD_AUTO=1 bash scripts/build.sh             # 跳过确认（CI 用）
#   bash scripts/build.sh --from-source            # 从源码全量构建引擎
#   UPSTREAM_VERSION=2.0.13 bash scripts/build.sh --from-source
#
# 前置条件：
#   - app/bin/opencode  官方引擎二进制（--from-source 时自动构建）
#   - bun 1.4.4+        v2.6.7 必需（可用 BUN_BIN 指定路径）
#   - node              v2.3+ 提取 Rune Web 资源用
#   - fnpack >= 1.2.4
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# 应用标识：fnOS 要求 fpk 文件名前缀必须等于它，因此全局只在此处解析一次
APPNAME=$(sed -n 's/^appname[[:space:]]*=[[:space:]]*\([^[:space:]]*\)/\1/p' "$ROOT/manifest" | head -1)
[ -n "$APPNAME" ] || { echo "ERROR: 无法从 manifest 解析 appname" >&2; exit 1; }
FPK_DIR="${FPK_DELIVER_DIR:-/vol1/1000/fnOS App/fpk/${APPNAME}}"
OLDFPK_DIR="${FPK_OLD_DIR:-/vol1/1000/fnOS App/fpk/oldfpk}"
UPSTREAM_VERSION="${UPSTREAM_VERSION:-$(tr -d '[:space:]' < "$ROOT/VERSION" 2>/dev/null || echo 2.0.12)}"
ARCH="${ARCH:-x86}"

# ARCH 决定：上游构建目标目录 + manifest 的 platform 字段
# 注意：fnOS 只接受 x86 / arm / loongarch / risc-v / all
case "$ARCH" in
    x86|x86_64) BIN_ARCH="linux-x64";   PLATFORM="x86" ;;
    arm|arm64)  BIN_ARCH="linux-arm64"; PLATFORM="arm" ;;
    *) echo "ERROR: 不支持的架构 $ARCH（可选 x86 / arm）" >&2; exit 1 ;;
esac

# --- 可选：从源码全量构建引擎 ---
if [ "${1:-}" = "--from-source" ]; then
    WORK="${WORK:-/tmp/opencode-build}"
    echo "=== 从源码构建 OpenCode v${UPSTREAM_VERSION} ==="
    rm -rf "$WORK"; mkdir -p "$WORK/src"

    # 用 tarball 而非 git clone：体积更小、速度快，且无需完整历史
    curl -fSL --retry 3 -o "$WORK/opencode.tar.gz" \
        "https://codeload.github.com/anomalyco/opencode/tar.gz/refs/tags/v${UPSTREAM_VERSION}"
    tar xzf "$WORK/opencode.tar.gz" -C "$WORK/src" --strip-components=1

    echo "--- 应用飞牛适配补丁 ---"
    # fnos-adaptation:      CSP 加 frame-ancestors，允许被飞牛桌面跨源 iframe 嵌入
    # fnos-session-cookie:  iframe 发不了 Basic 认证头，且页面加载后会把 ?auth_token=
    #                       从地址栏抹掉；改为首次访问下发 HttpOnly Cookie，后续请求凭
    #                       Cookie 认证，解决「登录不进去 / 刷新即掉登录」
    for p in fnos-adaptation fnos-session-cookie fnos-noauth fnos-custom-provider fnos-i18n-zh; do
        (cd "$WORK/src" && patch -p1 --forward < "$ROOT/docs/patches/${p}.patch")
    done

    echo "--- 安装依赖 ---"
    (cd "$WORK/src" && \
        BUN_TMPDIR="$WORK/tmp" BUN_INSTALL_CACHE_DIR="$WORK/bun-cache" \
        "${BUN_BIN:-bun}" install --ignore-scripts)

    echo "--- 构建引擎（内嵌 Web UI） ---"
    # 本地迭代可用 OPENCODE_BIN_SOURCE 指定已编译好的引擎，跳过耗时的源码构建。
    # 注意：该引擎必须已经打好 docs/patches/ 下的补丁，否则功能会缺失。
    if [ -n "${OPENCODE_BIN_SOURCE:-}" ]; then
        [ -x "${OPENCODE_BIN_SOURCE}" ] || { echo "ERROR: OPENCODE_BIN_SOURCE 不可执行：${OPENCODE_BIN_SOURCE}" >&2; exit 1; }
        mkdir -p "$ROOT/app/bin"
        cp "${OPENCODE_BIN_SOURCE}" "$ROOT/app/bin/opencode"
        echo "✓ 引擎已复用（${OPENCODE_BIN_SOURCE}）"
        SKIP_ENGINE_BUILD=1
    else
    # 用 git init 提供 build 脚本需要的分支信息（tarball 不含 .git）
    (cd "$WORK/src" && git init -q . 2>/dev/null || true)
    # v2.3+ 的 Web UI 为 Rune Web（Rust/WASM），本地无 Rust 工具链时从官方
    # CLI 发布包提取 Web 资源并覆盖中文 dense catalog。
    if [ -z "${OPENCODE_WEB_DIR:-}" ]; then
        node "$ROOT/scripts/extract-web-ui.mjs" "$WORK/web" "$UPSTREAM_VERSION" "$ARCH"
        export OPENCODE_WEB_DIR="$WORK/web"
    fi
    (cd "$WORK/src/packages/cli" && \
        OPENCODE_CHANNEL=local OPENCODE_VERSION=local \
        BUN_TMPDIR="$WORK/tmp" BUN_INSTALL_CACHE_DIR="$WORK/bun-cache" \
        "${BUN_BIN:-bun}" run script/build.ts --single --skip-install)

    mkdir -p "$ROOT/app/bin"
    cp "$WORK/src/packages/cli/dist/cli-${BIN_ARCH}/bin/opencode" "$ROOT/app/bin/opencode"
    echo "✓ 引擎已构建（${BIN_ARCH}）"
    fi
fi

# --- 依赖准备 ---
mkdir -p "$ROOT/app/bin"

# 复用已编译引擎（本地迭代用）：显式给出路径即覆盖 app/bin/opencode。
# 用途：只改打包配置/向导时，不必重建 200MB+ 的引擎。
# 注意：该引擎必须已包含 docs/patches/ 下的补丁。
if [ -n "${OPENCODE_BIN_SOURCE:-}" ]; then
    [ -x "${OPENCODE_BIN_SOURCE}" ] || { echo "ERROR: OPENCODE_BIN_SOURCE 不可执行：${OPENCODE_BIN_SOURCE}" >&2; exit 1; }
    cp "${OPENCODE_BIN_SOURCE}" "$ROOT/app/bin/opencode"
    echo "✓ 引擎已复用：${OPENCODE_BIN_SOURCE}"
fi

if [ ! -x "$ROOT/app/bin/opencode" ]; then
    echo "ERROR: app/bin/opencode 缺失。请先运行：bash scripts/build.sh --from-source" >&2
    exit 1
fi

# 补丁自检：引擎里必须能找到 cookie 认证与 CSP 补丁的痕迹，
# 避免复用了旧引擎却发出功能缺失的包（曾因此误发）。
# 注意：脚本开了 pipefail，`strings | grep -q` 会因 grep 提前退出导致 SIGPIPE，
# 从而误判为「找不到」。所以先把 strings 输出落盘再 grep。
ENGINE_STRINGS="$(mktemp)"
strings -n 8 "$ROOT/app/bin/opencode" > "$ENGINE_STRINGS" 2>/dev/null || true
if ! grep -q "opencode_auth_token" "$ENGINE_STRINGS"; then
    rm -f "$ENGINE_STRINGS"
    echo "ERROR: app/bin/opencode 缺少 session-cookie 补丁（疑似复用了旧引擎）" >&2
    echo "       请用 --from-source 重新构建" >&2
    exit 1
fi
if ! grep -q "frame-ancestors" "$ENGINE_STRINGS"; then
    rm -f "$ENGINE_STRINGS"
    echo "ERROR: app/bin/opencode 缺少 CSP frame-ancestors 补丁" >&2
    exit 1
fi

if ! grep -q "OPENCODE_DISABLE_AUTH" "$ENGINE_STRINGS"; then
    rm -f "$ENGINE_STRINGS"
    echo "ERROR: app/bin/opencode 缺少免密模式补丁（fnos-noauth）" >&2
    echo "       请用 --from-source 重新构建" >&2
    exit 1
fi
rm -f "$ENGINE_STRINGS"

chmod +x "$ROOT/app/bin/"* 2>/dev/null || true

# --- 同步版本号与 platform ---
bash "$ROOT/scripts/sync-version.sh"
if grep -qE '^platform[[:space:]]*=' "$ROOT/manifest"; then
    sed -i "s/^platform[[:space:]]*=.*/platform              = ${PLATFORM}/" "$ROOT/manifest"
else
    sed -i "/^version/a platform              = ${PLATFORM}" "$ROOT/manifest"
fi
echo "✓ platform = ${PLATFORM}"

echo "📦 即将打包：${APPNAME} v${UPSTREAM_VERSION} (${PLATFORM})"

# --- 校验：桌面入口与安装期凭据注入的约定 ---
# 凭据在【安装时】由向导提供（wizard_auth_password，用户名固定 opencode），
# 由 cmd/install_callback 写入 ${DATA_DIR}/credentials 并改写 ui/config 的 token。
# 因此包内 ui/config 的 token 只是占位值，这里校验的是“链路是否完整”：
#   app/ui/config 存在且带 auth_token 占位
#   wizard/install 提供账号密码字段
#   cmd/install_callback 会调用 opencode_apply_token
if [ -f "$ROOT/app/ui/config" ]; then
    python3 - "$ROOT" <<'PYEOF'
import json, re, sys, os
root = sys.argv[1]

cfg = json.load(open(os.path.join(root, "app/ui/config")))
entry = list(cfg[".url"].values())[0]
url = entry.get("url", "")
if "auth_token=" not in url:
    sys.exit("ERROR: app/ui/config 的 url 缺少 auth_token 占位")

wiz = json.load(open(os.path.join(root, "wizard/install")))
fields = set()
for st in wiz:
    for it in st.get("items", []):
        if it.get("field"):
            fields.add(it["field"])
if "wizard_auth_password" not in fields:
    sys.exit("ERROR: wizard/install 缺少密码字段（wizard_auth_password）")
if "wizard_auth_password_confirm" not in fields:
    sys.exit("ERROR: wizard/install 缺少确认密码字段（wizard_auth_password_confirm）")

cb = open(os.path.join(root, "cmd/install_callback"), encoding="utf-8").read()
if "opencode_apply_token" not in cb:
    sys.exit("ERROR: cmd/install_callback 未注入 auth_token（缺 opencode_apply_token）")
if "opencode_save_credentials" not in cb:
    sys.exit("ERROR: cmd/install_callback 未保存向导凭据")

lib = open(os.path.join(root, "cmd/_lib.sh"), encoding="utf-8").read()
for fn in ("opencode_apply_token", "opencode_make_token", "opencode_save_credentials"):
    if fn + "()" not in lib:
        sys.exit("ERROR: cmd/_lib.sh 缺少函数 " + fn)

print("✓ 凭据链路完整（wizard -> install_callback -> ui/config）")
PYEOF
fi

if [ "${BUILD_AUTO:-0}" != "1" ]; then
    read -r -p "确认打包? [y/N] " ans
    [[ "$ans" =~ ^[Yy]$ ]] || { echo "已取消"; exit 1; }
fi

# --- fnpack build ---
cd "$ROOT"
rm -f "$APPNAME.fpk"
# fnpack >= 1.3 要求本地开发者证书；无证书时用 --nosign 仅影响本地调试包
FNPACK_SIGN_FLAG=""
if fnpack cert status 2>&1 | /usr/bin/grep -q "not configured"; then
    FNPACK_SIGN_FLAG="--nosign"
    echo "✓ 未配置开发者证书，使用 --nosign（本地调试）"
fi
fnpack build $FNPACK_SIGN_FLAG >/dev/null
[ -f "$APPNAME.fpk" ] || { echo 'ERROR: 打包失败（未生成 $APPNAME.fpk）' >&2; exit 1; }

OUT="${APPNAME}-${UPSTREAM_VERSION}-${PLATFORM}.fpk"
mv "$APPNAME.fpk" "$OUT"
echo "✓ 构建完成：$OUT ($(du -h "$OUT" | cut -f1))"

# --- 生成校验和 ---
mkdir -p "$ROOT/dist"
mv "$OUT" "$ROOT/dist/$OUT"
(cd "$ROOT/dist" && sha256sum "$OUT" > "SHA256SUMS-${PLATFORM}")
echo "✓ 校验和：$(cat "$ROOT/dist/SHA256SUMS-${PLATFORM}")"

# --- 交付（仅本地环境存在该路径时）---
if [ -d "$(dirname "$FPK_DIR")" ]; then
    mkdir -p "$FPK_DIR" "$OLDFPK_DIR"
    # 同名旧包先归档，避免覆盖后无法回滚
    if [ -f "$FPK_DIR/$OUT" ]; then
        mv "$FPK_DIR/$OUT" "$OLDFPK_DIR/$OUT"
        echo "✓ 同名旧包已归档：$OLDFPK_DIR/$OUT"
    fi
    cp "$ROOT/dist/$OUT" "$FPK_DIR/"
    echo "✓ 已交付：$FPK_DIR/$OUT"
fi

echo "✅ 全部完成"
