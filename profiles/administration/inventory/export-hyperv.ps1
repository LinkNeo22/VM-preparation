# Run on a Windows Hyper-V host in an elevated PowerShell session.
# Read-only export; no VM or host configuration is changed.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$OutputPath
)
$ErrorActionPreference = 'Stop'
if (-not (Get-Command Get-VM -ErrorAction SilentlyContinue)) {
    throw 'Le module Hyper-V / la commande Get-VM est indisponible sur cet hôte.'
}
$hostName = [System.Net.Dns]::GetHostName()
$items = @(
    Get-VM | Sort-Object Name | ForEach-Object {
        $state = switch ($_.State.ToString()) {
            'Running' { 'online' }
            'Off' { 'offline' }
            'Saved' { 'offline' }
            default { 'unknown' }
        }
        [ordered]@{
            vm_id = [string]$_.Id
            name = [string]$_.Name
            status = $state
            os = [string]$_.GuestOperatingSystem
            cpu_count = [int]$_.ProcessorCount
            memory_bytes = [long]$_.MemoryAssigned
            disk_bytes = $null
            hypervisor_node = $hostName
            kind = 'virtual-machine'
        }
    }
)
$document = [ordered]@{
    schema_version = 1
    provider = 'hyper-v'
    hypervisor = $hostName
    discovered_at = [DateTime]::UtcNow.ToString('o')
    vms = @($items)
}
$json = $document | ConvertTo-Json -Depth 8
$directory = Split-Path -Parent $OutputPath
if ($directory -and -not (Test-Path -LiteralPath $directory)) {
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
}
[System.IO.File]::WriteAllText(
    [System.IO.Path]::GetFullPath($OutputPath),
    $json + [Environment]::NewLine,
    [System.Text.UTF8Encoding]::new($false)
)
Write-Host ("Export Hyper-V créé : {0} VM(s), fichier : {1}" -f $items.Count, $OutputPath)
