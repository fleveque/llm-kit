#!/usr/bin/env bash
# What GPU are we on, and how much of it is free?
#
# The kit was written on a laptop with an Intel Arc iGPU, whose ~23.7 GB
# Vulkan heap is shared with system RAM — there, offloading every layer is
# always right. On a discrete card it is often wrong: an RTX 4060 has 8 GB
# (Ti: 8 or 16) and forcing a 16 GB model onto it fails outright.
#
# So nothing here hardcodes an offload size. llama.cpp's own `-ngl auto`
# does the sizing; this file exists to *report* what it is working with and
# to suggest the one flag it cannot infer — see moe_advice below.

# Sets GPU_KIND (cuda|vulkan|metal|cpu), GPU_NAME, VRAM_TOTAL_MB, VRAM_FREE_MB
detect_gpu() {
  local line
  GPU_KIND="cpu"; GPU_NAME="none"; VRAM_TOTAL_MB=0; VRAM_FREE_MB=0

  line="$(llama-server --list-devices 2>/dev/null | grep -m1 -E '^ *[A-Za-z]+[0-9]+:')" || true
  [[ -z "$line" ]] && return 0

  # "  CUDA0: NVIDIA GeForce RTX 4060 (8188 MiB, 7900 MiB free)"
  if [[ "$line" =~ ^[[:space:]]*([A-Za-z]+)[0-9]+:[[:space:]]*(.+)[[:space:]]\(([0-9]+)[[:space:]]MiB,[[:space:]]*([0-9]+)[[:space:]]MiB[[:space:]]free\) ]]; then
    GPU_NAME="${BASH_REMATCH[2]}"
    VRAM_TOTAL_MB="${BASH_REMATCH[3]}"
    VRAM_FREE_MB="${BASH_REMATCH[4]}"
    case "${BASH_REMATCH[1],,}" in
      cuda|rocm|hip) GPU_KIND="cuda" ;;
      vulkan)        GPU_KIND="vulkan" ;;
      metal)         GPU_KIND="metal" ;;
      *)             GPU_KIND="${BASH_REMATCH[1],,}" ;;
    esac
  fi
}

# The one thing -ngl auto cannot work out for you.
#
# A Mixture-of-Experts model is mostly expert weights, but only a couple of
# experts run per token. So when the weights do not fit in VRAM, moving the
# EXPERTS to system RAM (--cpu-moe) and keeping attention on the GPU beats
# splitting by layer: you pay RAM bandwidth only for the few experts that
# actually fire. On a 64 GB desktop with an 8 GB card this is the difference
# between a 35B MoE being unusable and being the best model you can run.
#
# Prints advice on stderr; sets MOE_SUGGESTED=1 when it applies.
moe_advice() {
  local is_moe="$1" size_gb="$2" free_gb
  MOE_SUGGESTED=0
  [[ "$is_moe" == "1" ]] || return 0
  [[ "$VRAM_FREE_MB" -gt 0 ]] || return 0

  free_gb=$(( VRAM_FREE_MB / 1024 ))
  if (( $(printf '%.0f' "$size_gb") > free_gb )); then
    MOE_SUGGESTED=1
    echo ">> Note  : ${size_gb} GB of weights vs ${free_gb} GB free VRAM." >&2
    echo ">>         This is a MoE — CMOE=1 keeps the experts in system RAM" >&2
    echo ">>         and the rest on the GPU, which is usually much faster" >&2
    echo ">>         than letting -ngl auto split it by layer." >&2
  fi
}
