# llm-kit

Run local models with llama.cpp from any repo, with a system prompt chosen by
where you are standing.

```bash
./install.sh          # symlinks the three commands into ~/.local/bin
llm-chat              # chat, prompt auto-detected from the current repo
llm-serve             # OpenAI + Anthropic API on :8080 for opencode et al.
llm-ollama 27b        # build an Ollama model carrying this repo's prompt
llm-chat list         # models, sizes, overrides
```

Requires [llama.cpp](https://github.com/ggml-org/llama.cpp) on PATH
(`llama-cli`, `llama-server`); Arch: `pacman -S llama.cpp-vulkan`. `llm-ollama`
additionally needs [Ollama](https://ollama.com).

## The idea

The runner is generic; only the prompt is project-specific. So one pair of
scripts serves every repo, and the prompt is resolved from context:

| # | Source | Wins when |
|---|---|---|
| 1 | `PROMPT=none` | you want a bare model |
| 2 | `PROMPT=<file>` | you point at one |
| 3 | `PROMPT=<name>` | `prompts/<name>.md` exists |
| 4 | `<repo>/.ai/system-prompt.md` | the repo keeps its own |
| 5 | `prompts/<stack>.md` | marker file detected |
| 6 | `prompts/default.md` | nothing else matched |

**Rule 4 is the useful one.** A repo that maintains its own prompt — Quantic
does, in `.ai/system-prompt.md` — is picked up automatically. `cd` into it and
you get that project's context; `cd` into a Rails app and you get `rails.md`.
No configuration, no per-repo setup, nothing to remember.

Detection is by marker file: `mix.exs` → elixir, `config/application.rb` or
`Gemfile` → rails, `go.mod` → go, `package.json` → javascript. `AGENTS.md` at the repo root
is also honoured, so repos that already describe themselves for agents get it
for free.

Adding a stack is one file: drop `prompts/python.md` in and add a line to
`detect_stack` in `prompt.sh`.

## Models

| Name | Model | Default quant | Size |
|---|---|---|---|
| `qwen4` | Qwen4-35B-A3B (MoE, newest) | `UD-Q3_K_XL` | 19.4 GB + 11.5 GB on disk |
| `qwen3.8` | Qwen3.8-27B (dense, flagship) | `UD-Q3_K_XL` | 13.1 GB |
| `qwen3.6` | Qwen3.6-27B (dense) | `Q4_K_M` | 16.8 GB |
| `moe` | Qwen3.6-35B-A3B (MoE) | `Q3_K_M` | 16.6 GB |
| `coder` | Qwen3-Coder-30B-A3B | `UD-Q4_K_XL` | 17.7 GB |
| `gemma` | Gemma 4 12B | `Q4_K_M` | 7.4 GB |

Overrides: `QUANT=` `CTX=` `PORT=` `PROMPT=` `NGL=` `CMOE=1`.

**Pick by what is free, not by what is best.** Weights, KV cache and compute
buffers all have to fit in free VRAM at launch, and the runners print what
they found:

```bash
llama-server --list-devices     # "NAME (TOTAL MiB, FREE MiB free)"
```

Nothing here hardcodes an offload size. `-ngl` is left at llama.cpp's own
`auto`, which sizes to the card it finds — pin it with `NGL=<n>` or force
everything with `NGL=all` if you have a reason to. Hardcoding a number is
precisely how tooling written on one machine breaks on the next.

## Different machines

The kit was written on a laptop with an Intel Arc iGPU whose ~23.7 GB Vulkan
heap is *shared* with system RAM. A desktop with a discrete card is the
opposite shape — little VRAM, lots of RAM — and wants different choices.

**Shared-memory iGPU (laptop).** Everything competes for one pool, so a quant
that fits beats a bigger one that spills. Measured: `qwen3.8` at
`UD-Q3_K_XL` (13.1 GB of weights) against ~9 GB of free heap generates at
**3.7 t/s**; full offload wants ~17 GB free. When the machine is busy,
`gemma` at 7.4 GB is worth more than a larger model that does not fit.

**Discrete GPU, dedicated VRAM (desktop: RTX 4070 Ti Super, 16 GB + 64 GB
RAM).** Two differences that matter. The 16 GB is *yours* — no desktop
session eating into it, so free VRAM is close to total, unlike the laptop
where ~9 GB of a 23.7 GB heap is typical. And it is roughly an order of
magnitude faster at this work.

What fits, at the default quants:

| Model | Weights | On 16 GB |
|---|---|---|
| `gemma` | 7.4 GB | fits easily, room for a large context |
| `qwen3.8` | 13.1 GB | fits with room for KV — **the default, and the one to start with** |
| `moe` | 16.6 GB | just over; use `CMOE=1` |
| `qwen3.6` | 16.8 GB | just over; drop a quant or accept a split |
| `coder` | 17.7 GB | over; use `CMOE=1` |

The three that do not quite fit are the interesting case, and two of them are
MoE. A Mixture-of-Experts model is mostly expert weights, yet only a couple
of experts run per token — so put the experts in system RAM (where you have
64 GB) and keep attention on the GPU:

```bash
CMOE=1 llm-serve moe        # 35B MoE, experts in RAM, ~3B active per token
CMOE=1 llm-chat coder       # same for the coding MoE
```

That is `--cpu-moe`. It beats letting the offload split by layer, because you
pay RAM bandwidth only for the experts that actually fire. The runners detect
when it applies and say so:

```
>> GPU   : NVIDIA GeForce RTX 4070 Ti SUPER (cuda, 16100 MiB free) · -ngl auto
>> Note  : 16.6 GB of weights vs 15 GB free VRAM.
>>         This is a MoE — CMOE=1 keeps the experts in system RAM ...
```

With 64 GB you can also afford context: `CTX=65536`, or `llm-ollama <variant>
large` on the Ollama path.

What still does not fit anywhere: the Qwen3.8 MoEs. Flash-Next is 72.5 GB at
`UD-IQ1_S`, its most brutal 1-bit quant — more than the desktop's entire
64 GB of RAM, before KV cache. `moe` points at the 3.6-era 35B-A3B on both
machines for that reason.

**Measured on the desktop, through Ollama** (0.40.25, 32K context, 2026-12-22):

| Model | Generation | Prompt | On GPU | Use it for |
|---|---|---|---|---|
| `qwen3.6:35b` | 77 t/s | 1505 t/s | 58% | realtime chat |
| `qwen3-coder:30b` | 56 t/s | 1752 t/s | 98% | |
| `qwen4:35b-a3b-q4_K_M` | 50 t/s | 1102 t/s | 48% | coding, agents, background work |
| Qwen3.8-27B `UD-IQ3_S` | 35 t/s | 1661 t/s | 94% | |

Qwen4 holds its speed at 64K (52 t/s). The coding pick rests on Qwen's own
benchmarks and this speed, not on a coding test run here.

**Qwen4 is two things in one download:** 35B of MoE weights and a 20B n-gram
table that is only looked up. `llm-chat` and `llm-serve` pass the flags
Unsloth documents for reading that table from disk (`MODEL_ARGS` in
`models.sh`). It needs a llama.cpp from December 2026 or later, and **those
flags have not been run here**: the desktop has no llama.cpp installed, and
the numbers above are Ollama's.

**llama.cpp is untested on NVIDIA.** The CUDA specifics above are derived from llama.cpp's
flags and the shape of the hardware, not measured — the only machine this has
run on has an Intel iGPU. The detection parses `--list-devices` output, which
is the same shape on both backends, but expect to tune. Correct this section
once it has actually run on the desktop.

**No Qwen3.8 MoE.** That generation's MoEs are Flash-Next — 72.5 GB at
`UD-IQ1_S`, its most brutal 1-bit quant — and 2.4T-A95B. Neither is a laptop
model, so `moe` still points at the 3.6-era 35B-A3B, which is also the
fastest thing here. The next MoE that fits is `qwen4`.

## Thinking models

Qwen3.x reasons before answering, and the reasoning spends the token budget
first: a short `-n` gets consumed entirely by thinking and looks like a broken
setup. Give it room, or turn it off:

```bash
llm-chat qwen3.8 --reasoning-budget 0 -st -p "..."
llm-serve qwen3.8 --reasoning-budget 0        # do this for agent use
```

For an agent the cost lands on *every* tool call, so at laptop speeds this is
the difference between usable and unbearable.

## Clients

`llm-serve` exposes both API shapes on the same port:

- `POST /v1/chat/completions` — OpenAI-style. opencode, Aider, Continue,
  Cline, Zed.
- `POST /v1/messages` — genuine Anthropic Messages API, verified including a
  clean tool round-trip (`stop_reason: tool_use`). Claude Code can use this
  via `ANTHROPIC_BASE_URL`, though it is a blunt instrument: the environment
  is read once at process start, so nothing switches mid-session, and every
  config scope redirects more than you want. opencode holds both cloud and
  local providers at once and switches with `/models` inside a session, which
  is the better fit for "offline, or out of quota".

opencode provider block (merge into `~/.config/opencode/opencode.json`):

```json
{
  "provider": {
    "llamacpp": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "llama.cpp (local)",
      "options": { "baseURL": "http://localhost:8080/v1" },
      "models": { "local": { "name": "local GGUF" } }
    }
  }
}
```

The model id is literally `local`: llama-server serves whichever single model
you launched it with.

Expect a local 27B to be markedly weaker at agentic work than a frontier
model — these harnesses send a large system prompt and many tool definitions,
so loops are slower and tool calls go wrong more often. For agents, 32k
context is the floor and 64k comfortable; the default sits at the floor
because KV cache competes with weights for the same heap.

## Ollama

`llm-chat` and `llm-serve` drive llama.cpp. `llm-ollama` is the odd one out:
it builds an Ollama model with the current project's prompt **baked in**,
named after the repo you are standing in — `quantic-27b` in Quantic,
`<app>-27b` in a Rails app.

```bash
llm-ollama qwen4 large      # -> <project>-qwen4, for coding on the desktop
ollama pull qwen3.6:27b     # the base
llm-ollama list             # variants and context profiles
llm-ollama 27b              # -> <project>-27b
llm-ollama 27b large        # bigger context, for a 64 GB machine
ollama run quantic-27b
```

`qwen4` keeps the sampling settings it was published with; the older variants
get temperature 0.3 and top_p 0.9, as before.

Profiles set the context window only. Offload is left to Ollama, which sizes
it to whatever GPU it finds — the table used to carry hand-picked `num_gpu`
layer counts "sized for 16 GB VRAM" on a machine nobody had measured, which
is wrong on any other card and silently so. `NUM_GPU=<n>` pins it.

Why bother, when llama.cpp is faster on an iGPU? Because of the one real
asymmetry between the runtimes: **Ollama bakes the prompt into the model**, so
every client that connects inherits it. llama.cpp's server cannot — `llama-cli`
takes `-sysf`, but `llama-server` has no system-prompt flag at all, which is
correct for a server whose clients each send their own system message. If you
want the project context to follow the model everywhere, Ollama is the way.

Ollama has no include directive, so the prompt must be inlined into a
Modelfile. Generating it is what stops the copy-paste: the same prompt had
been pasted into eight Modelfiles in one repo, two of them describing the
wrong model entirely.

## Intel Vulkan

`-fa`, `-ub` and `--cache-reuse` crash the Intel driver on Lunar Lake. The
launch flags are deliberately plain; do not add them back without testing.
