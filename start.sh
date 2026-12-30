#!/usr/bin/env bash
set -uo pipefail

USB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
MODELS_DIR="${POCKET_AGENT_MODELS_DIR:-$USB_ROOT/models}"
MODEL_KEY="${POCKET_AGENT_MODEL:-2b}"
PORT="${POCKET_AGENT_PORT:-18081}"
DEFAULT_THREADS="$(nproc 2>/dev/null || echo 4)"
[ "$DEFAULT_THREADS" -gt 6 ] && DEFAULT_THREADS=6
THREADS="${POCKET_AGENT_THREADS:-$DEFAULT_THREADS}"
CTX="${POCKET_AGENT_CTX:-16384}"
MODE="session"
EXTRA_ARGS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --model|-m)
            MODEL_KEY="${2:-2b}"
            shift 2
            ;;
        --port|-p)
            PORT="${2:-18081}"
            shift 2
            ;;
        --ctx|-c)
            CTX="${2:-16384}"
            shift 2
            ;;
        --threads|-t)
            THREADS="${2:-$DEFAULT_THREADS}"
            shift 2
            ;;
        --run)
            MODE="run"
            shift
            EXTRA_ARGS=("$@")
            break
            ;;
        --info)
            MODE="info"
            shift
            ;;
        -r|--resume)
            EXTRA_ARGS+=("-r")
            shift
            ;;
        --help|-h)
            cat <<'HELP'
Usage: start.sh [options]
  -m, --model 2b|1.7b|35b|35b-gpu|PATH   Model on USB (default: 2b, 0 MB VRAM)
  -r, --resume                           Resume the last Goose session
  -p, --port PORT                        Local llama-server port (default: 18081)
  -c, --ctx TOKENS                       Context size (default: 16384; use 8192 on 8 GB RAM laptops)
  -t, --threads N                        CPU threads (default: min(nproc, 6))
      --run "PROMPT"                     Single non-interactive prompt
      --info                             Show isolated Goose configuration
HELP
            exit 0
            ;;
        *)
            EXTRA_ARGS+=("$1")
            shift
            ;;
    esac
done

EXTRA_SRV_FLAGS=("-ngl" "0" "--device" "none")
case "$MODEL_KEY" in
    2b)
        MODEL_PATH="$MODELS_DIR/Qwen3.5-2B-Q4_K_M.gguf"
        MODEL_ALIAS="qwen35-2b-usb"
        MODE_DESC="0 MB VRAM, CPU (${THREADS}t)"
        ;;
    1.7b)
        MODEL_PATH="$MODELS_DIR/Qwen3-1.7B-Q4_K_M.gguf"
        MODEL_ALIAS="qwen3-1.7b-usb"
        MODE_DESC="0 MB VRAM, CPU (${THREADS}t)"
        ;;
    35b)
        MODEL_PATH="$MODELS_DIR/Qwen3.5-35B-A3B-UD-IQ3_S.gguf"
        MODEL_ALIAS="qwen35-35b-usb-cpu"
        MODE_DESC="0 MB VRAM, CPU MoE (${THREADS}t)"
        ;;
    35b-gpu)
        MODEL_PATH="$MODELS_DIR/Qwen3.5-35B-A3B-UD-IQ3_S.gguf"
        MODEL_ALIAS="qwen35-35b-usb-gpu"
        EXTRA_SRV_FLAGS=("-ngl" "99" "-ot" ".ffn_.*_exps.=CPU")
        MODE_DESC="Hybrid Vulkan GPU + CPU MoE"
        ;;
    *)
        if [ -r "$MODEL_KEY" ]; then
            MODEL_PATH="$MODEL_KEY"
            MODEL_ALIAS="custom-usb"
            MODE_DESC="0 MB VRAM, CPU (${THREADS}t)"
        else
            printf '\033[1;31mError: unknown model "%s" (use 2b, 1.7b, 35b, 35b-gpu, or a .gguf path)\033[0m\n' "$MODEL_KEY" >&2
            exit 1
        fi
        ;;
esac

if [ ! -r "$MODEL_PATH" ]; then
    printf '\033[1;31mError: model file not found: %s\033[0m\n' "$MODEL_PATH" >&2
    exit 1
fi

SERVER_URL="http://127.0.0.1:${PORT}"
LOG_FILE="/tmp/pocket-agent-server-${PORT}.log"
MEMORY_FILE="$USB_ROOT/memory/MEMORY.md"
INBOX_FILE="$USB_ROOT/memory/INBOX.md"
mkdir -p "$USB_ROOT/state/home" "$USB_ROOT/state/config" "$USB_ROOT/state/data" "$USB_ROOT/state/state" "$USB_ROOT/state/cache"

# Handle noexec / exFAT USB mounts cleanly by staging binaries to /tmp only when needed
BIN_DIR="$USB_ROOT/bin"
STAGE_DIR=""
if ! "$BIN_DIR/llama-server" --version >/dev/null 2>&1; then
    STAGE_DIR="$(mktemp -d /tmp/pocket-agent-bin.XXXXXX)"
    cp -a "$BIN_DIR/." "$STAGE_DIR/"
    chmod +x "$STAGE_DIR/goose" "$STAGE_DIR/llama-server" 2>/dev/null || true
    BIN_DIR="$STAGE_DIR"
