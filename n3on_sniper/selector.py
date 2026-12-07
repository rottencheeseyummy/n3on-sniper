"""Post-MT5 interactive selectors:
  Step 1/2: Trading Method (ICT Silver Bullet / Sniper Entry vs Smart Money Concept)
  Step 2/2: Trading Style  (Scalping vs Intraday vs Swing, with Swing XAUUSD exclusion & SMC recommendation)
"""
from __future__ import annotations

import sys
import time

from rich import box
from rich.align import Align
from rich.console import Group
from rich.panel import Panel
from rich.table import Table
from rich.text import Text

from .strategy import METHODS, normalize_method
from .styles import STYLE_ORDER, STYLES, apply_style_config, normalize_style

ORDER = ("ict_sb", "smc")
NEON = ["#00f0ff", "#3d8bff", "#7a5cff", "#b04cff", "#ff3df2", "#ff3d9a"]


# --------------------------------------------------------------------------- Step 1: Method selector
def render_selector(cfg: dict, mode: str, conn_line: str, selected_idx: int, frame: int, width: int = 116):
    title = Text()
    for i, ch in enumerate(" ◢◤ N3ON//SNIPER • STEP 1/2: SELECT TRADING METHOD "):
        title.append(ch, style="bold " + NEON[(i + frame) % len(NEON)])

    banner = Text()
    if mode in ("live", "paper"):
        banner.append("  ✔ MT5 CONNECTED ", style="bold black on #00ff9c")
    else:
        banner.append("  ✔ SIM FEED READY ", style="bold black on #00f0ff")
    banner.append(f"  {conn_line}", style="bold #c9d1d9")

    cards = []
    for idx, key in enumerate(ORDER):
        meta = METHODS[key]
        active = idx == selected_idx
        sec = cfg.get(meta["section"], {})
        accent = meta["accent"]
        border = accent if active else "#374151"
        body = Text()
        if active:
            body.append("▶ SELECTED  ", style=f"bold black on {accent}")
            body.append(f" [{meta['code']}] {meta['name']}\n", style=f"bold {accent}")
        else:
            body.append(f"  [{meta['code']}] {meta['name']}\n", style="bold #c9d1d9")

        rec = meta.get("style_rec", "")
        if rec:
            rec_style = "bold #00ff9c" if key == "smc" else "bold #ffd23f"
            body.append(f"  {rec}\n\n", style=rec_style if active else "#8a93a6")
        else:
            body.append("\n")

        body.append(meta["tagline"] + "\n\n", style="bold #e6edf3" if active else "#9fb3c8")
        for bullet in meta["highlights"]:
            body.append("  • ", style=f"bold {accent}" if active else "#5f6b7a")
            body.append(bullet + "\n", style="#e6edf3" if active else "#8a93a6")

        body.append("\n  Models: ", style="#5f6b7a")
        body.append(meta["models"] + "\n", style=f"bold {accent}" if active else "#8a93a6")
        entry_opt = sec.get("fvg_entry") if key == "ict_sb" else sec.get("ob_entry", "proximal")
        body.append("  Config: ", style="#5f6b7a")
        body.append(
            f"min grade {sec.get('min_grade', 'C')}  |  {sec.get('entry_mode', 'market_on_touch')}  |  entry {entry_opt}",
            style="#9fb3c8" if active else "#5f6b7a",
        )
        cards.append(
            Panel(
                body,
                title=Text(f" [{meta['code']}] {meta['short']} ", style=f"bold black on {accent}" if active else "bold #8a93a6"),
                title_align="left",
                border_style=border,
                box=box.HEAVY if active else box.ROUNDED,
                padding=(1, 2),
            )
        )

    if width >= 102:
        grid = Table.grid(expand=True, padding=(0, 1))
        grid.add_column(ratio=1)
        grid.add_column(ratio=1)
        grid.add_row(cards[0], cards[1])
        body_block = grid
    else:
        body_block = Group(*cards)

    hint = Text()
    hint.append("  [1]", style="bold #ff3df2")
    hint.append(" ICT Silver Bullet / Sniper   ", style="#c9d1d9")
    hint.append("[2]", style="bold #00f0ff")
    hint.append(" Smart Money Concept (SMC)   ", style="#c9d1d9")
    hint.append("[←/→]", style="bold #ffd23f")
    hint.append(" switch   ", style="#8a93a6")
    hint.append("[ENTER]", style="bold #00ff9c")
    hint.append(" next   ", style="#8a93a6")
    hint.append("[Q]", style="bold #ff4d6d")
    hint.append(" quit", style="#8a93a6")

    badge = {"live": "LIVE", "paper": "PAPER", "sim": "SIM"}.get(mode, mode.upper())
    sub = Text(f"step 1/2 • mode {badge} • pick method first, then pick Scalping / Intraday / Swing", style="#5f6b7a")
    panel_w = min(max(width - 4, 80), 126)
    return Align.center(
        Panel(
            Group(banner, Text(""), body_block, Text(""), hint),
            title=title,
            subtitle=sub,
            border_style=NEON[frame % len(NEON)],
            box=box.HEAVY,
            padding=(1, 2),
            width=panel_w,
        ),
        vertical="middle",
    )


