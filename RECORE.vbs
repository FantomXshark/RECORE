Option Explicit

Dim shell, fso, baseDir, godotExe, cmd
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

baseDir = "C:\Projects\RECORE"
godotExe = baseDir & "\.tools\godot-4.8\Godot_v4.8-stable_win64.exe"

If Not fso.FileExists(godotExe) Then
    MsgBox "Godot not found:" & vbCrLf & godotExe, vbCritical, "RECORE"
    WScript.Quit 1
End If

shell.CurrentDirectory = baseDir
cmd = """" & godotExe & """ --path """ & baseDir & """"
' Godot win64 is a GUI-subsystem app, so no console appears; style 1 keeps the game window visible.
shell.Run cmd, 1, False
