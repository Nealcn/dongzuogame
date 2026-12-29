@echo off
chcp 65001 >nul
cd /d %~dp0
where python >nul 2>nul
if errorlevel 1 (
  echo 没找到 Python，请先安装 Python 3.11：https://www.python.org/downloads/
  echo 安装时记得勾选 Add Python to PATH
  pause
  exit /b
)
if not exist .venv (
  echo 首次运行，正在创建环境并安装依赖，请稍等...
  python -m venv .venv
  .venv\Scripts\python -m pip install --upgrade pip
  .venv\Scripts\python -m pip install -r requirements.txt
)
.venv\Scripts\python main.py
pause
