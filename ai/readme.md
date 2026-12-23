Top local models as of today (Dec 21, 2026)
Model
Type
Why it's on top
Fits your 16 GB?
Qwen4-35B-A3B (Dec 3)	MoE, 3B active	#1 on Artificial Analysis' open 4–40B Intelligence Index; 1M ctx	Barely — 37 GB in Ollama, runs mostly in your 32 GB RAM (slow-ish, ~126 tok/s on 3090s)
Qwen 3.8 27B (Aug)	Dense, multimodal, 262K ctx	Best overall dense pick; GPQA 89.2, IFBench 79.5 — the one Hermes already runs for you	Yes at 3-bit: 13.8 GB (AD-IQ3_S), ~8K practical context
Qwen 3.6 35B-A3B	MoE, 3B active	Speed king of the tier, ~130+ tok/s, fully on-card	Yes at 3-bit (13.2 GB)
Gemma 4 26B-A4B / 31B	MoE / dense	Best instruction-following of the tier (IFBench 72+), strong vision	26B-A4B yes (QAT 4-bit ~14–15.6 GB, tight); 31B no
Ornith 1.5 35B-A3B (new)	MoE	Agentic-coding pick, 13.7 GB at 3-bit	Yes
gpt-oss-20b	MoE, native MXFP4	OpenAI's reasoning/tool-call workhorse, 12.8 GiB	Yes, comfortable
Desensored — yes, and it's a real option for your box
The uncensored scene in Dec 2026 centers on abliterated (refusal-direction surgically removed) and Heretic (RL fine-tune) builds — note the Heretic tooling itself was archived by its author Nov 28, but all the existing builds still work. For the 16 GB tier specifically:

Build
Size (Q4_K_M)
Notes
huihui_ai/Qwen3.8-abliterated:27b (Ollama)	16.55 GB	De-censored version of the model you're already running. 5.4M downloads in 30 days. 16.55 GB is just over your card → use its 3-bit quant (~13 GB) and it fits fully
huihui_ai/gemma-4-abliterated:26b (Ollama)	18 GB	Near-zero capability loss vs stock Gemma 4 26B-A4B (best UGI NatInt in the group); a few expert layers spill to RAM
Gemma 4 26B-A4B Heretic (llmfan46 GGUF)	16.8 GB	~3/100 refusals remaining, fast MoE
Qwen 3.8 27B Heretic (heretic-org / mradermacher GGUF)	~16.5 GB	0/100 refusals (base is 99/100), KL 0.05
Two caveats: Qwen's base license is the Qwen Community License — personal home use is fine, but commercial/selling access needs a separate license. And huihui's Qwen 3.8 repo ships experimental ternary files that stock llama.cpp can't run — stick to standard quants.

What I'd actually run on your 9070 XT
Since the whole constraint is "Qwen3.8-27B owns the VRAM," the zero-friction desensored route is:

Swap the model, not the stack: drop huihui-ai's Qwen3.8-27B-abliterated 3-bit GGUF (~13 GB) into ~/.hermes/models/ where your current Q4_K_M file sits — same architecture, same llama.cpp server, de-censored, and it would sit fully in VRAM instead of CPU-spilling like the current Q4. Your chat gets uncensored and faster in one move.
Or consolidate on Ollama as I proposed (gpt-oss:20b / Qwen 3.6 3-bit for the normal slot + an abliterated model when you want it).
Want me to stage option 1 — download the abliterated 3-bit GGUF, verify its hash, and prepare the exact swap (old file kept as backup) for you to greenlight?


