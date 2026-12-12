# N3ON SNIPER — Android APK Edition

Android companion & standalone build of **N3ON SNIPER** (`ICT Silver Bullet` + `Smart Money Concept`) designed to coexist alongside the original Windows CLI (`run.bat`, `main.py`, `config.json`, `n3on_sniper/`) **without altering a single existing file**.

## Install Prebuilt APK

Download and install directly on Android (Android 6.0+ / API 23+):

- `android/releases/n3on-sniper-android.apk`

## Modes Included

1. **Standalone On-Device SIM + Live News Engine** (no PC required)
   - All 30 configured pairs (`XAUUSD`, 28 FX majors/crosses, `XAGUSD`)
   - Exact dual-method strategies: **ICT Silver Bullet / Sniper Entry** (`ict_sb`) & **Smart Money Concept** (`smc`)
   - Exact 3 trading styles: **Scalping** (`M1/M5/H1`), **Intraday** (`M5/M15/H1`), **Swing** (`M15/H1/H4` + `D1`/`W1`, auto-excludes `XAUUSD`, recommends `SMC`)
   - Real-time ForexFactory economic calendar (`ff_calendar_thisweek.json`) + RSS news wire (`FXStreet`, `InvLive`, `Investing`) + High-impact ±15m news blackout
   - Grade-based risk sizing (`A+ 1.0%`, `A 0.75%`, `B 0.50%`, `C 0.25%`), portfolio guards, BE, TP1/TP2 partials, R-step & protected-swing trailing
   - Built-in CLI command bar (`help`, `selftest`, `speed 30`, `method smc`, `style swing`, `pause`, `flatten`)
2. **Windows MT5 Remote Bridge (Live / Paper MT5)**
   - Run `android/bridge/run_bridge.bat` on your Windows PC alongside MetaTrader 5 (reads the untouched root `n3on_sniper/` and `config.json`).
   - Open the Android APK -> select `[2] WINDOWS MT5 REMOTE BRIDGE` -> enter `http://<PC-LAN-IP>:8765`.
   - Monitor live MT5 ticks, setups, positions & logs and trigger Pause / Method Switch / Style Switch / Flatten directly from Android.

## Build APK from Source

```powershell
cd android
flutter pub get
flutter test
flutter build apk --release
```

Output APK: `android/build/app/outputs/flutter-apk/app-release.apk`
