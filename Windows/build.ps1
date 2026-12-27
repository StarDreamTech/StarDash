$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$dest = Join-Path (Split-Path $PSScriptRoot) 'build/windows'
$null = New-Item -ItemType Directory -Force $dest
dotnet build StarDash.csproj -c Release -o "$dest/app"
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
$test = Start-Process -FilePath "$dest/app/StarDash.exe" -ArgumentList '--self-test' -WorkingDirectory $dest -PassThru
if (!$test.WaitForExit(45000)) { $test.Kill(); throw 'Self-test timed out' }
if (Test-Path "$dest/test.log") { Get-Content "$dest/test.log" }
if ($test.ExitCode -ne 0) { throw "Self-test failed ($($test.ExitCode))" }
$version = ([xml](Get-Content -Raw StarDash.csproj)).Project.PropertyGroup.Version
Compress-Archive -Path "$dest/app/*" -DestinationPath "$dest/StarDash-$version-windows.zip" -Force
