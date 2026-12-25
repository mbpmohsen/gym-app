# Run after cargo build --manifest-path server/Cargo.toml. No real services or user data.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$server = (Resolve-Path "$PSScriptRoot\..\server\target\debug\gym-server.exe").Path
$root = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()))).FullName
$destination = "$root\backups"
$files = [ordered]@{'gym.db'="$root\gym.db"; 'face.db'="$root\face.db"}
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile("$PSScriptRoot\Backup.ps1",[ref]$null,[ref]$errors)
if ($errors) { throw $errors }
foreach ($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$false)) {
    . ([scriptblock]::Create($fn.Extent.Text))
}
$events = [Collections.Generic.List[string]]::new()
function Get-Service { param($Name) return @{Status='Running'} }
function Stop-Service { param($Name) $events.Add("stop $Name") }
function Start-Service { param($Name,$ErrorAction) $events.Add("start $Name") }
try {
    @'
import sqlite3,sys,pathlib
for db,tables in [('gym','members settings visits payments subscriptions shifts plans face_events'),('face','members samples events')]:
    c=sqlite3.connect(pathlib.Path(sys.argv[1])/(db+'.db'))
    c.execute('pragma user_version=1')
    for t in tables.split(): c.execute(f'create table {t}(member_id, embedding)')
    c.execute('insert into members values(1,2)')
    c.commit()
    c.close()
'@ | python - $root
    if ($LASTEXITCODE) { throw 'fixture failed' }
    $archive = Invoke-GymOperation
    python -c "import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute('delete from members'); c.commit()" $files['gym.db']
    if ($LASTEXITCODE) { throw 'mutation failed' }
    $safety = Invoke-GymOperation $archive
    if (!(Test-Path -LiteralPath $safety)) { throw 'no recovery copy' }
    python -c "import sqlite3,sys; assert all(sqlite3.connect(p).execute('select * from members').fetchall()==[(1,2)] for p in sys.argv[1:])" $files['gym.db'] $files['face.db']
    if ($LASTEXITCODE) { throw 'restore failed' }
    if (($events -join ',') -ne 'stop GymServer,stop FaceService,start FaceService,start GymServer') { throw 'service order' }
    $events.Clear()
    [IO.File]::WriteAllText($archive,'invalid')
    $rejected = $false
    try { Invoke-GymOperation $archive } catch { $rejected = $true }
    if (!$rejected -or $events.Count) { throw 'invalid archive was not rejected before stopping services' }
    'Backup and restore passed'
} finally {
    [IO.Directory]::Delete($root,$true)
}
