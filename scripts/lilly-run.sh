#!/usr/bin/env bash
# Lilly 常時稼働 Stage 1 のローカルランナー。
# OS のスケジューラ（Windows タスク等）が毎日1回これを呼ぶ想定。
# 事務局ダイジェストを1件、資料/事務局ダイジェスト.md に追記する。
# ローカルのみ。commit も push もしない（クライアント由来データを無人で外部に出さないため）。
# 承認待ちがあれば、次にあなたが Lilly を開いたとき、ダイジェストで一目で分かる。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STALE_DAYS="${1:-3}"
bash "$ROOT/scripts/lilly-digest.sh" "$STALE_DAYS" >> "$ROOT/資料/事務局ダイジェスト.md"
