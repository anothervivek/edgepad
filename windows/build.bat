@echo off
rem Builds EdgePad.exe with the C# compiler that ships inside Windows. Nothing to install.
cd /d "%~dp0"
set CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe
"%CSC%" /nologo /optimize /target:winexe /out:EdgePad.exe /win32icon:EdgePad.ico /r:System.Management.dll /r:System.Web.Extensions.dll Core.cs Config.cs Native.cs Settings.cs App.cs
if errorlevel 1 (echo Build failed.) else (echo Built EdgePad.exe)
pause
