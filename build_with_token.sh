#!/usr/bin/env bash
# 用 GitHub Token 一键：建仓库 → 推代码 → 触发云端编译 → 等 IPA → 下载到本机
# 用法：GITHUB_TOKEN=ghp_xxx bash build_with_token.sh [仓库名]
set -e

TOKEN="${GITHUB_TOKEN:?请设置 GITHUB_TOKEN 环境变量}"
REPO_NAME="${1:-dsh-mobile}"
USERNAME="${GITHUB_USERNAME:-}"

echo "==> 校验 Token"
curl -sf -H "Authorization: Bearer $TOKEN" https://api.github.com/user > /tmp/gh_user.json || { echo "Token 无效"; exit 1; }
if [ -z "$USERNAME" ]; then
  USERNAME=$(python3.11 -c "import json;print(json.load(open('/tmp/gh_user.json'))['login'])")
fi
echo "用户：$USERNAME"

echo "==> 创建仓库（已存在则忽略）"
curl -sf -X POST https://api.github.com/user/repos \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
  -d "{\"name\":\"$REPO_NAME\",\"private\":false}" >/dev/null 2>&1 || echo "仓库已存在或已创建"

echo "==> 推送代码（带 token 的临时远程）"
cd "$(dirname "$0")"
git init -q
git config user.name "DSH Builder"
git config user.email "builder@local"
git add -A
git commit -q -m "build dsh mobile ios" || echo "无新改动"
git remote remove origin 2>/dev/null || true
git remote add origin "https://${TOKEN}@github.com/${USERNAME}/${REPO_NAME}.git"
git branch -M main
git push -q -f origin main

echo "==> 触发工作流"
sleep 3
curl -sf -X POST "https://api.github.com/repos/${USERNAME}/${REPO_NAME}/actions/workflows/build.yml/dispatches" \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
  -d '{"ref":"main"}' || echo "push 已自动触发，无需手动 dispatch"

echo "==> 等待编译完成（最多 10 分钟）"
for i in $(seq 1 40); do
  RUN=$(curl -sf -H "Authorization: Bearer $TOKEN" \
    "https://api.github.com/repos/${USERNAME}/${REPO_NAME}/actions/runs")
  STATUS=$(echo "$RUN" | python3.11 -c "import json,sys; r=json.load(sys.stdin)['workflow_runs']; print(r[0]['status'] if r else 'none')")
  CONC=$(echo "$RUN" | python3.11 -c "import json,sys; r=json.load(sys.stdin)['workflow_runs']; print(r[0]['conclusion'] if r else '')")
  echo "  [$i] status=$STATUS conclusion=$CONC"
  if [ "$STATUS" = "completed" ]; then
    if [ "$CONC" = "success" ]; then break; else echo "编译失败，去 Actions 页看日志"; exit 1; fi
  fi
  sleep 15
done

echo "==> 下载 IPA"
RUN_ID=$(curl -sf -H "Authorization: Bearer $TOKEN" \
  "https://api.github.com/repos/${USERNAME}/${REPO_NAME}/actions/runs" | \
  python3.11 -c "import json,sys;print(json.load(sys.stdin)['workflow_runs'][0]['id'])")
ART=$(curl -sf -H "Authorization: Bearer $TOKEN" \
  "https://api.github.com/repos/${USERNAME}/${REPO_NAME}/actions/runs/${RUN_ID}/artifacts")
DL=$(echo "$ART" | python3.11 -c "import json,sys; a=json.load(sys.stdin)['artifacts']; print(a[0]['archive_download_url'] if a else '')")
if [ -z "$DL" ]; then echo "未找到 IPA 制品"; exit 1; fi
curl -sfL -H "Authorization: Bearer $TOKEN" "$DL" -o /workspace/DSHMobile-ipa.zip
unzip -oq /workspace/DSHMobile-ipa.zip -d /workspace/
echo "✅ IPA 已下载：/workspace/DSHMobile-unsigned.ipa"
echo "   用 AltStore / Sideloadly 签名后装 iPhone"
