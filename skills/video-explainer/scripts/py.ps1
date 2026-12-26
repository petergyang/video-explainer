#Requires -Version 7.3
# Run a Video Explainer Python script using the isolated Windows environment.
$PSNativeCommandUseErrorActionPreference = $false
$PSNativeCommandArgumentPassing = 'Standard'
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
    throw 'The Video Explainer Python environment is missing. Run setup.ps1 first.'
}
$previous = $env:HYPERFRAMES_PYTHON
try {
    $env:HYPERFRAMES_PYTHON = $python
    & $python -X utf8 -B @args
    $result = $LASTEXITCODE
} finally {
    $env:HYPERFRAMES_PYTHON = $previous
}
exit $result
