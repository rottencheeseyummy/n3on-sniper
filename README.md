# N3ON SNIPER — Dual-Method (ICT Silver Bullet & Smart Money Concept) auto-trader (MT5, terminal)

A Python agent that runs in your terminal. It does not run as an EA inside MT5; it talks to your MT5 terminal through the official `MetaTrader5` Python API.

- **Two selectable trading methods** (Step 1/2 right after MT5 connects, or via `--method` / live `[M][M]` switch):
  1. **ICT Silver Bullet / Sniper Entry (`ict_sb`)**: liquidity map → raid + reclaim → MSS with displacement → FVG → entry/SL/TP → SB/Killzone confluence grading. *Best for Scalping & Intraday.*
  2. **Smart Money Concept — SMC (`smc`)**: multi-timeframe structure → Break of Structure (BOS) & Change of Character (CHoCH) → unmitigated Order Block (OB) POI + Imbalance (FVG) + Inducement (IDM) + HTF OB refinement → DOL targets. ***Recommended for Swing**; works on all styles.*
- **Three selectable trading styles** (Step 2/2 right after picking method, or via `--style` / live `[T][T]` switch):
  1. **Scalping (`scalping`)**: `M1 / M5 / H1`, tight SL, 30m expiry, max hold 3h, all pairs incl. `XAUUSD`.
  2. **Intraday Trader (`intraday`)**: `M5 / M15 / H1`, balanced SL/RR (2.2–8R), 2h expiry, max hold 8h, all pairs incl. `XAUUSD`.
  3. **Swing Trader (`swing`)**: `M15 / H1 / H4` (+ `D1` align), wider SL/RR (2.5–10R), 8h expiry, hold up to 5 days, **automatically excludes `XAUUSD`**, and recommends **SMC**.
- Polls every active pair (default: **XAUUSD** + all 28 FX majors/crosses + XAGUSD; 29 pairs in Swing without XAUUSD) every 200 ms. Every price change shows up in the colored **TICK STREAM**, along with a short read of where price is: which liquidity level it is raiding, how far it is from BSL/SSL, whether it is inside an OB or FVG, how far it is from an armed entry.
- Places market orders automatically (or limit orders, if you pick that mode) with **SL and TP attached on the broker side**. It also manages open trades: partial, breakeven, R-step trailing, time exit — automatically scaled to the active trading style.
- Risk depends on setup quality (grade A+/A/B/C), not a fixed lot size.

## Quick start (Windows)

```powershell
git clone https://github.com/rottencheeseyummy/n3on-sniper.git
cd n3on-sniper
pip install -r requirements.txt
python main.py --selftest          # offline checks (ICT + SMC + styles + XAUUSD filter), < 5 s
python main.py                     # MT5 preflight -> pick Method -> pick Style -> dashboard
python main.py --method smc --style swing       # SMC Swing directly (M15/H1/H4, XAUUSD excluded)
python main.py --method ict_sb --style scalping # ICT Silver Bullet Scalping directly (M1/M5/H1)
python main.py --mode paper        # real MT5 prices, simulated fills
python main.py --mode sim          # no MT5 needed: synthetic market, clock x12 from 09:50 NY
python main.py --headless --method smc --style swing --seconds 60   # plain log output
```
Or double-click `run.bat`.

Before you run live:
1. MT5 is open and logged in. Any account works; real accounts run as PAPER unless you set `allow_real_account: true`.
2. The **Algo Trading** button in the MT5 toolbar is ON (green).
3. Use a maximized terminal (Windows Terminal), ideally 200×55 or larger, so all 30 pairs fit.

Keys: `Q` quit · `P` pause or resume auto-trading (signals keep running) · `N` show/hide news widgets · `M` twice to switch method live (`ICT Silver Bullet` ↔ `SMC`) · `T` twice to cycle style (`Scalping` → `Intraday` → `Swing`) · `X` twice to flatten every N3ON position.

## MT5 connection check (preflight)

In `live` / `paper` mode the agent checks MT5 **before** the engine starts and shows a checklist:

| Check | If it fails |
|---|---|
| MetaTrader5 package | `pip install MetaTrader5` |
| Terminal running & reachable | open MetaTrader 5; if you have several MT5 installs, set `mt5.path` |
| Account logged in | MT5: File > Login to Trade Account |
| Connected to broker server | check internet / Rescan servers / re-login |
| Algo Trading ON (required for live) | click **Algo Trading** in the MT5 toolbar (Ctrl+E) |
| Account allows automated trading | not an investor (read-only) login; broker allows EAs |
| Symbols (XAUUSD + FX) | fix `symbol_suffix` or the symbol names |

