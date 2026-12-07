"""Trading style profiles: Scalping, Intraday, and Swing.

Each style controls:
  - Execution / intermediate / higher timeframes (exec_tf, mid_tf, htf_tf)
  - Excluded symbols (Swing automatically excludes XAUUSD due to high volatility/gap risk)
  - Recommended method (SMC is strongly recommended for Swing)
  - Strategy, risk, and trade-management overrides applied cleanly on top of base config
"""
from __future__ import annotations

import copy

STYLE_ORDER = ("scalping", "intraday", "swing")

STYLES = {
    "scalping": {
        "key": "scalping",
        "code": "1",
        "name": "Scalping",
        "short": "SCALPING",
        "tag": "SCP",
        "accent": "#ff3df2",
        "badge_style": "bold black on #ff3df2",
        "exec_tf": "M1",
        "mid_tf": "M5",
        "htf_tf": "H1",
        "recommended_methods": ("ict_sb", "smc"),
        "preferred_method": "ict_sb",
        "exclude_symbols": [],
        "tagline": "Fast M1 sniper entries on M5/H1 liquidity & micro structure",
        "highlights": [
            "Timeframes: M1 entry · M5 mid POI · H1 HTF bias",
            "Pairs: All configured pairs including XAUUSD & XAGUSD",
            "Tight SL (min 3p FX / 15p XAU), quick 30m setup expiry",
            "Management: 50% partial @ 1.0R, BE @ 1.0R, max hold 3h",
        ],
        "hold_label": "Minutes – 3h",
    },
    "intraday": {
        "key": "intraday",
        "code": "2",
        "name": "Intraday Trader",
        "short": "INTRADAY",
        "tag": "DAY",
        "accent": "#ffd23f",
        "badge_style": "bold black on #ffd23f",
        "exec_tf": "M5",
        "mid_tf": "M15",
        "htf_tf": "H1",
        "recommended_methods": ("ict_sb", "smc"),
        "preferred_method": "smc",
        "exclude_symbols": [],
        "tagline": "Clean session swings on M5 execution with M15 POI & H1 bias",
        "highlights": [
            "Timeframes: M5 entry · M15 mid POI · H1 HTF bias",
            "Pairs: All configured pairs including XAUUSD & XAGUSD",
            "Balanced SL (min 6p FX / 25p XAU), 2h setup expiry, RR 2.2–8R",
            "Management: 50% partial @ 1.2R, BE @ 1.0R, max hold 8h",
        ],
        "hold_label": "1h – 8h (same day)",
    },
    "swing": {
        "key": "swing",
        "code": "3",
        "name": "Swing Trader",
        "short": "SWING",
        "tag": "SWG",
        "accent": "#00ff9c",
        "badge_style": "bold black on #00ff9c",
        "exec_tf": "M15",
        "mid_tf": "H1",
        "htf_tf": "H4",
        "recommended_methods": ("smc",),
        "preferred_method": "smc",
        "exclude_symbols": ["XAUUSD"],
        "tagline": "Multi-day HTF structural moves on M15/H1/H4 (XAUUSD excluded)",
        "highlights": [
            "Timeframes: M15 entry · H1 mid POI · H4 + D1 HTF bias",
            "Pairs: FX majors/crosses + XAGUSD (XAUUSD auto-excluded!)",
            "Recommended method: ★ Smart Money Concept (SMC)",
            "Wider SL (min 15p), 8h expiry, RR 2.5–10R, hold up to 5 days",
        ],
        "hold_label": "Hours – 5 days",
    },
}

_STYLE_ALIASES = {
    "1": "scalping",
    "scalping": "scalping",
    "scalp": "scalping",
    "scp": "scalping",
    "2": "intraday",
    "intraday": "intraday",
    "inday": "intraday",
    "day": "intraday",
    "daytrade": "intraday",
    "3": "swing",
    "swing": "swing",
    "swg": "swing",
}


def normalize_style(name: str | None) -> str:
    if not name:
        return "scalping"
    k = _STYLE_ALIASES.get(str(name).strip().lower())
    if k is None:
        raise ValueError(f"unknown trading style '{name}' (expected 'scalping', 'intraday', or 'swing')")
    return k


def style_info(style: str) -> dict:
    return STYLES[normalize_style(style)]


def is_symbol_excluded(sym: str, broker_sym: str, excluded: list[str] | tuple[str, ...]) -> bool:
    if not excluded:
        return False
    su = sym.upper()
    bu = (broker_sym or sym).upper()
    for ex in excluded:
        eu = str(ex).upper().strip()
        if not eu:
            continue
        if su == eu or su.startswith(eu) or bu == eu or bu.startswith(eu):
            return True
    return False


def _deep_merge(base: dict, over: dict) -> dict:
    out = copy.deepcopy(base)
    for k, v in over.items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _deep_merge(out[k], v)
        else:
            out[k] = copy.deepcopy(v)
    return out


def apply_style_config(base_cfg: dict, style: str) -> tuple[dict, dict]:
    """Return (effective_cfg, style_profile) with style overrides applied cleanly without mutating base_cfg."""
    key = normalize_style(style)
    meta = copy.deepcopy(STYLES[key])
    user_over = (base_cfg.get("styles") or {}).get(key) or {}
    # Allow user overrides in config.json -> styles.<style> for timeframes, exclude_symbols, strategy/smc/risk/management
    for field in ("exec_tf", "mid_tf", "htf_tf", "exclude_symbols"):
        if field in user_over:
            meta[field] = copy.deepcopy(user_over[field])

    eff = copy.deepcopy(base_cfg)
    eff["style"] = key
    for sec in ("strategy", "smc", "risk", "management"):
        if isinstance(user_over.get(sec), dict):
            eff[sec] = _deep_merge(eff[sec], user_over[sec])
    eff["_style_profile"] = meta
    return eff, meta
