# syntax=docker/dockerfile:1
# api/tryon, one image for three jobs (build context = the repository root, for the Kafka JSON Schemas in api/common/contract):
#   docker build -f api/tryon/Dockerfile .
#   python -m worker                        the Kafka worker (Cloud Run service): photo renders through FASHN, and the three jobs below
#   python -m worker.gpu_job drape          Cloud Run job on an L4: GarmentCode pattern and box mesh, then the cloth drape (NVIDIA Warp)
#   python -m worker.gpu_job (kind in env)  Cloud Run job, CPU only: Anny body portraits (body) and the re-fit of a drape to a shopper (fit)
# The Warp fork GarmentCode simulates with (NvidiaWarp-GarmentCode) is under NVIDIA's Source Code License, research and evaluation use only,
# so it is built in only with --build-arg WITH_WARP=true (see ASSET-LICENSES.md); without it the drape job answers `failed` and nothing else changes.
ARG WITH_WARP=false
ARG CUDA=12.6.3
ARG GARMENTCODE_REF=d449629979028123a5c4dc9e732a2ec19b7fce31
ARG WARP_REF=63baf6855efdd89b2834b74640f84b3bb0d86b50

FROM ubuntu:24.04 AS sources
ARG GARMENTCODE_REF
RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates && rm -rf /var/lib/apt/lists/*
RUN git init -q /src/GarmentCode && cd /src/GarmentCode \
 && git remote add origin https://github.com/maria-korosteleva/GarmentCode.git \
 && git fetch -q --depth 1 origin "$GARMENTCODE_REF" && git checkout -q FETCH_HEAD && rm -rf .git

# The Warp fork, as a wheel; an empty folder when WITH_WARP is false.
FROM nvidia/cuda:${CUDA}-devel-ubuntu24.04 AS warp-build-true
ARG WARP_REF
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-venv python3-dev build-essential git git-lfs ca-certificates && rm -rf /var/lib/apt/lists/*
RUN git lfs install && git clone -q https://github.com/maria-korosteleva/NvidiaWarp-GarmentCode.git /src/warp && cd /src/warp && git checkout -q "$WARP_REF"
RUN python3 -m venv /opt/build && /opt/build/bin/pip install --no-cache-dir "numpy==1.26.4" wheel setuptools \
 && cd /src/warp && CUDA_PATH=/usr/local/cuda /opt/build/bin/python build_lib.py --cuda_path /usr/local/cuda \
 && /opt/build/bin/pip wheel --no-deps --no-build-isolation -w /wheels .
FROM ubuntu:24.04 AS warp-build-false
RUN mkdir -p /wheels
FROM warp-build-${WITH_WARP} AS warp-build

FROM nvidia/cuda:${CUDA}-runtime-ubuntu24.04
ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-venv libcairo2 libgl1 libglib2.0-0 libgomp1 && rm -rf /var/lib/apt/lists/*
WORKDIR /app

# GarmentCode's environment (numpy below 2), with the Warp wheel when it was built.
COPY api/tryon/requirements-garmentcode.txt ./
COPY --from=warp-build /wheels /wheels
RUN python3 -m venv /opt/venv-gc && /opt/venv-gc/bin/pip install -r requirements-garmentcode.txt \
 && if ls /wheels/*.whl >/dev/null 2>&1; then /opt/venv-gc/bin/pip install --no-deps /wheels/*.whl; fi \
 && rm -rf /wheels

# The worker's environment: Kafka, storage, the vision model, and the Anny body model on CPU torch.
COPY api/tryon/requirements.txt api/tryon/requirements-worker.txt api/tryon/requirements-anny.txt ./
RUN python3 -m venv /opt/venv && /opt/venv/bin/pip install -r requirements-worker.txt \
 && /opt/venv/bin/pip install --extra-index-url https://download.pytorch.org/whl/cpu -r requirements-anny.txt

COPY --from=sources /src/GarmentCode /opt/garment-drape/src/GarmentCode
COPY api/tryon/tryon ./tryon
COPY api/tryon/worker ./worker
COPY api/tryon/tools/garment_box.py api/tryon/tools/drape_warp.py ./tools/
COPY api/tryon/assets/base-clothing ./assets/base-clothing
COPY api/tryon/assets/g3d ./assets/g3d
COPY api/common/contract/*.schema.json ./contract/
RUN useradd -m -u 10001 appuser && chown -R appuser /app
USER appuser

ENV PATH=/opt/venv/bin:$PATH CONTRACT_DIR=/app/contract \
    GARMENTCODE_DIR=/opt/garment-drape/src/GarmentCode GARMENT_DRAPE_DIR=/opt/garment-drape TRYON_BOX_PYTHON=/opt/venv-gc/bin/python
ENV PORT=8087
EXPOSE 8087
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python -c "import os,urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:'+os.environ.get('PORT','8087')+'/health').status==200 else 1)"
CMD ["python", "-m", "worker"]
