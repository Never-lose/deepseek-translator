$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class SelectionWindow {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder name, int size);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
}
"@
$target = [SelectionWindow]::GetForegroundWindow()
if ($target -eq [IntPtr]::Zero) { exit 0 }
$name = [Text.StringBuilder]::new(256)
[void][SelectionWindow]::GetClassName($target, $name, 256)
$terminal = $name.ToString() -like 'CASCADIA_HOSTING_WINDOW_CLASS*'
$console = $name.ToString() -eq 'ConsoleWindowClass'

$browser = $name.ToString() -like 'Chrome_WidgetWin_*' -or $name.ToString() -eq 'MozillaWindowClass'

function Read-SelectedRange {
    # Read only the focused control's selected ranges, never the entire buffer.
    try {
        Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
        $focus = [System.Windows.Automation.AutomationElement]::FocusedElement
        if ($focus.Current.IsPassword) { exit 0 }
        $pattern = $null
        if ($focus.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern, [ref]$pattern)) {
            $selected = foreach ($range in $pattern.GetSelection()) { $range.GetText(3001) }
            $text = ($selected -join [Environment]::NewLine).Trim()
            if ($text) {
                if ([SelectionWindow]::GetForegroundWindow() -eq $target) { [Console]::Write($text) }
                exit 0
            }
        }
    } catch {
        # Some controls do not expose UI Automation text ranges.
    }
}

# Browser accessibility providers can block on large documents.
if (!$browser) { Read-SelectedRange }

Add-Type -AssemblyName System.Windows.Forms
function Test-Modifiers {
    foreach ($key in 16,17,18,91,92) {
        if ([SelectionWindow]::GetAsyncKeyState($key) -lt 0) { return $true }
    }
    return $false
}
for ($i=0; $i -lt 60 -and (Test-Modifiers); $i++) { Start-Sleep -Milliseconds 25 }
# Ctrl+C can interrupt a running console program.
$keys = if ($terminal) { '^+c', '^{INSERT}' } elseif ($console) { '^{INSERT}' } else { '^c', '^{INSERT}' }
foreach ($key in $keys) {
    if ((Test-Modifiers) -or [SelectionWindow]::GetForegroundWindow() -ne $target) { exit 0 }
    $before = [SelectionWindow]::GetClipboardSequenceNumber()
    try { [System.Windows.Forms.SendKeys]::SendWait($key) }
    catch { continue }
    for ($i=0; $i -lt 16; $i++) {
        Start-Sleep -Milliseconds 30
        if ([SelectionWindow]::GetForegroundWindow() -ne $target) { exit 0 }
        if ([SelectionWindow]::GetClipboardSequenceNumber() -ne $before) {
            # A clipboard owner can briefly lock it while publishing multiple formats.
            try { $text = [System.Windows.Forms.Clipboard]::GetText().Trim() }
            catch { continue }
            if ($text) { [Console]::Write($text); exit 0 }
        }
    }
}

if ($browser -and [SelectionWindow]::GetForegroundWindow() -eq $target) {
    Read-SelectedRange
}
exit 0
