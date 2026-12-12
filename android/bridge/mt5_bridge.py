"""Optional Windows MT5 Remote Bridge for N3ON SNIPER Android APK.

Runs completely standalone inside `android/bridge/` without modifying `run.bat`,
`main.py`, `config.json`, or any file in `n3on_sniper/`.

Usage (Windows PC with MetaTrader 5 open):
    python android/bridge/mt5_bridge.py --mode live --method smc --style scalping
    (or double-click android/bridge/run_bridge.bat)

Then open the N3ON SNIPER APK on Android -> Mode [2] Windows MT5 Remote Bridge
-> enter http://<PC-LAN-IP>:8765.
"""
from __future__ import annotations

import argparse
import json
import os
import socket
import sys
import threading
import time
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
if ROOT_DIR not in sys.path:
    sys.path.insert(0, ROOT_DIR)

from n3on_sniper.config import load_config
from n3on_sniper.engine import Engine
from n3on_sniper.executor import LiveExecutor, PaperExecutor
from n3on_sniper.feed import MT5Feed, SimFeed
from n3on_sniper.journal import Journal
from n3on_sniper.strategy import normalize_method
from n3on_sniper.styles import normalize_style


def _local_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def serialize_engine(eng: Engine) -> dict:
    now = eng.now()
    syms_out = []
    for sym, st in eng.syms.items():
        tk = st.tick
        an = st.an
        stage_txt, _ = eng.stage_of(sym, now)
        syms_out.append({
            "sym": sym,
            "digits": st.spec.digits,
            "bid": tk.bid if tk else None,
            "ask": tk.ask if tk else None,
            "last_move": st.last_move,
            "last_delta": st.last_delta,
            "bias": an.bias,
            "bias_d1": an.bias_d1,
            "zone": an.zone,
            "atr": an.atr,
            "day_ref": an.day_ref,
            "stage": stage_txt,
            "best_score": an.best_score,
            "best_grade": an.best_grade,
        })

    pos_out = []
    for p in eng.positions:
        pos_out.append({
            "ticket": p.ticket,
            "symbol": p.symbol,
            "direction": p.direction,
            "volume": p.volume,
            "entry": p.entry,
            "sl": p.sl,
            "tp": p.tp,
            "price": p.price,
            "pnl": p.pnl,
            "open_time": p.open_time,
            "r": p.r,
            "meta": p.meta,
        })

    setups_out = []
    for su in list(eng.setups.values())[-30:]:
        setups_out.append({
            "id": su.id,
            "symbol": su.symbol,
            "direction": su.direction,
            "model": su.model,
            "window": su.window,
            "entry": su.entry,
            "sl": su.sl,
            "tp": su.tp,
            "rr": su.rr,
            "grade": su.grade,
            "score": su.score,
            "confluences": list(su.confluences),
            "swept_label": su.swept_label,
            "swept_price": su.swept_price,
            "fvg_top": su.fvg_top,
            "fvg_bottom": su.fvg_bottom,
            "tp_label": su.tp_label,
            "created": su.created,
            "expires": su.expires,
            "status": su.status,
            "note": su.note,
        })

    logs_out = [{"ts": ts, "msg": msg, "style": stl} for ts, msg, stl in list(eng.logs)[-120:]]

    return {
        "mode": eng.mode,
        "method": eng.method,
        "style": eng.style,
        "now_utc": now,
        "paused": eng.paused,
        "halted": eng.halted,
        "link_down": eng.link_down,
        "algo_off": eng.algo_off,
        "day_start_equity": eng.day_start_equity,
        "ticks_total": eng.ticks_total,
        "tps": eng.tps,
        "account": eng.account or {},
        "status": eng.status or {},
        "day": eng.day or {},
        "symbols": syms_out,
        "positions": pos_out,
        "setups": setups_out,
        "logs": logs_out,
    }


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="N3ON SNIPER Android MT5 Remote Bridge")
    ap.add_argument("--config", default=os.path.join(ROOT_DIR, "config.json"))
    ap.add_argument("--mode", choices=["live", "paper", "sim"], default="paper")
    ap.add_argument("--method", default="ict_sb")
    ap.add_argument("--style", default="scalping")
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--token", default=os.environ.get("N3ON_BRIDGE_TOKEN", ""))
    args = ap.parse_args(argv)

    cfg = load_config(args.config)
    mode = args.mode
    method = normalize_method(args.method)
    style = normalize_style(args.style)
    journal = Journal(os.path.join(ROOT_DIR, cfg["logs_dir"]))

    feed = None
    if mode in ("live", "paper"):
        f = MT5Feed(cfg)
        ok, msg = f.connect()
        if ok:
            feed = f
            print(f"[BRIDGE] {msg}", flush=True)
        else:
            print(f"[BRIDGE] MT5 connect failed ({msg}) -> falling back to SIM mode", flush=True)
            mode = "sim"
    if feed is None:
        feed = SimFeed(cfg)

    if mode == "live":
        acc = feed.account() or {}
        if acc.get("trade_mode") == 2 and not cfg.get("allow_real_account"):
            print("[BRIDGE] Real account with allow_real_account=false -> switching to PAPER", flush=True)
            mode = "paper"

    ex = LiveExecutor(feed, cfg, journal) if mode == "live" else PaperExecutor(feed, cfg, journal)
    eng = Engine(cfg, feed, ex, journal, mode, method=method, style=style)
    ex.logf = eng.log
    lock = threading.Lock()
    stop_ev = threading.Event()

    def engine_loop():
        poll = cfg["poll_interval_ms"] / 1000.0
        while not stop_ev.is_set():
            t0 = time.time()
            with lock:
                try:
                    eng.step()
                except Exception as e:
                    eng.log(f"bridge step error: {e!r}", "bold #ff4d6d")
                    eng.journal.log(traceback.format_exc())
            rest = poll - (time.time() - t0)
            if rest > 0:
                time.sleep(rest)

    worker = threading.Thread(target=engine_loop, name="n3on-bridge-loop", daemon=True)
    worker.start()

    token = args.token

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *a):
            return

        def _auth_ok(self) -> bool:
            if not token:
                return True
            return self.headers.get("X-N3ON-Token", "") == token

        def _send_json(self, code: int, payload: dict):
            raw = json.dumps(payload).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def do_GET(self):
            if not self._auth_ok():
                self._send_json(401, {"error": "unauthorized"})
                return
            if self.path == "/api/health":
                with lock:
                    self._send_json(200, {
                        "ok": True,
                        "mode": eng.mode,
                        "method": eng.method,
                        "style": eng.style,
                        "company": (eng.status or {}).get("company", ""),
                    })
                return
            if self.path == "/api/state":
                with lock:
                    self._send_json(200, serialize_engine(eng))
                return
            self._send_json(404, {"error": "not found"})

        def do_POST(self):
            if not self._auth_ok():
                self._send_json(401, {"error": "unauthorized"})
                return
            if self.path != "/api/command":
                self._send_json(404, {"error": "not found"})
                return
            n = int(self.headers.get("Content-Length", "0"))
            body = json.loads(self.rfile.read(n).decode("utf-8") or "{}")
            action = str(body.get("action", "")).lower()
            with lock:
                if action == "toggle_pause":
                    eng.toggle_pause()
                elif action == "toggle_news":
                    eng.toggle_news()
                elif action == "switch_method":
                    eng.switch_method(normalize_method(body.get("method")))
                elif action == "switch_style":
                    eng.switch_style(normalize_style(body.get("style")))
                elif action == "flatten":
                    eng.flatten()
                elif action == "close_position":
                    ticket = int(body.get("ticket", 0))
                    for p in eng.positions:
                        if p.ticket == ticket:
                            eng.ex.close(p, reason="ANDROID_MANUAL")
                            break
                else:
                    self._send_json(400, {"error": f"unknown action {action}"})
                    return
            self._send_json(200, {"ok": True, "action": action})

    srv = ThreadingHTTPServer((args.host, args.port), Handler)
    ip = _local_ip()
    print(f"[BRIDGE] N3ON SNIPER Android Bridge listening on http://{ip}:{args.port}", flush=True)
    print(f"[BRIDGE] Mode={mode.upper()} | Method={method} | Style={style}", flush=True)
    if token:
        print("[BRIDGE] Auth token enabled (X-N3ON-Token)", flush=True)
    print("[BRIDGE] Press Ctrl+C to stop.", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        stop_ev.set()
        srv.server_close()
        eng.shutdown()
        print("[BRIDGE] Stopped cleanly.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
