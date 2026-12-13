#!/usr/bin/env bash
# Link repo skills/ into coding-agent skill directories.
#
#   ./scripts/setup-skills.sh            # detect current client
#   ./scripts/setup-skills.sh --all
#   ./scripts/setup-skills.sh --client claude|codex|hermes|cursor|pi|agents
#   ./scripts/setup-skills.sh --status
#   ./scripts/setup-skills.sh --unlink
#   ./scripts/setup-skills.sh --dry-run
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SKILLS_SRC="$PROJECT_ROOT/skills"
HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"

MODE="link"
CLIENT=""
ALL=0
DRY_RUN=0
FORCE=0

info()  { printf '[setup-skills] %s\n' "$*"; }
warn()  { printf '[setup-skills] warn: %s\n' "$*" >&2; }
error() { printf '[setup-skills] error: %s\n' "$*" >&2; }

usage() {
    cat <<'EOF'
Link skills/ into coding-agent skill directories.

  ./scripts/setup-skills.sh [options]

  --client NAME   claude | codex | hermes | cursor | pi | agents
  --all           every installed client
  --status        inspect links
  --unlink        remove links this script created
  --force         replace a conflicting symlink
  --dry-run       print actions only
  -h, --help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --client)
            CLIENT="${2:-}"
            [[ -n "$CLIENT" ]] || { error "--client requires a name"; exit 2; }
            shift 2
            ;;
        --all) ALL=1; shift ;;
        --status) MODE="status"; shift ;;
        --unlink) MODE="unlink"; shift ;;
        --force) FORCE=1; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) error "unknown argument: $1"; usage; exit 2 ;;
    esac
done

