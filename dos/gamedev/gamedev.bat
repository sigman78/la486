@echo off
if "%DJGPP%"=="C:\DJGPP\DJGPP.ENV" goto ready
set PATH=C:\DJGPP\BIN;%PATH%
set DJGPP=C:\DJGPP\DJGPP.ENV
set EMU387=C:\DJGPP\BIN\EMU387.DXE
set LFN=n
:ready
C:
cd \CODE
echo Type MAKE then ORBIT to play, or RHIDE ORBIT.C to edit.
echo MAKE FLAT.EXE builds the C++ memory test.
