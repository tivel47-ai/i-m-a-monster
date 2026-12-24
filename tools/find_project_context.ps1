[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateNotNullOrEmpty()]
    [string[]]$Query,
    [ValidateRange(1, 50)]
    [int]$Limit = 6,
    [switch]$IncludeArchive
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$root = Split-Path -Parent $PSScriptRoot
$terms = @($Query | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
if ($terms.Count -eq 0) { throw 'Supply at least one search term.' }
# GDScript types are often mentioned in PascalCase while their files and
# constants use snake_case. Look for both forms without a separate dictionary.
$aliases = @($terms | ForEach-Object { $_ -creplace '(?<=[a-z0-9])(?=[A-Z])', '_' })
$terms = @(($terms + $aliases) | Select-Object -Unique)

function Get-Score([string]$Text) {
    $score = 0
    foreach ($term in $terms) {
        if ($Text.IndexOf($term, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $score++ }
    }
    return $score
}

function Select-Matches($Lines) {
    $Lines | ForEach-Object {
        $score = Get-Score $_
        if ($score -gt 0) { [pscustomobject]@{ Text = $_; Score = $score } }
    } | Sort-Object -Property @{ Expression = 'Score'; Descending = $true }, Text |
        Select-Object -First $Limit -ExpandProperty Text
}

function Invoke-Rg([string[]]$Arguments) {
    $result = & rg @Arguments
    if ($LASTEXITCODE -gt 1) { throw "ripgrep failed (exit $LASTEXITCODE)." }
    return $result
}

function Show-Section([string]$Heading, $Rows) {
    Write-Output "`n[$Heading]"
    if ($Rows) { $Rows | Write-Output } else { Write-Output '(no matches)' }
}

Push-Location -LiteralPath $root
try {
    # Read the current index itself, rather than maintaining a second topic map.
    $index = Get-Content -Encoding UTF8 -LiteralPath 'docs/README.md'
    $routes = for ($i = 0; $i -lt $index.Count; $i++) {
        if ($index[$i].StartsWith('| ') -and $index[$i] -match '\]\(') {
            "docs/README.md:$($i + 1): $($index[$i])"
        }
    }
    $matchedRoutes = @(Select-Matches $routes)
    Show-Section 'Project index' $matchedRoutes

    $linkedFiles = @(foreach ($route in $matchedRoutes) {
        foreach ($link in [regex]::Matches($route, '\(\.\./((?:scripts|scenes|tools|tests)/[^)#]+)\)')) {
            $link.Groups[1].Value
        }
    })

    $patterns = @()
    foreach ($term in $terms) { $patterns += @('-e', $term) }
    $docs = @(Get-ChildItem -LiteralPath 'docs' -File -Filter '*.md' |
        ForEach-Object { "docs/$($_.Name)" })
    $docs += 'assets'
    if ($IncludeArchive) {
        $docs += 'docs/archive'
    }
    $headings = Invoke-Rg (@('-n', '--with-filename', '--color', 'never', '-g', '*.md', '^#{1,6} ') + $docs)
    Show-Section 'Specification headings' @(Select-Matches $headings)

    $excerpts = Invoke-Rg (@('-n', '--with-filename', '--color', 'never', '-i', '-F', '-m', '2',
        '-g', '*.md') + $patterns + @('--') + $docs)
    $shortExcerpts = @(Select-Matches $excerpts | ForEach-Object {
        if ($_.Length -gt 360) { $_.Substring(0, 360) + '...' } else { $_ }
    })
    Show-Section 'Specification excerpts' $shortExcerpts

    $settings = @('project.godot', 'default_bus_layout.tres') | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }
    $codeFiles = Invoke-Rg @('--files', '-g', '*.gd', '-g', '*.tscn', '-g', '*.tres',
        '-g', '*.ps1', '-g', '*.py', 'scripts', 'scenes', 'tools')
    $codeFiles = @($codeFiles) + @($settings)
    $matchedCode = @(Select-Matches $codeFiles | ForEach-Object { $_.Replace('\', '/') })
    $linkedCode = @($linkedFiles | Where-Object { $_ -notlike 'tests/*' })
    Show-Section 'Implementation files' @(($matchedCode + $linkedCode) | Select-Object -Unique -First $Limit)

    $codeMatches = Invoke-Rg (@('-n', '--with-filename', '--color', 'never', '-i', '-F', '-m', '2',
        '-g', '*.gd', '-g', '*.tscn', '-g', '*.tres', '-g', '*.godot', '-g', '*.py', '-g', '*.ps1') + $patterns +
        @('--', 'scripts', 'scenes', 'tools') + @($settings))
    $shortCode = @(Select-Matches $codeMatches | ForEach-Object {
        if ($_.Length -gt 240) { $_.Substring(0, 240) + '...' } else { $_ }
    })
    Show-Section 'Implementation matches' $shortCode

    $assetFiles = Invoke-Rg @('--files', '--no-ignore', '-g', '!*.import', '-g', '!*.uid', 'assets')
    Show-Section 'Asset paths' @(Select-Matches $assetFiles)

    $testFiles = Invoke-Rg @('--files', '-g', '*.gd', 'tests')
    $matchedTests = @(Select-Matches $testFiles | ForEach-Object { $_.Replace('\', '/') })
    $linkedTests = @($linkedFiles | Where-Object { $_ -like 'tests/*' })
    Show-Section 'Test names and index links' @(($matchedTests + $linkedTests) | Select-Object -Unique -First $Limit)

    # Search tests for resources linked by the chosen index rows, including
    # when the question uses Russian and the source files use English names.
    $resourcePatterns = @()
    foreach ($path in $linkedCode) { $resourcePatterns += @('-e', "res://$path") }
    $testReferences = Invoke-Rg (@('-l', '--color', 'never', '-i', '-F', '-g', '*.gd') +
        $patterns + $resourcePatterns + @('--', 'tests'))
    Show-Section 'Tests with matching text or resource references' @($testReferences | Sort-Object | Select-Object -First $Limit)
}
finally {
    Pop-Location
}
