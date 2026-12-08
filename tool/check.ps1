# Come check.sh, per Windows (PowerShell): per ogni pacchetto esegue
# dipendenze, formato, analisi statica e test, senza fermarsi al primo errore,
# poi le prove degli script Python, e alla fine stampa un riepilogo.
# I pacchetti che usano Flutter si saltano se `flutter` non è nel PATH.
#
# Uso:  .\tool\check.ps1
#       .\tool\check.ps1 *>&1 | Tee-Object check.log
$root = Split-Path -Parent $PSScriptRoot
$failed = @()
$skipped = @()

Get-ChildItem -Path "$root\packages" -Directory | ForEach-Object {
  $name = $_.Name
  Write-Host ""
  Write-Host "=== $name"
  Push-Location $_.FullName
  try {
    if (Select-String -Path pubspec.yaml -Pattern 'sdk: flutter' -Quiet) {
      if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        Write-Host "(saltato: serve Flutter, che qui non c'è)"
        $skipped += "${name}: serve Flutter"
        return
      }
      if (-not (Test-Path pubspec_overrides.yaml)) {
        Set-Content -Path pubspec_overrides.yaml -Value "# creato da tool/check.ps1: il nucleo locale invece del tag su GitHub`ndependency_overrides:`n  shared_folders_core:`n    path: ../core"
      }
      flutter pub get
      if ($LASTEXITCODE -ne 0) { $failed += "${name}: flutter pub get"; return }
      dart format --output=none --set-exit-if-changed .
      if ($LASTEXITCODE -ne 0) { $failed += "${name}: formato (dart format .)" }
      flutter analyze --fatal-infos
      if ($LASTEXITCODE -ne 0) { $failed += "${name}: analisi statica (flutter analyze)" }
      if (Test-Path test) {
        flutter test
        if ($LASTEXITCODE -ne 0) { $failed += "${name}: test (flutter test)" }
      }
      return
    }
    dart pub get
    if ($LASTEXITCODE -ne 0) { $failed += "${name}: dart pub get"; return }
    dart format --output=none --set-exit-if-changed .
    if ($LASTEXITCODE -ne 0) { $failed += "${name}: formato (dart format .)" }
    dart analyze --fatal-infos
    if ($LASTEXITCODE -ne 0) { $failed += "${name}: analisi statica (dart analyze)" }
    dart test
    if ($LASTEXITCODE -ne 0) { $failed += "${name}: test (dart test)" }
  } finally { Pop-Location }
}

# Script Python (installazione Android, cambio di versione).
$py = Get-Command python3 -ErrorAction SilentlyContinue
if (-not $py) { $py = Get-Command python -ErrorAction SilentlyContinue }
if ($py) {
  foreach ($dir in @("tool", "templates\tool", "packages\flutter\tool")) {
    Write-Host ""
    Write-Host "=== python: $dir"
    & $py.Source -m unittest discover -s "$root\$dir" -p "test_*.py"
    if ($LASTEXITCODE -ne 0) { $failed += "python: $dir" }
  }
} else {
  $skipped += "script Python: python non trovato"
}

Write-Host ""
if ($skipped.Count -gt 0) {
  Write-Host "=== SALTATI"
  $skipped | ForEach-Object { Write-Host " - $_" }
  Write-Host ""
}
if ($failed.Count -gt 0) {
  Write-Host "=== RIEPILOGO: passaggi falliti"
  $failed | ForEach-Object { Write-Host " - $_" }
  exit 1
}
Write-Host "Tutto ok."