fi

# Inject MEMORY.md (up to 3 KB) into system instructions on every start
MEM_CONTENT="(no MEMORY.md found — create $MEMORY_FILE to give this agent persistent context)"
[ -r "$MEMORY_FILE" ] && MEM_CONTENT=$(head -c 3072 "$MEMORY_FILE")

cat > "$USB_ROOT/state/home/.goosehints" <<EOF
# Pocket Agent USB
1. You are a lightweight reserve AI agent running from a USB drive (${MODEL_ALIAS}, ${MODE_DESC}). Be concise, accurate, and grounded in tool output.
2. The CURRENT MEMORY section below is already loaded — answer greetings or questions about user info/projects directly from it without calling shell tools.
3. Only write to ${MEMORY_FILE} when the user explicitly asks to remember something (never use literal \$VAR names as filenames).
4. Escalation queue (INBOX): ${INBOX_FILE} — when a task exceeds a small model's limits (complex logic, multi-file refactors, deep audits), say so plainly and offer to append a short entry to ${INBOX_FILE} (requires Allow).
5. ANTI-CONFABULATION: never invent numbers, completion percentages, or test results. If data is missing, state "no data".

--- CURRENT MEMORY (MEMORY.md) ---
${MEM_CONTENT}
--- END MEMORY ---
EOF
cp -f "$USB_ROOT/state/home/.goosehints" "$USB_ROOT/state/config/.goosehints" 2>/dev/null || true

# Full isolation of Goose & XDG state onto the USB drive (prevents loading heavy host skills)
export HOME="$USB_ROOT/state/home"
export XDG_CONFIG_HOME="$USB_ROOT/state/config"
export XDG_DATA_HOME="$USB_ROOT/state/data"
export XDG_STATE_HOME="$USB_ROOT/state/state"
export XDG_CACHE_HOME="$USB_ROOT/state/cache"
export GOOSE_PATH_ROOT="$USB_ROOT/state"
export GOOSE_DISABLE_KEYRING=1
export OPENAI_API_KEY="local-dummy"
export OPENAI_HOST="$SERVER_URL"
export GOOSE_MODEL="$MODEL_ALIAS"
export GOOSE_PROVIDER="openai"
export GOOSE_CONTEXT_LIMIT="$CTX"
export LD_LIBRARY_PATH="$BIN_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

STARTED_SERVER=0
SERVER_PID=""

cleanup() {
    if [ "$STARTED_SERVER" -eq 1 ] && [ -n "$SERVER_PID" ]; then
        printf '\n\033[2mStopping Pocket Agent (%s)...\033[0m\n' "$MODEL_ALIAS" >&2
        kill -TERM "$SERVER_PID" 2>/dev/null || true
        wait "$SERVER_PID" 2>/dev/null || true
    fi
    if [ -n "$STAGE_DIR" ]; then
        rm -rf "$STAGE_DIR" 2>/dev/null || true
    fi
    sync 2>/dev/null || true
}
trap cleanup EXIT INT TERM

server_ready() {
    curl -sf --max-time 1 --noproxy '*' "${SERVER_URL}/health" 2>/dev/null | grep -q '"ok"'
}

if ! server_ready; then
    printf '\033[1;36mStarting Pocket Agent [%s] (%s, port %s)...\033[0m\n' "$MODEL_ALIAS" "$MODE_DESC" "$PORT" >&2
    nice -n 10 "$BIN_DIR/llama-server" \
        -m "$MODEL_PATH" \
        --alias "$MODEL_ALIAS" \
        --host 127.0.0.1 \
        --port "$PORT" \
        "${EXTRA_SRV_FLAGS[@]}" \
        -t "$THREADS" \
        -c "$CTX" \
        -np 1 \
        -fa on \
        -ctk q8_0 -ctv q8_0 \
        --jinja \
        --reasoning-budget 0 \
        --temp 0.3 \
        --repeat-penalty 1.1 \
        > "$LOG_FILE" 2>&1 &
    SERVER_PID=$!
    STARTED_SERVER=1

    for _ in $(seq 1 240); do
        if server_ready; then
            break
        fi
        if ! kill -0 "$SERVER_PID" 2>/dev/null; then
            printf '\033[1;31mError: llama-server failed to start (see %s):\033[0m\n' "$LOG_FILE" >&2
            tail -n 15 "$LOG_FILE" >&2 || true
            exit 1
        fi
        sleep 0.25
    done

    if ! server_ready; then
        printf '\033[1;31mError: timed out waiting for llama-server\033[0m\n' >&2
        exit 1
    fi
    printf '\033[1;32mReady [%s] (127.0.0.1:%s | %s)\033[0m\n\n' "$MODEL_ALIAS" "$PORT" "$MODE_DESC" >&2
fi

cd "$USB_ROOT/state/home"
USB_SYS="$(cat "$USB_ROOT/state/home/.goosehints")"

case "$MODE" in
    run)
        "$BIN_DIR/goose" run -q --system "$USB_SYS" -t "${EXTRA_ARGS[*]}"
        ;;
    info)
        "$BIN_DIR/goose" info -v
        ;;
    session)
        "$BIN_DIR/goose" session --system "$USB_SYS" "${EXTRA_ARGS[@]}"
        ;;
esac
