$e = Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1001} -MaxEvents 40 | Where-Object { $_.Message -match 'Godot' } | Select-Object -First 2
if ($e) {
  foreach ($ev in $e) {
    Write-Output ("TIME: " + $ev.TimeCreated)
    $lines = $ev.Message -split "`n"
    foreach ($ln in $lines) {
      if ($ln -match 'Godot|应用程序名|Application Name|异常代码|Exception Code|故障模块|Fault Module|P1|P4|P6|P7') {
        Write-Output ("  " + $ln.Trim())
      }
    }
    Write-Output "----"
  }
} else {
  Write-Output "NO GODOT WER EVENT"
}
