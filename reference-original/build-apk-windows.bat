@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"

where flutter >nul 2>&1
if errorlevel 1 (
  echo [THONG BAO] May tinh chua cai Flutter SDK.
  echo Ban co the build file APK mien phi tren GitHub Actions theo file build-apk-github.yml
  echo hoac cai dat Flutter SDK de build truc tiep tren may Windows.
  pause
  exit /b 1
)

echo ==========================================================
echo   DANG KHOI TAO CAU TRUC ANDROID VA BUILD CHOTLIVE APK
echo ==========================================================

call flutter create . --project-name chotlive --org vn.chotlive.app --platforms=android,ios
if errorlevel 1 (
  echo [LOI] Khong the khoi tao khung du an Flutter.
  pause
  exit /b 1
)

where node >nul 2>&1
if not errorlevel 1 (
  node configure-platforms.js
)

call flutter pub get
call flutter build apk --release

if exist "build\app\outputs\flutter-apk\app-release.apk" (
  copy /Y "build\app\outputs\flutter-apk\app-release.apk" "CHOTLIVE-v2.0.apk" >nul
  echo ==========================================================
  echo [THANH CONG] Da tao xong file cai dat: CHOTLIVE-v2.0.apk
  echo Copy file CHOTLIVE-v2.0.apk sang dien thoai Android de cai!
  echo ==========================================================
  explorer .
) else (
  echo [LOI] Qua trinh build APK gap su co. Vui long xem thong bao phia tren.
)
pause
