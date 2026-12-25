#!/usr/bin/env bash
# 事務局ダイジェストの1件分を標準出力に生成する（追記は呼び出し側/スキルが行う）。
# 第1引数: 滞留と見なす日数（既定3）。
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STALE_DAYS="${1:-3}"
MEMBERS="$ROOT/社員"
CHIKEN="$ROOT/資料/共有知見.md"
today="$(date +%Y-%m-%d)"

age_days() {
  local d="$1" s now
  [[ "$d" =~ ^20[0-9][0-9]-[0-9][0-9]-[0-9][0-9]$ ]] || { printf ''; return; }
  s="$(date -d "$d" +%s 2>/dev/null)" || { printf ''; return; }
  now="$(date +%s)"
  printf '%d' $(( (now - s) / 86400 ))
}

age_tag() {
  local age="$1"
  if [[ -z "$age" ]]; then printf '（経過不明）'
  elif (( age >= STALE_DAYS )); then printf '（滞留 %d日）' "$age"
  else printf '（%d日）' "$age"; fi
}

printf '## %s 事務局ダイジェスト\n\n' "$today"

printf '### 現状\n\n'
printf '```\n'
bash "$ROOT/scripts/lilly-status.sh"
printf '```\n\n'

printf '### 要・人間判断（%d日以上は滞留）\n\n' "$STALE_DAYS"

need=0

# 未レビューの学び（共有知見の ## 未レビュー 節）
if [[ -f "$CHIKEN" ]]; then
  printf '**未レビューの学び（有効化の承認待ち）**\n'
  found=0
  section=""
  while IFS= read -r line; do
    if [[ "$line" == "## "* ]]; then
      case "$line" in
        "## 未レビュー"*) section="u" ;;
        *) section="" ;;
      esac
      continue
    fi
    [[ "$section" == "u" ]] || continue
    [[ "$line" =~ ^20[0-9][0-9]-.*\| ]] || continue
    found=1; need=1
    d="$(printf '%s' "$line" | awk '{print $1}')"
    printf -- '- %s %s\n' "$(age_tag "$(age_days "$d")")" "$line"
  done < "$CHIKEN"
  (( found )) || printf -- '- なし\n'
  printf '\n'
fi

# レビュー待ちの係（下書き・採用の承認待ち）
printf '**レビュー待ちの係（採用の承認待ち）**\n'
found=0
if [[ -d "$MEMBERS/レビュー待ち" ]]; then
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    found=1; need=1
    d="$(git -C "$ROOT" log --diff-filter=A --format=%ad --date=short -- "社員/レビュー待ち/$name" 2>/dev/null | tail -1)"
    printf -- '- %s %s\n' "$(age_tag "$(age_days "$d")")" "$name"
  done < <(find "$MEMBERS/レビュー待ち" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort)
fi
(( found )) || printf -- '- なし\n'
printf '\n'

if (( need == 0 )); then
  printf '承認待ちはありません。\n\n'
fi

printf -- '---\n\n'
