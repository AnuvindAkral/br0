# Run br0's model on the spare laptop

The Mac runs br0, the notch, Calendar, speech recognition and window text
extraction. The Ryzen 7 4800H laptop can serve the language model for br0 over
a private connection. Use a supported NVIDIA driver, Ollama on the laptop
and an SSH server you can already sign into.

The RTX 2060 is on Ollama's NVIDIA support list. Start with `qwen3:4b`, whose
Q4_K_M weights are about 2.5 GB. Actual memory includes the runtime, context
and other GPU use. Start with one request at a time and a 4,096-token context.
Try `qwen3:1.7b` if the 4B model runs partly on CPU or feels slow. Benchmark
before trying a larger model on 8 GB of system RAM. [Supported GPUs](https://docs.ollama.com/gpu) ·
[Qwen3 4B](https://ollama.com/library/qwen3:4b) · [Context length](https://docs.ollama.com/context-length)

On the laptop, verify NVIDIA sees the GPU and pull the model into Ollama.

```sh
nvidia-smi
ollama pull qwen3:4b
ollama run qwen3:4b
```

Keep the laptop's Ollama listener on its default loopback address. On the Mac,
open an SSH tunnel using the laptop account and host you already use.

```sh
ssh -N -o ExitOnForwardFailure=yes \
  -L 127.0.0.1:11435:127.0.0.1:11434 USER@SPARE-LAPTOP
```

In br0, choose **Settings → AI model → Ollama**, enter
`http://127.0.0.1:11435` and model `qwen3:4b`. Test with a short question while
the tunnel stays open. `ollama ps` on the laptop shows whether processing uses
GPU, CPU, or both. For longer source excerpts, increase the context gradually
and compare the same test. [Ollama FAQ](https://docs.ollama.com/faq)

The tunnel carries the selected question and context to your laptop. Choose
Apple Intelligence to keep language inference on the Mac when supported.
Performance and authentication on the actual spare laptop remain unmeasured.
