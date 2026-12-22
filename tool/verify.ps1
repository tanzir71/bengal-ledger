[CmdletBinding()]
param(
    [switch]$AfterPush
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot

try {
    Write-Host "=== Bengal Ledger Gate ==="

    # 1. flutter analyze --no-fatal-infos
    Write-Host "[1/7] flutter analyze --no-fatal-infos"
    & flutter analyze --no-fatal-infos
    if ($LASTEXITCODE -ne 0) {
        throw "Step 1 failed: flutter analyze exited with $LASTEXITCODE"
    }

    # 2. flutter test + count >= largest in PROGRESS.md
    Write-Host "[2/7] flutter test"
    $progressPath = Join-Path $repoRoot "handover/PROGRESS.md"
    $maxRecordedTests = 0
    if (Test-Path $progressPath) {
        foreach ($line in Get-Content $progressPath) {
            if ($line -match '^\|') {
                $cols = $line.Split('|')
                if ($cols.Length -ge 5) {
                    $testsCell = $cols[4].Trim()
                    if ($testsCell -match '^\d+$') {
                        $val = [int]$testsCell
                        if ($val -gt $maxRecordedTests) {
                            $maxRecordedTests = $val
                        }
                    }
                }
            }
        }
    }

    $testOutput = & flutter test --reporter expanded 2>&1 | Tee-Object -Variable testLines
    $testExit = $LASTEXITCODE
    $testOutput | ForEach-Object { Write-Host $_ }
    if ($testExit -ne 0) {
        throw "Step 2 failed: flutter test exited with $testExit"
    }

    $passedTests = 0
    foreach ($line in $testLines) {
        $text = "$line"
        if ($text -match '\+(\d+)(?:\s+-\d+)?:\s+All tests passed!') {
            $passedTests = [int]$Matches[1]
        }
    }
    if ($passedTests -le 0) {
        throw "Step 2 failed: could not parse passed test count from flutter test output"
    }
    if ($passedTests -lt $maxRecordedTests) {
        throw "Step 2 failed: passed tests ($passedTests) < highest recorded in PROGRESS.md ($maxRecordedTests)"
    }
    Write-Host "Tests passed: $passedTests (minimum from PROGRESS.md: $maxRecordedTests)"

    # Locate Android SDK
    $sdkDir = $env:ANDROID_HOME
    if ([string]::IsNullOrWhiteSpace($sdkDir) -or -not (Test-Path $sdkDir)) {
        $sdkDir = Join-Path $env:LOCALAPPDATA "Android\Sdk"
    }
    $buildToolsRoot = Join-Path $sdkDir "build-tools"
    $hasSdk = (Test-Path $buildToolsRoot) -and ((Get-ChildItem $buildToolsRoot -Directory -ErrorAction SilentlyContinue | Measure-Object).Count -gt 0)

    $apkPath = Join-Path $repoRoot "build/app/outputs/flutter-apk/app-release.apk"
    $permSummary = "not run"
    $zipalignSummary = "not run"
    $buildSummary = "not run"

    if (-not $hasSdk) {
        $doctorOut = (& flutter doctor 2>&1) -join "`n"
        if ($doctorOut -match '\[✓\] Android toolchain' -or $doctorOut -match '\[√\] Android toolchain') {
            throw "Step 3 failed: flutter doctor reports Android toolchain but build-tools not found at $buildToolsRoot"
        }
        Write-Host "[3/7] flutter build apk --release: not run (no Android toolchain)"
        Write-Host "[4/7] aapt dump permissions: not run (no Android toolchain)"
        Write-Host "[5/7] zipalign: not run (no Android toolchain)"
    } else {
        # 3. flutter build apk --release
        Write-Host "[3/7] flutter build apk --release"
        & flutter build apk --release
        if ($LASTEXITCODE -ne 0) {
            throw "Step 3 failed: flutter build apk --release exited with $LASTEXITCODE"
        }
        if (-not (Test-Path $apkPath)) {
            throw "Step 3 failed: APK not found at $apkPath"
        }
        $buildSummary = "ok"

        $latestBuildTools = Get-ChildItem $buildToolsRoot -Directory |
            Sort-Object { [version]$_.Name } |
            Select-Object -Last 1
        $aapt = Join-Path $latestBuildTools.FullName "aapt.exe"
        $zipalign = Join-Path $latestBuildTools.FullName "zipalign.exe"

        # 4. aapt dump permissions
        Write-Host "[4/7] aapt dump permissions"
        $aaptOut = & $aapt dump permissions $apkPath 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "Step 4 failed: aapt exited with $LASTEXITCODE"
        }
        $allowedPerms = @(
            'android.permission.READ_SMS',
            'android.permission.USE_BIOMETRIC',
            'bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'
        )
        $foundPerms = [System.Collections.Generic.HashSet[string]]::new()
        foreach ($line in $aaptOut) {
            $text = "$line".Trim()
            if ($text -match "^uses-permission(?:-sdk-23)?:\s*name='([^']+)'") {
                [void]$foundPerms.Add($Matches[1])
            } elseif ($text -match '^permission:\s*(\S+)$') {
                [void]$foundPerms.Add($Matches[1])
            }
        }
        if ($foundPerms.Count -eq 0) {
            throw "Step 4 failed: no permissions parsed from aapt output"
        }
        $unexpected = @($foundPerms | Where-Object { $_ -notin $allowedPerms })
        if ($unexpected.Count -gt 0) {
            throw "Step 4 failed: unexpected APK permissions: $($unexpected -join ', ')"
        }
        $sortedPerms = @($foundPerms | Sort-Object)
        $permSummary = $sortedPerms -join ', '
        Write-Host "APK permissions: $permSummary"

        # 5. zipalign -c -P 16 4
        Write-Host "[5/7] zipalign -c -P 16 4"
        & $zipalign -c -P 16 4 $apkPath
        if ($LASTEXITCODE -ne 0) {
            throw "Step 5 failed: zipalign verification failed with $LASTEXITCODE"
        }
        $zipalignSummary = "ok"
    }

    # 6. Immutable fixture & baseline check
    Write-Host "[6/7] fixture immutability (handover/data, test/baseline)"
    foreach ($protectedPath in @('handover/data', 'test/baseline')) {
        $firstCommit = (& git log --diff-filter=A --reverse --format=%H -- $protectedPath | Select-Object -First 1)
        if (-not [string]::IsNullOrWhiteSpace($firstCommit)) {
            & git diff --quiet $firstCommit HEAD -- $protectedPath
            if ($LASTEXITCODE -ne 0) {
                throw "Step 6 failed: $protectedPath changed since commit $firstCommit"
            }
            & git diff --quiet HEAD -- $protectedPath
            if ($LASTEXITCODE -ne 0) {
                throw "Step 6 failed: $protectedPath has unstaged changes"
            }
            $porcelain = (& git status --porcelain -- $protectedPath)
            if (-not [string]::IsNullOrWhiteSpace(($porcelain -join ''))) {
                throw "Step 6 failed: $protectedPath has working tree changes: $($porcelain -join '; ')"
            }
        }
    }

    # 7. Clean tree & pushed check (only with -AfterPush)
    $afterPushSummary = "skipped (no -AfterPush)"
    if ($AfterPush) {
        Write-Host "[7/7] git status and origin/main..HEAD"
        $statusOut = (& git status --porcelain)
        if (-not [string]::IsNullOrWhiteSpace(($statusOut -join ''))) {
            throw "Step 7 failed: working tree is not clean:`n$($statusOut -join "`n")"
        }
        $unpushed = (& git rev-list origin/main..HEAD)
        if (-not [string]::IsNullOrWhiteSpace(($unpushed -join ''))) {
            throw "Step 7 failed: unpushed commits on HEAD:`n$($unpushed -join "`n")"
        }
        $afterPushSummary = "ok"
    } else {
        Write-Host "[7/7] post-push check skipped (pass -AfterPush to enforce)"
    }

    Write-Host "VERIFY PASS: analyze=ok; tests=$passedTests (min=$maxRecordedTests); apk=$buildSummary; zipalign=$zipalignSummary; perms=[$permSummary]; fixtures=ok; afterPush=$afterPushSummary"
    exit 0
}
catch {
    Write-Error $_
    exit 1
}
finally {
    Pop-Location
}
