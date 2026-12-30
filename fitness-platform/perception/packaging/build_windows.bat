@echo off
rem 感知端打包（Windows 实机，Python 3.11 x64）
rem 用法: 在 perception 目录下运行 packaging\build_windows.bat
setlocal
cd /d %~dp0..
python --version || goto :err
python -m pip install -r packaging\requirements-perception.txt || goto :err
python mediapipe_source.py --selftest || goto :err
python -m PyInstaller packaging\perception.spec --noconfirm || goto :err
echo.
echo 构建完成: dist\perception\perception.exe
echo 部署: 把 dist\perception 整个文件夹拷到游戏 exe 同目录
echo 双人模式另需 pose_landmarker.task 放到 dist\perception\ 内（见 README-打包说明.md）
exit /b 0
:err
echo 构建失败，见上方输出
exit /b 1
