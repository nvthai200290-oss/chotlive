$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) { throw 'Can cai Flutter SDK va Android SDK truoc khi build.' }
if (-not (Get-Command node -ErrorAction SilentlyContinue)) { throw 'Can Node.js de ap dung cau hinh Android.' }
flutter create . --project-name chotlive --org vn.chotlive.app --platforms=android --no-pub
if ($LASTEXITCODE) { throw 'flutter create failed' }
node configure-platforms.js
if ($LASTEXITCODE) { throw 'Android configuration failed' }
flutter pub get
if ($LASTEXITCODE) { throw 'Dependency resolution failed' }
flutter analyze lib test
if ($LASTEXITCODE) { throw 'Static analysis failed' }
flutter test
if ($LASTEXITCODE) { throw 'Tests failed' }
flutter build apk --release
if ($LASTEXITCODE) { throw 'APK build failed' }
Write-Output 'APK: build/app/outputs/flutter-apk/app-release.apk'
