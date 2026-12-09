# api/tryon, the Kafka worker (python -m worker). Build context = the repository root, so the image can copy
# the Kafka JSON Schemas from api/common/contract:
#   docker build -f api/tryon/Dockerfile .
# Without GARMENTCODE_DIR it answers render_requested only (the photoreal Try On and the Measure portrait, provider
# TRYON_RENDER_PROVIDER); the garment drape needs GarmentCode and a GPU host over ssh, so it is not in this image.
FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 CONTRACT_DIR=/app/contract
WORKDIR /app

COPY api/tryon/requirements.txt api/tryon/requirements-worker.txt ./
RUN pip install -r requirements-worker.txt

COPY api/tryon/tryon ./tryon
COPY api/tryon/worker ./worker
COPY api/tryon/assets/base-clothing ./assets/base-clothing
COPY api/common/contract/*.schema.json ./contract/
RUN useradd -m -u 10001 appuser && chown -R appuser /app
USER appuser

ENV PORT=8087
EXPOSE 8087
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python -c "import os,urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:'+os.environ.get('PORT','8087')+'/health').status==200 else 1)"
CMD ["python", "-m", "worker"]
