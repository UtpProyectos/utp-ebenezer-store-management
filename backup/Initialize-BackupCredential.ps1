[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$DbHost,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$DbUser
)

$ErrorActionPreference = 'Stop'
$credentialDirectory = Join-Path $env:LOCALAPPDATA 'EbenEzer\Credentials'
$passwordFile = Join-Path $credentialDirectory 'backup.pgpass'
New-Item -ItemType Directory -Path $credentialDirectory -Force | Out-Null
if (-not (Test-Path -LiteralPath $passwordFile)) {
    New-Item -ItemType File -Path $passwordFile | Out-Null
}

$file = Get-Item -LiteralPath $passwordFile -Force
if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'La ruta de la credencial debe ser un archivo local normal.'
}

$access = New-Object System.Security.AccessControl.FileSecurity
$access.SetAccessRuleProtection($true, $false)
$owner = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
foreach ($identity in @($owner, [System.Security.Principal.SecurityIdentifier]::new('S-1-5-18'))) {
    $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
        $identity, 'FullControl', 'Allow'
    )
    $access.AddAccessRule($rule)
}
# Persist access rules only. Set-Acl can also try to update audit settings.
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    $file.SetAccessControl($access)
} else {
    [System.IO.FileSystemAclExtensions]::SetAccessControl($file, $access)
}

$password = Read-Host 'Contrasena de la base de datos de Supabase' -AsSecureString
try {
    if ($password.Length -eq 0) {
        throw 'La contrasena esta vacia.'
    }

    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
    try {
        $value = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
        $fields = foreach ($field in @($DbHost, '5432', 'postgres', $DbUser, $value)) {
            if ($field -match '[\r\n]') {
                throw 'Los campos de la credencial deben ocupar una sola linea.'
            }
            $field.Replace('\', '\\').Replace(':', '\:')
        }
        [IO.File]::WriteAllText($passwordFile, ($fields -join ':') + "`n", [Text.UTF8Encoding]::new($false))
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
        Remove-Variable value, fields -ErrorAction SilentlyContinue
    }
} finally {
    $password.Dispose()
}

Write-Output 'Credencial guardada. Probando el respaldo sin solicitar la contrasena otra vez.'
& (Join-Path $PSScriptRoot 'Backup-EbenEzer.ps1') -DbHost $DbHost -DbUser $DbUser -PasswordFile $passwordFile
