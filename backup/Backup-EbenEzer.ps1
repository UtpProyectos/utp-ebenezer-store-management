[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$DbHost,
    [Parameter(Mandatory)][string]$DbUser,
    [string]$Database = 'postgres',
    [ValidateRange(1,65535)][int]$Port = 5432,
    [string]$BackupDirectory = (Join-Path $env:LOCALAPPDATA 'EbenEzer\Backups'),
    [string]$PasswordFile
)

$ErrorActionPreference = 'Stop'
$docker = (Get-Command docker.exe -CommandType Application -ErrorAction Stop |
    Select-Object -First 1).Source
$image = 'postgres:18.7'
$directory = (New-Item -ItemType Directory -Path $BackupDirectory -Force).FullName
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$runId = [guid]::NewGuid().ToString('N').Substring(0, 8)
$name = "ebenezer-public-$stamp-$runId.backup"
$partial = "$name.partial"
$outputMount = "type=bind,source=$directory,target=/backups"

$dumpOptions = @(
    '-h', $DbHost, '-p', $Port.ToString(), '-U', $DbUser, '-d', $Database,
    '--schema=public', '--format=custom', "--file=/backups/$partial"
)

if ($PasswordFile) {
    $passwordPath = (Get-Item -LiteralPath $PasswordFile).FullName
    $passwordMount = "type=bind,source=$passwordPath,target=/run/ebenezer.pgpass,readonly"
    $entry = 'set -eu; umask 077; passfile=$(mktemp); cp /run/ebenezer.pgpass "$passfile"; export PGPASSFILE="$passfile"; exec pg_dump --no-password "$@" #'
    $entry | & $docker run --rm -i --mount $outputMount --mount $passwordMount -e PGSSLMODE=require `
        $image sh -s -- @dumpOptions
} else {
    & $docker run --rm -it --mount $outputMount -e PGSSLMODE=require `
        $image pg_dump --password @dumpOptions
}
if ($LASTEXITCODE -ne 0) {
    throw "pg_dump falló (código $LASTEXITCODE). Cualquier archivo .partial queda descartado como respaldo."
}

$partialPath = Join-Path $directory $partial
if ((Get-Item -LiteralPath $partialPath).Length -le 0) {
    throw 'El archivo generado está vacío.'
}

& $docker run --rm --mount "$outputMount,readonly" $image pg_restore --list "/backups/$partial"
if ($LASTEXITCODE -ne 0) {
    throw "No se pudo listar el índice del archivo (código $LASTEXITCODE)."
}

$digest = (Get-FileHash -LiteralPath $partialPath -Algorithm SHA256).Hash.ToLowerInvariant()
$archive = Join-Path $directory $name
Rename-Item -LiteralPath $partialPath -NewName $name
Set-Content -LiteralPath "$archive.sha256" -Value "$digest  $name" -Encoding ASCII

Write-Output 'Backup generado e índice legible.'
Get-Item -LiteralPath $archive | Select-Object Name, Length, LastWriteTime
Write-Output "SHA256 $digest"
