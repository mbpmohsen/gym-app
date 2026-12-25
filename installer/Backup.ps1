param([switch]$Daily)
$ErrorActionPreference = 'Stop'
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrator')) {
    if ($Daily) { throw 'Administrator account required' }
    Start-Process -FilePath "$PSHOME\powershell.exe" -Verb RunAs -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = Join-Path $env:ProgramData 'GymApp'
$server = Join-Path $PSScriptRoot 'gym-server\gym-server.exe'
$files = [ordered]@{
    'gym.db' = "$root\gym-server\data\gym.db"
    'face.db' = "$root\face-service\data\face.db"
}
$preferences = Join-Path $env:LocalAppData 'GymApp\destination.txt'
$destination = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'GymApp Backups'
if (Test-Path -LiteralPath $preferences) { $destination = [IO.File]::ReadAllText($preferences) }

function Invoke-DatabaseTool($action, $folder) {
    & $server $action $files['gym.db'] $files['face.db'] $folder
    if ($LASTEXITCODE -ne 0) { throw 'خطا در خواندن پایگاه داده یا اعتبارسنجی فایل پشتیبان' }
}

function New-GymBackup($folder) {
    [IO.Directory]::CreateDirectory($destination) | Out-Null
    [IO.Directory]::CreateDirectory($folder) | Out-Null
    Invoke-DatabaseTool snapshot $folder
    foreach ($name in $files.Keys) {
        $path = Join-Path $folder $name
        [IO.File]::WriteAllText("$path.sha256", (Get-FileHash -LiteralPath $path).Hash)
    }
    $output = Join-Path $destination ("GymApp-{0:yyyyMMdd-HHmmss-fff}.zip" -f (Get-Date))
    [IO.Compression.ZipFile]::CreateFromDirectory($folder, "$output.partial")
    [IO.File]::Move("$output.partial", $output)
    return $output
}

function Restore-GymBackup($archive, $work) {
    $incoming = [IO.Directory]::CreateDirectory("$work\incoming").FullName
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
        foreach ($name in $files.Keys) {
            $path = Join-Path $incoming $name
            foreach ($part in @($name, "$name.sha256")) {
                $entry = $zip.GetEntry($part)
                if (!$entry -or ($part -ne $name -and $entry.Length -ne 64)) { throw 'فایل پشتیبان ناقص است' }
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $incoming $part))
            }
            if ((Get-FileHash -LiteralPath $path).Hash -ne [IO.File]::ReadAllText("$path.sha256")) {
                throw 'فایل پشتیبان آسیب دیده است'
            }
        }
    } finally { $zip.Dispose() }
    Invoke-DatabaseTool validate-backup $incoming
    $running = @()
    try {
        foreach ($service in 'GymServer','FaceService') {
            if ((Get-Service -Name $service).Status -ne 'Stopped') {
                $running += $service
                Stop-Service -Name $service
            }
        }
        $safety = New-GymBackup "$work\original"
        $moved = [ordered]@{}
        $installed = @()
        $suffix = [guid]::NewGuid().ToString()
        try {
            foreach ($name in $files.Keys) {
                $target = $files[$name]
                [IO.File]::Copy((Join-Path $incoming $name), "$target.new-$suffix")
                foreach ($old in @($target, "$target-wal", "$target-shm", "$target-journal")) {
                    if ([IO.File]::Exists($old)) {
                        [IO.File]::Move($old, "$old.$suffix")
                        $moved[$old] = "$old.$suffix"
                    }
                }
                [IO.File]::Move("$target.new-$suffix", $target)
                $installed += $target
            }
        } catch {
            foreach ($path in $installed) { [IO.File]::Delete($path) }
            foreach ($old in $moved.Keys) { [IO.File]::Move($moved[$old], $old) }
            throw
        }
        foreach ($old in $moved.Values) { [IO.File]::Delete($old) }
        return $safety
    } finally {
        [array]::Reverse($running)
        $failed = @()
        foreach ($service in $running) {
            try { Start-Service -Name $service -ErrorAction Stop }
            catch { $failed += $service }
        }
        if ($failed) { throw "راه‌اندازی مجدد سرویس انجام نشد. وضعیت سرویس را در ویندوز بررسی کنید: $failed" }
    }
}

function Invoke-GymOperation([string]$archive) {
    $lock = [IO.File]::Open("$root\backup.lock", 'OpenOrCreate', 'ReadWrite', 'None')
    $work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    try {
        if ($archive) { Restore-GymBackup $archive $work }
        else { New-GymBackup "$work\snapshot" }
    } finally {
        $lock.Dispose()
        if ([IO.Directory]::Exists($work)) { [IO.Directory]::Delete($work, $true) }
    }
}

