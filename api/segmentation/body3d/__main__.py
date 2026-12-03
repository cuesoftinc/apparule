"""python -m body3d export --preset amara --height-cm 172 --out amara.glb [--rings] [--texture-size 2048]"""

from __future__ import annotations

import argparse
import json

from .params import PRESETS


def main() -> None:
    parser = argparse.ArgumentParser(prog="body3d", description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    export = sub.add_parser("export", help="export one body as a .glb")
    export.add_argument("--preset", choices=sorted(PRESETS), default="amara")
    export.add_argument("--height-cm", type=float, default=None)
    export.add_argument("--out", required=True)
    export.add_argument("--rings", action="store_true", help="include the measurement-ring overlay")
    export.add_argument("--texture-size", type=int, default=2048)
    export.add_argument("--no-hair", action="store_true")
    args = parser.parse_args()

    from .export import build_glb

    info = build_glb(PRESETS[args.preset], args.out, height_cm=args.height_cm, texture_size=args.texture_size, rings=args.rings, hair=not args.no_hair)
    print(json.dumps({k: info[k] for k in ("path", "bytes", "measurements", "arm_angle_deg")}, indent=2))


if __name__ == "__main__":
    main()
