#!/usr/bin/env bash
# The GGUF model table, shared by llm-chat and llm-serve.
#
# Sizes assume the Intel Arc iGPU on a Lunar Lake laptop: a ~23.7 GB Vulkan
# heap SHARED with system RAM, so "weights + KV cache + compute buffers" must
# fit in what is FREE at launch, not in 23.7 GB. Check before you pick:
#
#   llama-server --list-devices   # "(23720 MiB, N MiB free)"
#
# A quant that fits beats a bigger one that spills to CPU — the difference is
# roughly an order of magnitude in tokens/sec, not a few percent.

DEFAULT_MODEL="qwen3.8"

resolve_model() {
  case "$1" in
    qwen3.8|qwen)
      REPO="unsloth/Qwen3.8-27B-GGUF"
      QUANT="${QUANT:-UD-Q3_K_XL}"     # 13.1 GB · UD-Q4_K_M 16.5 · UD-Q2_K_XL 9.8
      CTX="${CTX:-32768}"
      NOTE="dense 27B, current flagship — text, vision, video"
      ;;
    qwen3.6)
      REPO="unsloth/Qwen3.6-27B-GGUF"
      QUANT="${QUANT:-Q4_K_M}"         # 16.8 GB
      CTX="${CTX:-32768}"
      NOTE="dense 27B, previous generation — known-good fallback"
      ;;
    moe)
      REPO="unsloth/Qwen3.6-35B-A3B-GGUF"
      QUANT="${QUANT:-Q3_K_M}"         # 16.6 GB · Q4_K_M (22.1 GB) will not fit
      CTX="${CTX:-32768}"
      NOTE="35B MoE, ~3B active/token — the only MoE that fits this laptop"
      ;;
    coder)
      REPO="unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF"
      QUANT="${QUANT:-UD-Q4_K_XL}"     # 17.7 GB
      CTX="${CTX:-32768}"
      NOTE="30B MoE tuned for agentic coding and tool calls"
      ;;
    gemma|gemma4)
      REPO="ggml-org/gemma-4-12B-it-GGUF"
      QUANT="${QUANT:-Q4_K_M}"         # 7.4 GB — the one that fits when RAM is tight
      CTX="${CTX:-32768}"
      NOTE="12B dense — small and quick, the pick when the heap is busy"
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

  qwen3.8   dense 27B, flagship — text/vision/video    UD-Q3_K_XL  13.1 GB
  qwen3.6   dense 27B, previous generation              Q4_K_M     16.8 GB
  moe       35B MoE, ~3B active/token                   Q3_K_M     16.6 GB
  coder     30B MoE, agentic coding + tool calls       UD-Q4_K_XL  17.7 GB
  gemma     12B dense — small, quick, always fits       Q4_K_M      7.4 GB

Overrides:  QUANT=UD-Q4_K_M  CTX=16384  PORT=9000  PROMPT=rails|none|<file>

Quant spelling differs by generation: Qwen3.6 repos publish plain `Q4_K_M`,
Qwen3.8 repos publish Unsloth-dynamic `UD-` variants. The wrong spelling
fails at download time, not at launch.

No Qwen3.8 MoE: that generation's MoEs are Flash-Next (72.5 GB at UD-IQ1_S,
its most brutal 1-bit quant) and 2.4T-A95B. Neither is a laptop model, so
`moe` still points at the 3.6-era 35B-A3B.
TXT
}
