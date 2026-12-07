# Third-party notices (api/moderation)

The real classifier (`classifier/siglip.py`) downloads these model weights at
image build. They are never committed to this repository.

| Model | Revision | Licence | Use |
| --- | --- | --- | --- |
| [google/siglip2-base-patch16-256](https://huggingface.co/google/siglip2-base-patch16-256) | `3f9f96cb90da5dbc758b01813f2f6f1aee24c1ab` | Apache-2.0 | Zero-shot fashion score; zero-shot nudity, gore and hate checks |
| [Falconsai/nsfw_image_detection](https://huggingface.co/Falconsai/nsfw_image_detection) | `96cb0d0342c7afb80cab76ecc58b265fa44da256` | Apache-2.0 | Nudity and sexual-content check |

Both licences allow commercial use and redistribution with this notice. The
models are used unmodified; the prompts and thresholds in `classifier/siglip.py`
are ours.

Runtime libraries of the real classifier (`requirements-model.txt`): PyTorch
(BSD-3-Clause), Transformers, Tokenizers, safetensors and huggingface-hub
(Apache-2.0), Pillow (MIT-CMU), SentencePiece (Apache-2.0), protobuf
(BSD-3-Clause).

The evaluation images used to calibrate the thresholds are not part of this
repository.
