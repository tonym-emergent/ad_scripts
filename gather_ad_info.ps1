<#
.SYNOPSIS
    Collects comprehensive Active Directory environment information
    for Server 2016+ environments and outputs both CSVs and an HTML report.
.OUTPUTS
    CSV/Text files + HTML dashboard
.NOTES
    Run as Domain Admin (or account with sufficient read rights).
#>

# ==============================
# Configurable output directory
# ==============================
$Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$OutputDir = "C:\AD_Inventory_$Timestamp"
New-Item -Path $OutputDir -ItemType Directory -Force | Out-Null

$ReportFile = "$OutputDir\AD_Inventory_Report.html"
$HTML = @()

Write-Host "Exporting AD Information to $OutputDir ..." -ForegroundColor Cyan

# ------------------------------
# Helper function for HTML
# ------------------------------
function Add-Section {
    param($Title, $Data)
    $HTML += "<h2 style='background:#2F4F4F;color:white;padding:5px;'>$Title</h2>"
    if ($Data -is [string]) {
        $HTML += "<pre>$Data</pre>"
    } else {
        $HTML += ($Data | ConvertTo-Html -Fragment | Out-String)
    }
}

# ------------------------------
# Forest & Domain Information
# ------------------------------
$Forest = Get-ADForest
$Domain = Get-ADDomain
$Forest | Export-Csv "$OutputDir\Forest_Info.csv" -NoTypeInformation
$Domain | Export-Csv "$OutputDir\Domain_Info.csv" -NoTypeInformation
Add-Section "Forest Information" $Forest
Add-Section "Domain Information" $Domain

# ------------------------------
# FSMO Roles
# ------------------------------
$FSMO = [PSCustomObject]@{
    SchemaMaster        = $Forest.SchemaMaster
    DomainNamingMaster  = $Forest.DomainNamingMaster
    InfrastructureMaster= $Domain.InfrastructureMaster
    PDCEmulator         = $Domain.PDCEmulator
    RIDMaster           = $Domain.RIDMaster
}
$FSMO | Export-Csv "$OutputDir\FSMO_Roles.csv" -NoTypeInformation
Add-Section "FSMO Role Holders" $FSMO

# ------------------------------
# Domain Controllers
# ------------------------------
$DCs = Get-ADDomainController -Filter * | 
    Select-Object HostName,IPv4Address,Site,OperatingSystem,IsGlobalCatalog,IsReadOnly
$DCs | Export-Csv "$OutputDir\Domain_Controllers.csv" -NoTypeInformation
Add-Section "Domain Controllers" $DCs

# ------------------------------
# Sites & Subnets
# ------------------------------
$Sites   = Get-ADReplicationSite -Filter *
$Subnets = Get-ADReplicationSubnet -Filter *
$Sites   | Export-Csv "$OutputDir\AD_Sites.csv" -NoTypeInformation
$Subnets | Export-Csv "$OutputDir\AD_Subnets.csv" -NoTypeInformation
Add-Section "AD Sites" $Sites
Add-Section "AD Subnets" $Subnets

# ------------------------------
# Replication Health
# ------------------------------
$ReplSummary = (repadmin /replsummary)
$ReplDetail  = (repadmin /showrepl * /csv)
$ReplSummary | Out-File "$OutputDir\Replication_Summary.txt"
$ReplDetail  | Out-File "$OutputDir\Replication_Detail.csv"
Add-Section "Replication Summary" ($ReplSummary -join "`n")

# ------------------------------
# DNS Zones (requires DNS tools)
# ------------------------------
try {
    $PrimaryDC = (Get-ADDomainController -Discover -Service "PrimaryDC").HostName
    $DNSZones = Get-DnsServerZone -ComputerName $PrimaryDC
    $DNSZones | Export-Csv "$OutputDir\DNS_Zones.csv" -NoTypeInformation
    Add-Section "DNS Zones (from $PrimaryDC)" $DNSZones
} catch {
    Add-Section "DNS Zones" "DNS Module not available on this system."
}

# ------------------------------
# DHCP Scopes (if role installed)
# ------------------------------
if (Get-WindowsFeature -Name DHCP | Where-Object {$_.InstallState -eq "Installed"}) {
    Import-Module DhcpServer
    $DHCPScopes = Get-DhcpServerv4Scope
    $DHCPScopes | Export-Csv "$OutputDir\DHCP_Scopes.csv" -NoTypeInformation
    Add-Section "DHCP Scopes" $DHCPScopes
} else {
    Add-Section "DHCP Scopes" "DHCP Server role not installed."
}

# ------------------------------
# Group Policy Summary
# ------------------------------
$GPOs = Get-GPO -All | Select-Object DisplayName,Id,Owner,CreationTime,ModificationTime
$GPOs | Export-Csv "$OutputDir\GPOs.csv" -NoTypeInformation
Add-Section "Group Policies" $GPOs

# ------------------------------
# Users & Groups (counts only to keep report readable)
# ------------------------------
$UserCount  = (Get-ADUser -Filter *).Count
$GroupCount = (Get-ADGroup -Filter *).Count
Add-Section "AD User & Group Counts" ([PSCustomObject]@{
    Users  = $UserCount
    Groups = $GroupCount
})

# ------------------------------
# Build final HTML
# ------------------------------
$HTMLHeader = @"
<html>
<head>
<title>Active Directory Inventory Report</title>
<style>
body { font-family:Segoe UI, Arial; background:#f5f5f5; color:#333; }
h1 { background:#1E90FF; color:white; padding:10px; }
h2 { margin-top:20px; }
table { border-collapse:collapse; width:100%; margin-bottom:20px; }
th, td { border:1px solid #999; padding:5px; text-align:left; }
th { background:#ddd; }
</style>
</head>
<body>
<h1>Active Directory Inventory Report - $((Get-Date).ToString())</h1>
"@

$HTMLFooter = "</body></html>"

$HTMLReport = $HTMLHeader + ($HTML -join "`n") + $HTMLFooter
$HTMLReport | Out-File $ReportFile -Encoding UTF8

# ------------------------------
# Finished
# ------------------------------
Write-Host "Collection Complete! Results saved in $OutputDir" -ForegroundColor Green
Write-Host "Open $ReportFile in your browser for the HTML report." -ForegroundColor Yellow
