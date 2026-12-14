{
  pkgs,
  lib,
  config,
  self,
  secrets,
  host,
  ...
}:
let
  llama_pkg = (
    pkgs.llama-cpp.override {
      cudaSupport = true;
      vulkanSupport = true;
      cpuArchDynamicDispatch = true;
    }
  );
  /*
    .overrideAttrs
    # TMP version bump since nixpkgs lacks behind
    (
      old: {
        version = "1.1.1";

        src = pkgs.fetchFromGitHub {
          owner = "ggml-org";
          repo = "llama.cpp";
          tag = "v1.1.1";
          hash = "sha256-TbaztJwADE4M3BsdAQ/tz44UuzHWDRU6uWZWInzjgLw=";
        };

        npmDepsHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";
      }
    );
  */

  models = {
    # see:
    # every attribute is a command line arg to 'llama serve' and partially 'llama download'
    # https://wiki.nixos.org/wiki/Llama-cpp#Migration_to_nixos-unstable_(RFC42)
    # https://github.com/ggml-org/llama.cpp/blob/master/docs/preset.md
    # https://huggingface.co/unsloth/Qwen3.8-27B-GGUF?local-app=llama.cpp

    "Qwen3.8-27B" = rec {
      alias = "Qwen3.8";
      hf-repo = "unsloth/Qwen3.8-27B-GGUF:Q5_K_S"; # 18.7 GB
      #hf-repo = "unsloth/Qwen3.8-27B-GGUF:Q8_K_XL"; # 31.6GB
      #hf-repo = "unsloth/Qwen3.8-27B-GGUF:Q6_K"; # 22 GB

      n-gpu-layers = 63; # of 64
      n-gpu-layers-draft = 0;

      ctx-size = 75 * 1024;
      #reasoning-budget = ctx-size / 4;
      #reasoning-effort = "low";
      #n-predict = ctx-size / 4;
      #no-reasoning-preserve = "";

      temperature = 1.0;
      top-k = 20;
      top-p = 0.95;
      min-p = 0.0;
      repeat-penalty = 1.0;
      presence-penalty = 0.0;

      spec-type = "draft-mtp";
      spec-draft-n-max = 2;
      spec-draft-type-k = "q8_0";
      spec-draft-type-v = "q8_0";
    };

    "Qwen4-35B-A3B" = {
      alias = "Qwen4";
      hf-repo = "unsloth/Qwen4-35B-A3B-GGUF:Q4_K_S"; # 22.7 + 11.3 GB

      temperature = 1.0;
      top-k = 20;
      top-p = 0.95;
      min-p = 0.0;

      load-mode = "mmap";
      lazy-mode = "on";

      spec-type = "draft-mtp";
      spec-draft-n-max = 2;

      ctx-size = 160 * 1024;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
      flash-attn = "on";
    };

    #"TestModel_SmolLM2" = {
    #  hf-repo = "tensorblock/SmolLM2-135M-Instruct-GGUF";
    #  hf-file = "SmolLM2-135M-Instruct-Q3_K_M.gguf";
    #  #spec-type = "none";
    #};
  };

  cuda_device = "CUDA0";

in
{
  home-manager.users.${secrets.username}.home.packages = [
    llama_pkg
  ];

  services.llama-cpp = {
    enable = true;
    package = llama_pkg;

    settings = {
      host = "127.0.0.1";
      port = 8080;

      device = cuda_device;
      threads = 23;
      cache-ram = -1; # 24 * 1024;
      #fit-target = cache-ram;
      numa = "numactl";

      flash-attn = "on";
      batch-size = 1024;
      ubatch-size = 256;
      override-tensor = builtins.concatStringsSep "," [
        "token_embd.weight=CPU"
        "per_layer_token_embd=CPU"
      ]; # frees vram
      load-mode = "none";
      rope-scaling = "yarn";
      #kv-unified = "";
      keep = -1;
      context-shift = "";
      #jinja = "";

      reasoning-budget-message = lib.escapeShellArg "Internal reasoning truncated! Compact your relevant progress!";
      offline = "";
      cors-origins = "localhost";
      parallel = 1;
      models-max = 1;
      sleep-idle-seconds = 5 * 60;
      verbosity = if host.debug then 3 else 2;

      models-preset = (pkgs.formats.ini { }).generate "llama-models-presets.ini" models;
    };
  };

  systemd.services = {
    llama-cpp = {
      after = [ config.systemd.services.llama-model-loader.name ];
      requires = [ config.systemd.services.llama-model-loader.name ];
      wantedBy = lib.mkForce [ ];

      environment = {
        # DANGEROUS: exceeds ram fast! Beware of too much ctx-size and heavy tool calls.
        GGML_CUDA_ENABLE_UNIFIED_MEMORY = "1";

        # https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md
        GGML_CUDA_FORCE_MMQ = "1";
        GGML_CUDA_FA_ALL_QUANTS = "1";
        #GGML_CUDA_FORCE_CUBLAS = "1";
      };

      serviceConfig = (
        import "${self}/lib/mk_systemd_service.nix" {
          PrivateDevices = false; # required for cuda
          ProcSubset = lib.mkForce "all"; # required for "/proc/meminfo" / unified memory
          MemoryMax = "30G";
          MemoryHigh = "28G";
          OOMPolicy = "kill";
          ManagedOOMSwap = "kill";
          ManagedOOMMemoryPressure = "kill";
          ManagedOOMMemoryPressureLimit = "30%";
          ManagedOOMMemoryPressureDurationSec = "1s";
        }
      );
    };

    llama-model-loader = {
      requires = [ "network-online.target" ];

      unitConfig.RefuseManualStart = true;

      serviceConfig =
        (builtins.removeAttrs config.systemd.services.llama-cpp.serviceConfig [
          "IPAddressDeny"
          "AddressAllow"
          "ExecStart"
          "Restart"
        ])
        // {
          Type = "oneshot";
        };

      script = ''
        cached_models=$(${llama_pkg}/bin/llama-cli --cache-list)
        found_devices=$(${llama_pkg}/bin/llama-cli --list-devices)

        ${lib.optionalString host.debug ''
          echo Cached models in "$LLAMA_CACHE"
          echo "$cached_models"
          echo "$found_devices"
        ''}

        if ! grep -q "${cuda_device}" <<< "$found_devices"; then
          echo Missing cuda device: ${cuda_device}
          exit 1
        fi

        ${builtins.toString (
          builtins.map (model: ''
            echo Checking "${model.hf-repo}"

            if ! grep -q "${model.hf-repo}" <<< "$cached_models"; then
              echo Mising! Downloading from huggingface.co ...
              ${llama_pkg}/bin/llama download --hf-repo "${model.hf-repo}"
              echo 'llama download' terminated
            fi
          '') (builtins.attrValues models)
        )}

        chmod --recursive a-w "$LLAMA_CACHE"
      '';
    };
  };
}