list_repo_skills() {
    local dir
    [[ -d "$SKILLS_SRC" ]] || { error "skills folder not found: $SKILLS_SRC"; exit 1; }
    for dir in "$SKILLS_SRC"/*; do
        [[ -d "$dir" && -f "$dir/SKILL.md" ]] || continue
        basename "$dir"
    done
}

detect_current_client() {
    local ai_agent="${AI_AGENT:-}"
    if [[ "${PI_CODING_AGENT:-}" == "true" || "$ai_agent" == "pi" ]]; then
        echo pi
    elif [[ "${HERMES_AGENT:-}" == "true" || "$ai_agent" == "hermes-agent" || -n "${HERMES_SESSION_ID:-}" ]]; then
        echo hermes
    elif [[ -n "${CLAUDECODE:-}" || -n "${CLAUDE_CODE:-}" || "$ai_agent" == "claude" || "$ai_agent" == "claude-code" ]]; then
        echo claude
    elif [[ -n "${CODEX_HOME:-}" || -n "${CODEX_THREAD_ID:-}" || "$ai_agent" == "codex" ]]; then
        echo codex
    elif [[ -n "${CURSOR_AGENT:-}" || "$ai_agent" == "cursor" ]]; then
        echo cursor
    fi
}

client_present() {
    case "$1" in
        claude) command -v claude >/dev/null 2>&1 || [[ -d "$HOME/.claude" ]] ;;
        codex)  command -v codex  >/dev/null 2>&1 || [[ -d "$HOME/.codex" ]] ;;
        hermes) command -v hermes >/dev/null 2>&1 || [[ -d "$HERMES_HOME" ]] ;;
        cursor) command -v cursor >/dev/null 2>&1 || [[ -d "$HOME/.cursor" ]] ;;
        pi)     command -v pi >/dev/null 2>&1 || [[ -d "$HOME/.pi/agent" ]] ;;
        agents) [[ -d "$HOME/.agents" ]] ;;
        *) return 1 ;;
    esac
}

client_dest_dirs() {
    case "$1" in
        claude) printf '%s\n' "$HOME/.claude/skills" ;;
        codex)
            printf '%s\n' "$HOME/.codex/skills"
            printf '%s\n' "$HOME/.agents/skills"
            ;;
        pi)
            printf '%s\n' "$HOME/.pi/agent/skills"
            printf '%s\n' "$HOME/.agents/skills"
            ;;
        agents) printf '%s\n' "$HOME/.agents/skills" ;;
        cursor) printf '%s\n' "$HOME/.cursor/skills" ;;
        hermes) printf '%s\n' "$HERMES_HOME/skills/otel-agent" ;;
        *) error "unknown client: $1"; return 1 ;;
    esac
}

abspath() {
    python3 -c 'import os,sys; print(os.path.abspath(sys.argv[1]))' "$1"
}

relative_to() {
    python3 -c 'import os,sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' "$1" "$2"
}

resolve_link_target() {
    local dest="$1" raw
    raw="$(readlink "$dest")"
    if [[ "$raw" == /* ]]; then
        printf '%s\n' "$raw"
    else
        abspath "$(dirname "$dest")/$raw"
    fi
}

is_our_link() {
    local dest="$1" src="$2"
    [[ -L "$dest" ]] || return 1
    [[ "$(resolve_link_target "$dest")" == "$src" ]]
}

run_cmd() {
    if [[ "$DRY_RUN" -eq 1 ]]; then
        printf '  dry-run: %s\n' "$*"
        return 0
    fi
    "$@"
}

link_one() {
    local src="$1" dest="$2" dest_dir link_target
    dest_dir="$(dirname "$dest")"
    [[ -d "$dest_dir" ]] || run_cmd mkdir -p "$dest_dir"

    if [[ -L "$dest" ]]; then
        if is_our_link "$dest" "$src"; then
            printf '  keep  %s\n' "$dest"
            return 0
        fi
        if [[ "$FORCE" -eq 1 ]]; then
            warn "replacing $dest"
            run_cmd rm -f "$dest"
        else
            warn "skip (other symlink): $dest  (pass --force)"
            return 0
        fi
    elif [[ -e "$dest" ]]; then
        warn "skip (not a symlink): $dest"
        return 0
    fi

    link_target="$src"
    if [[ "$dest" == "$PROJECT_ROOT/"* ]]; then
        link_target="$(relative_to "$src" "$dest_dir")"
    fi
    run_cmd ln -s "$link_target" "$dest"
    printf '  link  %s -> %s\n' "$dest" "$link_target"
}

unlink_one() {
    local src="$1" dest="$2"
    if is_our_link "$dest" "$src"; then
        run_cmd rm -f "$dest"
        printf '  unlink %s\n' "$dest"
    elif [[ -L "$dest" ]]; then
        warn "skip (other symlink): $dest"
    elif [[ -e "$dest" ]]; then
        warn "skip (not a symlink): $dest"
    fi
}

status_one() {
    local src="$1" dest="$2"
    if is_our_link "$dest" "$src"; then
        printf '  ok    %s\n' "$dest"
    elif [[ -L "$dest" ]]; then
        printf '  other %s -> %s\n' "$dest" "$(readlink "$dest")"
    elif [[ -e "$dest" ]]; then
        printf '  file  %s\n' "$dest"
    else
        printf '  miss  %s\n' "$dest"
    fi
}

resolve_clients() {
    local detected name
    if [[ -n "$CLIENT" ]]; then
        printf '%s\n' "$CLIENT"
        return
    fi
    if [[ "$ALL" -eq 1 ]]; then
        for name in claude codex hermes cursor pi agents; do
            client_present "$name" && printf '%s\n' "$name"
        done
        return
    fi
    detected="$(detect_current_client)"
    if [[ -n "$detected" ]]; then
        printf '%s\n' "$detected"
        return
    fi
    for name in claude codex hermes cursor pi agents; do
        client_present "$name" && printf '%s\n' "$name"
    done
}

SKILLS=""
while IFS= read -r skill; do
    [[ -n "$skill" ]] || continue
    SKILLS="$SKILLS $skill"
done <<EOF
$(list_repo_skills)
EOF
SKILLS="${SKILLS# }"
[[ -n "$SKILLS" ]] || { error "no skills with SKILL.md under $SKILLS_SRC"; exit 1; }

CLIENTS=""
while IFS= read -r client; do
    [[ -n "$client" ]] || continue
    CLIENTS="$CLIENTS $client"
done <<EOF
$(resolve_clients)
EOF
CLIENTS="${CLIENTS# }"
[[ -n "$CLIENTS" ]] || { error "no coding client detected. Pass --client NAME or --all"; exit 1; }

info "repo     $PROJECT_ROOT"
info "skills   $SKILLS"
info "clients  $CLIENTS"
[[ "$DRY_RUN" -eq 1 ]] && info "mode     dry-run"

for client in $CLIENTS; do
    printf '\n'
    info "$client"
    while IFS= read -r dest_root; do
        [[ -n "$dest_root" ]] || continue
        printf '  dest  %s\n' "$dest_root"
        for skill in $SKILLS; do
            src="$SKILLS_SRC/$skill"
            dest="$dest_root/$skill"
            case "$MODE" in
                link) link_one "$src" "$dest" ;;
                unlink) unlink_one "$src" "$dest" ;;
                status) status_one "$src" "$dest" ;;
            esac
        done
    done <<EOF
$(client_dest_dirs "$client")
EOF
done

printf '\n'
case "$MODE" in
    link)   info "done. Start a new session so skills are picked up." ;;
    unlink) info "unlinked." ;;
    status) info "status complete." ;;
esac