If something isn't ready, the screen shows **HOW TO FIX** steps and retries every 5 s. `R` retries now, `S` continues in SIM, `Q` quits. Once every check passes, it shows `✔ MT5 CONNECTED` and runs the 2-step setup wizard:
1. **Step 1/2 — Method**: choose `[1] ICT Silver Bullet / Sniper Entry` or `[2] Smart Money Concept (SMC)`.
2. **Step 2/2 — Trading Style**: choose `[1] Scalping (M1/M5/H1)`, `[2] Intraday (M5/M15/H1)`, or `[3] Swing (M15/H1/H4, XAUUSD auto-excluded)`. If you pick Swing while on ICT Silver Bullet, the wizard prompts you to switch to **SMC (Recommended for Swing)** in one keypress.
While running: if MT5 drops (offline, or the terminal gets closed), the header shows `MT5 DISCONNECTED • RECONNECTING`, new entries are blocked (armed setups stay armed), and the agent re-attaches to the terminal every 10 s. If Algo Trading gets switched off mid-session, entries are blocked until you switch it back on. Open positions keep their broker-side SL/TP the whole time.
Settings: `preflight.enabled`, `preflight.retry_sec`, `preflight.reconnect_sec`.

## News widgets

- **CALENDAR**: ForexFactory weekly calendar (`nfs.faireconomy.media/ff_calendar_thisweek.json`): impact ●●●, currency, countdown, forecast (F) / previous (P). Medium+ shown by default (`news.calendar_min_impact`). Refreshed every 30 min and cached in `state/` (that endpoint rate-limits). That feed does not publish actual values.
- **FOREX NEWS WIRE**: RSS headlines from FXStreet, investingLive (ex-ForexLive) and Investing.com, refreshed every 60 s, deduplicated, auto-tagged by currency (USD/EUR/GBP/JPY/CHF/CAD/AUD/NZD/XAU/XAG/OIL). New headlines blink `NEW`; hot words (NFP, CPI, FOMC, hike, cut, intervention...) are highlighted and also written to the engine log.
- Header shows the next high-impact event with a countdown.
- **News blackout**: a High-impact event locks new entries for ±15 min on every pair containing that currency (USD events also lock XAUUSD/XAGUSD). Market watch shows `NEWS LOCK USD in 4m`. Configure in `news.blackout` (`enabled: false` to trade through news).
- Add or remove feeds in `news.feeds` (any RSS/Atom URL). News runs in a background thread, so a network outage never stalls the trading loop.

## The two methods

### Method 1 — ICT Silver Bullet / Sniper Entry (`ict_sb`, `config.json → strategy`)

| Step | Rule |
|---|---|
| Liquidity map | PDH/PDL, Asia range (20:00–00:00 NY), London range (02–05), NY AM range (07–11), EQH/EQL (M5), H1/M5/M1 swing highs and lows. Each level is tracked as **resting** or **taken** (the time of its first breach). |
| Raid | Price trades through a resting level and closes back inside within `reclaim_bars`, so it is a stop hunt and not a breakout |
| MSS | Price closes through the swing that fed the raid within `mss_max_bars`, with a displacement candle body ≥ `displacement_atr` × ATR |
| Entry | The largest unmitigated FVG left by the displacement. Entry at the proximal edge (default) or CE (`fvg_entry: "ce"`) |
| SL | Beyond the raid extreme + ATR buffer + spread. If that is wider than `max_sl_atr`, it tightens to beyond the FVG candles |
| TP | The nearest resting opposite liquidity that gives RR ≥ `min_rr` (draw on liquidity). If none exists, TP is set at `min_rr`, capped at `max_rr` |
| Model tag | MSS inside 03–04 / 10–11 / 14–15 NY = **SILVER BULLET**; inside another killzone = **ICT SNIPER**; anything else = **SNIPER OFF-KZ** (capped at grade C) |

Confluence score: SB window +3, killzone +1, major-level raid +1, strong displacement +1, HTF (H1) bias aligned +2 (against it −1), premium/discount +1, OTE overlap +1, OB+FVG +1, SMT divergence vs correlated pair +1, real DOL target +1, RR ≥ 3 +1.
Grades: A+ ≥ 8, A ≥ 6, B ≥ 4, else C.

### Method 2 — Smart Money Concept (`smc`, `config.json → smc`)

