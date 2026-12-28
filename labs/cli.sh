#!/usr/bin/env bash
# Lệnh `lab` bên trong phòng lab.
set -u
root=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
cert=${LAB_CERT:?}
state=/work/.state; mkdir -p "$state/done"
. "$root/lib.sh"
. "$root/env/$cert.sh"

load() {
  local n=${1#"$cert"-lab-} f
  [[ $n =~ ^[0-9]+$ ]] || die "Số bài không đúng: $1. Xem: lab list"
  f=$(ls "$root/$cert/$(printf %02d "$((10#$n))")"-*.sh 2>/dev/null) || die "Không có bài $1. Xem: lab list"
  LAB_FILE=$f; ID=$(lab_id "$f")
  . "$f"
}
lab_id() { local b; b=$(basename "$1"); echo "$cert-lab-${b%%-*}"; }
current() { [ -f "$state/current" ] || die "Chưa mở bài nào. Chạy: lab start 1"; load "$(cat "$state/current")"; }
show_task() { bold "$ID · $TITLE ($MINUTES phút)"; echo; printf '%s\n' "$TASK"; }

case ${1:-help} in
  env-up) env_up ;;
  env-down) env_down ;;
  list)
    for f in "$root/$cert"/*.sh; do
      ( . "$f"; id=$(lab_id "$f"); m=' '; [ -f "$state/done/$id" ] && m='✓'
        printf '%s %2d  %-52s %2s phút\n' "$m" "$((10#${id##*-}))" "$TITLE" "$MINUTES" )
    done ;;
  start)
    load "${2:-$(cat "$state/current" 2>/dev/null || echo 1)}"
    echo "Đang chuẩn bị $ID…"
    ( setup ) >"$state/setup.log" 2>&1 || { tail -20 "$state/setup.log"; die "Chuẩn bị bài bị lỗi. Log: $state/setup.log"; }
    echo "$ID" >"$state/current"; date +%s >"$state/started"
    clear 2>/dev/null; show_task; echo; dim "Làm xong gõ: lab check   Bí thì: lab hint, lab solution" ;;
  task) current; show_task ;;
  hint) current; printf '%s\n' "$HINT" ;;
  solution) current; solution_of "$LAB_FILE"; echo; bold "Vì sao"; printf '%s\n' "$WHY"; echo; dim "$DOC" ;;
  check)
    current; check
    spent=$(( ($(date +%s) - $(cat "$state/started")) / 60 ))
    echo
    if [ "$FAILED" = 0 ]; then
      touch "$state/done/$ID"; good "ĐẬU · $PASSED/$PASSED · $spent phút (mục tiêu $MINUTES)"; dim "Bài tiếp: lab next"
    else bad "CHƯA ĐẬU · $PASSED/$((PASSED + FAILED)). Sửa rồi gõ lại: lab check"; exit 1; fi ;;
  next) current; n=$((10#${ID##*-} + 1)); exec "$0" start "$n" ;;
  auto) # tự giải bài đang mở, dùng để kiểm tra bộ lab
    current
    if [ -n "${HOST:-}" ]; then { echo set -e; solution_of "$LAB_FILE"; } | run_on "$HOST"; else ( set -e; solve ); fi ;;
  *)
    cat <<'TXT'
lab list       Danh sách bài
lab start 1    Mở bài 1 (gõ lại để làm lại từ đầu)
lab task       Xem lại đề
lab check      Chấm bài
lab hint       Gợi ý
lab solution   Lời giải
lab next       Bài tiếp
TXT
    ;;
esac
