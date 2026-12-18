let
  module =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.embed-server;
      name = "embed-server";
      containerPort = 8080;
      # harrier-oss-v1-0.6b (Qwen3, last-token pooling) at q8_0, which halves
      # the weights. It runs on the CPU, leaving the GPU to scribe's models: on
      # the GPU it held ~1.5 GB, most of it CUDA buffers rather than weights. The GGUF
      # carries pooling_type=last and add_eos_token, matching the HF tokenizer's
      # trailing <|endoftext|>; validated against sentence-transformers with
      # ~/Projects/snippet-evals/validate_embed_server.py (cosine >= 0.998).
      # llama-server downloads it on first start into stateDir, keeping the
      # 610 MiB model out of the system closure.
      modelFile = "harrier-oss-v1-0.6b.Q8_0.gguf";
      modelUrl = "https://huggingface.co/mradermacher/harrier-oss-v1-0.6b-GGUF/resolve/d79decec1ab9442e969e79804515b9c31683d30e/${modelFile}";
      stateDir = "/var/lib/${name}";
    in
    {
      options.services.embed-server = {
        enable =
          lib.mkEnableOption "OpenAI-compatible embedding server for tool search (llama.cpp, CPU)"
          // {
            default = true;
          };

        port = lib.mkOption {
          type = lib.types.port;
          default = 38978;
          description = "Host port for POST /v1/embeddings, bound to 127.0.0.1.";
        };
      };

      config = lib.mkIf cfg.enable {
        virtualisation.podman.enable = true;

        virtualisation.oci-containers.containers.${name} = {
          autoStart = true;
          # server-b11176, per-platform manifest.
          image =
            "ghcr.io/ggml-org/llama.cpp:server@"
            + {
              x86_64-linux = "sha256:b74a168a10b13129ce8973582a5c699fadecde45945a8b8b004b79e34f4ff1ab";
              aarch64-linux = "sha256:9ec6c08be381cfd3ea66357e9e020179a5f9d3bd04f6ab424ec306fbc99ea33f";
            }
            .${pkgs.stdenv.hostPlatform.system};
          ports = [ "127.0.0.1:${cfg.port |> toString}:${containerPort |> toString}" ];
          volumes = [ "${stateDir}:/models" ];
          extraOptions = [
            "--security-opt=label=disable"
            # The first healthcheck fires while the model is still loading,
            # so a live llama-server process counts as healthy.
            "--health-cmd"
            ''curl -fs --max-time 5 http://localhost:${containerPort |> toString}/health || [ "$(cat /proc/1/comm)" = llama-server ]''
          ];
          cmd = [
            "-m"
            "/models/${modelFile}"
            "--model-url"
            modelUrl
            "--embedding"
            "--pooling"
            "last"
            "--host"
            "0.0.0.0"
            "--port"
            (containerPort |> toString)
            # 1 slot x 1024 tokens; the longest catalogue doc is ~630 tokens. Queries
            # take ~35 ms, so one slot rarely queues; a query arriving mid catalogue
            # re-embed (~1 min) waits for it. Embeddings need a whole input in one ubatch.
            "-c"
            "1024"
            "-np"
            "1"
            "-b"
            "1024"
            "-ub"
            "1024"
          ];
        };

        systemd.tmpfiles.rules = [ "d ${stateDir} 0755 root root -" ];

        # First start pulls the image and the model.
        systemd.services."podman-${name}".serviceConfig.TimeoutStartSec = lib.mkForce "30min";
      };
    };
in
{
  flake.modules.nixos.agent-services = module;
}
