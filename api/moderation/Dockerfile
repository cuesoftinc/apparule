# api/moderation. Build context = the repository root, so the image can copy
# the JSON Schemas from api/common/contract:
#   docker build -f api/moderation/Dockerfile .
FROM mirror.gcr.io/library/python:3.12-slim
ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 CONTRACT_DIR=/app/contract
WORKDIR /app

# OpenCV's runtime library (image and video decoding).
RUN for i in 1 2 3 4 5; do \
      apt-get -o Acquire::Retries=5 update \
      && apt-get -o Acquire::Retries=5 install -y --no-install-recommends libglib2.0-0 && break; \
      [ "$i" = 5 ] && exit 1; sleep $((i * 5)); \
    done && rm -rf /var/lib/apt/lists/*

# WITH_MODEL=true (the default) adds the real classifier: torch from the CPU
# wheel index, then the pinned weights fetched once into /models at build time
# (MODEL_OFFLINE=true: the service never reaches out for them at start).
# WITH_MODEL=false builds the light image that runs the fake in TEST_MODE.
ARG WITH_MODEL=true
COPY api/moderation/requirements.txt api/moderation/requirements-model.txt ./
RUN pip install -r requirements.txt
# torch comes only from the CPU index, at the version requirements-model.txt pins (one pin, so a dependency bump cannot
# pull the CUDA build from PyPI: on 22 Dec 2026 that tripled the image to 5.2 GB and slowed every cold start). The build
# fails if the installed torch carries CUDA.
RUN if [ "$WITH_MODEL" = "true" ]; then \
      TORCH="$(grep -E '^torch==' requirements-model.txt)" && [ -n "$TORCH" ] \
      && pip install "$TORCH" --index-url https://download.pytorch.org/whl/cpu \
      && grep -v -E '^torch==' requirements-model.txt > /tmp/rest.txt \
      && pip install -r /tmp/rest.txt "$TORCH" --extra-index-url https://download.pytorch.org/whl/cpu \
      && rm /tmp/rest.txt \
      && python -c "import sys, torch; sys.exit('torch has CUDA: ' + str(torch.version.cuda) if torch.version.cuda else 0)"; \
    fi

# Only weights.py is copied first, so the weights layer is rebuilt only when a pinned revision changes.
COPY api/moderation/classifier/weights.py ./fetch_weights.py
# The weights belong to the service user: the hub library reads and writes its tree cache under /models at load.
RUN useradd -m -u 10001 appuser && mkdir -p /models && if [ "$WITH_MODEL" = "true" ]; then python fetch_weights.py /models; fi && chown -R appuser /models && rm fetch_weights.py

COPY api/moderation/ ./
COPY api/common/contract/*.schema.json ./contract/
# The fixed prompt texts encoded once with the baked weights (classifier/siglip.py PROMPTS_FILE): a cold start reads them
# instead of running the text model. A start whose torch, weights or prompts differ ignores the file and encodes them.
# Only the new file changes owner: a recursive chown here would copy every weight file into this layer again.
RUN if [ "$WITH_MODEL" = "true" ]; then \
      HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 python -m classifier.siglip bake /models && chown appuser /models/prompt-embeddings.npz; \
    fi
RUN chown -R appuser /app
COPY --from=gcr.io/datadoghq/serverless-init:1 /datadog-init /app/datadog-init
USER appuser

# The weights are baked in: HF_HUB_OFFLINE stops the lookups at huggingface.co that local_files_only still makes at load.
ENV MODEL_CACHE_DIR=/models MODEL_OFFLINE=true HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
ENV PORT=8084
EXPOSE 8084
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD python -c "import os,urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:'+os.environ.get('PORT','8084')+'/ready').status==200 else 1)"
# No access log: the route is called once per upload and logged per decision.
ENTRYPOINT ["/app/datadog-init"]
CMD ["ddtrace-run", "python", "serve.py"]
