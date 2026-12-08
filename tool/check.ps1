# Come check.sh, per Windows (PowerShell): per ogni pacchetto esegue
# dipendenze, formato, analisi statica e test, senza fermarsi al primo errore,
# e alla fine stampa un riepilogo.
#
# Uso:  .\tool\check.ps1
#       .\tool\check.ps1 *>&1 | Tee-Object check.log
$root = Split-Path -Parent $PSScriptRoot
$failed = @()

Get-ChildItem -Path "$root\packages" -Directory | ForEach-Object {
  $name = $_.Name
  Write-Host ""
  Write-Host "=== $name"
  Push-Location $_.FullName
  try {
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

Write-Host ""
if ($failed.Count -gt 0) {
  Write-Host "=== RIEPILOGO: passaggi falliti"
  $failed | ForEach-Object { Write-Host " - $_" }
  exit 1
}
Write-Host "Tutto ok."
