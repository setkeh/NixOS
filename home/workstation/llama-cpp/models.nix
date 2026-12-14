{ config, pkgs, lib, ... }:
let
  # Every model llama-server can load, described once. The deployed models
  # directory and models.ini are both generated from this attrset, so the paths
  # llama-server reads can never drift from the files that were actually pinned.
  #
  # Hashes are the SHA-256 Hugging Face publishes for each LFS file (the `oid`
  # from the paths-info API), converted to SRI with:
  #   nix hash convert --hash-algo sha256 --to sri <hex>
  # The URL is pinned to a repo commit rather than `main` so the URL itself is
  # stable; the hash is what guarantees the bytes.
  models = {
    "qwen3.8-flash" = {
      repo = "unsloth/Qwen3.8-Flash-Next-GGUF";
      revision = "38bb39ee97821de2c9009abb7e93950eec396e66";
      dir = "UD-IQ3_XXS";
      shards = [
        {
          file = "Qwen3.8-Flash-Next-UD-IQ3_XXS-00001-of-00003.gguf";
          hash = "sha256-Jo+B/e3zFJpTjyUjCJJ6TV0fbgYsF4VopR47UZdE+Kg=";
        }
        {
          file = "Qwen3.8-Flash-Next-UD-IQ3_XXS-00002-of-00003.gguf";
          hash = "sha256-z+YAsja4jH+tFhOlyl6DufK+tjy9RMMrK+UKRHR8aV8=";
        }
        {
          file = "Qwen3.8-Flash-Next-UD-IQ3_XXS-00003-of-00003.gguf";
          hash = "sha256-8ZEro0x5Qn0ilaWNyytzK1kxr1vvejc8YFV6V9nuclA=";
        }
      ];
      # Vision projector (mtmd). Lives at the repo root, not in `dir`. Omit for
      # text-only models. Offloaded to the GPU by default; set
      # `no-mmproj-offload = true` in settings to keep it on the CPU.
      mmproj = {
        file = "mmproj-F16.gguf";
        hash = "sha256-H3t/C5hM8GXGBDYMKcgJg2LtYbKQ2w/xLG82C7GoqYA=";
      };
      # Per-model llama-server settings, written verbatim into this model's
      # ini section. Anything llama-server accepts as a long option works here.
      settings = {
        ctx-size = 128000;
        n-gpu-layers = 99;
        n-cpu-moe = 36;
        flash-attn = true;
        # Host-RAM cap for the prompt cache. It competes with the page cache that
        # holds the experts, so keep it modest on a 62 GB box.
        cache-ram = 6144;
        # q8_0 KV cache halves the per-token KV cost; needs flash-attn (on).
        cache-type-k = "q8_0";
        cache-type-v = "q8_0";
        # No ubatch-size above the default: 2048 grew the compute buffer at runtime until the
        # GPU ran out of memory for command submission and niri crashed (Aegis-AIOS #140). The
        # model still loads fine at 2048; the failure only shows on the first large prefill.
        load-mode = "auto";
      };
    };

    # The everyday tier: voice, home automation, coding, review and the librarian. A dense 27B
    # small enough to live entirely in VRAM, so none of its weights are paged from disk or read
    # from system RAM. Hybrid attention: only 16 of its 64 layers keep a KV cache, so a 128k
    # context costs ~4.2 GiB at q8 (Aegis-AIOS #140).
    "qwen3.8-27b" = {
      repo = "unsloth/Qwen3.8-27B-GGUF";
      revision = "4ca720788d1e01f1bff70c033e0d0028fd02e502";
      # No `dir`: this repo keeps its GGUFs at the root.
      shards = [
        {
          file = "Qwen3.8-27B-UD-Q4_K_M.gguf";
          hash = "sha256-Mi4ZT/eXQce6pJfCQPZ39UsgGw76tEyo5Q8SKzkSNII=";
        }
      ];
      mmproj = {
        file = "mmproj-F16.gguf";
        hash = "sha256-y7hBqe4GNrLsFy9buN8uqN/rAekP58YSZYHWYqC05D4=";
      };
      settings = {
        # Hermes will not start below 64k.
        ctx-size = 128000;
        n-gpu-layers = 99;
        flash-attn = true;
        cache-type-k = "q8_0";
        cache-type-v = "q8_0";
        # The projector stays on the CPU: 0.88 GiB of VRAM is the margin that keeps niri
        # alive, and voice never sends images. Image turns still work, just slower.
        no-mmproj-offload = true;
        load-mode = "auto";
        cache-ram = 16384;
        log-verbosity = 4;
      };
    };

    # Coding MoE: 30B total, 3B active. Text only. 17.3 GiB of weights plus ~52 KiB of q8 KV
    # per token (48 layers x 4 KV heads x 128) would overrun the card at 64k, so the experts of
    # 6 layers (~2 GiB) stay in system RAM; with 3B active that costs little speed.
    "qwen3-coder-30b" = {
      repo = "unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF";
      revision = "b17cb02dd882d5b6ab62fc777ad2995f19668350";
      shards = [
        {
          file = "Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf";
          hash = "sha256-+tw+X41Cv36JSnhbBQguR9ruTfJmgDiYF+IJMFbwiK0=";
        }
      ];
      settings = {
        ctx-size = 65536;
        n-gpu-layers = 99;
        n-cpu-moe = 6;
        flash-attn = true;
        cache-type-k = "q8_0";
        cache-type-v = "q8_0";
        load-mode = "auto";
        # Model card defaults; requests can still override them.
        temp = 0.7;
        top-p = 0.8;
        top-k = 20;
        repeat-penalty = 1.05;
      };
    };

    # Qwen4 MoE: 35B total, 3B active, vision, native 1M context. 40 layers, but only the 10
    # sparse-attention layers keep a KV cache (2 KV heads x 256), so 128k at q8 is ~1.7 GiB; the
    # weights are what fill the card. Each quant is two files: file 1 is the model (19.1 GiB:
    # 16.8 experts, 2.3 the rest, with the MTP layer built in) and file 2 is only the per-layer
    # n-gram table ("engram", 11.5 GB), which stays on disk and is read on demand.
    "qwen4-35b" = {
      repo = "unsloth/Qwen4-35B-A3B-GGUF";
      revision = "3260a77d6f04ad2a5b227b1915b6a1d148140fad";
      dir = "UD-IQ4_XS";
      shards = [
        {
          file = "Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf";
          hash = "sha256-msHW0gdlavRXVx96zQaJbwrxpxxAzRTqHJnSwdK9GDI=";
        }
        {
          file = "Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf";
          hash = "sha256-QZuThW55pvIzgWDZjTtrdQQsV3hq+SwwEEBbe4CNxLQ=";
        }
      ];
      mmproj = {
        file = "mmproj-BF16.gguf";
        hash = "sha256-2zzO9ydJMnK9M4yoej4YbKr1/kQhGN4cVh9+B6wVpw4=";
      };
      settings = {
        ctx-size = 131072;
        n-gpu-layers = 99;
        # Experts of this many layers stay in system RAM (~0.41 GiB each). Measured 2026-12-14
        # on 1.1.1: at 8, llama-server held 19.8 GiB of VRAM. At 14 it holds 17.6 GiB loaded and
        # 18.2 GiB after a 31k-token prompt (13.4 weights, 1.7 KV, 0.3 recurrent state, ~1 compute,
        # ~0.8 MTP draft context, the rest ROCm overhead): ~21 GiB on the card beside a 3 GiB
        # desktop. Each step down adds ~0.41 GiB; keep the desktop in mind before lowering it.
        n-cpu-moe = 14;
        flash-attn = true;
        cache-type-k = "q8_0";
        cache-type-v = "q8_0";
        # Engram on the SSD: mmap the files, read n-gram table rows from disk on demand
        # instead of keeping the 11.5 GB resident, and never put the table in VRAM.
        load-mode = "mmap";
        lazy-mode = "on";
        override-tensor = "per_layer_token_embd=CPU";
        # Speculative decoding with the MTP layer built into the quant. Unsloth's numbers: draft
        # tokens 2 and 3 are where the updated (Dec 7) MTP gains, so draft at least 2. Measured
        # here: 512-token generation 85.7 tok/s with it vs 64.5 without (57% of drafts accepted),
        # for ~1.9 GiB more VRAM.
        spec-type = "draft-mtp";
        spec-draft-n-max = 2;
        # Same VRAM margin rule as the 27B: the projector stays on the CPU.
        no-mmproj-offload = true;
        # Model card, thinking mode (the default); requests can still override them.
        temp = 1.0;
        top-p = 0.95;
        top-k = 20;
        min-p = 0.0;
      };
    };

    # Gemma 4 MoE: 26B total, 4B active, 15.8 GiB of weights. Sliding-window attention on most
    # layers keeps the KV cache small, so it stays at the default f16 and flash-attn is left on
    # auto (Gemma's wide global-layer heads are not a given on the ROCm flash-attn path).
    "gemma4-26b" = {
      repo = "unsloth/gemma-4-26B-A4B-it-GGUF";
      revision = "c099eb48e663fd284577b04978a94ffccb261841";
      shards = [
        {
          file = "gemma-4-26B-A4B-it-UD-Q4_K_XL.gguf";
          hash = "sha256-73KMjgwzf9EGe5R68Abjip7yQZ5W/s7U/Sm0vwY24ww=";
        }
      ];
      mmproj = {
        file = "mmproj-F16.gguf";
        hash = "sha256-QYpthyMGfNcSI1+su8XLpsj7vUE/wSktKqzloCfVpC8=";
      };
      settings = {
        ctx-size = 65536;
        n-gpu-layers = 99;
        # Same VRAM margin as the 27B: the projector stays on the CPU.
        no-mmproj-offload = true;
        load-mode = "auto";
        temp = 1.0;
        top-p = 0.95;
        top-k = 64;
      };
    };
  };

  # Settings applied to every model via the `[*]` section.
  globalSettings = {
    ctx-size = 4096;
    n-gpu-layers = 99;
  };

  modelsDir = "${config.xdg.configHome}/llama-cpp/models";

  fetchFile = model: relPath: hash:
    pkgs.fetchurl {
      url = "https://huggingface.co/${model.repo}/resolve/${model.revision}/${relPath}";
      inherit hash;
    };

  # Where a shard lives in its repo. `dir` is optional: some repos keep every quant in a
  # subdirectory, others keep the GGUFs at the root.
  shardPath = model: shard:
    if model ? dir then "${model.dir}/${shard.file}" else shard.file;

  # The projector is linked under a per-model name so two models shipping a
  # file called mmproj-F16.gguf cannot collide in the shared directory.
  mmprojName = name: "${name}.mmproj.gguf";

  # One directory containing every shard of every model, as symlinks into the
  # store. llama.cpp finds split files by rewriting the -0000N-of-0000M suffix
  # of the first shard's path, so all shards must sit side by side.
  modelsFarm = pkgs.linkFarm "llama-cpp-models" (lib.concatLists (lib.mapAttrsToList
    (name: model:
      map (shard: {
        name = shard.file;
        path = fetchFile model (shardPath model shard) shard.hash;
      }) model.shards
      ++ lib.optional (model ? mmproj) {
        name = mmprojName name;
        path = fetchFile model model.mmproj.file model.mmproj.hash;
      })
    models));

  # llama-server is pointed at the first shard; it loads the rest itself.
  modelSection = name: model: {
    model = "${modelsDir}/${(builtins.head model.shards).file}";
  } // lib.optionalAttrs (model ? mmproj) {
    mmproj = "${modelsDir}/${mmprojName name}";
  } // model.settings;

  modelsIni = lib.generators.toINI {
    mkKeyValue = lib.generators.mkKeyValueDefault { } " = ";
  } ({ "*" = globalSettings; } // lib.mapAttrs modelSection models);

in {
  xdg.configFile."llama-cpp/models".source = modelsFarm;
  xdg.configFile."llama-cpp/models.ini".text = modelsIni;
}
