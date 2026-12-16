# vehgrow: shapes grown from contents

Replaces the shape code of `dev/tools/vehsolve` (briefs, geometry, parts, floating check and drawing are still used).
Owner, 2026-12-08: "very obviously being hard-coded. rewrite the generator every time". So when the look is wrong,
change what the shape is derived from (contents, threats, factory, a physical limit); never type an angle or a taper.

1. `inside.lua` places people, gun travel, engine, ammunition and fuel at real sizes.
2. `skin.lua` grows a convex shell: each face is the one that saves most armour weight while holding everything.
3. `design.lua` tries engine place and type, driver recline, turret crew and loader, and keeps the best for that country.
4. `dress.lua` puts running gear, add-on blocks, reactive tiles and fittings where the thing they serve is.

    luajit dev/tools/vehgrow/run.lua out.json
    python dev/tools/vehsolve/draw.py out.json out.png board

Not covered yet: the truck, internal clash checks, turret sweep over the engine deck, headless tests.
