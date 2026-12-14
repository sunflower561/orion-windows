param(
    [switch]$Resolve
)

$ErrorActionPreference = "Stop"

function Write-GitHubOutput([string]$Name, [string]$Value) {
    if ([string]::IsNullOrWhiteSpace($env:GITHUB_OUTPUT)) {
        throw "GITHUB_OUTPUT is not available."
    }
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "$Name=$Value" -Encoding utf8
}

if ($Resolve) {
    $headers = @{
        Accept = "application/vnd.github+json"
        "User-Agent" = "Orion-Windows-LLVM-Resolver"
        "X-GitHub-Api-Version" = "2022-11-28"
    }
    if (![string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN)) {
        $headers.Authorization = "Bearer $env:GITHUB_TOKEN"
    }
    $release = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $release = Invoke-RestMethod -Uri "https://api.github.com/repos/llvm/llvm-project/releases/latest" -Headers $headers -TimeoutSec 45
            break
        } catch {
            if ($attempt -eq 3) {
                throw "Unable to resolve the latest official LLVM stable release after 3 attempts: $($_.Exception.Message)"
            }
            Start-Sleep -Seconds (5 * $attempt)
        }
    }

    if ($release.draft -or $release.prerelease) {
        throw "GitHub returned a draft or prerelease LLVM release; refusing it."
    }
    if ($release.tag_name -match '^llvmorg-(\d+\.\d+\.\d+)    $major = [int]($version.Split('.')[0])
    if ($major -lt 22) {
        throw "LLVM $version is too old for the Visual Studio 2026 MSVC STL; Clang 22 or newer is required."
    }

    $asset = $release.assets | Where-Object { $_.name -eq "LLVM-$version-win64.msi" } | Select-Object -First 1
    if (!$asset -or [string]::IsNullOrWhiteSpace([string]$asset.browser_download_url)) {
        throw "Official LLVM $version Windows x64 MSI is missing from the release."
    }
    $digest = [string]$asset.digest
    if ($digest -match '^sha256:([0-9a-fA-F]{64})    exit 0
}

$version = [string]$env:ORION_LLVM_VERSION
$url = [string]$env:ORION_LLVM_URL
$expectedSha256 = [string]$env:ORION_LLVM_SHA256
if ($version -notmatch '^\d+\.\d+\.\d+$' -or [int]($version.Split('.')[0]) -lt 22) {
    throw "Invalid or unsupported ORION_LLVM_VERSION: '$version'"
}
if ($url -notmatch '^https://github\.com/llvm/llvm-project/releases/download/llvmorg-[0-9.]+/LLVM-[0-9.]+-win64\.msi$') {
    throw "LLVM download URL is not an official llvm/llvm-project Windows x64 release URL: '$url'"
}
if ($expectedSha256 -notmatch '^[0-9a-fA-F]{64}$') {
    throw "Invalid official LLVM SHA-256 digest: '$expectedSha256'"
}

$downloads = Join-Path $PWD "external/vcpkg/downloads"
New-Item -ItemType Directory -Force -Path $downloads | Out-Null
$installer = Join-Path $downloads "LLVM-$version-win64.msi"
$expectedSha256 = $expectedSha256.ToLowerInvariant()

$validCachedInstaller = $false
if (Test-Path -LiteralPath $installer) {
    $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -eq $expectedSha256) {
        $validCachedInstaller = $true
        Write-Host "Using SHA-256 verified cached LLVM installer."
    } else {
        Remove-Item -LiteralPath $installer -Force
    }
}

if (!$validCachedInstaller) {
    $lastError = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
            Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 900
            $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $expectedSha256) {
                throw "LLVM installer SHA-256 mismatch: expected $expectedSha256, got $actual"
            }
            $lastError = $null
            break
        } catch {
            $lastError = $_
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
            if ($attempt -eq 3) {
                throw "Official LLVM download/verification failed after 3 attempts: $($_.Exception.Message)"
            }
            Write-Warning "LLVM download attempt $attempt failed: $($_.Exception.Message)"
            Start-Sleep -Seconds (5 * $attempt)
        }
    }
    if ($lastError) {
        throw "Official LLVM download failed: $lastError"
    }
}

