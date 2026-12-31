# PyInstaller one-folder 打包配置（Windows 实机构建）
# 构建: pyinstaller packaging/perception.spec --noconfirm
# 产物: dist/perception/perception.exe（整文件夹拷到游戏 exe 同目录）
# one-folder 而非 one-file：启动快（不解压临时目录）、模型文件可外置替换。
import os

from PyInstaller.utils.hooks import collect_all

SRC = os.path.join(SPECPATH, "..", "mediapipe_source.py")

datas, binaries, hiddenimports = [], [], []
_cfg = os.path.join(SPECPATH, "..", "perception_config.json")
if os.path.exists(_cfg):  # 阈值集中配置随包分发（缺失时代码回退默认）
    datas.append((_cfg, "."))
for pkg in ("mediapipe", "cv2"):
    d, b, h = collect_all(pkg)
    datas += d
    binaries += b
    hiddenimports += h

a = Analysis(
    [SRC],
    pathex=[],
    binaries=binaries,
    datas=datas,
    hiddenimports=hiddenimports,
    hookspath=[],
    runtime_hooks=[],
    excludes=["tkinter", "matplotlib", "scipy", "pandas"],
    noarchive=False,
)
pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="perception",
    console=True,  # 保留控制台：守护拉起时日志可见，正式版可改 False
    disable_windowed_traceback=False,
)
coll = COLLECT(
    exe,
    a.binaries,
    a.datas,
    strip=False,
    upx=False,  # UPX 易触发杀软误报，不用
    name="perception",
)
