#!/usr/bin/env bash
# The GGUF model table, shared by llm-chat and llm-serve.
#
# Each entry carries SIZE_GB and IS_MOE so the runners can say something
# useful about the machine they are actually on — nothing here assumes a
# particular GPU. See host.sh.
#
# The default quants are chosen for a ~16 GB budget, which is the awkward
# middle: comfortable on a 24 GB shared heap, too big for an 8 GB discrete
# card without help. On a small-VRAM machine either drop a quant or, for the
# MoE entries, set CMOE=1 and keep the experts in system RAM.

DEFAULT_MODEL="qwen3.8"

resolve_model() {
  MODEL_ARGS=()   # flags one model needs and the others do not
  case "$1" in
    qwen4)
      REPO="unsloth/Qwen4-35B-A3B-GGUF"
      QUANT="${QUANT:-UD-Q3_K_XL}"     # 30.9 GB: 19.4 weights + 11.5 n-gram table
      CTX="${CTX:-32768}"
      SIZE_GB="19.4"; IS_MOE=1         # the part that competes for VRAM
      NOTE="35B MoE, ~3B active/token, newest — needs a llama.cpp from Dec 2026"
      # The n-gram table is only looked up, never multiplied: read it from
      # disk on demand instead of spending VRAM on it (Unsloth's guide).
      MODEL_ARGS=(--load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU)
      ;;
    qwen3.8|qwen)
      REPO="unsloth/Qwen3.8-27B-GGUF"
      QUANT="${QUANT:-UD-Q3_K_XL}"     # 13.1 GB · UD-Q4_K_M 16.5 · UD-Q2_K_XL 9.8
      CTX="${CTX:-32768}"
      SIZE_GB="13.1"; IS_MOE=0
      NOTE="dense 27B, current flagship — text, vision, video"
      ;;
    qwen3.6)
      REPO="unsloth/Qwen3.6-27B-GGUF"
      QUANT="${QUANT:-Q4_K_M}"         # 16.8 GB
      CTX="${CTX:-32768}"
      SIZE_GB="16.8"; IS_MOE=0
      NOTE="dense 27B, previous generation — known-good fallback"
      ;;
    moe)
      REPO="unsloth/Qwen3.6-35B-A3B-GGUF"
      QUANT="${QUANT:-Q3_K_M}"         # 16.6 GB · Q4_K_M (22.1 GB) will not fit
      CTX="${CTX:-32768}"
      SIZE_GB="16.6"; IS_MOE=1
      NOTE="35B MoE, ~3B active/token"
      ;;
    coder)
      REPO="unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF"
      QUANT="${QUANT:-UD-Q4_K_XL}"     # 17.7 GB
      CTX="${CTX:-32768}"
      SIZE_GB="17.7"; IS_MOE=1
      NOTE="30B MoE tuned for agentic coding and tool calls"
      ;;
    gemma|gemma4)
      REPO="ggml-org/gemma-4-12B-it-GGUF"
      QUANT="${QUANT:-Q4_K_M}"         # 7.4 GB — the one that fits when RAM is tight
      CTX="${CTX:-32768}"
      SIZE_GB="7.4"; IS_MOE=0
      NOTE="12B dense — small and quick, the pick when memory is tight"
      ;;
    -h|--help|help|list|"")
      list_models; exit 0 ;;
    *)
      echo "Unknown model '$1'." >&2; list_models >&2; exit 1 ;;
  esac
}

list_models() {
  cat <<'TXT'
Models (first argument; default: qwen3.8)

  qwen4     35B MoE, newest — agents and coding       UD-Q3_K_XL  30.9 GB *
  qwen3.8   dense 27B, flagship — text/vision/video    UD-Q3_K_XL  13.1 GB
  qwen3.6   dense 27B, previous generation              Q4_K_M     16.8 GB
  moe       35B MoE, ~3B active/token                   Q3_K_M     16.6 GB *
  coder     30B MoE, agentic coding + tool calls       UD-Q4_K_XL  17.7 GB *
  gemma     12B dense — small, quick, always fits       Q4_K_M      7.4 GB

  * MoE — with CMOE=1 the experts live in system RAM, so these run well on a
    small GPU with plenty of RAM.

Overrides:  QUANT=UD-Q4_K_M  CTX=16384  PORT=9000  PROMPT=rails|none|<file>
            NGL=auto|all|<n>   CMOE=1

Quant spelling differs by generation: Qwen3.6 repos publish plain `Q4_K_M`,
Qwen3.8 repos publish Unsloth-dynamic `UD-` variants. The wrong spelling
fails at download time, not at launch.

qwen4 is 19.4 GB of weights plus an 11.5 GB n-gram table read from disk.

No Qwen3.8 MoE: that generation's MoEs are Flash-Next (72.5 GB at UD-IQ1_S,
its most brutal 1-bit quant) and 2.4T-A95B. Neither is a laptop model, so
`moe` still points at the 3.6-era 35B-A3B.
TXT
}
