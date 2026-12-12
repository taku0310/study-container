"""Kubernetes レッスン（08〜14）で使う小さな Web アプリ。

どの Pod が応答したか（ホスト名）やバージョン、設定値を返すので、
ロードバランスやローリングアップデートの様子が目で見て分かります。
"""
import os
import socket
import time

from flask import Flask

app = Flask(__name__)

VERSION = os.environ.get("APP_VERSION", "1.0")
STARTED_AT = time.time()
# 起動してからこの秒数が経つまで /ready は 503 を返す（レッスン 14 で使用）
STARTUP_DELAY = float(os.environ.get("STARTUP_DELAY", "0"))
healthy = True


@app.get("/")
def index():
    greeting = os.environ.get("GREETING", "Hello")
    api_key = os.environ.get("API_KEY")
    secret = f"API_KEY={'*' * len(api_key)}" if api_key else "API_KEY=未設定"
    return f"{greeting} from {socket.gethostname()} (v{VERSION}) {secret}\n"


@app.get("/health")
def health():
    """liveness probe 用: 壊れていたら 500"""
    return ("ok\n", 200) if healthy else ("broken\n", 500)


@app.get("/ready")
def ready():
    """readiness probe 用: 起動直後の準備中は 503"""
    if time.time() - STARTED_AT < STARTUP_DELAY:
        return "starting\n", 503
    return "ready\n", 200


@app.post("/break")
def break_app():
    """わざと /health を失敗させる（レッスン 14 で使用）"""
    global healthy
    healthy = False
    return f"{socket.gethostname()} を壊しました。/health が 500 を返します\n"