$clang = Join-Path $env:ProgramFiles "LLVM/bin/clang-cl.exe"
$installedVersion = $null
if (Test-Path -LiteralPath $clang) {
    $existing = (& $clang --version 2>&1 | Out-String)
    if ($LASTEXITCODE -eq 0 -and $existing -match "clang version $([regex]::Escape($version))") {
        $installedVersion = $version
    }
}
if (!$installedVersion) {
    $log = Join-Path $downloads "LLVM-$version-install.log"
    $arguments = @('/i', $installer, '/qn', '/norestart', '/l*v', $log)
    $process = Start-Process -FilePath "msiexec.exe" -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -notin @(0, 3010)) {
        throw "LLVM $version MSI installation failed with exit code $($process.ExitCode). See $log"
    }
}

if (!(Test-Path -LiteralPath $clang)) {
    throw "LLVM installation completed but clang-cl.exe is missing: $clang"
}
$clangOutput = (& $clang --version 2>&1 | Out-String)
if ($LASTEXITCODE -ne 0 -or $clangOutput -notmatch "clang version $([regex]::Escape($version))") {
    throw ("Installed clang-cl does not match the selected official LLVM " + $version + " release:" + [Environment]::NewLine + $clangOutput)
}
Write-Host "Verified official clang-cl $version at $clang"

$versionFile = Join-Path $downloads "orion-clang-version.txt"
[System.IO.File]::WriteAllText(
    $versionFile,
    ($version + [Environment]::NewLine),
    [System.Text.UTF8Encoding]::new($false)
)

if ([string]::IsNullOrWhiteSpace($env:GITHUB_ENV)) {
    throw "GITHUB_ENV is not available."
}
@(
    "ORION_CLANG_CL=$clang"
    "ORION_CLANG_VERSION=$version"
    "ORION_CLANG_VERSION_FILE=$versionFile"
    "CC=$clang"
    "CXX=$clang"
) | Add-Content -LiteralPath $env:GITHUB_ENV -Encoding utf8

Write-Host "LLVM toolchain is ready: $version"
) {
        $sha256 = $Matches[1].ToLowerInvariant()
    } else {
        throw "Official LLVM release asset does not publish a valid SHA-256 digest; refusing an unverifiable compiler."
    }

    Write-Host "Selected latest official LLVM stable release: $version"
    Write-Host "Asset: $($asset.name)"
    Write-Host "SHA-256: $sha256"
    Write-GitHubOutput "version" $version
    Write-GitHubOutput "url" ([string]$asset.browser_download_url)
    Write-GitHubOutput "sha256" $sha256
    exit 0
}

$version = [string]$env:ORION_LLVM_VERSION
$url = [string]$env:ORION_LLVM_URL
$expectedSha256 = [string]$env:ORION_LLVM_SHA256
if ($version -notmatch '^\d+\.\d+\.\d+$' -or [int]($version.Split('.')[0]) -lt 22) {
    throw "Invalid or unsupported ORION_LLVM_VERSION: '$version'"
}
if ($url -notmatch '^https://github\.com/llvm/llvm-project/releases/download/llvmorg-[0-9.]+/LLVM-[0-9.]+-win64\.msi$') {
    throw "LLVM download URL is not an official llvm/llvm-project Windows x64 release URL: '$url'"
}
if ($expectedSha256 -notmatch '^[0-9a-fA-F]{64}$') {
    throw "Invalid official LLVM SHA-256 digest: '$expectedSha256'"
}

$downloads = Join-Path $PWD "external/vcpkg/downloads"
New-Item -ItemType Directory -Force -Path $downloads | Out-Null
$installer = Join-Path $downloads "LLVM-$version-win64.msi"
$expectedSha256 = $expectedSha256.ToLowerInvariant()

$validCachedInstaller = $false
if (Test-Path -LiteralPath $installer) {
    $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -eq $expectedSha256) {
        $validCachedInstaller = $true
        Write-Host "Using SHA-256 verified cached LLVM installer."
    } else {
        Remove-Item -LiteralPath $installer -Force
    }
}

