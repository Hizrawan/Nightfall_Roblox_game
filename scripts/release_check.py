#!/usr/bin/env python3
"""Pre-release static checks (M19). Run from the project root: python3 scripts/release_check.py
Needs only Python 3. Exit code 1 if any check fails."""
import re, sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
src = root / "src"
errors, warnings = [], []

files = [p for p in src.rglob("*.luau")]

# 1. strict header
for p in files:
    first = p.read_text(encoding="utf-8").splitlines()[:1]
    if first != ["--!strict"]:
        errors.append(f"{p.relative_to(root)}: first line must be --!strict")

# 2. every service module is registered in SERVICE_ORDER
main = (src / "server/Bootstrap/Main.server.luau").read_text(encoding="utf-8")
order = set(re.findall(r'^\t"(\w+Service)"', main, re.M))
for p in (src / "server/Services").glob("*.luau"):
    if p.stem not in order:
        errors.append(f"{p.stem}: not listed in SERVICE_ORDER (Main.server.luau)")
for name in order:
    if not (src / "server/Services" / f"{name}.luau").exists():
        errors.append(f"SERVICE_ORDER lists {name} but the module does not exist")

# 3. remotes used by code exist in Remotes.luau
remotes_src = (src / "shared/Remotes.luau").read_text(encoding="utf-8")
used = set()
for p in files:
    used |= set(re.findall(r'Remotes\.get\("(\w+)"\)', p.read_text(encoding="utf-8")))
for name in sorted(used):
    if not re.search(rf'\b{name}\b', remotes_src):
        errors.append(f"remote {name} is used but not declared in Remotes.luau")

# 4. Dev flags may only be read next to an IsStudio() check (same file)
for p in files:
    if p.name in ("GameConfig.luau",):
        continue
    text = p.read_text(encoding="utf-8")
    if "GameConfig.Dev" in text and "IsStudio" not in text:
        errors.append(f"{p.relative_to(root)}: reads GameConfig.Dev without an IsStudio() check")

# 5. debug leftovers
for p in files:
    text = p.read_text(encoding="utf-8")
    if re.search(r"\bDebugSpawn\b", text) and "IsStudio" not in text:
        errors.append(f"{p.relative_to(root)}: DebugSpawn without IsStudio guard")
    for i, line in enumerate(text.splitlines(), 1):
        if re.search(r"\b(TODO|FIXME|XXX)\b", line):
            warnings.append(f"{p.relative_to(root)}:{i}: {line.strip()[:70]}")

# 6. release metadata present
cfg = (src / "shared/GameConfig.luau").read_text(encoding="utf-8")
if "Release = {" not in cfg:
    errors.append("GameConfig.Release missing")

# 7. DataStore names are versioned and unique (a rename silently starts every player from zero)
names = re.findall(r'DataStoreName = "([^"]+)"', cfg)
for n in names:
    if not re.search(r"_v\d+$", n):
        errors.append(f"DataStoreName {n!r} must end with _v<number>")
if len(names) != len(set(names)):
    errors.append("two services share one DataStoreName")

# 7b. L6 leaderboard stores: versioned and unique too (board stores + the entries store)
lb = (src / "shared/LeaderboardConfig.luau").read_text(encoding="utf-8")
board_stores = re.findall(r'StoreName = "([^"]+)"', lb)
board_stores += re.findall(r'EntriesStoreName = "([^"]+)"', cfg)
for n in board_stores:
    if not re.search(r"_v\d+$", n):
        errors.append(f"leaderboard store {n!r} must end with _v<number>")
if len(board_stores) != len(set(board_stores)):
    errors.append("two leaderboard stores share one name")

# 8. L8 shop: a Robux offer without a Developer Product id can not be sold (warning until the products exist)
shop = (src / "shared/ShopConfig.luau").read_text(encoding="utf-8")
for m in re.finditer(r'ItemId = "(\w+)", Currency = "Robux"[^}]*?ProductId = (\d+)', shop):
    if m.group(2) == "0":
        warnings.append(f"ShopConfig: Robux offer {m.group(1)} has ProductId 0 (create the Developer Product in Creator Hub)")

# 9. L10 moderation: the admin list must stay server-only (GameConfig and src/shared are replicated to every client)
if (src / "shared" / "AdminList.luau").exists():
    errors.append("AdminList must live in src/server/Systems, never in src/shared (it would be sent to every client)")
admin = (src / "server/Systems/AdminList.luau").read_text(encoding="utf-8")
ids = re.search(r"UserIds = \{([^}]*)\}", admin)
if ids is None or not re.search(r"\d", ids.group(1)):
    warnings.append("AdminList: no admin UserId configured (nobody can use the admin panel in a live server)")
for p in files:
    if "shared" in p.parts and "AdminList" in p.read_text(encoding="utf-8").replace("AdminList.luau", ""):
        if p.name != "ModerationConfig.luau" and p.name != "GameConfig.luau" and p.name != "ModerationMath.luau":
            errors.append(f"{p.relative_to(root)}: shared code must not reference AdminList")

# 10. Boss test nights must be empty in a release
boss_test = re.search(r"TestNights = \{([^}]*)\}", (src / "shared/GameConfig.luau").read_text(encoding="utf-8"))
if boss_test and boss_test.group(1).strip():
    warnings.append(f"GameConfig.Monsters.Boss.TestNights is set ({boss_test.group(1).strip()}): empty it for release")

for w in warnings:
    print("WARN ", w)
for e in errors:
    print("ERROR", e)
print(f"{len(files)} files checked, {len(errors)} errors, {len(warnings)} warnings")
sys.exit(1 if errors else 0)
