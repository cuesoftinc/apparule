# api/segmentation. Build context = the repository root, so the image can copy
# the Kafka JSON Schemas from api/common/contract:
#   docker build -f api/segmentation/Dockerfile .
FROM mirror.gcr.io/library/python:3.12-slim
ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 PIP_DEFAULT_TIMEOUT=120 PIP_RETRIES=10 CONTRACT_DIR=/app/contract
WORKDIR /app

# System libraries required by mediapipe / opencv at runtime (mediapipe 1.x
# loads libEGL/libGLESv2 even for CPU inference).
RUN for i in 1 2 3 4 5; do \
      apt-get -o Acquire::Retries=5 update \
      && apt-get -o Acquire::Retries=5 install -y --no-install-recommends libgl1 libglib2.0-0 libegl1 libgles2 && break; \
      [ "$i" = 5 ] && exit 1; sleep $((i * 5)); \
    done && rm -rf /var/lib/apt/lists/*

COPY api/segmentation/requirements.txt api/segmentation/requirements-anny.txt ./
RUN pip install -r requirements.txt

# WITH_ANNY=true adds the Anny fit (MEASURE_METHOD=anny_fit_v1): torch from the CPU wheel index, then requirements-anny.txt (Anny and its
# CC0 assets), then the trained weights pinned in anny_fit/weights.py into ANNY_FIT_MODELS (a mounted folder there wins, as in compose).
# WITH_ANNY=false builds the light image.
ARG WITH_ANNY=false
ENV ANNY_FIT_MODELS=/models/anny_fit_v1_r3 ANNY_CACHE_DIR=/app/.anny-cache
RUN if [ "$WITH_ANNY" = "true" ]; then \
      pip install torch==2.15.0 --index-url https://download.pytorch.org/whl/cpu && \
      SETUPTOOLS_SCM_PRETEND_VERSION_FOR_ANNY=0.6.2 pip install -r requirements-anny.txt; \
    fi
COPY api/segmentation/anny_fit/weights.py ./fetch_anny_weights.py
# Where the build fetches the pinned weights from; empty is the release folder in anny_fit/weights.py. Every file is checked against its pin.
ARG ANNY_WEIGHTS_URL=
RUN if [ "$WITH_ANNY" = "true" ]; then python fetch_anny_weights.py "$ANNY_FIT_MODELS" "$ANNY_WEIGHTS_URL"; fi && rm fetch_anny_weights.py

COPY api/segmentation/ ./
COPY api/common/contract/*.schema.json ./contract/
# The 3D body (api/common's /me/body) is built by body3d: its CC0 assets (MakeHuman eyes, brows and lashes, checked against their SHA-256 pins) are fetched into the image.
ENV APPARULE_BODY3D_ASSETS=/app/body3d-assets
RUN if [ "$WITH_ANNY" = "true" ]; then python -m body3d.fetch_assets; fi
RUN useradd -m -u 10001 appuser && chown -R appuser /app
COPY --from=gcr.io/datadoghq/serverless-init:1 /datadog-init /app/datadog-init
USER appuser
# Every cache the service reads at start lives under /app, owned by appuser and filled by this build, never under HOME: Cloud Run's
# first generation sets HOME=/home, which appuser cannot write.
ENV WARP_CACHE_PATH=/app/.warp-cache MPLCONFIGDIR=/app/.matplotlib
# Anny builds its model data on first use (ANNY_CACHE_DIR) and warp compiles the skinning kernel on first use (WARP_CACHE_PATH): both are
# built here by the warm-up the service runs at start, so a cold start loads them and writes neither to Cloud Run's in-memory disk.
RUN if [ "$WITH_ANNY" = "true" ]; then python -c "from anny_fit.estimate import AnnyFit; AnnyFit().warm()" && \
      python -c "from body3d.body import _base_index_map; _base_index_map()" && \
      ls -d "$WARP_CACHE_PATH"/*/wp_anny.skinning.* >/dev/null; fi
# mediapipe imports matplotlib, which builds its font cache in MPLCONFIGDIR on first import: built here, not at every cold start.
RUN python -c "import matplotlib.font_manager" && ls "$MPLCONFIGDIR"/fontlist-*.json >/dev/null

ENV PORT=8081
EXPOSE 8081
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD python -c "import os,urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:'+os.environ.get('PORT','8081')+'/health').status==200 else 1)"
# No access log: the only routes are the health checks, polled every 30s;
# work happens over Kafka and is logged per message.
ENTRYPOINT ["/app/datadog-init"]
CMD ["ddtrace-run", "python", "serve.py"]
