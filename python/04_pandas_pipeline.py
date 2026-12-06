"""Compatibility command: run the course-style pipeline \
and its separate checks."""

from pathlib import Path
import runpy

folder = Path(__file__).resolve().parent
runpy.run_path(str(folder / "pipeline.py"), run_name="__main__")
runpy.run_path(str(folder / "validate.py"), run_name="__main__")
