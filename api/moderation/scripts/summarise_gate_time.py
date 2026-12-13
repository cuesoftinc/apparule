"""Median and max per clip and image from the JSON lines measure_gate_time.py wrote.

    python summarise_gate_time.py results.jsonl [--limit 90]
Only the last attempt of a cell counts (an earlier one was repeated because the host was busy); every run is kept in the file.
"""

import argparse
import json
import statistics
from collections import defaultdict


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("results")
    parser.add_argument("--limit", type=float, default=90.0)
    args = parser.parse_args()
    rows = [json.loads(line) for line in open(args.results) if line.strip()]
    last = {}
    for r in rows:
        key = (r["clip"], r["label"])
        last[key] = max(last.get(key, 0), r["attempt"])
    cells = defaultdict(list)
    for r in rows:
        if r["attempt"] == last[(r["clip"], r["label"])]:
            cells[(r["clip"], r["label"])].append(r)
    order = []
    for r in rows:
        if (r["clip"], r["label"]) not in order:
            order.append((r["clip"], r["label"]))
    head = "clip label runs | wall med/max | decode med | model s/frame med | scored | decoded | cuts | outcomes | inside limit | other busy max | load1 max | MHz"
    print(head)
    for key in order:
        rs = cells[key]
        wall = [r["wall_s"] for r in rs]
        inside = sum(1 for r in rs if r["wall_s"] <= args.limit and r["status"] in (200, 422))
        outcomes = ",".join(sorted({(r["outcome"] or f"{r['status']} {r['error']}/{r['reason']}") for r in rs}))
        mpf = [r["model_s_per_frame"] for r in rs if r["model_s_per_frame"]]
        print(
            f"{key[0]} {key[1]} {len(rs)} | {statistics.median(wall):.1f}/{max(wall):.1f} | {statistics.median(r['decode_s'] for r in rs):.1f} | "
            f"{statistics.median(mpf) if mpf else 0:.3f} | {'/'.join(str(r['frames_scored']) for r in rs)} | {'/'.join(str(r['frames_decoded']) for r in rs)} | "
            f"{'/'.join(str(r['cut_frames']) for r in rs)} | {outcomes} | {inside}/{len(rs)} | {max(r['other_busy_pct'] or 0 for r in rs)} | "
            f"{max(r['load1_after'] for r in rs)} | {statistics.median(r['mhz_pinned'] or 0 for r in rs):.0f}"
        )


if __name__ == "__main__":
    main()
