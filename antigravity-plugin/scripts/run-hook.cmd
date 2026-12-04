: << 'CMDBATCH'
@echo off
setlocal
where node >nul 2>nul && (
  node "%~dp0hook-handler.js" %*
  exit /b %ERRORLEVEL%
)
if exist "%ProgramFiles%\nodejs\node.exe" (
  "%ProgramFiles%\nodejs\node.exe" "%~dp0hook-handler.js" %*
  exit /b %ERRORLEVEL%
)
if exist "%LOCALAPPDATA%\Programs\nodejs\node.exe" (
  "%LOCALAPPDATA%\Programs\nodejs\node.exe" "%~dp0hook-handler.js" %*
  exit /b %ERRORLEVEL%
)
if "%~2"=="PreToolUse" (
  echo {"decision":"allow"}
) else (
  echo {}
)
exit /b 0
CMDBATCH
exec "$(dirname "$0")/run-hook.sh" "$@"
