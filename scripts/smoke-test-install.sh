#!/usr/bin/env bash
# Installs a packaged release and exercises the CLI end to end.
# Run it in a disposable environment: its temporary workspace is left behind.
# Usage: smoke-test-install.sh <install.sh> <directory with the release asset>
set -euo pipefail

INSTALLER="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
ASSET_DIR="$(cd "$2" && pwd)"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
SESSION="yggtree-smoke-$$"

stop_tmux() { tmux kill-session -t "$SESSION" 2>/dev/null || true; }
trap stop_tmux EXIT

pass() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n%s\n' "$1" "${2:-}" >&2; exit 1; }

expect_output() {
  local name="$1" expected="$2" output
  shift 2
  output="$("$@" 2>&1)" || fail "$name" "$output"
  [[ "$output" == *"$expected"* ]] || fail "$name (expected: $expected)" "$output"
  pass "$name"
}

wait_until() {
  local name="$1"
  shift
  for _ in $(seq 150); do
    if "$@" >/dev/null 2>&1; then return 0; fi
    sleep 0.1
  done
  fail "timed out: $name" "$(tmux capture-pane -p -t "$SESSION" 2>&1)"
}

screen_shows() { tmux capture-pane -p -J -t "$SESSION" | grep -qF "$1"; }
file_contains() { grep -qxF "$2" "$1"; }
tmux_windows() { tmux list-windows -t "$SESSION" -F '#{window_name} #{pane_current_path}'; }
tmux_window_open() { tmux_windows | grep -qF "$1"; }
type_line() { tmux send-keys -t "$SESSION" "$1" Enter; }

export HOME="$WORK/home"
mkdir -p "$HOME/.local/bin" "$WORK/stubs"
git config --global user.name smoke
git config --global user.email smoke@example.invalid
git config --global init.defaultBranch main

cat > "$WORK/stubs/curl" <<STUB
#!/usr/bin/env bash
output=""
while [[ \$# -gt 0 ]]; do
  case "\$1" in
    -o) output="\$2"; shift 2 ;;
    *) url="\$1"; shift ;;
  esac
done
file="$ASSET_DIR/\${url##*/}"
if [[ -n "\$output" ]]; then cp "\$file" "\$output"; else cat "\$file"; fi
STUB
chmod +x "$WORK/stubs/curl"

expect_output "install with a verified checksum" "SHA256 verified" \
  env PATH="$WORK/stubs:$PATH" bash "$INSTALLER" --version v0.0.0-smoke
export PATH="$HOME/.local/bin:$PATH"
expect_output "launcher" "." yggtree --version

git init -q --bare "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/repo" 2>/dev/null
cd "$WORK/repo"
echo original > tracked
git add tracked
git commit -qm initial
git push -q -u origin main
git branch feat/b

realm="$HOME/.yggtree/repo"
expect_output "create" "Worktree ready" yggtree create feat/a --base main --source local --no-open --no-enter --no-bootstrap
expect_output "checkout" "Worktree ready" yggtree wc --ref feat/b --name b --no-open --no-enter --no-bootstrap
expect_output "list" '"branch": "feat/a"' yggtree list --json
expect_output "path" "$realm/feat-a" yggtree path feat/a
expect_output "exec" "feat/a" yggtree exec feat/a -- git branch --show-current

printf '#!/bin/sh\necho "$1" > "%s/opened"\n' "$WORK" > "$HOME/.local/bin/code"
chmod +x "$HOME/.local/bin/code"
enter_without_shell() { echo 'echo "inside:$PWD"' | env -u SHELL yggtree open feat/a --tool code --enter; }
expect_output "enter without SHELL" "inside:$realm/feat-a" enter_without_shell
expect_output "editor receives the worktree" "$realm/feat-a" cat "$WORK/opened"

expect_output "handoff" "Sandbox ready" yggtree handoff --name trial --no-open --no-bootstrap
echo changed > "$realm/sandbox-trial/tracked"

tmux new-session -d -s "$SESSION" -x 160 -y 50 -c "$realm/sandbox-trial" "bash --norc --noprofile"
type_line "yggtree apply"
wait_until "apply prompt" screen_shows "to origin?"
type_line ""
wait_until "apply" file_contains tracked changed
pass "apply"
wait_until "sandbox deletion prompt" screen_shows "(y/N)"
type_line ""
type_line "clear; yggtree unapply"
wait_until "unapply prompt" screen_shows "(Y/n)"
type_line ""
wait_until "unapply" file_contains tracked original
pass "unapply"

type_line "clear; yggtree open feat/a --tool tmux"
wait_until "tmux window" tmux_window_open "yggtree-feat-a $realm/feat-a"
pass "open tmux"

expect_output "delete" "Deleted worktree" yggtree delete feat/a --yes
[[ ! -e "$realm/feat-a" ]] || fail "delete left the directory behind"
expect_output "prune" "Worktrees pruned" yggtree prune

echo "All install checks passed on $(uname -sm)"