if (!$validCachedInstaller) {
    $lastError = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
            Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 900
            $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $expectedSha256) {
                throw "LLVM installer SHA-256 mismatch: expected $expectedSha256, got $actual"
            }
            $lastError = $null
            break
        } catch {
            $lastError = $_
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
            if ($attempt -eq 3) {
                throw "Official LLVM download/verification failed after 3 attempts: $($_.Exception.Message)"
            }
            Write-Warning "LLVM download attempt $attempt failed: $($_.Exception.Message)"
            Start-Sleep -Seconds (5 * $attempt)
        }
    }
    if ($lastError) {
        throw "Official LLVM download failed: $lastError"
    }
}

$clang = Join-Path $env:ProgramFiles "LLVM/bin/clang-cl.exe"
$installedVersion = $null
if (Test-Path -LiteralPath $clang) {
    $existing = (& $clang --version 2>&1 | Out-String)
    if ($LASTEXITCODE -eq 0 -and $existing -match "clang version $([regex]::Escape($version))") {
        $installedVersion = $version
    }
}
if (!$installedVersion) {
    $log = Join-Path $downloads "LLVM-$version-install.log"
    $arguments = @('/i', $installer, '/qn', '/norestart', '/l*v', $log)
    $process = Start-Process -FilePath "msiexec.exe" -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -notin @(0, 3010)) {
        throw "LLVM $version MSI installation failed with exit code $($process.ExitCode). See $log"
    }
}

if (!(Test-Path -LiteralPath $clang)) {
    throw "LLVM installation completed but clang-cl.exe is missing: $clang"
}
$clangOutput = (& $clang --version 2>&1 | Out-String)
if ($LASTEXITCODE -ne 0 -or $clangOutput -notmatch "clang version $([regex]::Escape($version))") {
    throw ("Installed clang-cl does not match the selected official LLVM " + $version + " release:" + [Environment]::NewLine + $clangOutput)
}
Write-Host "Verified official clang-cl $version at $clang"

$versionFile = Join-Path $downloads "orion-clang-version.txt"
[System.IO.File]::WriteAllText(
    $versionFile,
    ($version + [Environment]::NewLine),
    [System.Text.UTF8Encoding]::new($false)
)

if ([string]::IsNullOrWhiteSpace($env:GITHUB_ENV)) {
    throw "GITHUB_ENV is not available."
}
@(
    "ORION_CLANG_CL=$clang"
    "ORION_CLANG_VERSION=$version"
    "ORION_CLANG_VERSION_FILE=$versionFile"
    "CC=$clang"
    "CXX=$clang"
) | Add-Content -LiteralPath $env:GITHUB_ENV -Encoding utf8

Write-Host "LLVM toolchain is ready: $version"
) {
        $version = $Matches[1]
    } else {
        throw "Unexpected LLVM stable release tag: '$($release.tag_name)'"
    }
    $major = [int]($version.Split('.')[0])
    if ($major -lt 22) {
        throw "LLVM $version is too old for the Visual Studio 2026 MSVC STL; Clang 22 or newer is required."
    }

    $asset = $release.assets | Where-Object { $_.name -eq "LLVM-$version-win64.msi" } | Select-Object -First 1
    if (!$asset -or [string]::IsNullOrWhiteSpace([string]$asset.browser_download_url)) {
        throw "Official LLVM $version Windows x64 MSI is missing from the release."
    }
    $digest = [string]$asset.digest
    if ($digest -match '^sha256:([0-9a-fA-F]{64})    exit 0
}

$version = [string]$env:ORION_LLVM_VERSION
$url = [string]$env:ORION_LLVM_URL
$expectedSha256 = [string]$env:ORION_LLVM_SHA256
if ($version -notmatch '^\d+\.\d+\.\d+$' -or [int]($version.Split('.')[0]) -lt 22) {
    throw "Invalid or unsupported ORION_LLVM_VERSION: '$version'"
}
if ($url -notmatch '^https://github\.com/llvm/llvm-project/releases/download/llvmorg-[0-9.]+/LLVM-[0-9.]+-win64\.msi$') {
    throw "LLVM download URL is not an official llvm/llvm-project Windows x64 release URL: '$url'"
}
if ($expectedSha256 -notmatch '^[0-9a-fA-F]{64}$') {
    throw "Invalid official LLVM SHA-256 digest: '$expectedSha256'"
}

