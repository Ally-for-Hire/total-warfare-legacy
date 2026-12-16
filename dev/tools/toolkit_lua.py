"""Turn dev/tools/vehicle_model/toolkit.json into lua/tw/sv_toolkit.lua.

    python dev/tools/toolkit_lua.py           write the Lua file
    python dev/tools/toolkit_lua.py --check   exit 1 when the file on disk differs from the output

Run from the repository root. The output is deterministic: the JSON's key order is kept, lines end in LF,
indentation is tabs, and every list entry sits on one line.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOURCE = os.path.join(ROOT, "dev", "tools", "vehicle_model", "toolkit.json")
TARGET = os.path.join(ROOT, "lua", "tw", "sv_toolkit.lua")
COMMAND = "python dev/tools/toolkit_lua.py"

KEYWORDS = {
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if", "in",
    "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while",
}
IDENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")

HEADER = """\
-- ACF-3 part tables as plain Lua data, for the vehicle generator.
--
-- GENERATED FILE: do not edit. Regenerate with `%(command)s` from the repository root
-- (`%(command)s --check` fails when this file is out of date). The data is the content of
-- dev/tools/vehicle_model/toolkit.json, which dev/tools/vehicle_model/acf_toolkit.py reads from the
-- ACF-3 part definitions (lua/acf/entities). Keys and nesting are the JSON's; a JSON null is left out.
--
-- TW.Toolkit has these members:
--   engines     array, sorted by peak_kw. One entry per ACF engine class.
--   gearboxes   array. One entry per ACF gearbox class.
--   guns        array. One entry per ACF weapon class that has a caliber range.
--   crew        array. One entry per ACF crew type that has a mass.
--   armor       array. One entry per ACF armour material.
--   fuel        array. One entry per ACF fuel type.
--   globals     table of ACF.* numeric constants (name -> value).
--   source      text describing where the data came from.
--   torque_mult number a designer multiplies an engine's peak_kw by to get in-game power.
--   crew_models array. One entry per ACF crew model class.
--   turret      table: drives, motors and gyros (arrays of ACF turret classes) and autoloader (one table).
--   containers  table: the size limits ACF puts on a container (fuel tank, supply crate).
--
-- Units of the fields that are easy to misread:
--   id           the class name after "ACF.Engines.", "ACF.Gearboxes.", "ACF.Guns.", "ACF.CrewTypes.",
--                "ACF.ArmorTypes." or "ACF.FuelTypes." (engine and gearbox ids may contain dots and dashes).
--   mass         kilograms (ACF CLASS.Mass). A gun's mass is its mass at its base caliber (cal.Base).
--   torque       newton metres at the engine's peak (ACF CLASS.Torque).
--   idle, redline  engine speed in rpm (ACF CLASS.RPM.Idle and .Limit).
--   peak_kw      kilowatts: the maximum over the engine's torque curve of torque * curve * rpm / 9548.8.
--   cost         points: 5 + peak_kw / ACF.EngineKwPerPoint.
--   eff          fuel efficiency of the engine type (ACF CLASS.Efficiency).
--   max_torque   a gearbox's torque rating (ACF CLASS.MaxTorque).
--   size_in      extents of the part's model bounding box in inches along the model's own x, y, z.
--   lo_in        the minimum corner of that box in inches, in the same model frame as size_in: the box spans
--                lo_in to lo_in + size_in, and the model's origin (the entity's position) is (0, 0, 0).
--   model        the part's model path (ACF CLASS.Model). Gearboxes and guns are scaled by ACF: their size_in, lo_in
--                and attachment positions are for the unscaled model (ACF multiplies an attachment's position by the
--                entity's Scale, and a gun's breech by caliber / breech.caliber). Engines are not scaled.
--   shaft        an engine's output: the "driveshaft" attachment ACF registers for its model, { pos = { x, y, z },
--                ang = { pitch, yaw, roll } }, pos in inches and ang in degrees, in the model frame. ACF builds the
--                link plane from pos only: its normal is +x, or +y for an engine flagged IsTrans.
--   trans        true on an engine whose ACF class sets IsTrans (a transaxial engine; the field is absent otherwise).
--                ACF then puts its output at the entity's origin, pointing along its local -y, whatever shaft says.
--   attach       a gearbox's registered attachments by ACF's names: input, driveshaftL, driveshaftR, each { pos, ang }
--                as for shaft. ACF links a gearbox through the position of input and of the two driveshafts.
--   breech       a gun's "Breech" entry of ACF BreechConfigs: pos = { x, y, z } is its LPos in inches in the model
--                frame at caliber = MeasuredCaliber (the unit of ACF's Caliber: 17.0 for the 170 mm Cannon).
--                Guns whose BreechConfigs has no entry named "Breech" have no breech field.
--   crew_models  id is the class name after "ACF.CrewModels." and is what an acf_crew's CrewModelID holds (ACF resolves
--                "ACF.CrewModels." .. CrewModelID; an unknown id becomes "Sitting"). scan and mouth are ACF's ScanOffsetL
--                and MouthOffsetL, { x, y, z } in the model frame (the unit of size_in); ergo is BaseErgoScores, keyed
--                by crew type as ACF keys it.
--   turret       Each drive, motor and gyro: id is the class name after "ACF.Turrets.Drive.", "ACF.Turrets.Motor." or
--                "ACF.Turrets.Gyro."; ID is ACF's CLASS.ID. Fields keep ACF's names and hold the inputs ACF stores; the
--                formulas that use them (ring height, mass limit, teeth count, motor torque) live in ACF.
--                  drives:  Mass base mass; Size = { Base, Min, Max, Ratio }: ring diameter limits (the RingSize user
--                           var) and the ring-height ratio; Teeth = { Min, Max }: teeth count at Size.Min and Size.Max;
--                           MassLimit = { Min, Max }: at Size.Min and Size.Max, the square root of the load limit.
--                  motors:  Mass, Speed, Efficiency and Accel (seconds to full speed) are base values; ScaleLimit =
--                           { Min, Max } is the CompSize range; Teeth = { Base, Min, Max } the Teeth user var; Torque =
--                           { Min, Max } the torque at ScaleLimit.Min and ScaleLimit.Max. size_in and lo_in are for
--                           CompSize 1.
--                  gyros:   Mass; IsDual.
--                autoloader: model; ref_size is ACF's RefSize (acf_autoloader/init.lua), the size ACF scales the model
--                           from. The caliber (mm) and length (cm) limits are the globals MinAutoloaderCaliber,
--                           MaxAutoloaderCaliber, MinAutoloaderLength and MaxAutoloaderLength.
--                A part whose model is not in ACF-3's folder (the single-axis gyro's) has no size_in or lo_in.
--   containers   ContainerMinSize and ContainerMaxSize: the shortest and longest side of a container, game units.
--   cal          a gun's caliber limits in millimetres: Base (the caliber mass and size are given for), Min, Max.
--   scale_factor, cost_scalar, round  a gun's ACF ScaleFactor, CostScalar and Round table (MaxLength,
--                CaseScale, PropLength).
--   Density      armour density in g/cm^3 (kg/L).
--   CostMul      armour points per square metre of plate per metre of thickness.
--   HealthMul, KineticMul, ChemicalMul, SpallMul  armour effectiveness multipliers against the matching damage.
--   fuel density kilograms per litre.

