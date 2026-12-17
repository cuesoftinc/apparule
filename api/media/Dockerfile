# api/media. Build context = the repository root, so the image can copy
# the Kafka JSON Schemas from api/common/contract:
#   docker build -f api/media/Dockerfile .
FROM mirror.gcr.io/library/python:3.12-slim
ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 CONTRACT_DIR=/app/contract
WORKDIR /app

# ffmpeg and ffprobe make the HLS ladder (transcode/ffmpeg.py).
RUN for i in 1 2 3 4 5; do \
      apt-get -o Acquire::Retries=5 update \
      && apt-get -o Acquire::Retries=5 install -y --no-install-recommends ffmpeg && break; \
      [ "$i" = 5 ] && exit 1; sleep $((i * 5)); \
    done && rm -rf /var/lib/apt/lists/*

COPY api/media/requirements.txt ./
RUN pip install -r requirements.txt

COPY api/media/ ./
COPY api/common/contract/*.schema.json ./contract/
RUN useradd -m -u 10001 appuser && chown -R appuser /app
COPY --from=gcr.io/datadoghq/serverless-init:1 /datadog-init /app/datadog-init
USER appuser

ENV PORT=8085
EXPOSE 8085
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python -c "import os,urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:'+os.environ.get('PORT','8085')+'/health').status==200 else 1)"
# No access log: the only routes are the health checks, polled every 30s;
# work happens over Kafka and is logged per job.
ENTRYPOINT ["/app/datadog-init"]
CMD ["ddtrace-run", "python", "serve.py"]
