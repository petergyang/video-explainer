#Requires -Version 7.3
[CmdletBinding()]
param([switch]$Voice)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Invoke-Checked([string]$Executable, [string[]]$Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$(Split-Path -Leaf $Executable) failed (exit $LASTEXITCODE)."
    }
}

$missing = @('ffmpeg.exe', 'ffprobe.exe', 'npm.cmd') | Where-Object {
    -not (Get-Command $_ -CommandType Application -ErrorAction SilentlyContinue)
}
if ($missing) {
    throw "Missing on PATH: $($missing -join ', '). Install FFmpeg and Node.js 22+ (with npm), then retry."
}
$node = foreach ($directory in ($env:PATH -split [IO.Path]::PathSeparator)) {
    $directory = $directory.Trim('"')
    if ([IO.Path]::IsPathFullyQualified($directory)) {
        $candidate = [IO.Path]::Combine($directory, 'node.exe')
        if ([IO.File]::Exists($candidate)) {
            $candidate
            break
        }
    }
}
if (-not $node) {
    throw 'Node.js 22 or newer (node.exe) must be in an absolute PATH directory.'
}
$nodeMajor = & $node -p 'parseInt(process.versions.node,10)'
if ($LASTEXITCODE -ne 0 -or [int]$nodeMajor -lt 22) {
    throw 'Node.js 22 or newer is required.'
}

$runtime = if ($env:VIDEO_EXPLAINER_RUNTIME) {
    $env:VIDEO_EXPLAINER_RUNTIME
} else {
    Join-Path $HOME '.cache/video-explainer'
}
$venv = if ($env:VIDEO_EXPLAINER_VENV) { $env:VIDEO_EXPLAINER_VENV } else { Join-Path $runtime 'venv' }
if (-not [IO.Path]::IsPathFullyQualified($runtime) -or -not [IO.Path]::IsPathFullyQualified($venv)) {
    throw 'VIDEO_EXPLAINER_RUNTIME and VIDEO_EXPLAINER_VENV must be absolute paths.'
}
$python = Join-Path $venv 'Scripts/python.exe'
if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
    $basePython = Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $basePython) { throw 'Python 3.10 or newer is required on PATH as python.exe.' }
    & $basePython.Source -c 'import sys; sys.exit(sys.version_info < (3, 10))'
    if ($LASTEXITCODE -ne 0) { throw 'Python 3.10 or newer is required on PATH as python.exe.' }
    New-Item -ItemType Directory -Path $runtime -Force | Out-Null
    Invoke-Checked $basePython.Source @('-m', 'venv', $venv)
} else {
    & $python -B -c 'import sys; sys.exit(sys.version_info < (3, 10))'
    if ($LASTEXITCODE -ne 0) { throw 'The existing Video Explainer venv needs Python 3.10 or newer.' }
}
& $python -B -c 'import numpy' 2>$null
if ($LASTEXITCODE -ne 0) {
    Invoke-Checked $python @('-m', 'pip', 'install', '--disable-pip-version-check', 'numpy')
}

$launcher = Join-Path $PSScriptRoot 'py.ps1'
$spec = & $launcher -c 'import sys; sys.path.insert(0, sys.argv[1]); from common import HF; print(HF)' $PSScriptRoot
if ($LASTEXITCODE -ne 0 -or $spec -notmatch '^hyperframes@\d+\.\d+\.\d+$') {
    throw 'Could not determine the pinned HyperFrames version.'
}
$manifest = Join-Path $runtime 'node_modules/hyperframes/package.json'
$version = if (Test-Path -LiteralPath $manifest -PathType Leaf) {
    try { (Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json).version } catch { $null }
}
$entry = Join-Path $runtime 'node_modules/hyperframes/bin/hyperframes.mjs'
if ("hyperframes@$version" -ne $spec -or -not (Test-Path -LiteralPath $entry -PathType Leaf)) {
    New-Item -ItemType Directory -Path $runtime -Force | Out-Null
    Push-Location -LiteralPath $runtime
    try {
        Invoke-Checked 'npm.cmd' @('install', '--prefix', '.', '--ignore-scripts', '--no-audit', '--no-fund', '--save-exact', $spec)
    } finally {
        Pop-Location
    }
}

function Invoke-HyperFrames([string[]]$Arguments) {
    $code = 'import subprocess, sys; sys.path.insert(0, sys.argv[1]); from common import hf_cmd, hf_env; sys.exit(subprocess.call(hf_cmd(*sys.argv[2:]), env=hf_env()))'
    Invoke-Checked $launcher (@('-c', $code, $PSScriptRoot) + $Arguments)
}

Invoke-HyperFrames @('browser', 'ensure')
if ($Voice) {
    & $python -B -c 'import kokoro_onnx, soundfile' 2>$null
    if ($LASTEXITCODE -ne 0) {
        Invoke-Checked $python @('-m', 'pip', 'install', '--disable-pip-version-check', 'kokoro-onnx', 'soundfile')
    }
    Invoke-HyperFrames @('models', 'install', 'parakeet')
    $wav = Join-Path ([IO.Path]::GetTempPath()) ("video-explainer-" + [guid]::NewGuid() + ".wav")
    try {
        Invoke-HyperFrames @('tts', 'Ready.', '-o', $wav, '--json')
    } finally {
        if (Test-Path -LiteralPath $wav -PathType Leaf) { Remove-Item -LiteralPath $wav }
    }
}
Write-Output "Ready: $spec, its headless browser, FFmpeg, and Python."
if (-not $Voice) { Write-Output 'For local Kokoro voice and Parakeet alignment, run setup.ps1 -Voice.' }
