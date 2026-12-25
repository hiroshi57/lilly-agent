#!/usr/bin/env bash
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MEMBERS="$ROOT/社員"
DELIV="$ROOT/成果物"
CHIKEN="$ROOT/資料/共有知見.md"

dirs_under() {
  local dir="$1"
  [[ -d "$dir" ]] || return 0
  find "$dir" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort
}

files_matching() {
  local dir="$1"
  [[ -d "$dir" ]] || return 0
  find "$dir" -maxdepth 1 -type f -name '*検品結果*.md' -print 2>/dev/null | sort
}

line_count() {
  local file="$1" pattern="$2"
  [[ -f "$file" ]] || { printf '0'; return; }
  awk -v pat="$pattern" '$0 ~ pat { n++ } END { print n+0 }' "$file"
}

# JSON string escape via bash native substitution (multibyte-safe; no sed).
json_string() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}
json_array() {
  local first=1 item
  printf '['
  for item in "$@"; do
    ((first)) || printf ','
    first=0
    printf '"%s"' "$(json_string "$item")"
  done
  printf ']'
}

active=()
review_waiting=()
retired=()
if [[ -d "$MEMBERS" ]]; then
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    [[ "$name" == "レビュー待ち" || "$name" == "退職" ]] && continue
    [[ -f "$MEMBERS/$name/職務記述書.md" ]] && active+=("$name")
  done < <(dirs_under "$MEMBERS")
fi
while IFS= read -r name; do [[ -n "$name" ]] && review_waiting+=("$name"); done < <(dirs_under "$MEMBERS/レビュー待ち")
while IFS= read -r name; do [[ -n "$name" ]] && retired+=("$name"); done < <(dirs_under "$MEMBERS/退職")

pending_approval=0
approved_unprocessed=0
processed=0
while IFS= read -r file; do
  [[ -n "$file" ]] || continue
  if grep -q '^事務局処理済み:' "$file"; then
    ((processed+=1))
  elif grep -q '^承認済み:' "$file"; then
    ((approved_unprocessed+=1))
  else
    ((pending_approval+=1))
  fi
done < <(files_matching "$DELIV")

unreviewed=0
learning_active=0
if [[ -f "$CHIKEN" ]]; then
  section=""
  while IFS= read -r line; do
    if [[ "$line" == "## "* ]]; then
      case "$line" in
        "## 未レビュー"*) section="unreviewed" ;;
        "## 有効"*) section="active" ;;
        *) section="" ;;
      esac
      continue
    fi
    [[ "$line" =~ ^20[0-9][0-9]-.*\| ]] || continue
    case "$section" in
      unreviewed) ((unreviewed+=1)) ;;
      active) ((learning_active+=1)) ;;
    esac
  done < "$CHIKEN"
fi

memo_json=""
for name in ${active[@]+"${active[@]}"}; do
  count="$(line_count "$MEMBERS/$name/改善メモ.md" '^-? *20[0-9][0-9]-')"
  [[ -n "$memo_json" ]] && memo_json+=","
  memo_json+="\"$(json_string "$name")\": $count"
done

changes=()
if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  while IFS='|' read -r date kind name; do
    [[ -n "$date" && -n "$kind" && -n "$name" ]] || continue
    changes+=("$date $kind $name")
    ((${#changes[@]} >= 10)) && break
  done < <(
    git -C "$ROOT" log --diff-filter=AD --name-status --format='COMMIT|%ad' --date=short -- 社員 2>/dev/null |
    awk -F '\t' '
      /^COMMIT\|/ { date=substr($0,8); next }
      /^[AD]\t/ && $0 ~ /\/職務記述書\.md$/ {
        kind=substr($0,1,1)=="A" ? "増" : "減"
        path=substr($0,3)
        sub(/^社員\//,"",path); sub(/\/職務記述書\.md$/,"",path)
        print date "|" kind "|" path
      }'
  )
fi

if [[ "${1:-}" == "--json" ]]; then
  printf '{'
  printf '"active":'; json_array ${active[@]+"${active[@]}"}
  printf ',"review_waiting":'; json_array ${review_waiting[@]+"${review_waiting[@]}"}
  printf ',"retired":'; json_array ${retired[@]+"${retired[@]}"}
  printf ',"work":{"pending_approval":%d,"approved_unprocessed":%d,"processed":%d}' "$pending_approval" "$approved_unprocessed" "$processed"
  printf ',"learning":{"unreviewed":%d,"active":%d,"memo_lines":{%s}}' "$unreviewed" "$learning_active" "$memo_json"
  printf ',"changes":'; json_array ${changes[@]+"${changes[@]}"}
  printf '}\n'
  exit 0
fi

printf '現役%d / レビュー待ち%d / 退職%d / 仕掛かり: 承認待ち%d・未処理%d・処理済み%d\n' \
  "${#active[@]}" "${#review_waiting[@]}" "${#retired[@]}" \
  "$pending_approval" "$approved_unprocessed" "$processed"
printf 'A. 現役の係（active）: %d件\n' "${#active[@]}"
printf '  %s\n' "${active[@]:-(なし)}"
printf 'B. レビュー待ち（下書き・増える候補）: %d件\n' "${#review_waiting[@]}"
printf '  %s\n' "${review_waiting[@]:-(なし)}"
printf 'C. 退職（止まった係）: %d件\n' "${#retired[@]}"
printf '  %s\n' "${retired[@]:-(なし)}"
printf 'D. 仕掛かりの仕事（処理待ち）\n'
printf '  承認待ち: %d件 / 承認済み・未処理: %d件 / 処理済み: %d件\n' "$pending_approval" "$approved_unprocessed" "$processed"
printf 'E. 学びの状態: 未レビュー%d件 / 有効%d件\n' "$unreviewed" "$learning_active"
for name in ${active[@]+"${active[@]}"}; do
  printf '  %s 改善メモ: %s件\n' "$name" "$(line_count "$MEMBERS/$name/改善メモ.md" '^-? *20[0-9][0-9]-')"
done
printf 'F. 増減（最近の履歴）\n'
if ((${#changes[@]})); then
  printf '  %s\n' "${changes[@]}"
else
  printf '  (git履歴なし)\n'
fi
exit 0
