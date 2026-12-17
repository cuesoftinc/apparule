# syntax=docker/dockerfile:1
# api/tryon, one image for three jobs (build context = the repository root, for the Kafka JSON Schemas in api/common/contract):
#   docker build -f api/tryon/Dockerfile .
#   python -m worker                        the Kafka worker (Cloud Run service): photo renders through FASHN, and the three jobs below
#   python -m worker.gpu_job drape          Cloud Run job on an L4: GarmentCode pattern and box mesh, then the cloth drape (upstream NVIDIA Warp, Apache-2.0)
#   python -m worker.gpu_job (kind in env)  Cloud Run job, CPU only: Anny body portraits (body) and the re-fit of a drape to a shopper (fit)
# Warp needs only the NVIDIA driver, which Cloud Run mounts into a GPU instance, so the base is plain Ubuntu.
ARG GARMENTCODE_REF=d449629979028123a5c4dc9e732a2ec19b7fce31

FROM mirror.gcr.io/library/ubuntu:24.04 AS sources
ARG GARMENTCODE_REF
RUN for i in 1 2 3 4 5; do \
      apt-get -o Acquire::Retries=5 update \
      && apt-get -o Acquire::Retries=5 install -y --no-install-recommends git ca-certificates && break; \
      [ "$i" = 5 ] && exit 1; sleep $((i * 5)); \
    done && rm -rf /var/lib/apt/lists/*
RUN git init -q /src/GarmentCode && cd /src/GarmentCode \
 && git remote add origin https://github.com/maria-korosteleva/GarmentCode.git \
 && git fetch -q --depth 1 origin "$GARMENTCODE_REF" && git checkout -q FETCH_HEAD && rm -rf .git

FROM mirror.gcr.io/library/ubuntu:24.04
ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 PIP_DEFAULT_TIMEOUT=120 PIP_RETRIES=5 DEBIAN_FRONTEND=noninteractive
# libegl1 and libgles2: mediapipe 1.x's native task library (the portrait's cut-out, the texture's pose) links libEGL and libGLESv2 even on CPU;
# without them every cut-out failed with an OSError and the portrait kept FASHN's backdrop.
RUN for i in 1 2 3 4 5; do \
      apt-get -o Acquire::Retries=5 update \
      && apt-get -o Acquire::Retries=5 install -y --no-install-recommends python3 python3-venv libcairo2 libgl1 libegl1 libgles2 libglib2.0-0 libgomp1 && break; \
      [ "$i" = 5 ] && exit 1; sleep $((i * 5)); \
    done && rm -rf /var/lib/apt/lists/*
WORKDIR /app

# GarmentCode's environment (numpy below 2): the pattern and the box mesh.
COPY api/tryon/requirements-garmentcode.txt ./
RUN python3 -m venv /opt/venv-gc && /opt/venv-gc/bin/pip install -r requirements-garmentcode.txt

# The worker's environment: Kafka, storage, the vision model, Warp for the drape and the Anny body model on CPU torch.
COPY api/tryon/requirements.txt api/tryon/requirements-worker.txt api/tryon/requirements-anny.txt api/tryon/requirements-drape.txt ./
RUN python3 -m venv /opt/venv && /opt/venv/bin/pip install -r requirements-worker.txt -r requirements-drape.txt \
 && /opt/venv/bin/pip install --extra-index-url https://download.pytorch.org/whl/cpu -r requirements-anny.txt

COPY --from=sources /src/GarmentCode /opt/garment-drape/src/GarmentCode
COPY api/tryon/tryon ./tryon
COPY api/tryon/worker ./worker
# The shopper's body is the Measure body, composed by body3d itself (api/segmentation/body3d): its code, the two baseline characters' sculpted, photo-textured
# heads (characters/F1 and M1), and its CC0 eyes, brows and lashes, fetched here against their pinned SHA-256 (the HDRI the viewers light with comes with them).
COPY api/segmentation/body3d/*.py ./body3d/
COPY api/segmentation/body3d/characters ./body3d/characters
ENV APPARULE_BODY3D_ASSETS=/app/body3d-assets
RUN /opt/venv/bin/python -m body3d.fetch_assets
COPY api/tryon/tools/garment_box.py api/tryon/tools/drape_open.py api/tryon/tools/warm_anny_cache.py ./tools/
COPY api/tryon/assets/base-clothing ./assets/base-clothing
COPY api/segmentation/selfie_segmenter.tflite ./assets/selfie_segmenter.tflite
COPY api/tryon/assets/g3d ./assets/g3d
COPY api/common/contract/*.schema.json ./contract/
# Anny builds its model data from source files into ANNY_CACHE_DIR on first use (about 85 s a run); built here, the jobs read it from the image.
ENV ANNY_CACHE_DIR=/opt/anny-cache
RUN /opt/venv/bin/python tools/warm_anny_cache.py
RUN useradd -m -u 10001 appuser && chown -R appuser /app /opt/anny-cache
COPY --from=gcr.io/datadoghq/serverless-init:1 /datadog-init /app/datadog-init
USER appuser

ENV PATH=/opt/venv/bin:$PATH CONTRACT_DIR=/app/contract \
    GARMENTCODE_DIR=/opt/garment-drape/src/GarmentCode TRYON_BOX_PYTHON=/opt/venv-gc/bin/python
ENV PORT=8087
EXPOSE 8087
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python -c "import os,urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:'+os.environ.get('PORT','8087')+'/health').status==200 else 1)"
# The wrapper is the ENTRYPOINT: a Cloud Run job or service sets `args`, never `command`, so it keeps running ("ddtrace-run" "python" "-m" "worker.gpu_job" "drape").
ENTRYPOINT ["/app/datadog-init"]
CMD ["ddtrace-run", "python", "-m", "worker"]
