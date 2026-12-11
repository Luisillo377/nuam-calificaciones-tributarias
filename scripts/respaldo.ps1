<#
.SYNOPSIS
  Respaldo de la base del proyecto Supabase vinculado (T20, NUAM-16).

.DESCRIPTION
  Genera tres archivos en respaldos/<fecha-hora>/, una carpeta que git ignora:
    - roles.sql   : roles propios del proyecto (se restauran primero).
    - esquema.sql : tablas, funciones, triggers, políticas RLS y permisos.
    - datos.sql   : solo los registros (COPY), sin esquema.
  El volcado puede traer datos y usuarios: nunca entra al repositorio.

  Usa `supabase db dump --remote`, que apunta al proyecto vinculado
  (en la CLI 3.x, `--linked` es un alias obsoleto de `--remote`).
  Necesita Docker en marcha (la CLI corre pg_dump en un contenedor) y
  la CLI con sesión iniciada (`npx supabase login`).

  La restauración está en docs/03_construccion/respaldo_restauracion.md.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts/respaldo.ps1
#>
[CmdletBinding()]
param(
  # Carpeta base del respaldo, relativa a la raíz del repositorio.
  [string]$Destino = 'respaldos'
)

$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot
Set-Location $raiz

# El destino tiene que estar ignorado por git; si no, no se respalda.
git check-ignore -q "$Destino/x.sql"
if ($LASTEXITCODE -ne 0) {
  throw "La carpeta '$Destino' no está ignorada por git. Agrégala a .gitignore antes de respaldar."
}

docker info *> $null
if ($LASTEXITCODE -ne 0) { throw 'Docker no está en marcha: la CLI de Supabase lo necesita para pg_dump.' }

$carpeta = Join-Path $Destino (Get-Date -Format 'yyyyMMdd-HHmmss')
New-Item -ItemType Directory -Force -Path $carpeta | Out-Null
$roles = Join-Path $carpeta 'roles.sql'
$esquema = Join-Path $carpeta 'esquema.sql'
$datos = Join-Path $carpeta 'datos.sql'

Write-Host "Respaldando los roles en $roles"
npx supabase db dump --remote --role-only --file $roles
if ($LASTEXITCODE -ne 0) { throw 'Falló el volcado de los roles.' }

Write-Host "Respaldando el esquema en $esquema"
npx supabase db dump --remote --file $esquema
if ($LASTEXITCODE -ne 0) { throw 'Falló el volcado del esquema.' }

Write-Host "Respaldando los datos en $datos"
npx supabase db dump --remote --data-only --use-copy --file $datos
if ($LASTEXITCODE -ne 0) { throw 'Falló el volcado de los datos.' }

Get-ChildItem $carpeta | Select-Object Name, @{ n = 'KB'; e = { [math]::Round($_.Length / 1KB, 1) } } | Format-Table -AutoSize
Write-Host "Listo. Respaldo en $carpeta (ignorado por git)."