if ($Daily) {
    if (![IO.Directory]::Exists($destination)) { throw 'Backup destination unavailable' }
    Invoke-GymOperation
    exit
}

$form = New-Object Windows.Forms.Form
$form.Text = 'Gym App | پشتیبان‌گیری و بازیابی'
$form.Font = New-Object Drawing.Font('Tahoma',10)
$form.ClientSize = New-Object Drawing.Size(540,370)
$form.StartPosition = 'CenterScreen'
$form.RightToLeft = 'Yes'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
function Add-Control($type,$title,$x,$y,$width,$height) {
    $control = New-Object "Windows.Forms.$type"
    $control.Text = $title
    $control.SetBounds($x,$y,$width,$height)
    $form.Controls.Add($control)
    return $control
}
$locationLabel = Add-Control Label $destination 20 24 350 52
$locationLabel.RightToLeft = 'No'
$choose = Add-Control Button 'انتخاب پوشه' 380 16 140 40
$choose.Add_Click({
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    if ($dialog.ShowDialog() -eq 'OK') {
        $script:destination = $dialog.SelectedPath
        [IO.Directory]::CreateDirectory((Split-Path $preferences)) | Out-Null
        [IO.File]::WriteAllText($preferences,$destination)
        $locationLabel.Text = $destination
    }
})
$save = Add-Control Button 'پشتیبان‌گیری اکنون' 275 82 245 48
$restore = Add-Control Button 'بازیابی از فایل' 20 82 245 48
$save.Add_Click({
    try {
        $output = Invoke-GymOperation
        [Windows.Forms.MessageBox]::Show("نسخه پشتیبان ذخیره شد: $output")
    } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message) }
})
$restore.Add_Click({
    $pick = New-Object Windows.Forms.OpenFileDialog
    $pick.Filter = 'Gym App (*.zip)|*.zip'
    $pick.InitialDirectory = $destination
    if ($pick.ShowDialog() -ne 'OK') { return }
    $warning = 'هر دو سرویس موقتاً متوقف و اطلاعات فعلی جایگزین می‌شوند. فقط فایل مورد اعتماد خود را انتخاب کنید. ادامه می‌دهید؟'
    if ([Windows.Forms.MessageBox]::Show($warning,'Gym App','YesNo','Warning','Button2') -ne 'Yes') { return }
    try {
        $copy = Invoke-GymOperation $pick.FileName
        [Windows.Forms.MessageBox]::Show("بازیابی انجام شد. دوباره وارد برنامه شوید. نسخه قبلی: $copy")
    } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message) }
})
$null = Add-Control Label 'فایل شامل اطلاعات اعضا و داده‌های تشخیص چهره است و رمزگذاری نشده است. پوشه‌ای خصوصی و امن انتخاب کنید.' 20 296 500 65
$taskName = 'GymApp Daily Backup'
$schedule = Add-Control Button '' 275 148 245 42
$history = Add-Control Button 'مشاهده نسخه‌های پشتیبان' 20 148 245 42
$status = Add-Control Label '' 20 202 500 90
function Update-BackupStatus {
    $task = Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue
    $schedule.Text = if ($task) { 'توقف پشتیبان‌گیری روزانه' } else { 'فعال‌سازی پشتیبان‌گیری روزانه' }
    $latest = Get-ChildItem -LiteralPath $destination -Filter 'GymApp-*.zip' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $status.Text = "هر روز ساعت ۲۲، هنگام ورود کاربر به ویندوز. آخرین نسخه: $($latest.LastWriteTime)"
    if ($task) {
        $info = $task | Get-ScheduledTaskInfo
        $status.Text += "  نتیجه آخرین اجرا: $($info.LastTaskResult) (۰ یعنی موفق)"
    }
}
$scriptFile = $PSCommandPath
$schedule.Add_Click({
    try {
        if (Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $taskName -TaskPath '\' -Confirm:$false
        } else {
            [IO.Directory]::CreateDirectory($destination) | Out-Null
            $argsText = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$scriptFile`" -Daily"
            $action = New-ScheduledTaskAction -Execute "$PSHOME\powershell.exe" -Argument $argsText
            $trigger = New-ScheduledTaskTrigger -Daily -At '22:00'
            $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
            $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
            $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
            Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal | Out-Null
        }
        Update-BackupStatus
    } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message) }
})
$history.Add_Click({
    if ([IO.Directory]::Exists($destination)) {
        Start-Process -FilePath "$env:WINDIR\explorer.exe" -ArgumentList "`"$destination`""
    }
})
$save.Add_Click({ Update-BackupStatus })
$choose.Add_Click({ Update-BackupStatus })
$restore.Add_Click({ Update-BackupStatus })
Update-BackupStatus
[void]$form.ShowDialog()
