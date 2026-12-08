# ── Build Stage ─────────────────────────────────────────────────────────────
FROM python:3.11-slim AS builder

WORKDIR /app
COPY requirements.txt .

RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc python3-dev \
    && pip install --user --no-cache-dir -r requirements.txt \
    && apt-get purge -y --auto-remove gcc python3-dev \
    && rm -rf /var/lib/apt/lists/*

# ── Final Production Stage ──────────────────────────────────────────────────
FROM python:3.11-slim

LABEL maintainer="Vapi DevOps"
LABEL org.opencontainers.image.source="https://github.com/ROR-Technologies/Jenkins_On_AKS"

WORKDIR /app

# Non-root user for security
RUN groupadd -g 1001 vapiuser && \
    useradd -u 1001 -g vapiuser -s /bin/sh vapiuser

# Copy installed dependencies from builder
COPY --from=builder --chown=vapiuser:vapiuser /root/.local /home/vapiuser/.local
COPY --chown=vapiuser:vapiuser . .

# Environment setup
ENV PATH=/home/vapiuser/.local/bin:$PATH
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1

USER vapiuser

# Default port
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD ["curl", "-f", "http://localhost:8080/health"]

CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "4", "--threads", "2", "--timeout", "60", "app:app"]
