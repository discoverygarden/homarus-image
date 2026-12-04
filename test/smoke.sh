#!/usr/bin/env bash
# Smoke test: ./test/smoke.sh <image>
# 1. /healthcheck, an mp3 transcode and a video thumbnail (fixtures built with the image's own ffmpeg).
set -euo pipefail
IMAGE="${1:?usage: $0 <image>}"
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
NAME="homarus-smoke-$$"
cleanup() {
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

wait_healthy() { # <port> <container>
  for _ in $(seq 1 30); do
    [ "$(curl -s -o /dev/null -w '%{http_code}' "localhost:$1/healthcheck" || true)" = 200 ] && return 0
    sleep 1
  done
  echo "container on port $1 never became healthy"; docker logs "$2" 2>&1 | tail -20; return 1
}

echo "1. conversions"
docker run -d --name "$NAME" -p 18700:8080 "$IMAGE" >/dev/null
wait_healthy 18700 "$NAME"
docker exec "$NAME" sh -ec 'cd /tmp
  ffmpeg -loglevel error -f lavfi -i sine=frequency=440:duration=2 -y in.mp3
  ffmpeg -loglevel error -f lavfi -i testsrc=duration=2:size=320x240:rate=15 -c:v libx264 -y in.mp4'
docker cp "$NAME:/tmp/in.mp3" "$WORK/in.mp3"; docker cp "$NAME:/tmp/in.mp4" "$WORK/in.mp4"
code=$(curl -s -X POST -H 'Content-Type: audio/mpeg' -H 'Accept: audio/mpeg' -H 'X-Islandora-Args: -codec:a libmp3lame -q:a 5' --data-binary @"$WORK/in.mp3" localhost:18700/ -o "$WORK/out.mp3" -w '%{http_code}')
[ "$code" = 200 ] && [ -s "$WORK/out.mp3" ] || { echo "mp3 transcode failed ($code)"; exit 1; }
code=$(curl -s -X POST -H 'Content-Type: video/mp4' -H 'Accept: image/jpeg' -H 'X-Islandora-Args: -ss 00:00:01.000 -frames 1 -vf scale=256:-2' --data-binary @"$WORK/in.mp4" localhost:18700/ -o "$WORK/out.jpg" -w '%{http_code}')
[ "$code" = 200 ] && [ -s "$WORK/out.jpg" ] || { echo "video thumbnail failed ($code)"; exit 1; }
echo "  mp3 $(wc -c < "$WORK/out.mp3")B, thumbnail $(wc -c < "$WORK/out.jpg")B"

echo "smoke ok"
