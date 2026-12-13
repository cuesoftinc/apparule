"""The real model's pinned weights, and the one step that downloads them.

Standalone on purpose (no imports from this service): the image build copies
only this file to fetch the weights, so that layer is cached until a revision
changes. `python weights.py CACHE_DIR` (or `python -m classifier.weights
CACHE_DIR`) fills the cache; the service then runs with MODEL_OFFLINE=true.
"""

import os
import sys

SIGLIP_ID, SIGLIP_REV = "google/siglip2-base-patch16-256", "3f9f96cb90da5dbc758b01813f2f6f1aee24c1ab"
NSFW_ID, NSFW_REV = "Falconsai/nsfw_image_detection", "96cb0d0342c7afb80cab76ecc58b265fa44da256"


def fetch(cache_dir: str) -> None:
    from huggingface_hub import snapshot_download

    for repo, revision in ((SIGLIP_ID, SIGLIP_REV), (NSFW_ID, NSFW_REV)):
        snapshot_download(repo, revision=revision, cache_dir=cache_dir, allow_patterns=["*.safetensors", "*.json", "*.txt", "*.model"])


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: python weights.py CACHE_DIR")
    fetch(os.path.abspath(sys.argv[1]))
    print(f"fetched {SIGLIP_ID}@{SIGLIP_REV[:7]} and {NSFW_ID}@{NSFW_REV[:7]} into {sys.argv[1]}")
