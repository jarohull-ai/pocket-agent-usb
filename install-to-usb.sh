#!/usr/bin/env bash
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <target-directory-on-usb>"
    echo "Example: $0 /run/media/$USER/MY_USB/pocket-agent"
    exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
TARGET="$1"

mkdir -p "$TARGET/bin" "$TARGET/models" "$TARGET/memory" \
         "$TARGET/state/home" "$TARGET/state/config" "$TARGET/state/data" \
         "$TARGET/state/state" "$TARGET/state/cache"

cp "$SCRIPT_DIR/start.sh" "$TARGET/start.sh"
chmod +x "$TARGET/start.sh"

cp -n "$SCRIPT_DIR/templates/config.yaml" "$TARGET/state/config/config.yaml"
cp -n "$SCRIPT_DIR/templates/MEMORY.example.md" "$TARGET/memory/MEMORY.md"
cp -n "$SCRIPT_DIR/templates/INBOX.example.md" "$TARGET/memory/INBOX.md"

echo "[1/3] Checking/installing goose binary..."
if [ ! -x "$TARGET/bin/goose" ]; then
    if command -v goose >/dev/null 2>&1; then
        cp -a "$(command -v goose)" "$TARGET/bin/goose"
        echo "  Copied existing goose binary from host."
    else
        echo "  Downloading latest Linux x86_64 goose release..."
        GOOSE_URL=$(curl -fsSL https://api.github.com/repos/block/goose/releases/latest \
            | python3 -c 'import json,sys; assets=json.load(sys.stdin).get("assets",[]); print(next((a["browser_download_url"] for a in assets if "x86_64-unknown-linux-gnu.tar.bz2" in a["name"]), ""))')
        if [ -z "$GOOSE_URL" ]; then
            echo "Error: could not find goose Linux x86_64 release asset." >&2
            exit 1
        fi
        TMP_G=$(mktemp -d)
        curl -fL "$GOOSE_URL" | tar -xjf - -C "$TMP_G"
        find "$TMP_G" -name goose -type f -exec cp -a {} "$TARGET/bin/goose" \;
        chmod +x "$TARGET/bin/goose"
        rm -rf "$TMP_G"
    fi
fi

echo "[2/3] Checking/installing llama-server..."
if [ ! -x "$TARGET/bin/llama-server" ]; then
    if command -v llama-server >/dev/null 2>&1; then
        LLAMA_DIR="$(dirname "$(readlink -f "$(command -v llama-server)")")"
        cp -a "$LLAMA_DIR/llama-server" "$TARGET/bin/"
        cp -a "$LLAMA_DIR"/lib*.so* "$TARGET/bin/" 2>/dev/null || true
        echo "  Copied existing llama-server from $LLAMA_DIR."
    else
        echo "  Downloading latest Linux x64 llama.cpp release..."
        LLAMA_URL=$(curl -fsSL https://api.github.com/repos/ggml-org/llama.cpp/releases/latest \
            | python3 -c 'import json,sys; assets=json.load(sys.stdin).get("assets",[]); print(next((a["browser_download_url"] for a in assets if "bin-ubuntu-x64.tar.gz" in a["name"] or "bin-ubuntu-vulkan-x64.tar.gz" in a["name"]), ""))')
        if [ -z "$LLAMA_URL" ]; then
            echo "Error: could not find llama.cpp Linux x64 release asset." >&2
            exit 1
        fi
        TMP_L=$(mktemp -d)
        curl -fL "$LLAMA_URL" | tar -xzf - -C "$TMP_L"
        find "$TMP_L" -name llama-server -type f -exec cp -a {} "$TARGET/bin/" \;
        find "$TMP_L" -name 'lib*.so*' -exec cp -a {} "$TARGET/bin/" \;
        chmod +x "$TARGET/bin/llama-server"
        rm -rf "$TMP_L"
    fi
fi

echo "[3/3] Downloading Qwen3.5-2B-Q4_K_M.gguf (1.19 GB)..."
MODEL_FILE="$TARGET/models/Qwen3.5-2B-Q4_K_M.gguf"
if [ ! -f "$MODEL_FILE" ]; then
    curl -fL --retry 3 -C - -o "$MODEL_FILE" \
        "https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/main/Qwen3.5-2B-Q4_K_M.gguf"
fi

sync
echo ""
echo "Installed Pocket Agent USB to: $TARGET"
echo "Edit $TARGET/memory/MEMORY.md, then run:"
echo "  $TARGET/start.sh"
