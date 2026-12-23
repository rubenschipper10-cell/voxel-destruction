#!/bin/bash
cd /workspace/chats/017da0bf52b2b3719079f811 || exit 1
mkdir -p build/p30_clips build/p30_logs
: > build/p30_clips/status.txt
date -u +"start %Y-%m-%dT%H:%M:%SZ" >> build/p30_clips/status.txt
for wave in "barrel metal_glass nuke" "rocket wall"; do
  pids=""
  for c in $wave; do
    bash tools/p30_clips_job.sh "$c" &
    pids="$pids $!"
  done
  for p in $pids; do wait "$p"; done
done
date -u +"end %Y-%m-%dT%H:%M:%SZ" >> build/p30_clips/status.txt
echo P30_CLIPS_DONE >> build/p30_clips/status.txt
