# Starts the focus watcher (see focus-watcher.cs). Runs hidden, one instance per user.
$src = Join-Path $PSScriptRoot 'focus-watcher.cs'
Add-Type -TypeDefinition (Get-Content $src -Raw) -Language CSharp
[FocusWatcher]::Run()
