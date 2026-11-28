#!/usr/bin/env python3
"""Smoke-test the share payload without loading personal SavedVariables."""
from pathlib import Path
import os
import subprocess
import sys

project = Path(__file__).resolve().parents[1]
env = dict(os.environ, POLESTAR_SHARE_ROOT=str(project))
lua = env.get("LUA", "lua5.1")
results = []
failed = False
for scenario in ("fresh", "missing-core", "missing-codex"):
    run = subprocess.run(
        [lua, str(project / "tests/portable-smoke.lua"), scenario],
        cwd=project, env=env, text=True, capture_output=True,
    )
    results.append(f"Scenario: {scenario}\nExit: {run.returncode}\n{run.stdout}{run.stderr}")
    failed = failed or run.returncode != 0
output = "\n".join(results)
for value, label in (
    (str(project), "[share]"),
    (env.get("POLESTAR_STOCK_DIR"), "[stock Polestar]"),
    (env.get("POLESTAR_CODEX_DIR"), "[stock Codex]"),
    (env.get("POLESTAR_STUB_DIR"), "[test fixtures]"),
):
    if value:
        output = output.replace(value, label)
(project / "tests/portable-results.txt").write_text(output)
print(output, end="")
sys.exit(1 if failed else 0)
