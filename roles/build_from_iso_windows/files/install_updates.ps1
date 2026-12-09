# Installs Windows updates and restarts, until there are none left (install_updates in the role's
# defaults). The scheduled task install_updates runs this as SYSTEM every time Windows starts. At the
# end it removes the task and leaves install_updates.done, which the role waits for.
$base = 'C:\Windows\Temp\install_updates'

function Log($text) { Add-Content "$base.log" "$(Get-Date -Format s) $text" }

function Finish($text) {
  Log $text
  schtasks /delete /tn install_updates /f
  Set-Content "$base.done" $text
  exit
}

# An update that fails every time must not restart the VM forever
if (@(Select-String 'Restarting' "$base.log" -ErrorAction SilentlyContinue).Count -ge 6) { Finish 'Stopped after 6 restarts' }

while ($true) {
  try {
    $session = New-Object -ComObject Microsoft.Update.Session
    # Software: no drivers. BrowseOnly=0: no optional updates
    $found = $session.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='Software' and BrowseOnly=0").Updates
    $updates = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($update in $found) {
      # Not an upgrade to another Windows version, and not one with its own license terms
      $upgrade = $update.Categories | Where-Object { $_.CategoryID -eq '3689bdc8-b205-4af4-8d4a-a63924c5e9d5' }
      if (-not $upgrade -and $update.EulaAccepted) {
        Log $update.Title
        [void]$updates.Add($update)
      }
    }
    if ($updates.Count -eq 0) { Finish 'No updates left' }

    $downloader = $session.CreateUpdateDownloader()
    $downloader.Updates = $updates
    Log "Downloaded, result $($downloader.Download().ResultCode)"   # 2: succeeded, 3: with errors, 4: failed
    $installer = $session.CreateUpdateInstaller()
    $installer.Updates = $updates
    Log "Installed, result $($installer.Install().ResultCode)"
    Log 'Restarting'
    Restart-Computer -Force
    exit
  } catch {
    Log "Error, trying again in a minute: $_"
    Start-Sleep -Seconds 60
  }
}