def select_method(cfg: dict, mode: str, conn_line: str, headless: bool, keyfn) -> str | None:
    """Prompt the user to choose 'ict_sb' or 'smc' after MT5 connects. Returns method key or None if quit."""
    default_key = normalize_method(cfg.get("method", "ict_sb"))
    if headless or not sys.stdin.isatty():
        return _select_headless(cfg, mode, conn_line, default_key)
    try:
        import msvcrt  # noqa: F401
    except ImportError:
        return _select_headless(cfg, mode, conn_line, default_key)
    return _select_ui(cfg, mode, conn_line, default_key, keyfn)


def _select_headless(cfg: dict, mode: str, conn_line: str, default_key: str) -> str | None:
    print(f"\n{'MT5 CONNECTED' if mode in ('live', 'paper') else 'SIM READY'}: {conn_line}", flush=True)
    print("Step 1/2 — Select trading method:", flush=True)
    for key in ORDER:
        m = METHODS[key]
        mark = " (default)" if key == default_key else ""
        print(f"  [{m['code']}] {m['name']}{mark}  —  {m.get('style_rec', '')}", flush=True)
        print(f"      {m['tagline']}", flush=True)
    if not sys.stdin.isatty():
        print(f"Non-interactive stdin detected -> using default method: {METHODS[default_key]['name']}", flush=True)
        return default_key
    while True:
        try:
            raw = input(f"Choose method [1=ICT Silver Bullet, 2=SMC, Enter={METHODS[default_key]['code']}, Q=quit]: ").strip()
        except (EOFError, KeyboardInterrupt):
            return None
        if not raw:
            return default_key
        if raw.lower() in ("q", "quit", "exit"):
            return None
        try:
            return normalize_method(raw)
        except ValueError:
            print("Invalid choice. Enter 1 (ICT Silver Bullet), 2 (SMC), or Q to quit.", flush=True)


def _select_ui(cfg: dict, mode: str, conn_line: str, default_key: str, keyfn) -> str | None:
    from rich.console import Console
    from rich.live import Live

    while keyfn() is not None:
        pass

    console = Console()
    selected = ORDER.index(default_key) if default_key in ORDER else 0
    frame = 0
    with Live(console=console, screen=True, auto_refresh=False) as live:
        while True:
            frame += 1
            live.update(render_selector(cfg, mode, conn_line, selected, frame, console.size.width), refresh=True)
            k = keyfn()
            if k is not None:
                if k in ("q", "Q", "\x1b"):
                    return None
                if k == "1":
                    return "ict_sb"
                if k == "2":
                    return "smc"
                if k in ("LEFT", "RIGHT", "UP", "DOWN", "\t"):
                    selected = 1 - selected
                elif k in ("\r", "\n", " "):
                    return ORDER[selected]
            time.sleep(0.08)


