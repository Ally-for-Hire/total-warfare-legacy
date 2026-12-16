"""Add placement and link data for the catalogue's parts to toolkit.json, read from the installed ACF-3.

    python dev/tools/vehicle_model/acf_mounts.py        merge the fields into toolkit.json in place
    python dev/tools/vehicle_model/acf_mounts.py --check  exit 1 when toolkit.json would change

ACF-3 is read from the folder next to this addon (../ACF-3). The script is idempotent: it sets the same keys every run
and keeps every other key of toolkit.json as it is. Added fields (all lengths in inches, in the part's own model frame):

    engines     model, lo_in (minimum corner of the model's bounding box), shaft = {pos, ang}  (the "driveshaft" attachment),
                trans = true when the class sets IsTrans (a transaxial engine: its output is at its origin, along its local -y)
    gearboxes   model, lo_in, attach = {input, driveshaftL, driveshaftR}, each {pos, ang}
    guns        model, breech = {pos, caliber}  (the "Breech" entry of BreechConfigs; guns without one get no field)

and these top-level sections, each part with size_in / lo_in from its model's bounding box where the model file exists:

    crew_models   id (the class name after "ACF.CrewModels.", which acf_crew's CrewModelID user var holds), name, model,
                  scan (ScanOffsetL), mouth (MouthOffsetL), ergo (BaseErgoScores)
    turret        drives (Horizontal, Vertical), motors (Electric, Hydraulic), gyros (Single, Dual) and the autoloader's
                  model and RefSize; stored inputs only, the formulas that use them stay in ACF
    containers    ContainerMinSize and ContainerMaxSize

Attachments are those ACF registers with ACF.SetCustomAttachment(s) for the part's model. ACF's EntMeta:GetAttachment
answers from that registry whenever a model has any entry in it, and only falls back to the model's own attachments when
it has none. A catalogue model without the needed registered attachment is an error here: nothing is guessed.

After running this, regenerate the Lua file: python dev/tools/toolkit_lua.py
"""
import glob
import json
import os
import re
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
TOOLKIT = os.path.join(ROOT, "dev", "tools", "vehicle_model", "toolkit.json")
ACF_ROOT = os.path.normpath(os.path.join(ROOT, "..", "ACF-3"))
ACF_LUA = os.path.join(ACF_ROOT, "lua")
KINDS = {"engines": "ACF.Engines.", "gearboxes": "ACF.Gearboxes.", "guns": "ACF.Guns."}
BLOCK_DIRS = ("engines", "gearboxes", "guns", "crew_models", "turrets", "components")
GEARBOX_ATTACHMENTS = ("input", "driveshaftL", "driveshaftR")


def fail(message):
    sys.stderr.write("acf_mounts: %s\n" % message)
    sys.exit(2)


def read(path):
    with open(path, encoding="latin-1") as handle:
        return handle.read()


def strip_comments(text):
    return re.sub(r"--[^\n]*", "", text)


def number(text):
    """A Lua number expression made of digits, signs and operators."""
    text = text.strip()
    if not re.fullmatch(r"[-+*/().0-9eE\s]+", text):
        fail("cannot read the number expression %r" % text)
    return eval(text, {"__builtins__": {}}, {})


def triple(args):
    parts = [p for p in args.split(",") if p.strip()]
    values = [number(p) for p in parts] + [0] * (3 - len(parts))
    return values[:3]


def vector(text):
    match = re.search(r"Vector\(([^)]*)\)", text)
    return triple(match.group(1)) if match else [0, 0, 0]


def angle(text):
    match = re.search(r"Angle\(([^)]*)\)", text)
    return triple(match.group(1)) if match else [0, 0, 0]


def class_blocks():
    """Text of every ACF.Engines / ACF.Gearboxes / ACF.Guns class definition, by class name."""
    blocks = {}
    for kind in BLOCK_DIRS:
        for path in sorted(glob.glob(os.path.join(ACF_LUA, "acf", "entities", kind, "*.lua"))):
            parts = re.split(r'DefineClass\(\s*"(ACF\.[^"]+)"', strip_comments(read(path)))
            for index in range(1, len(parts), 2):
                blocks[parts[index]] = parts[index + 1]
    return blocks


