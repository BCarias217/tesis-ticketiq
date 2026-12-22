# ============================================================================
# Respaldo de la base de datos de TicketIQ (PostgreSQL)
# - Lee la conexión (DB_HOST, DB_PORT, DB_USER, DB_PASSWORD, DB_NAME) del .env
# - Crea un respaldo con pg_dump en la carpeta "respaldos", con fecha y hora
# - Conserva solo los últimos 7 respaldos y anota cada ejecución en respaldo.log
# Uso:   powershell -ExecutionPolicy Bypass -File scripts\respaldo.ps1
# Diario: se programa con el Programador de tareas de Windows (ver README)
# ============================================================================
param(
  [string]$EnvFile = (Join-Path $PSScriptRoot "..\.env"),
  [string]$Destino = (Join-Path $PSScriptRoot "..\respaldos"),
  [int]$Conservar = 7
)

$ErrorActionPreference = "Stop"

# 1) Leer las variables del .env sin mostrarlas en pantalla
$cfg = @{}
Get-Content $EnvFile | Where-Object { $_ -match '^\s*([A-Z_]+)\s*=\s*(.*)\s*$' } | ForEach-Object {
  $cfg[$Matches[1]] = $Matches[2].Trim('"').Trim("'")
}

# 2) Buscar pg_dump (viene con la instalación de PostgreSQL)
$pgDump = Get-ChildItem "C:\Program Files\PostgreSQL\*\bin\pg_dump.exe" -ErrorAction SilentlyContinue |
  Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
if (-not $pgDump) { $pgDump = "pg_dump" }

# 3) Preparar la carpeta y el nombre del archivo
New-Item -ItemType Directory -Force -Path $Destino | Out-Null
$fecha   = Get-Date -Format "yyyy-MM-dd_HH-mm"
$archivo = Join-Path $Destino "ticketiq_$fecha.dump"
$log     = Join-Path $Destino "respaldo.log"

# 4) Hacer el respaldo (formato comprimido de PostgreSQL, se restaura con pg_restore)
$env:PGPASSWORD = $cfg["DB_PASSWORD"]
try {
  & $pgDump -h $cfg["DB_HOST"] -p $cfg["DB_PORT"] -U $cfg["DB_USER"] -d $cfg["DB_NAME"] -F c -f $archivo
  if ($LASTEXITCODE -ne 0) { throw "pg_dump terminó con código $LASTEXITCODE" }
  $kb = [math]::Round((Get-Item $archivo).Length / 1KB, 1)
  $msg = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  OK     $([IO.Path]::GetFileName($archivo))  ($kb KB)"
} catch {
  $msg = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  ERROR  $($_.Exception.Message)"
} finally {
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
}
Add-Content -Path $log -Value $msg
Write-Host $msg

# 5) Rotación: borrar los respaldos más viejos y dejar solo los últimos $Conservar
Get-ChildItem $Destino -Filter "ticketiq_*.dump" | Sort-Object LastWriteTime -Descending |
  Select-Object -Skip $Conservar | Remove-Item -Force

Write-Host "Respaldos guardados en: $Destino"
Get-ChildItem $Destino -Filter "ticketiq_*.dump" | Sort-Object LastWriteTime -Descending |
  Format-Table Name, @{n="KB";e={[math]::Round($_.Length/1KB,1)}}, LastWriteTime -AutoSize