"""


def number(value):
    """A number printed so that it reads back equal."""
    if isinstance(value, bool):
        raise TypeError("bool is not a number")
    if isinstance(value, int):
        return str(value)
    if value != value or value in (float("inf"), float("-inf")):
        raise ValueError("non-finite number in toolkit.json")
    return repr(value)


def string(value):
    out = ['"']
    for ch in value:
        code = ord(ch)
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        elif code < 32 or code == 127:
            out.append("\\%03d" % code)
        else:
            out.append(ch)
    out.append('"')
    return "".join(out)


def key(name):
    if IDENT.match(name) and name not in KEYWORDS:
        return name
    return "[" + string(name) + "]"


def inline(value):
    """A value on one line."""
    if value is None:
        return "nil"
    if value is True:
        return "true"
    if value is False:
        return "false"
    if isinstance(value, (int, float)):
        return number(value)
    if isinstance(value, str):
        return string(value)
    if isinstance(value, list):
        if not value:
            return "{}"
        return "{ " + ", ".join(inline(v) for v in value) + " }"
    if isinstance(value, dict):
        parts = ["%s = %s" % (key(k), inline(v)) for k, v in value.items() if v is not None]
        if not parts:
            return "{}"
        return "{ " + ", ".join(parts) + " }"
    raise TypeError("unsupported JSON value: %r" % (value,))


def block(value, depth):
    """A table with one member per line down to the lists of entries; each entry is inline."""
    pad = "\t" * (depth + 1)
    close = "\t" * depth
    if isinstance(value, list):
        if not value:
            return "{}"
        return "{\n" + "".join(pad + inline(v) + ",\n" for v in value) + close + "}"
    if isinstance(value, dict):
        lines = []
        for k, v in value.items():
            if v is None:
                continue
            if depth < 2 and isinstance(v, (list, dict)):
                lines.append("%s%s = %s,\n" % (pad, key(k), block(v, depth + 1)))
            else:
                lines.append("%s%s = %s,\n" % (pad, key(k), inline(v)))
        if not lines:
            return "{}"
        return "{\n" + "".join(lines) + close + "}"
    return inline(value)


def generate():
    with open(SOURCE, "r", encoding="utf-8") as handle:
        data = json.load(handle)
    return HEADER % {"command": COMMAND} + "TW = TW or {}\n\nTW.Toolkit = " + block(data, 0) + "\n"


def main(argv):
    check = "--check" in argv
    unknown = [a for a in argv if a != "--check"]
    if unknown:
        sys.stderr.write("usage: %s [--check]\n" % COMMAND)
        return 2
    text = generate()
    if check:
        try:
            with open(TARGET, "rb") as handle:
                current = handle.read()
        except FileNotFoundError:
            current = None
        if current != text.encode("utf-8"):
            sys.stderr.write("lua/tw/sv_toolkit.lua is out of date: run `%s`\n" % COMMAND)
            return 1
        return 0
    with open(TARGET, "wb") as handle:
        handle.write(text.encode("utf-8"))
    print("wrote %s (%d bytes)" % (os.path.relpath(TARGET, ROOT), len(text.encode("utf-8"))))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
