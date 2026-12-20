$ErrorActionPreference = 'Stop'

dart format --set-exit-if-changed lib test tool
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

flutter analyze --fatal-infos
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

flutter test
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if ($env:BUILD_WINDOWS -eq '1') {
    flutter build windows --debug
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
