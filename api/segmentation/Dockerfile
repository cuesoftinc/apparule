# api/segmentation. Build context = the repository root, so the image can copy
# the Kafka JSON Schemas from api/common/contract:
#   docker build -f api/segmentation/Dockerfile .
FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 PIP_DEFAULT_TIMEOUT=120 PIP_RETRIES=10 CONTRACT_DIR=/app/contract
WORKDIR /app

# System libraries required by mediapipe / opencv at runtime (mediapipe 1.x
# loads libEGL/libGLESv2 even for CPU inference).
RUN apt-get update && apt-get install -y --no-install-recommends \
    libgl1 libglib2.0-0 libegl1 libgles2 && rm -rf /var/lib/apt/lists/*

COPY api/segmentation/requirements.txt api/segmentation/requirements-anny.txt ./
RUN pip install -r requirements.txt

# WITH_ANNY=true adds the Anny fit (MEASURE_METHOD=anny_fit_v1): torch from the CPU wheel index, then requirements-anny.txt (Anny and its
# CC0 assets). The trained weights stay outside the image: mount them and set ANNY_FIT_MODELS. WITH_ANNY=false builds the light image.
ARG WITH_ANNY=false
RUN if [ "$WITH_ANNY" = "true" ]; then \
      pip install torch==2.15.0 --index-url https://download.pytorch.org/whl/cpu && \
      SETUPTOOLS_SCM_PRETEND_VERSION_FOR_ANNY=0.6.2 pip install -r requirements-anny.txt; \
    fi

COPY api/segmentation/ ./
COPY api/common/contract/*.schema.json ./contract/
RUN useradd -m -u 10001 appuser && chown -R appuser /app
USER appuser

ENV PORT=8081
EXPOSE 8081
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD python -c "import os,urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:'+os.environ.get('PORT','8081')+'/health').status==200 else 1)"
# No access log: the only routes are the health checks, polled every 30s;
# work happens over Kafka and is logged per message.
CMD ["python", "serve.py"]
