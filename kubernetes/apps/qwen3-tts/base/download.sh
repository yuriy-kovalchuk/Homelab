#!/bin/sh
# Fetches the talker named by $TALKER ($TALKER_SHA256) and the shared codec.
set -eu
base=https://huggingface.co/Serveurperso/Qwen3-TTS-GGUF/resolve/b7ee2e8c7459c3bea99da23e3d178125a7d1713c

fetch() {
  [ -f "/models/$1" ] && return
  # Per pod, so that both Deployments can start on an empty volume at once.
  part="/models/$1.$HOSTNAME.part"
  wget -O "$part" "$base/$1"
  echo "$2  $part" | sha256sum -c - || { rm -f "$part"; exit 1; }
  mv -f "$part" "/models/$1"
}

rm -f "/models/"*".$HOSTNAME.part"
fetch "$TALKER" "$TALKER_SHA256"
fetch qwen-tokenizer-12hz-Q8_0.gguf 1883beeed99348fc35e23dd225e9082f93f6f8c109330a33d935baa8acdbfd94
