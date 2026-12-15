#!/bin/zsh
# Qwen4 for Skylight on :12345. One request at a time, and prefix cache in RAM only,
# so nothing derived from screenshots is written to SSD.
exec sushi serve --model $HOME/.sushi/models/beamster/Qwen4-35B-A3B-Sushi-STQ-4bpw \
  --mtp --kv-quant 8 --ctx-size 32768 --max-concurrent 1 \
  --prefix-cache-disk 0 --prefix-cache-mem 4GB "$@"
