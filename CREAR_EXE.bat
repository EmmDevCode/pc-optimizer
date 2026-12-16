@echo off
:: Genera Optimizador.exe a partir de Optimizador.ps1 (necesita internet la primera vez)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0CREAR_EXE.ps1"
