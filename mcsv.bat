@echo off
rem mcsv.bat: docker compose thin wrapper. All logic lives in entrypoint.sh.
setlocal
cd /d "%~dp0"

if not exist ".env" (
    copy /y ".env.example" ".env" >nul
    echo Created .env from .env.example. Edit it first: EULA, MC_VERSION, LOADER ...
    exit /b 0
)

if "%~1"=="up" (
    docker compose up -d --build
) else if "%~1"=="down" (
    docker compose down
) else if "%~1"=="restart" (
    docker compose restart
) else if "%~1"=="logs" (
    docker compose logs -f --tail=200
) else if "%~1"=="console" (
    echo Detach with Ctrl-P then Ctrl-Q. Ctrl-C does not stop the server.
    docker compose attach --sig-proxy=false mc
) else if "%~1"=="status" (
    docker compose ps
) else (
    echo Usage: %~nx0 ^<up^|down^|restart^|logs^|console^|status^>
    exit /b 1
)
endlocal
