#!/bin/bash
# Renders the candidate B pictures (C83) on homebox's GPU (C90), as the iPad
# capture lane made them on 8 Dec 2026: the three 3D Body views and the two
# wide capture camera frames. Needs Blender on homebox, the studio HDRI and
# the default-look exports (plain.glb, rings.glb and their hair .npz) made
# from the body3d export with candidate B's look (feature/body/candidate-b-look).
# usage: candidate_b_pictures.sh WORK bake | time [SAMPLES] | final [SAMPLES]
set -euo pipefail
WORK=${1:?work folder holding out/ and studio_small_09_4k.hdr}
cd "$WORK"
B="${BLENDER:-/snap/bin/blender} -b --python-use-system-env"
T=$(cd "$(dirname "$0")" && pwd)
HDRI=studio_small_09_4k.hdr
case "${2:?bake, time or final}" in
  bake) $B -P "$T/bake_ao.py" -- out/rings.glb out/rings_ao.png ;;
  time)
    start=$(date +%s.%N)
    $B -P "$T/render_blender.py" -- out/plain.glb out/time --hdri "$HDRI" --hair out/plain_hair.npz --views front --samples "${3:-160}" --size 2400x1280 --hdri-strength 0.6 --exposure 0.4 --backdrop white
    echo "FRAME_SECONDS $(echo "$(date +%s.%N) - $start" | bc)" ;;
  final)
    S=${3:-160}
    $B -P "$T/render_blender.py" -- out/rings.glb out/body-render --hdri "$HDRI" --hair out/rings_hair.npz --views front --samples "$S" --size 820x1340 --hdri-strength 0.35
    $B -P "$T/render_blender.py" -- out/rings.glb out/body-render --hdri "$HDRI" --hair out/rings_hair.npz --views side,back --samples "$S" --size 940x1340 --hdri-strength 0.35
    $B -P "$T/render_blender.py" -- out/plain.glb out/sample --hdri "$HDRI" --hair out/plain_hair.npz --views front,side --samples "$S" --size 2400x1280 --hdri-strength 0.45 --exposure -0.25 --backdrop white ;;
  *) echo "unknown step $2" >&2; exit 2 ;;
esac