$downloads = Join-Path $PWD "external/vcpkg/downloads"
New-Item -ItemType Directory -Force -Path $downloads | Out-Null
$installer = Join-Path $downloads "LLVM-$version-win64.msi"
$expectedSha256 = $expectedSha256.ToLowerInvariant()

$validCachedInstaller = $false
if (Test-Path -LiteralPath $installer) {
    $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -eq $expectedSha256) {
        $validCachedInstaller = $true
        Write-Host "Using SHA-256 verified cached LLVM installer."
    } else {
        Remove-Item -LiteralPath $installer -Force
    }
}

if (!$validCachedInstaller) {
    $lastError = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
            Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 900
            $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $expectedSha256) {
                throw "LLVM installer SHA-256 mismatch: expected $expectedSha256, got $actual"
            }
            $lastError = $null
            break
        } catch {
            $lastError = $_
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
            if ($attempt -eq 3) {
                throw "Official LLVM download/verification failed after 3 attempts: $($_.Exception.Message)"
            }
            Write-Warning "LLVM download attempt $attempt failed: $($_.Exception.Message)"
            Start-Sleep -Seconds (5 * $attempt)
        }
    }
    if ($lastError) {
        throw "Official LLVM download failed: $lastError"
    }
}

$clang = Join-Path $env:ProgramFiles "LLVM/bin/clang-cl.exe"
$installedVersion = $null
if (Test-Path -LiteralPath $clang) {
    $existing = (& $clang --version 2>&1 | Out-String)
    if ($LASTEXITCODE -eq 0 -and $existing -match "clang version $([regex]::Escape($version))") {
        $installedVersion = $version
    }
}
if (!$installedVersion) {
    $log = Join-Path $downloads "LLVM-$version-install.log"
    $arguments = @('/i', $installer, '/qn', '/norestart', '/l*v', $log)
    $process = Start-Process -FilePath "msiexec.exe" -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -notin @(0, 3010)) {
        throw "LLVM $version MSI installation failed with exit code $($process.ExitCode). See $log"
    }
}

if (!(Test-Path -LiteralPath $clang)) {
    throw "LLVM installation completed but clang-cl.exe is missing: $clang"
}
$clangOutput = (& $clang --version 2>&1 | Out-String)
if ($LASTEXITCODE -ne 0 -or $clangOutput -notmatch "clang version $([regex]::Escape($version))") {
    throw ("Installed clang-cl does not match the selected official LLVM " + $version + " release:" + [Environment]::NewLine + $clangOutput)
}
Write-Host "Verified official clang-cl $version at $clang"

$versionFile = Join-Path $downloads "orion-clang-version.txt"
[System.IO.File]::WriteAllText(
    $versionFile,
    ($version + [Environment]::NewLine),
    [System.Text.UTF8Encoding]::new($false)
)

if ([string]::IsNullOrWhiteSpace($env:GITHUB_ENV)) {
    throw "GITHUB_ENV is not available."
}
@(
    "ORION_CLANG_CL=$clang"
    "ORION_CLANG_VERSION=$version"
    "ORION_CLANG_VERSION_FILE=$versionFile"
    "CC=$clang"
    "CXX=$clang"
) | Add-Content -LiteralPath $env:GITHUB_ENV -Encoding utf8

Write-Host "LLVM toolchain is ready: $version"
) {
        $sha256 = $Matches[1].ToLowerInvariant()
    } else {
        throw "Official LLVM release asset does not publish a valid SHA-256 digest; refusing an unverifiable compiler."
    }

    Write-Host "Selected latest official LLVM stable release: $version"
    Write-Host "Asset: $($asset.name)"
    Write-Host "SHA-256: $sha256"
    Write-GitHubOutput "version" $version
    Write-GitHubOutput "url" ([string]$asset.browser_download_url)
    Write-GitHubOutput "sha256" $sha256
    exit 0
}

