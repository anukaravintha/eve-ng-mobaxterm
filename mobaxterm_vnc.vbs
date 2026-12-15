Option Explicit

' EVE-NG VNC URL handler for MobaXterm.
' Expected input: vnc://<host>:<port>
' Uses WScript (not CScript), so no console window is shown.

Dim rawUrl, re, matches, host, portText, portNumber
Dim shell, commandLine, mobaExe

If WScript.Arguments.Count < 1 Then WScript.Quit 1
rawUrl = Trim(WScript.Arguments(0))

Set re = New RegExp
re.Pattern = "^(?:vnc://)?([A-Za-z0-9._-]+):([0-9]{1,5})(?:[/?#].*)?$"
re.IgnoreCase = True
re.Global = False

If Not re.Test(rawUrl) Then
    LogMessage "ERROR: Invalid VNC URL: " & rawUrl
    WScript.Quit 2
End If

Set matches = re.Execute(rawUrl)
host = matches(0).SubMatches(0)
portText = matches(0).SubMatches(1)

If Not IsNumeric(portText) Then
    LogMessage "ERROR: Invalid VNC port: " & portText
    WScript.Quit 3
End If
portNumber = CLng(portText)
If portNumber < 1 Or portNumber > 65535 Then
    LogMessage "ERROR: VNC port out of range: " & portText
    WScript.Quit 3
End If

mobaExe = FindMobaExe()
If Len(mobaExe) = 0 Then
    LogMessage "ERROR: MobaXterm.exe was not found. Install MobaXterm or register its App Paths entry."
    WScript.Quit 4
End If

Set shell = CreateObject("WScript.Shell")
commandLine = Chr(34) & mobaExe & Chr(34) & _
    " -newtab ""livesession VNC -RemoteHost " & host & _
    " -Port " & CStr(portNumber) & _
    " -SessionTitle EVE-NG-" & CStr(portNumber) & _
    " -AutoScaleDisplay yes"""

On Error Resume Next
shell.Run commandLine, 1, False
If Err.Number <> 0 Then
    LogMessage "ERROR: Could not start MobaXterm: " & Err.Description
    Err.Clear
    WScript.Quit 5
End If
On Error GoTo 0

LogMessage "Opened VNC session: host=" & host & " port=" & CStr(portNumber) & _
    " title=EVE-NG-" & CStr(portNumber)
WScript.Quit 0

Function FindMobaExe()
    Dim fso, sh, candidates, i, candidate, regKeys, value
    Set fso = CreateObject("Scripting.FileSystemObject")
    Set sh = CreateObject("WScript.Shell")

    regKeys = Array( _
        "HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe\", _
        "HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe\", _
        "HKLM\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\MobaXterm.exe\" _
    )
    For i = 0 To UBound(regKeys)
        On Error Resume Next
        value = sh.RegRead(regKeys(i))
        If Err.Number = 0 Then
            candidate = CStr(value)
            If fso.FileExists(candidate) Then
                FindMobaExe = candidate
                On Error GoTo 0
                Exit Function
            End If
        End If
        Err.Clear
        On Error GoTo 0
    Next

    candidates = Array( _
        sh.ExpandEnvironmentStrings("%ProgramFiles(x86)%\Mobatek\MobaXterm\MobaXterm.exe"), _
        sh.ExpandEnvironmentStrings("%ProgramFiles%\Mobatek\MobaXterm\MobaXterm.exe"), _
        sh.ExpandEnvironmentStrings("%LOCALAPPDATA%\Programs\Mobatek\MobaXterm\MobaXterm.exe"), _
        sh.ExpandEnvironmentStrings("%LOCALAPPDATA%\MobaXterm\MobaXterm.exe") _
    )
    For i = 0 To UBound(candidates)
        If fso.FileExists(candidates(i)) Then
            FindMobaExe = candidates(i)
            Exit Function
        End If
    Next
    FindMobaExe = ""
End Function

Sub LogMessage(message)
    On Error Resume Next
    Dim sh, fso, folder, path, stream
    Set sh = CreateObject("WScript.Shell")
    Set fso = CreateObject("Scripting.FileSystemObject")
    folder = sh.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\EVE-NG"
    If Not fso.FolderExists(folder) Then fso.CreateFolder(folder)
    path = folder & "\mobaxterm-vnc.log"
    Set stream = fso.OpenTextFile(path, 8, True)
    stream.WriteLine Now & " | " & message
    stream.Close
End Sub
