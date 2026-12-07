Set fso = CreateObject("Scripting.FileSystemObject")
base = fso.GetParentFolderName(WScript.ScriptFullName)
command = "powershell.exe -NoProfile -Sta -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & base & "\KdeScreenshotSyncTray.ps1"""
code = CreateObject("WScript.Shell").Run(command, 0, True)
WScript.Quit code