$version = [string]$env:ORION_LLVM_VERSION
$url = [string]$env:ORION_LLVM_URL
$expectedSha256 = [string]$env:ORION_LLVM_SHA256
if ($version -notmatch '^\d+\.\d+\.\d+$' -or [int]($version.Split('.')[0]) -lt 22) {
    throw "Invalid or unsupported ORION_LLVM_VERSION: '$version'"
}
if ($url -notmatch '^https://github\.com/llvm/llvm-project/releases/download/llvmorg-[0-9.]+/LLVM-[0-9.]+-win64\.msi$') {
    throw "LLVM download URL is not an official llvm/llvm-project Windows x64 release URL: '$url'"
}
if ($expectedSha256 -notmatch '^[0-9a-fA-F]{64}$') {
    throw "Invalid official LLVM SHA-256 digest: '$expectedSha256'"
}

$downloads = Join-Path $PWD "external/vcpkg/downloads"
New-Item -ItemType Directory -Force -Path $downloads | Out-Null
$installer = Join-Path $downloads "LLVM-$version-win64.msi"
$expectedSha256 = $expectedSha256.ToLowerInvariant()

$validCachedInstaller = $false
if (Test-Path -LiteralPath $installer) {
    $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -eq $expectedSha256) {
        $validCachedInstaller = $true
        Write-Host "Using SHA-256 verified cached LLVM installer."
    } else {
        Remove-Item -LiteralPath $installer -Force
    }
}

if (!$validCachedInstaller) {
    $lastError = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
            Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 900
            $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $expectedSha256) {
                throw "LLVM installer SHA-256 mismatch: expected $expectedSha256, got $actual"
            }
            $lastError = $null
            break
        } catch {
            $lastError = $_
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
            if ($attempt -eq 3) {
                throw "Official LLVM download/verification failed after 3 attempts: $($_.Exception.Message)"
            }
            Write-Warning "LLVM download attempt $attempt failed: $($_.Exception.Message)"
            Start-Sleep -Seconds (5 * $attempt)
        }
    }
    if ($lastError) {
        throw "Official LLVM download failed: $lastError"
    }
}

$clang = Join-Path $env:ProgramFiles "LLVM/bin/clang-cl.exe"
$installedVersion = $null
if (Test-Path -LiteralPath $clang) {
    $existing = (& $clang --version 2>&1 | Out-String)
    if ($LASTEXITCODE -eq 0 -and $existing -match "clang version $([regex]::Escape($version))") {
        $installedVersion = $version
    }
}
if (!$installedVersion) {
    $log = Join-Path $downloads "LLVM-$version-install.log"
    $arguments = @('/i', $installer, '/qn', '/norestart', '/l*v', $log)
    $process = Start-Process -FilePath "msiexec.exe" -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -notin @(0, 3010)) {
        throw "LLVM $version MSI installation failed with exit code $($process.ExitCode). See $log"
    }
}

if (!(Test-Path -LiteralPath $clang)) {
    throw "LLVM installation completed but clang-cl.exe is missing: $clang"
}
$clangOutput = (& $clang --version 2>&1 | Out-String)
if ($LASTEXITCODE -ne 0 -or $clangOutput -notmatch "clang version $([regex]::Escape($version))") {
    throw ("Installed clang-cl does not match the selected official LLVM " + $version + " release:" + [Environment]::NewLine + $clangOutput)
}
Write-Host "Verified official clang-cl $version at $clang"

$versionFile = Join-Path $downloads "orion-clang-version.txt"
[System.IO.File]::WriteAllText(
    $versionFile,
    ($version + [Environment]::NewLine),
    [System.Text.UTF8Encoding]::new($false)
)

if ([string]::IsNullOrWhiteSpace($env:GITHUB_ENV)) {
    throw "GITHUB_ENV is not available."
}
@(
    "ORION_CLANG_CL=$clang"
    "ORION_CLANG_VERSION=$version"
    "ORION_CLANG_VERSION_FILE=$versionFile"
    "CC=$clang"
    "CXX=$clang"
) | Add-Content -LiteralPath $env:GITHUB_ENV -Encoding utf8

Write-Host "LLVM toolchain is ready: $version"
