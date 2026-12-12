# レッスン 07 のベストプラクティスを踏襲したイメージ
FROM python:3.12-slim

# ビルド時に --build-arg APP_VERSION=2.0 で差し替えられる
ARG APP_VERSION=1.0
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    APP_VERSION=${APP_VERSION}

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

RUN useradd --create-home --uid 10001 appuser
COPY --chown=appuser:appuser app.py .
USER appuser

EXPOSE 8000
# 状態（壊れたかどうか）を 1 プロセスで持つため worker は 1 つ、スレッドで並列化
CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "1", "--threads", "4", "app:app"]