# --------------------------------------------------------------------------- Step 2: Style selector
def render_style_selector(
    cfg: dict,
    mode: str,
    method: str,
    conn_line: str,
    selected_idx: int,
    frame: int,
    width: int = 124,
    confirm_smc_for_swing: bool = False,
):
    mmeta = METHODS[normalize_method(method)]
    title = Text()
    for i, ch in enumerate(" ◢◤ N3ON//SNIPER • STEP 2/2: SELECT TRADING STYLE "):
        title.append(ch, style="bold " + NEON[(i + frame) % len(NEON)])

    banner = Text()
    if mode in ("live", "paper"):
        banner.append("  ✔ MT5 CONNECTED ", style="bold black on #00ff9c")
    else:
        banner.append("  ✔ SIM FEED READY ", style="bold black on #00f0ff")
    banner.append("  METHOD: ", style="#8a93a6")
    banner.append(f" {mmeta['short']} ", style=mmeta["badge_style"])
    banner.append(f"   {conn_line}", style="#9fb3c8")

    cards = []
    for idx, skey in enumerate(STYLE_ORDER):
        eff, prof = apply_style_config(cfg, skey)
        active = idx == selected_idx
        accent = prof["accent"]
        border = accent if active else "#374151"
        body = Text()

        if active:
            body.append("▶ SELECTED ", style=f"bold black on {accent}")
            body.append(f" [{prof['code']}] {prof['name']}\n", style=f"bold {accent}")
        else:
            body.append(f"  [{prof['code']}] {prof['name']}\n", style="bold #c9d1d9")

        # Compatibility / recommendation badge relative to the chosen method
        if skey == "swing":
            if method == "smc":
                body.append("  ★ BEST MATCH WITH SMC\n", style="bold #00ff9c" if active else "#5f8a75")
            else:
                body.append("  ★ SMC RECOMMENDED FOR SWING\n", style="bold #ffd23f" if active else "#8a7a42")
        elif method in prof["recommended_methods"]:
            body.append(f"  ✔ GREAT WITH {mmeta['short']}\n", style=f"bold {accent}" if active else "#6b7a90")

        body.append("\n" + prof["tagline"] + "\n\n", style="bold #e6edf3" if active else "#9fb3c8")

        tf_line = f"{prof['exec_tf']} entry · {prof['mid_tf']} POI · {prof['htf_tf']} HTF"
        body.append("  TF:   ", style="#5f6b7a")
        body.append(tf_line + "\n", style=f"bold {accent}" if active else "#c9d1d9")

        body.append("  Hold: ", style="#5f6b7a")
        body.append(prof["hold_label"] + "\n", style="#e6edf3" if active else "#8a93a6")

        excl = prof.get("exclude_symbols") or []
        body.append("  Pair: ", style="#5f6b7a")
        if excl:
            body.append(f"SKIP {', '.join(excl)} (auto-excluded)\n", style="bold #ff4d6d" if active else "#b35060")
        else:
            body.append("All pairs incl. XAUUSD\n", style="#9fb3c8" if active else "#5f6b7a")

        rk = eff["risk"]
        mg = eff["management"]
        sec = eff[mmeta["section"]]
        min_sl = sec["min_sl_pips"].get("default", 3.0)
        body.append("\n  Risk: ", style="#5f6b7a")
        body.append(f"RR {rk['min_rr']:g}-{rk['max_rr']:g}R | min SL {min_sl:g}p | max {rk['max_open_trades']} pos\n",
                    style="#9fb3c8" if active else "#5f6b7a")
        body.append("  Mgmt: ", style="#5f6b7a")
        body.append(f"TP1 {mg['partial_pct']}%@{mg['partial_at_r']:g}R | BE@{mg['breakeven_at_r']:g}R | trail@{mg['trail_at_r']:g}R",
                    style="#9fb3c8" if active else "#5f6b7a")

        cards.append(
            Panel(
                body,
                title=Text(
                    f" [{prof['code']}] {prof['short']} ({prof['exec_tf']}) ",
                    style=f"bold black on {accent}" if active else "bold #8a93a6",
                ),
                title_align="left",
                border_style=border,
                box=box.HEAVY if active else box.ROUNDED,
                padding=(1, 1),
            )
        )

    if width >= 116:
        grid = Table.grid(expand=True, padding=(0, 1))
        grid.add_column(ratio=1)
        grid.add_column(ratio=1)
        grid.add_column(ratio=1)
        grid.add_row(cards[0], cards[1], cards[2])
        body_block = grid
    else:
        body_block = Group(*cards)

    parts = [banner, Text(""), body_block, Text("")]
    if confirm_smc_for_swing:
        rec_txt = Text()
        rec_txt.append("  ★ SWING METHOD RECOMMENDATION\n", style="bold #ffd23f")
        rec_txt.append(
            "  You picked SWING while using ICT Silver Bullet (designed for 1h NY windows).\n"
            "  Smart Money Concept (SMC) is strongly recommended for SWING (H4/H1/M15 structure, XAUUSD excluded).\n\n",
            style="#e6edf3",
        )
        rec_txt.append("  [Y / ENTER]", style="bold #00ff9c")
        rec_txt.append(" Switch to SMC + SWING (Recommended)    ", style="bold #e6edf3")
        rec_txt.append("[N]", style="bold #ff3df2")
        rec_txt.append(" Keep ICT Silver Bullet + SWING    ", style="#c9d1d9")
        rec_txt.append("[ESC]", style="bold #8a93a6")
        rec_txt.append(" back", style="#8a93a6")
        parts.append(
            Panel(
                rec_txt,
                title=Text(" RECOMMENDED FOR SWING: SMC ", style="bold black on #00ff9c"),
                title_align="left",
                border_style="#00ff9c",
                box=box.HEAVY,
                padding=(0, 1),
            )
        )
    else:
        hint = Text()
        hint.append("  [1]", style="bold #ff3df2")
        hint.append(" Scalping (M1)   ", style="#c9d1d9")
        hint.append("[2]", style="bold #ffd23f")
        hint.append(" Intraday (M5)   ", style="#c9d1d9")
        hint.append("[3]", style="bold #00ff9c")
        hint.append(" Swing (M15, NO XAUUSD)   ", style="#c9d1d9")
        hint.append("[←/→]", style="bold #00f0ff")
        hint.append(" select   ", style="#8a93a6")
        hint.append("[ENTER]", style="bold #00ff9c")
        hint.append(" launch   ", style="#8a93a6")
        hint.append("[Q]", style="bold #ff4d6d")
        hint.append(" quit", style="#8a93a6")
        parts.append(hint)

    badge = {"live": "LIVE", "paper": "PAPER", "sim": "SIM"}.get(mode, mode.upper())
    sub = Text(
        f"step 2/2 • mode {badge} • Swing automatically skips XAUUSD & recommends SMC (switch anytime via [T][T])",
        style="#5f6b7a",
    )
    panel_w = min(max(width - 2, 84), 136)
    return Align.center(
        Panel(
            Group(*parts),
            title=title,
            subtitle=sub,
            border_style=NEON[frame % len(NEON)],
            box=box.HEAVY,
            padding=(1, 2),
            width=panel_w,
        ),
        vertical="middle",
    )