| Step | Rule |
|---|---|
| HTF Structure | Maps H1 external bias (HH/HL vs LH/LL), H1 dealing range (Premium/Discount), M5 intermediate bias, and unmitigated M5 Supply/Demand Order Blocks (POIs). |
| BOS / CHoCH | Detects M1 candle **body closes** beyond confirmed structural swings. Breaking a prior uptrend's HL (or after HH) triggers **CHoCH** (reversal); breaking in trend direction triggers **BOS** (continuation). |
| Order Block (OB) | Locates the last opposing candle at the origin of the impulsive break leg (extreme OB with body refinement, or decisional OB fallback). Verifies the OB is unmitigated (`FRESH` or lightly `TAPPED` ≤ 75%). |
| Inducement & Imbalance | Checks for FVG **Imbalance** (`OB+IMB`) leaving the OB and internal swing **Inducement (IDM)** resting ahead of or swept into the OB. |
| Entry | Proximal edge of the Order Block (`ob_entry: "proximal"`, default) or 50% Mean Threshold (`"mid"`). |
| SL & TP | SL beyond OB/swing extreme + ATR buffer + spread (tightened to OB distal if > `max_sl_atr`). TP targets the nearest intact opposite liquidity (DOL) with RR ≥ `min_rr`, capped at `max_rr`. |
| Sessions | Structure-driven across all sessions (`outside_kz_max_grade: "A+"`), with +1 confluence bonus during Killzones/SB windows. |

SMC confluence score: CHoCH +1, OB+Imbalance (FVG) +1, M5 OB POI overlap +1, H1 bias +2 (counter −1), M5 bias +1, IDM swept +2 (IDM ahead +1), premium/discount +1, major liquidity sweep at origin +1, strong impulse +1, active session +1, SMT +1, real DOL target +1, RR ≥ 3 +1.
Grades: A+ ≥ 8, A ≥ 6, B ≥ 4, else C.

Setups expire 30 min after MSS (ICT) or 45 min after BOS/CHoCH (SMC) in Scalping mode, and scale automatically with the active style's timeframe.

## Trading styles (`config.json → styles`)

| Style | Timeframes (Exec / Mid / HTF) | Excluded Pairs | Min SL (FX) | RR Range | Trade Management | Recommended Method |
|---|---|---|---|---|---|---|
| **Scalping** | `M1 / M5 / H1` | None (all 30 incl. XAUUSD) | 3 pips | 2.0–6.0R | TP1 50% @ 1.0R · BE @ 1.0R · max 3h | ICT Silver Bullet / SMC |
| **Intraday** | `M5 / M15 / H1` | None (all 30 incl. XAUUSD) | 6 pips | 2.2–8.0R | TP1 50% @ 1.2R · BE @ 1.0R · max 8h | ICT Silver Bullet / SMC |
| **Swing** | `M15 / H1 / H4` (+ `D1`) | **`XAUUSD` auto-excluded** | 15 pips | 2.5–10.0R | TP1 40% @ 1.5R · BE @ 1.2R · trail @ 2.5R · max 5d | **★ SMC (Smart Money Concept)** |

## Flexible risk (config.json → `risk`)

| Grade | Risk per trade (of equity) |
|---|---|
| A+ | 1.00 % |
| A | 0.75 % |
| B | 0.50 % |
| C | 0.25 % |

Lot size is computed with `order_calc_profit` for the exact symbol, so the money at risk is exact for XAUUSD, JPY crosses, and so on.
Portfolio guards:
- max 10 open trades, 1 per symbol, max 4 trades leaning the same way on one currency
- daily loss halt at −4 % of the day's starting equity
- spread must be ≤ 25 % of the SL distance

Tuning:
- `strategy.min_grade: "B"` cuts out the C trades.
- `strategy.trade_outside_killzones: false` gives you pure killzone/SB trading.
- `strategy.entry_mode: "limit"` rests broker-side limit orders at the FVG instead of using touch entry.

## Files

```
main.py                    entry point
config.json                all settings (created on first run)
n3on_sniper/app.py         CLI, preflight + method selection, UI/headless loops, hotkeys
n3on_sniper/selector.py    post-MT5 interactive Method (Step 1/2) & Style (Step 2/2) selectors
n3on_sniper/styles.py      Scalping / Intraday / Swing profiles, TF presets & XAUUSD Swing exclusion
n3on_sniper/engine.py      tick loop, setup lifecycle, triggers, trade management
n3on_sniper/strategy.py    shared base + ICT Silver Bullet / sniper model + method registry
n3on_sniper/smc.py         Smart Money Concept (SMC) model: BOS/CHoCH, Order Blocks, IDM, M5 POI
n3on_sniper/ict.py         ATR, pivots, FVG, structure primitives
n3on_sniper/feed.py        MT5 feed (UTC-normalised) + synthetic SIM feed
n3on_sniper/executor.py    LiveExecutor (MT5 orders) + PaperExecutor
n3on_sniper/risk.py        grade-based sizing + portfolio guards
n3on_sniper/sessions.py    NY-time killzones / Silver Bullet windows (DST aware)
n3on_sniper/ui.py          rich dashboard
n3on_sniper/news.py        calendar + RSS headlines thread, currency tagging, news blackout
n3on_sniper/journal.py     logs/engine_*.log, logs/signals.csv, logs/trades.csv
n3on_sniper/selftest.py    offline tests
```

The agent only touches positions that carry its own magic number (`880011`). Positions from your other bots are left alone.
