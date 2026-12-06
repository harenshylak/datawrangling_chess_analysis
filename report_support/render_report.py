"""Render with Quarto's compatible bundled Pandoc on this Mac.

An unrelated Anaconda Pandoc on PATH has an incompatible architecture here.
Prepending Quarto's own tools avoids changing any global installation.
"""

import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
document = sys.argv[1] if len(sys.argv) > 1 else "report.qmd"
if document == "report.qmd":
    subprocess.run(
        [sys.executable, str(ROOT / "report_support/template_workflow.py")],
        cwd=ROOT,
        check=True,
    )
quarto = shutil.which("quarto")
if quarto is None:
    quarto = (
        "/Applications/RStudio.app/Contents/Resources/app/quarto/bin/quarto"
    )
quarto = Path(quarto)
if not quarto.exists():
    raise SystemExit("Install Quarto or add it to PATH before rendering.")
environment = os.environ.copy()
architecture = (
    "aarch64" if platform.machine() in {"arm64", "aarch64"} else "x86_64"
)
bundled_tools = quarto.parent / "tools" / architecture
if (bundled_tools / "pandoc").exists():
    environment["RSTUDIO_PANDOC"] = str(bundled_tools)
    environment["PATH"] = (
        str(bundled_tools) + os.pathsep + environment.get("PATH", "")
    )
subprocess.run(
    [str(quarto), "render", document],
    cwd=ROOT,
    env=environment,
    check=True,
)