def select_style(cfg: dict, mode: str, method: str, conn_line: str, headless: bool, keyfn) -> tuple[str | None, str | None]:
    """Prompt the user to choose trading style after method selection.
    Returns (style_key, final_method) or (None, None) if cancelled."""
    method = normalize_method(method)
    default_key = normalize_style(cfg.get("style", "scalping"))
    if headless or not sys.stdin.isatty():
        return _select_style_headless(cfg, mode, method, conn_line, default_key)
    try:
        import msvcrt  # noqa: F401
    except ImportError:
        return _select_style_headless(cfg, mode, method, conn_line, default_key)
    return _select_style_ui(cfg, mode, method, conn_line, default_key, keyfn)


def _select_style_headless(cfg: dict, mode: str, method: str, conn_line: str, default_key: str) -> tuple[str | None, str | None]:
    mmeta = METHODS[method]
    print(f"\nStep 2/2 — Select trading style (current method: {mmeta['name']}):", flush=True)
    for skey in STYLE_ORDER:
        p = STYLES[skey]
        mark = " (default)" if skey == default_key else ""
        extra = " [NO XAUUSD | ★ SMC recommended]" if skey == "swing" else ""
        print(f"  [{p['code']}] {p['name']} ({p['exec_tf']}/{p['mid_tf']}/{p['htf_tf']}){mark}{extra}", flush=True)
        print(f"      {p['tagline']}", flush=True)
    if not sys.stdin.isatty():
        print(f"Non-interactive stdin detected -> using default style: {STYLES[default_key]['name']}", flush=True)
        return default_key, method
    while True:
        try:
            raw = input(
                f"Choose style [1=Scalping, 2=Intraday, 3=Swing, Enter={STYLES[default_key]['code']}, Q=quit]: "
            ).strip()
        except (EOFError, KeyboardInterrupt):
            return None, None
        if not raw:
            chosen = default_key
        elif raw.lower() in ("q", "quit", "exit"):
            return None, None
        else:
            try:
                chosen = normalize_style(raw)
            except ValueError:
                print("Invalid choice. Enter 1 (Scalping), 2 (Intraday), 3 (Swing), or Q to quit.", flush=True)
                continue
        if chosen == "swing" and method == "ict_sb":
            try:
                ans = input(
                    "Swing works best with Smart Money Concept (SMC) on H4/H1/M15 (XAUUSD excluded). "
                    "Switch to SMC? [Y/n]: "
                ).strip().lower()
            except (EOFError, KeyboardInterrupt):
                return None, None
            if ans in ("", "y", "yes", "ya"):
                return "swing", "smc"
            return "swing", "ict_sb"
        return chosen, method


