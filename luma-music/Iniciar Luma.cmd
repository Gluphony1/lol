@echo off
cd /d "%~dp0"
if not exist ".venv\Scripts\python.exe" (
  echo Falta el entorno Python. Consulta README.md para instalar las dependencias.
  pause
  exit /b 1
)
if not exist "node_modules" (
  echo Faltan las dependencias de Node. Ejecuta npm ci.
  pause
  exit /b 1
)
echo Iniciando Luma. El navegador se abrira cuando termine la preparacion.
npm run local -- --open-browser
pause
