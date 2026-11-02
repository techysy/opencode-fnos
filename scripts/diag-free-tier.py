#!/usr/bin/env python3
"""诊断：为什么免费模型报 "free tier can only be used from within OpenCode"

在飞牛 nas 上以能读数据目录的身份运行（root 或 opencode 用户）：
    python3 diag-free-tier.py

它只读，不改任何东西。
"""
import glob
import json
import os
import sqlite3
import sys
import time
import urllib.error
import urllib.request

DATA = os.environ.get("OPENCODE_DATA_DIR", "/vol4/@appdata/opencode")
SERVER = "https://opencode.ai/console"
CLIENT = "opencode-cli"


def find_db():
    roots = [os.path.join(DATA, "share"), os.path.join(DATA, "data")]
    for root in roots:
        for pat in ("opencode-*.db", "**/opencode-*.db"):
            for f in glob.glob(os.path.join(root, pat), recursive=True):
                if not f.endswith(("-wal", "-shm")):
                    return f
    return None


def http(path, body):
    req = urllib.request.Request(
        SERVER + path,
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "User-Agent": "opencode-cli"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", "replace")
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {"_raw": raw[:200]}
    except Exception as e:
        return 0, {"_error": str(e)}


def get(path, token):
    req = urllib.request.Request(
        SERVER + path,
        headers={"Accept": "application/json", "Authorization": "Bearer " + token, "User-Agent": "opencode-cli"},
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read() or b"{}")
    except Exception as e:
        return {"_error": str(e)}


def main():
    print("== 1. 数据目录 ==")
    print("  DATA:", DATA, "readable:", os.access(DATA, os.R_OK))
    db = find_db()
    print("  db  :", db)
    if not db:
        print("  ✗ 找不到引擎数据库（检查权限 / 目录布局）")
        return 1

    print("\n== 2. credential 表 ==")
    try:
        con = sqlite3.connect("file:" + db + "?mode=ro", uri=True)
        cols = [c[1] for c in con.execute("pragma table_info(credential)")]
        print("  列:", cols)
        rows = con.execute(
            "select id, integration_id, label, method_id, active, value, time_updated from credential"
        ).fetchall()
        print("  行数:", len(rows))
        for cid, iid, label, method, active, value, upd in rows:
            print(f"  - integration={iid!r} label={label!r} method={method!r} active={active}")
            try:
                v = json.loads(value)
                print("    type:", v.get("type"), "| 有 access:", bool(v.get("access")), "| 有 key:", bool(v.get("key")))
                exp = v.get("expires")
                if exp:
                    left = (exp - int(time.time() * 1000)) // 1000
                    print("    expires:", "已过期" if left <= 0 else f"还有 {left}s")
                print("    metadata:", {k: v.get("metadata", {}).get(k) for k in ("email", "orgID", "orgName", "server")})
            except Exception as e:
                print("    ✗ value 解析失败:", e, str(value)[:80])
        kv = con.execute("select key, value from kv where key like '%source%'").fetchall()
        for k, v in kv:
            print("  kv:", k, "=", str(v)[:120])
        con.close()
    except Exception as e:
        print("  ✗ 读取失败:", e)
        return 1

    print("\n== 3. OAuth token 是否还有效 ==")
    try:
        con = sqlite3.connect("file:" + db + "?mode=ro", uri=True)
        row = con.execute(
            "select value from credential where integration_id='opencode' and active=1"
        ).fetchone()
        con.close()
    except Exception:
        row = None
    if not row:
        print("  ✗ 没有 active 的 opencode 凭据 -> 引擎会用 apiKey=public，就是当前报错的原因")
        print("    修复：/var/apps/opencode/cmd/login")
        return 0
    v = json.loads(row[0])
    token = v.get("access")
    if not token:
        print("  ✗ 凭据里没有 access token")
        return 0
    user = get("/api/user", token)
    if user.get("_error"):
        print("  ✗ token 已失效或被拒:", user["_error"])
        print("    （引擎会用 refresh token 自动续期；续期失败则需重新 login）")
    else:
        print("  ✓ token 有效:", {k: user.get(k) for k in ("id", "email") if k in user})
    print("\n== 4. 设备码端点 ==")
    st, d = http("/auth/device/code", {"client_id": CLIENT, "supports_org_scope": True})
    print("  HTTP", st, "| 拿到 user_code:", bool(isinstance(d, dict) and d.get("user_code")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
