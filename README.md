# Pocket Agent USB

[![CI](https://github.com/jarohull-ai/pocket-agent-usb/actions/workflows/ci.yml/badge.svg)](https://github.com/jarohull-ai/pocket-agent-usb/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/github/license/jarohull-ai/pocket-agent-usb)](LICENSE)
[![Platform: Linux](https://img.shields.io/badge/platform-Linux-blue?logo=linux&logoColor=white)](#quickstart)
[![VRAM: 0 MB](https://img.shields.io/badge/VRAM-0%20MB-brightgreen)](#real-measured-benchmarks)
[![RAM: ~2.1 GB @ 16K](https://img.shields.io/badge/RAM-~2.1%20GB%20%40%2016K-informational)](#real-measured-benchmarks)
[![Stack: Goose + llama.cpp](https://img.shields.io/badge/stack-Goose%20%2B%20llama.cpp-orange)](#architecture)

**A zero-VRAM, ~2 GB RAM, fully portable CLI AI agent (`Block Goose` + `llama.cpp` + `Qwen3.5-2B`) that lives and runs directly from a USB drive.**

Plug it into your workstation to run a **second local agent in parallel** without touching your GPU — or plug it into an **older, low-RAM laptop with no GPU at all** and get a private, offline AI assistant in seconds with zero host installation.

---

## Why This Exists

Running local AI agents on a real desktop hits two everyday bottlenecks:

1. **One GPU, already busy.** If you have a single consumer GPU (e.g., 8 GB VRAM), your primary coding model or voice stack already occupies most of it. Spawning a second local agent usually means unloading the first model or hitting OOM.
2. **RAM is shared with real work.** Even on a 16–32 GB machine, your browser, IDE, compilers, and other background agents need RAM. A second agent cannot eat another 12–16 GB just to do lightweight recon, log parsing, or quick notes.

**Pocket Agent USB** solves both by keeping a complete, self-contained **reserve agent** on a USB drive:
- **0 MB VRAM** (`--device none -ngl 0`) — never touches your GPU, runs cleanly alongside a primary GPU agent on a separate port (`18081` vs `18080`).
- **~2.1 GB RAM** at a full **16K context window** (thanks to `Qwen3.5-2B`'s 75% Gated DeltaNet layers) and ~1.7–1.9 GB at 4K–8K — light enough to run comfortably even on an **8 GB RAM laptop with no dedicated GPU**.
- **0 MB on the host disk** — binaries, model weights (`1.19 GB`), config, session state, and Markdown memory all live on the USB drive via `GOOSE_PATH_ROOT` and `XDG_*` isolation.
- **Friendly CPU scheduling** — runs under `nice -n 10`, yielding CPU cycles to your desktop, compiler, and primary agent.
- **No silent amnesia** — injects `memory/MEMORY.md` directly via `goose --system` on every start, so a small 2B model knows your context from second one without burning a tool call.
- **Safe by default** — runs in `GOOSE_MODE: approve` (human-in-the-loop approval before any file write or shell command) and includes an `INBOX.md` escalation queue for handing hard tasks off to a larger model later.

---

## Real Measured Benchmarks

Measured live on **AMD Ryzen 5 5500 (6C/12T), 32 GB DDR4, Linux**, reading directly from an external USB drive (`ext4`) with **0 MB VRAM** (`-ngl 0 --device none -t 6 -c 16384 --reasoning-budget 0`):

| Model (`Q4_K_M`) | Size on USB | RAM (RSS) | VRAM | CPU Decode | Prefill | Pure JSON | Notes |
|---|---:|---:|---:|---:|---:|---|---|
| **`Qwen3.5-2B`** *(default)* | **1.19 GB** | **2.16 GB** *(16K ctx)* | **0 MB** | **26–29 tok/s** | **144–178 tok/s** | **PASS** | Best balance: lowest RAM (DeltaNet KV), clean JSON, strong multilingual support |
| `Qwen3-1.7B` | 1.03 GB | 2.71 GB *(8K ctx)* | 0 MB | 35 tok/s | 175 tok/s | Minor `</think>` leak | Fastest raw CPU decode, higher KV-cache RAM |
| `MiniCPM5-2B` | 1.50 GB | 2.84 GB *(8K ctx)* | 0 MB | 25–27 tok/s | 120 tok/s | Truncated by `<think>` | Good English/Rust, weaker multilingual |

### Impact of Isolating Host Skills (`HOME` Sandbox)

By isolating `HOME` to `$USB_ROOT/state/home`, Goose skips scanning dozens of host skills and configs:

| Metric (Goose + `Qwen3.5-2B` CPU) | Unisolated Host `HOME` | Isolated USB `HOME` |
|---|---:|---:|
| Startup prompt size | `~8,100` tokens (`50%` of 16K) | **`~2,350` tokens** (`25%` of 16K) |
| First turn (cold prefill on CPU) | `55–88 s` | **`19–27 s`** |
| Follow-up turns (warm KV cache) | `4–16 s` | **`2.5–5.5 s`** |

---

## Honest Strengths & Limits (2B Reality Check)

Small 2B models are great when used inside their lane and unreliable outside it. Based on live 6-task agent testing:

**Where it shines:**
- **Parallel read-only recon:** single targeted `rg`, `cat`, `ls`, `tail`, `git log` queries while your GPU runs a heavier model.
- **Structured extraction & formatting:** pulling clean JSON from logs, summarizing short files, maintaining Markdown notes.
- **Small self-contained scripts:** writing and running tiny Python/Bash utilities with real terminal output.
- **Low-RAM / GPU-less laptops:** genuinely usable interactive CLI agent at `2.5–5.5 s/turn` on CPU alone.

**Where it hits its ceiling (escalate to `INBOX.md` / larger model):**
- **Don't chain 2–3 unrelated shell checks in one prompt** — if one returns empty output (e.g., clean `git status`), a 2B model may blend output from the neighboring command.
- **Multi-step logic puzzles & complex reasoning** — disabled thinking (`--reasoning-budget 0`) keeps latency low, but hurts tricky riddles and deep architecture work.
- **Keep `GOOSE_MODE: approve` enabled** — in `auto` mode, small models can get overeager (writing unrequested files or running broad `find /` scans).

---

## Architecture

```text
<USB_DRIVE>/pocket-agent/
├── start.sh                    # Dynamic launcher (isolated HOME/XDG/GOOSE_PATH_ROOT, --system memory)
├── bin/
│   ├── goose                   # Block Goose CLI binary
│   ├── llama-server            # llama.cpp server binary + lib*.so*
│   └── lib*.so*
├── models/
│   └── Qwen3.5-2B-Q4_K_M.gguf  # 1.19 GB default CPU model (or point to existing models dir)
├── memory/
│   ├── MEMORY.md               # Portable user/project context (injected via --system on start)
│   └── INBOX.md                # Escalation queue for tasks handed off to a larger model
└── state/
    ├── home/                   # Isolated working dir & HOME (prevents loading heavy host skills)
    ├── config/config.yaml      # Minimal Goose config (only `developer` extension enabled, approve mode)
    ├── data/                   # Portable sessions
    ├── state/                  # Logs
    └── cache/
```

**`noexec` / `exFAT` resilience:** If your USB drive is mounted with `noexec` or on `exFAT`, `start.sh` automatically stages only the binaries to a private `/tmp/pocket-agent.XXXXXX` directory, runs them from there, and cleans up on exit via `trap` + `sync`. On `ext4` (recommended for Linux), binaries execute directly from USB with zero copy overhead.

---

## Quickstart

### 1. Install onto a USB drive

```bash
git clone https://github.com/jarohull-ai/pocket-agent-usb.git
cd pocket-agent-usb
./install-to-usb.sh /path/to/your/usb/pocket-agent
```

The installer downloads:
- Latest Linux `goose` CLI binary
- Prebuilt Linux `llama.cpp` (`llama-server` + shared libs)
- `unsloth/Qwen3.5-2B-GGUF` (`Qwen3.5-2B-Q4_K_M.gguf`, 1.19 GB)
- Clean templates for `config.yaml`, `MEMORY.md`, and `INBOX.md`

### 2. Edit your portable memory

Edit `<USB>/pocket-agent/memory/MEMORY.md` with your name, active projects, and preferences (keep it concise, under 3 KB). Never store passwords, API keys, or secrets in plaintext on an unencrypted USB drive.

### 3. Run

```bash
# Default: Qwen3.5-2B, 0 MB VRAM, CPU-only, port 18081
/path/to/your/usb/pocket-agent/start.sh

# Resume the previous session
/path/to/your/usb/pocket-agent/start.sh -r

# Optional: switch to another GGUF model on the same USB drive
/path/to/your/usb/pocket-agent/start.sh --model 1.7b
/path/to/your/usb/pocket-agent/start.sh --model /path/to/usb/models/other-model.gguf

# Optional: run a larger MoE model from USB (CPU-only or hybrid Vulkan GPU + CPU MoE)
/path/to/your/usb/pocket-agent/start.sh --model 35b
/path/to/your/usb/pocket-agent/start.sh --model 35b-gpu
```

### 4. Optional Desktop Launcher (Linux / Hyprland / Wayland)

Copy `templates/pocket-agent-usb.desktop` to `~/.local/share/applications/`, update the `Exec=` path to your USB mount point, and run `update-desktop-database ~/.local/share/applications`.

---

## Configuration Overrides (Environment Variables)

| Variable | Default | Purpose |
|---|---|---|
| `POCKET_AGENT_PORT` | `18081` | Local `llama-server` port (avoids `18080` / `8080` collisions) |
| `POCKET_AGENT_THREADS` | `6` *(auto-capped by `nproc`)* | CPU threads for `llama-server` (runs under `nice -n 10`) |
| `POCKET_AGENT_CTX` | `16384` | Context window (`8192` saves ~300 MB RAM on 8 GB laptops) |
| `POCKET_AGENT_MODELS_DIR` | `$USB_ROOT/models` | Directory containing `.gguf` files |

---

## License

MIT — see [LICENSE](LICENSE).