def balanced(text, start):
    """The text of the {...} table whose opening brace is at text[start]."""
    depth = 0
    for index in range(start, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    fail("unbalanced braces in an attachment table")


def attachment_registry():
    """model -> list of {name, pos, ang}, as ACF.SetCustomAttachment(s) / AddCustomAttachment(s) leave it (files in name order)."""
    registry = {}
    single = re.compile(r'ACF\.(Set|Add)CustomAttachment\(\s*"([^"]+)"\s*,\s*"([^"]+)"\s*(?:,\s*(Vector\([^)]*\)))?\s*(?:,\s*(Angle\([^)]*\)))?')
    many = re.compile(r'ACF\.(Set|Add)CustomAttachments\(\s*"([^"]+)"\s*,\s*\{')
    paths = sorted(glob.glob(os.path.join(ACF_LUA, "**", "*.lua"), recursive=True))
    for path in paths:
        text = strip_comments(read(path))
        calls = []
        for match in single.finditer(text):
            entry = {"name": match.group(3), "pos": vector(match.group(4) or ""), "ang": angle(match.group(5) or "")}
            calls.append((match.start(), match.group(1), match.group(2), [entry]))
        for match in many.finditer(text):
            table = balanced(text, match.end() - 1)
            entries = []
            for item in re.finditer(r"\{[^{}]*\}", table[1:-1]):
                body = item.group(0)
                name = re.search(r'Name\s*=\s*"([^"]+)"', body)
                if not name:
                    continue
                pos = re.search(r"Pos\s*=\s*(Vector\([^)]*\))", body)
                ang = re.search(r"Ang\s*=\s*(Angle\([^)]*\))", body)
                entries.append({"name": name.group(1), "pos": vector(pos.group(1) if pos else ""), "ang": angle(ang.group(1) if ang else "")})
            calls.append((match.start(), match.group(1), match.group(2), entries))
        for _, mode, model, entries in sorted(calls, key=lambda call: call[0]):
            if mode == "Set":
                registry[model] = []
            registry.setdefault(model, []).extend(entries)
    return registry


def model_bounds(model, optional=False):
    """Minimum corner of the model's bounding box, inches, rounded to 2 places (the view box, else the hull box)."""
    path = os.path.join(ACF_ROOT, model)
    if not os.path.exists(path):
        if optional:
            return None
        fail("model file missing: %s" % path)
    with open(path, "rb") as handle:
        head = handle.read(160)
    hull_min, hull_max = struct.unpack_from("<3f", head, 104), struct.unpack_from("<3f", head, 116)
    view_min, view_max = struct.unpack_from("<3f", head, 128), struct.unpack_from("<3f", head, 140)
    low = view_min if any(view_max) else hull_min
    high = view_max if any(view_max) else hull_max
    return [round(high[axis] - low[axis], 2) for axis in range(3)], [round(low[axis], 2) for axis in range(3)]


def model_of(blocks, class_name):
    block = blocks.get(class_name)
    if block is None:
        fail("no class %s in the installed ACF-3" % class_name)
    match = re.search(r'CLASS\.Model\s*=\s*"([^"]+)"', block)
    if not match:
        fail("class %s sets no Model of its own" % class_name)
    return match.group(1)


def attachment(registry, model, name, who):
    for entry in registry.get(model, []):
        if entry["name"] == name:
            return {"pos": entry["pos"], "ang": entry["ang"]}
    fail("%s: model %s has no registered attachment %r (ACF would fall back to the model's own; not read here)" % (who, model, name))


def breech(blocks, class_name):
    block = blocks[class_name]
    caliber = re.search(r"MeasuredCaliber\s*=\s*([-\d.]+)", block)
    location = re.search(r'Name\s*=\s*"Breech"\s*,\s*LPos\s*=\s*(Vector\([^)]*\))', block)
    if not (caliber and location):
        return None
    return {"pos": vector(location.group(1)), "caliber": number(caliber.group(1))}


def table_numbers(block, field):
    """The numeric members of CLASS.<field> = { ... } as an ordered dict, or None when the class sets no such table."""
    match = re.search(r"CLASS\.%s\s*=\s*\{([^{}]*)\}" % field, block)
    if not match:
        return None
    return {key: number(value) for key, value in re.findall(r"(\w+)\s*=\s*([-+\d.eE*/() ]+?)\s*(?:,|$|\n)", match.group(1))}


def scalar(block, field):
    match = re.search(r"CLASS\.%s\s*=\s*([-+\d.]+)" % field, block)
    if not match:
        fail("class sets no number %s" % field)
    return number(match.group(1))


def text_field(block, field):
    match = re.search(r'CLASS\.%s\s*=\s*"([^"]*)"' % field, block)
    if not match:
        fail("class sets no string %s" % field)
    return match.group(1)


def with_box(entry, model):
    """Add size_in / lo_in when the model file is in ACF-3's folder; a model from the base game is left without."""
    bounds = model_bounds(model, optional=True)
    if bounds is None:
        entry.pop("size_in", None)
        entry.pop("lo_in", None)
        print("no model file in ACF-3 for %s: no size_in / lo_in" % model)
    else:
        entry["size_in"], entry["lo_in"] = bounds
    return entry


def crew_models(blocks):
    out = []
    for name, block in blocks.items():
        if not name.startswith("ACF.CrewModels.") or name == "ACF.CrewModels.BaseCrewModel":
            continue
        model = text_field(block, "Model")
        ergo = table_numbers(block, "BaseErgoScores")
        entry = {"id": name[len("ACF.CrewModels."):], "name": text_field(block, "Name"), "model": model}
        with_box(entry, model)
        entry["scan"] = vector(re.search(r"CLASS\.ScanOffsetL\s*=\s*(Vector\([^)]*\))", block).group(1))
        entry["mouth"] = vector(re.search(r"CLASS\.MouthOffsetL\s*=\s*(Vector\([^)]*\))", block).group(1))
        entry["ergo"] = ergo
        out.append(entry)
    return out


def turret_part(blocks, prefix, ident, fields):
    name = prefix + ident
    block = blocks.get(name)
    if block is None:
        fail("no class %s in the installed ACF-3" % name)
    model = text_field(block, "Model")
    entry = {"id": ident, "ID": text_field(block, "ID"), "name": text_field(block, "Name"), "model": model}
    with_box(entry, model)
    for kind, field in fields:
        if kind == "num":
            entry[field] = scalar(block, field)
        elif kind == "table":
            value = table_numbers(block, field)
            if value is None:
                fail("%s sets no table %s" % (name, field))
            entry[field] = value
        elif kind == "bool":
            entry[field] = re.search(r"CLASS\.%s\s*=\s*(true|false)" % field, block).group(1) == "true"
    return entry


def turret(blocks):
    drive_fields = [("num", "Mass"), ("table", "Size"), ("table", "Teeth"), ("table", "MassLimit")]
    motor_fields = [("num", "Mass"), ("num", "Speed"), ("num", "Efficiency"), ("num", "Accel"), ("table", "ScaleLimit"),
                    ("table", "Teeth"), ("table", "Torque")]
    autoloader = blocks.get("ACF.Components.Autoloader")
    if autoloader is None:
        fail("no ACF.Components.Autoloader class")
    ref = re.search(r"local RefSize\s*=\s*(Vector\([^)]*\))", strip_comments(read(os.path.join(ACF_LUA, "entities", "acf_autoloader", "init.lua"))))
    if not ref:
        fail("no RefSize in entities/acf_autoloader/init.lua")
    loader = {"model": text_field(autoloader, "Model"), "ref_size": vector(ref.group(1))}
    with_box(loader, loader["model"])
    return {
        "drives": [turret_part(blocks, "ACF.Turrets.Drive.", name, drive_fields) for name in ("Horizontal", "Vertical")],
        "motors": [turret_part(blocks, "ACF.Turrets.Motor.", name, motor_fields) for name in ("Electric", "Hydraulic")],
        "gyros": [turret_part(blocks, "ACF.Turrets.Gyro.", name, [("num", "Mass"), ("bool", "IsDual")]) for name in ("Single", "Dual")],
        "autoloader": loader,
    }


def containers():
    text = strip_comments(read(os.path.join(ACF_LUA, "acf", "core", "globals.lua")))
    out = {}
    for key in ("ContainerMinSize", "ContainerMaxSize"):
        match = re.search(r"ACF\.%s\s*=\s*([-\d.]+)" % key, text)
        if not match:
            fail("no ACF.%s in core/globals.lua" % key)
        out[key] = number(match.group(1))
    return out


def merge(kit):
    blocks = class_blocks()
    registry = attachment_registry()
    for entry in kit["engines"]:
        name = KINDS["engines"] + entry["id"]
        model = model_of(blocks, name)
        entry["model"] = model
        entry["lo_in"] = model_bounds(model)[1]
        entry["shaft"] = attachment(registry, model, "driveshaft", name)
        if re.search(r"CLASS\.IsTrans\s*=\s*true", blocks[name]):
            entry["trans"] = True
        else:
            entry.pop("trans", None)
    for entry in kit["gearboxes"]:
        name = KINDS["gearboxes"] + entry["id"]
        model = model_of(blocks, name)
        entry["model"] = model
        entry["lo_in"] = model_bounds(model)[1]
        entry["attach"] = {key: attachment(registry, model, key, name) for key in GEARBOX_ATTACHMENTS}
    for entry in kit["guns"]:
        name = KINDS["guns"] + entry["id"]
        entry["model"] = model_of(blocks, name)
        found = breech(blocks, name)
        if found:
            entry["breech"] = found
        else:
            entry.pop("breech", None)
    kit["crew_models"] = crew_models(blocks)
    kit["turret"] = turret(blocks)
    kit["containers"] = containers()
    return kit


def main(argv):
    if not os.path.isdir(ACF_LUA):
        fail("ACF-3 not found at %s" % ACF_LUA)
    with open(TOOLKIT, "rb") as handle:
        original = handle.read()
    kit = merge(json.loads(original))
    text = json.dumps(kit, separators=(",", ":")).encode("utf-8")
    if "--check" in argv:
        if text != original:
            sys.stderr.write("toolkit.json is out of date: run python dev/tools/vehicle_model/acf_mounts.py\n")
            return 1
        return 0
    if text == original:
        print("toolkit.json already up to date")
    else:
        with open(TOOLKIT, "wb") as handle:
            handle.write(text)
        print("updated toolkit.json (%d bytes)" % len(text))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