def _select_style_ui(cfg: dict, mode: str, method: str, conn_line: str, default_key: str, keyfn) -> tuple[str | None, str | None]:
    from rich.console import Console
    from rich.live import Live

    while keyfn() is not None:
        pass

    console = Console()
    selected = STYLE_ORDER.index(default_key) if default_key in STYLE_ORDER else 0
    frame = 0
    confirm_smc = False
    with Live(console=console, screen=True, auto_refresh=False) as live:
        while True:
            frame += 1
            live.update(
                render_style_selector(
                    cfg, mode, method, conn_line, selected, frame, console.size.width,
                    confirm_smc_for_swing=confirm_smc,
                ),
                refresh=True,
            )
            k = keyfn()
            if k is not None:
                if confirm_smc:
                    if k in ("y", "Y", "\r", "\n", " "):
                        return "swing", "smc"
                    if k in ("n", "N"):
                        return "swing", method
                    if k in ("\x1b", "b", "B"):
                        confirm_smc = False
                    elif k in ("q", "Q"):
                        return None, None
                else:
                    if k in ("q", "Q", "\x1b"):
                        return None, None
                    picked = None
                    if k == "1":
                        picked = "scalping"
                    elif k == "2":
                        picked = "intraday"
                    elif k == "3":
                        picked = "swing"
                    elif k in ("LEFT", "UP"):
                        selected = (selected - 1) % len(STYLE_ORDER)
                    elif k in ("RIGHT", "DOWN", "\t"):
                        selected = (selected + 1) % len(STYLE_ORDER)
                    elif k in ("\r", "\n", " "):
                        picked = STYLE_ORDER[selected]
                    if picked is not None:
                        if picked == "swing" and method == "ict_sb":
                            selected = STYLE_ORDER.index("swing")
                            confirm_smc = True
                        else:
                            return picked, method
            time.sleep(0.08)
