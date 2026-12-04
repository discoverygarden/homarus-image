#!/usr/bin/env bash
# Smoke test: ./test/smoke.sh <image>
# Builds fixtures with the image's own ffmpeg, then checks /healthcheck, an mp3 transcode and a video thumbnail.
set -euo pipefail
IMAGE="${1:?usage: $0 <image>}"
NAME="homarus-smoke-$$"
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$NAME" "$IMAGE" >/dev/null
for _ in $(seq 1 30); do
  [ "$(docker exec "$NAME" curl -s -o /dev/null -w '%{http_code}' localhost:8080/healthcheck || true)" = 200 ] && break
  sleep 1
done
docker exec "$NAME" sh -ec '
  cd /tmp
  [ "$(curl -s -o /dev/null -w "%{http_code}" localhost:8080/healthcheck)" = 200 ] || { echo "healthcheck failed"; exit 1; }
  ffmpeg -loglevel error -f lavfi -i sine=frequency=440:duration=2 -y in.mp3
  ffmpeg -loglevel error -f lavfi -i testsrc=duration=2:size=320x240:rate=15 -c:v libx264 -y in.mp4
  code=$(curl -s -X POST -H "Content-Type: audio/mpeg" -H "Accept: audio/mpeg" -H "X-Islandora-Args: -codec:a libmp3lame -q:a 5" --data-binary @in.mp3 localhost:8080/ -o out.mp3 -w "%{http_code}")
  [ "$code" = 200 ] && [ -s out.mp3 ] || { echo "mp3 transcode failed ($code)"; exit 1; }
  code=$(curl -s -X POST -H "Content-Type: video/mp4" -H "Accept: image/jpeg" -H "X-Islandora-Args: -ss 00:00:01.000 -frames 1 -vf scale=256:-2" --data-binary @in.mp4 localhost:8080/ -o out.jpg -w "%{http_code}")
  [ "$code" = 200 ] && [ -s out.jpg ] || { echo "video thumbnail failed ($code)"; exit 1; }
  echo "smoke ok: mp3 $(wc -c < out.mp3)B, thumbnail $(wc -c < out.jpg)B"
'
