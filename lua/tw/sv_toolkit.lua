-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- ACF-3 part tables as plain Lua data, for the vehicle generator.
--
-- GENERATED FILE: do not edit. Regenerate with `python dev/tools/toolkit_lua.py` from the repository root
-- (`python dev/tools/toolkit_lua.py --check` fails when this file is out of date). The data is the content of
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

TW = TW or {}

TW.Toolkit = {
	engines = {
		{ id = "Electric-Tiny-NoBatt", name = "Tiny Electric Standalone Motor", type = "Electric", fuel = { "Electric" }, mass = 80, torque = 31, peak_kw = 8.1, cost = 5.3, size_in = { 18.91, 14.91, 13.19 }, eff = 0.85, idle = 0, redline = 10000, model = "models/engines/emotor-standalone-tiny.mdl", lo_in = { -9.9, -7.46, -5.8 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, -90, 90 } } },
		{ id = "0.25-I1", name = "250cc Single Cylinder", type = "GenericPetrol", fuel = { "Petrol" }, mass = 30, torque = 17, peak_kw = 10.0, cost = 5.4, size_in = { 19.97, 11.18, 19.19 }, eff = 0.304, idle = 1200, redline = 7500, model = "models/engines/1cylsml.mdl", lo_in = { -4.37, -5.57, -4.26 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, -90, 90 } } },
		{ id = "0.8L-I2", name = "0.8L I2 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 75, torque = 99, peak_kw = 19.2, cost = 5.8, size_in = { 17.75, 11.09, 19.9 }, eff = 0.243, idle = 500, redline = 2950, model = "models/engines/inline2s.mdl", lo_in = { -11.46, -5.57, 0.0 }, shaft = { pos = { -6, 0, 4 }, ang = { 0, 180, 90 } } },
		{ id = "0.5-I1", name = "500cc Single Cylinder", type = "GenericPetrol", fuel = { "Petrol" }, mass = 35, torque = 35, peak_kw = 21.7, cost = 5.9, size_in = { 27.65, 15.48, 26.47 }, eff = 0.304, idle = 900, redline = 8000, model = "models/engines/1cylmed.mdl", lo_in = { -6.05, -7.72, -5.8 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, -90, 90 } } },
		{ id = "0.6-V2", name = "600cc V-Twin", type = "GenericPetrol", fuel = { "Petrol" }, mass = 50, torque = 45, peak_kw = 24.5, cost = 6.0, size_in = { 12.75, 22.5, 20.1 }, eff = 0.304, idle = 900, redline = 7000, model = "models/engines/v-twins2.mdl", lo_in = { -1.5, -11.25, -5.25 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "1.1-I3", name = "1.1L I3 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 100, torque = 147, peak_kw = 29.2, cost = 6.1, size_in = { 19.4, 11.29, 20.03 }, eff = 0.243, idle = 550, redline = 3000, model = "models/engines/inline3s.mdl", lo_in = { -9.38, -5.45, 0.0 }, shaft = { pos = { -6, 0, 4.4 }, ang = { 0, 180, 90 } } },
		{ id = "1.4-B4", name = "1.4L Flat 4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 95, torque = 102, peak_kw = 35.8, cost = 6.4, size_in = { 20.77, 24.96, 13.66 }, eff = 0.304, idle = 600, redline = 4500, model = "models/engines/b4small.mdl", lo_in = { -0.64, -12.43, -5.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "1.2-V2", name = "1200cc V-Twin", type = "GenericPetrol", fuel = { "Petrol" }, mass = 80, torque = 81, peak_kw = 39.3, cost = 6.5, size_in = { 17.0, 30.0, 26.8 }, eff = 0.304, idle = 725, redline = 6250, model = "models/engines/v-twinm2.mdl", lo_in = { -2.0, -15.0, -7.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "1.2-I3", name = "1.2L I3 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 65, torque = 88, peak_kw = 41.7, cost = 6.6, size_in = { 19.4, 11.29, 20.03 }, eff = 0.304, idle = 1100, redline = 6000, model = "models/engines/inline3s.mdl", lo_in = { -9.38, -5.45, 0.0 }, shaft = { pos = { -6, 0, 4.4 }, ang = { 0, 180, 90 } } },
		{ id = "1.3-I1", name = "1300cc Single Cylinder", type = "GenericPetrol", fuel = { "Petrol" }, mass = 80, torque = 86, peak_kw = 44.4, cost = 6.7, size_in = { 35.33, 19.78, 33.75 }, eff = 0.304, idle = 600, redline = 6700, model = "models/engines/1cylbig.mdl", lo_in = { -7.72, -9.86, -7.34 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, -90, 90 } } },
		{ id = "1.9L-V4", name = "1.9L V4 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 160, torque = 170, peak_kw = 44.7, cost = 6.8, size_in = { 21.41, 24.06, 32.71 }, eff = 0.243, idle = 650, redline = 4000, model = "models/engines/v4s.mdl", lo_in = { -6.4, -12.03, -6.18 }, shaft = { pos = { -4.79, 0, 3.88 }, ang = { 0, 90, 90 } } },
		{ id = "2.4-B4", name = "2.4L Flat 4 Multifuel", type = "GenericDiesel", fuel = { "Diesel", "Petrol" }, mass = 190, torque = 261, peak_kw = 48.5, cost = 6.9, size_in = { 20.77, 24.96, 13.66 }, eff = 0.243, idle = 550, redline = 2800, model = "models/engines/b4small.mdl", lo_in = { -0.64, -12.43, -5.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "1.6-I4", name = "1.6L I4 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 135, torque = 149, peak_kw = 48.6, cost = 6.9, size_in = { 26.06, 11.06, 19.64 }, eff = 0.243, idle = 650, redline = 5000, model = "models/engines/inline4s.mdl", lo_in = { -13.99, -5.55, 0.0 }, shaft = { pos = { -6, 0, 4 }, ang = { 0, 180, 90 } } },
		{ id = "2.9-I5", name = "2.9L I5 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 185, torque = 189, peak_kw = 51.6, cost = 7.0, size_in = { 28.36, 11.28, 20.0 }, eff = 0.243, idle = 500, redline = 4200, model = "models/engines/inline5s.mdl", lo_in = { -14.9, -5.63, 0.0 }, shaft = { pos = { -10, 0, 4.4 }, ang = { 0, 180, 90 } } },
		{ id = "0.9L-I2", name = "0.9L I2 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 95, torque = 113, peak_kw = 52.7, cost = 7.1, size_in = { 17.75, 11.09, 19.9 }, eff = 0.304, idle = 750, redline = 6000, model = "models/engines/inline2s.mdl", lo_in = { -11.46, -5.57, 0.0 }, shaft = { pos = { -6, 0, 4 }, ang = { 0, 180, 90 } } },
		{ id = "900cc-R", name = "0.9L Rotary", type = "Wankel", fuel = { "Petrol" }, mass = 80, torque = 74, peak_kw = 54.5, cost = 7.1, size_in = { 14.69, 13.83, 14.73 }, eff = 0.335, idle = 950, redline = 9200, model = "models/engines/wankel_2_small.mdl", lo_in = { -1.94, -6.45, -7.22 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "1.5-I4", name = "1.5L I4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 80, torque = 91, peak_kw = 56.4, cost = 7.2, size_in = { 26.06, 11.06, 19.64 }, eff = 0.304, idle = 900, redline = 8000, model = "models/engines/inline4s.mdl", lo_in = { -13.99, -5.55, 0.0 }, shaft = { pos = { -6, 0, 4 }, ang = { 0, 180, 90 } } },
		{ id = "1.0L-I4", name = "1.0L I4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 120, torque = 68, peak_kw = 63.1, cost = 7.5, size_in = { 26.06, 11.06, 19.64 }, eff = 0.304, idle = 1200, redline = 12000, model = "models/engines/inline4s.mdl", lo_in = { -13.99, -5.55, 0.0 }, shaft = { pos = { -6, 0, 4 }, ang = { 0, 180, 90 } } },
		{ id = "3.0-I6", name = "3.0L I6 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 210, torque = 213, peak_kw = 68.1, cost = 7.7, size_in = { 32.23, 11.06, 19.87 }, eff = 0.243, idle = 650, redline = 4900, model = "models/engines/inline6s.mdl", lo_in = { -15.81, -5.54, 0.0 }, shaft = { pos = { -12, 0, 4.4 }, ang = { 0, 180, 90 } } },
		{ id = "2.3-I5", name = "2.3L I5 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 145, torque = 128, peak_kw = 69.7, cost = 7.7, size_in = { 28.36, 11.28, 20.0 }, eff = 0.304, idle = 900, redline = 7000, model = "models/engines/inline5s.mdl", lo_in = { -14.9, -5.63, 0.0 }, shaft = { pos = { -10, 0, 4.4 }, ang = { 0, 180, 90 } } },
		{ id = "2.1-B4", name = "2.1L Flat 4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 180, torque = 188, peak_kw = 73.4, cost = 7.9, size_in = { 20.77, 24.96, 13.66 }, eff = 0.304, idle = 700, redline = 5000, model = "models/engines/b4small.mdl", lo_in = { -0.64, -12.43, -5.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "1.8L-V4", name = "1.8L V4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 135, torque = 127, peak_kw = 74.0, cost = 7.9, size_in = { 21.41, 24.06, 32.71 }, eff = 0.304, idle = 900, redline = 7500, model = "models/engines/v4s.mdl", lo_in = { -6.4, -12.03, -6.18 }, shaft = { pos = { -4.79, 0, 3.88 }, ang = { 0, 90, 90 } } },
		{ id = "2.4-V2", name = "2400cc V-Twin", type = "GenericPetrol", fuel = { "Petrol" }, mass = 145, torque = 164, peak_kw = 77.0, cost = 8.0, size_in = { 21.25, 37.5, 33.51 }, eff = 0.304, idle = 900, redline = 6000, model = "models/engines/v-twinl2.mdl", lo_in = { -2.5, -18.75, -8.75 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "2.8-B6", name = "2.8L Flat 6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 145, torque = 139, peak_kw = 77.9, cost = 8.1, size_in = { 23.48, 24.96, 13.66 }, eff = 0.304, idle = 750, redline = 7250, model = "models/engines/b6small.mdl", lo_in = { -0.93, -12.43, -5.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "2.8-I3", name = "2.8L I3 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 265, torque = 316, peak_kw = 78.9, cost = 8.1, size_in = { 29.09, 16.93, 30.04 }, eff = 0.243, idle = 600, redline = 3800, model = "models/engines/inline3m.mdl", lo_in = { -14.08, -8.18, 0.0 }, shaft = { pos = { -9, 0, 6.6 }, ang = { 0, 180, 90 } } },
		{ id = "2.2-I6", name = "2.2L I6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 170, torque = 141, peak_kw = 81.9, cost = 8.2, size_in = { 32.23, 11.06, 19.87 }, eff = 0.304, idle = 800, redline = 7500, model = "models/engines/inline6s.mdl", lo_in = { -15.81, -5.54, 0.0 }, shaft = { pos = { -12, 0, 4.4 }, ang = { 0, 180, 90 } } },
		{ id = "Electric-Small-NoBatt", name = "Small Electric Standalone Motor", type = "Electric", fuel = { "Electric" }, mass = 180, torque = 321, peak_kw = 84.0, cost = 8.3, size_in = { 26.41, 22.37, 19.36 }, eff = 0.85, idle = 0, redline = 10000, model = "models/engines/emotor-standalone-sml.mdl", lo_in = { -3.82, -11.19, -8.28 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, -90, 90 } } },
		{ id = "1.3L-R", name = "1.3L Rotary", type = "Wankel", fuel = { "Petrol" }, mass = 195, torque = 131, peak_kw = 94.5, cost = 8.7, size_in = { 18.94, 17.82, 19.0 }, eff = 0.335, idle = 950, redline = 9000, model = "models/engines/wankel_2_med.mdl", lo_in = { -2.45, -8.31, -9.32 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "3.8-R7", name = "3.8L R7 Petrol", type = "Radial", fuel = { "Petrol" }, mass = 275, torque = 340, peak_kw = 106.9, cost = 9.2, size_in = { 10.92, 28.7, 28.32 }, eff = 0.4, idle = 700, redline = 4800, model = "models/engines/radial7s.mdl", lo_in = { -6.0, -14.32, -14.71 }, shaft = { pos = { -6, 0, 0 }, ang = { 0, 180, 90 } } },
		{ id = "3.6-V6", name = "3.6L V6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 255, torque = 275, peak_kw = 107.3, cost = 9.2, size_in = { 23.89, 24.04, 31.24 }, eff = 0.304, idle = 700, redline = 5000, model = "models/engines/v6small.mdl", lo_in = { -0.84, -12.02, -10.05 }, shaft = { pos = { 1.06, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "4.5-V8", name = "4.5L V8 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 395, torque = 406, peak_kw = 107.9, cost = 9.2, size_in = { 29.16, 24.06, 32.71 }, eff = 0.243, idle = 800, redline = 4000, model = "models/engines/v8s.mdl", lo_in = { -15.22, -12.03, -6.18 }, shaft = { pos = { -13.62, 0, 3.94 }, ang = { 0, 90, 90 } } },
		{ id = "3.4-I3", name = "3.4L I3 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 230, torque = 209, peak_kw = 110.7, cost = 9.3, size_in = { 29.09, 16.93, 30.04 }, eff = 0.304, idle = 900, redline = 6800, model = "models/engines/inline3m.mdl", lo_in = { -14.08, -8.18, 0.0 }, shaft = { pos = { -9, 0, 6.6 }, ang = { 0, 180, 90 } } },
		{ id = "Electric-Small", name = "Small Electric Motor", type = "Electric", fuel = { "Electric" }, mass = 320, torque = 428, peak_kw = 112.1, cost = 9.4, size_in = { 40.63, 36.97, 17.31 }, eff = 0.85, idle = 0, redline = 10000, model = "models/engines/emotorsmall.mdl", lo_in = { -2.56, -18.64, -7.1 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "2.4L-V6", name = "2.4L V6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 190, torque = 181, peak_kw = 112.4, cost = 9.4, size_in = { 23.89, 24.04, 31.24 }, eff = 0.304, idle = 950, redline = 8000, model = "models/engines/v6small.mdl", lo_in = { -0.84, -12.02, -10.05 }, shaft = { pos = { 1.06, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "Turbine-Small-Ground-Trans", name = "Small Transaxial Ground Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 265, torque = 908, peak_kw = 116.3, cost = 9.6, size_in = { 46.61, 14.62, 14.49 }, eff = 0.375, idle = 450, redline = 4000, model = "models/engines/turbine_s.mdl", lo_in = { -24.11, -7.38, -7.24 }, shaft = { pos = { 0, -7.5, 0 }, ang = { 0, -90, 0 } }, trans = true },
		{ id = "3.1-I4", name = "3.1L I4 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 320, torque = 454, peak_kw = 118.3, cost = 9.6, size_in = { 39.09, 16.59, 29.47 }, eff = 0.243, idle = 500, redline = 4000, model = "models/engines/inline4m.mdl", lo_in = { -20.98, -8.33, 0.0 }, shaft = { pos = { -9, 0, 6 }, ang = { 0, 180, 90 } } },
		{ id = "4.0-V12", name = "4.0L V12 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 380, torque = 462, peak_kw = 121.6, cost = 9.8, size_in = { 37.93, 24.06, 32.71 }, eff = 0.243, idle = 650, redline = 4000, model = "models/engines/v12s.mdl", lo_in = { -19.61, -12.03, -6.18 }, shaft = { pos = { -18.09, 0, 3.88 }, ang = { 0, 90, 90 } } },
		{ id = "Turbine-Small-Trans", name = "Small Transaxial Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 220, torque = 331, peak_kw = 127.7, cost = 10.0, size_in = { 46.61, 14.62, 14.49 }, eff = 0.375, idle = 1400, redline = 12000, model = "models/engines/turbine_s.mdl", lo_in = { -24.11, -7.38, -7.24 }, shaft = { pos = { 0, -7.5, 0 }, ang = { 0, -90, 0 } }, trans = true },
		{ id = "4.1-I5", name = "4.1L I5 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 475, torque = 510, peak_kw = 127.8, cost = 10.0, size_in = { 42.54, 16.93, 29.99 }, eff = 0.243, idle = 650, redline = 3800, model = "models/engines/inline5m.mdl", lo_in = { -22.36, -8.45, 0.0 }, shaft = { pos = { -15, 0, 6.6 }, ang = { 0, 180, 90 } } },
		{ id = "1.9L-I4", name = "1.9L I4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 210, torque = 187, peak_kw = 130.2, cost = 10.1, size_in = { 26.06, 11.06, 19.64 }, eff = 0.304, idle = 950, redline = 9000, model = "models/engines/inline4s.mdl", lo_in = { -13.99, -5.55, 0.0 }, shaft = { pos = { -6, 0, 4 }, ang = { 0, 180, 90 } } },
		{ id = "3.7-I4", name = "3.7L I4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 265, torque = 266, peak_kw = 134.9, cost = 10.3, size_in = { 39.09, 16.59, 29.47 }, eff = 0.304, idle = 900, redline = 6500, model = "models/engines/inline4m.mdl", lo_in = { -20.98, -8.33, 0.0 }, shaft = { pos = { -9, 0, 6 }, ang = { 0, 180, 90 } } },
		{ id = "3.3L-V4", name = "3.3L V4 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 345, torque = 539, peak_kw = 138.0, cost = 10.4, size_in = { 26.7, 30.07, 40.89 }, eff = 0.243, idle = 600, redline = 3900, model = "models/engines/v4m.mdl", lo_in = { -7.93, -15.03, -7.73 }, shaft = { pos = { -5.99, 0, 4.85 }, ang = { 0, 90, 90 } } },
		{ id = "3.2-B4", name = "3.2L Flat 4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 275, torque = 276, peak_kw = 140.0, cost = 10.5, size_in = { 28.8, 43.0, 19.0 }, eff = 0.304, idle = 900, redline = 6500, model = "models/engines/b4med.mdl", lo_in = { -0.8, -22.0, -7.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "Turbine-Medium-Ground-Trans", name = "Medium Transaxial Ground Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 550, torque = 1058, peak_kw = 140.4, cost = 10.5, size_in = { 69.79, 21.81, 21.48 }, eff = 0.375, idle = 600, redline = 4000, model = "models/engines/turbine_m.mdl", lo_in = { -36.04, -11.07, -10.74 }, shaft = { pos = { 0, -11.25, 0 }, ang = { 0, -90, 0 } }, trans = true },
		{ id = "4.3-V10", name = "4.3L V10 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 220, torque = 308, peak_kw = 150.4, cost = 10.9, size_in = { 32.86, 24.04, 32.59 }, eff = 0.304, idle = 900, redline = 6250, model = "models/engines/v10sml.mdl", lo_in = { -19.19, -12.02, -6.06 }, shaft = { pos = { -17.56, 0, 3.83 }, ang = { 0, 0, 90 } } },
		{ id = "3.9-I5", name = "3.9L I5 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 320, torque = 306, peak_kw = 154.0, cost = 11.0, size_in = { 42.54, 16.93, 29.99 }, eff = 0.304, idle = 700, redline = 6500, model = "models/engines/inline5m.mdl", lo_in = { -22.36, -8.45, 0.0 }, shaft = { pos = { -15, 0, 6.6 }, ang = { 0, 180, 90 } } },
		{ id = "5.7-V8", name = "5.7L V8 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 330, torque = 348, peak_kw = 154.9, cost = 11.1, size_in = { 29.16, 24.06, 32.71 }, eff = 0.304, idle = 800, redline = 5700, model = "models/engines/v8s.mdl", lo_in = { -15.22, -12.03, -6.18 }, shaft = { pos = { -13.62, 0, 3.94 }, ang = { 0, 90, 90 } } },
		{ id = "2.0L-R", name = "2.0L Rotary", type = "Wankel", fuel = { "Petrol" }, mass = 265, torque = 205, peak_kw = 155.9, cost = 11.1, size_in = { 24.23, 17.82, 19.0 }, eff = 0.335, idle = 950, redline = 9500, model = "models/engines/wankel_3_med.mdl", lo_in = { -2.45, -8.31, -9.32 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "8.3-B6", name = "8.3L Flat 6 Multifuel", type = "GenericDiesel", fuel = { "Diesel", "Petrol" }, mass = 550, torque = 571, peak_kw = 156.0, cost = 11.1, size_in = { 35.1, 43.0, 19.87 }, eff = 0.243, idle = 500, redline = 4200, model = "models/engines/b6med.mdl", lo_in = { -1.27, -22.0, -7.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "5.2-V6", name = "5.2L V6 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 590, torque = 575, peak_kw = 162.1, cost = 11.4, size_in = { 29.8, 29.92, 39.05 }, eff = 0.243, idle = 650, redline = 4300, model = "models/engines/v6med.mdl", lo_in = { -0.99, -14.96, -12.57 }, shaft = { pos = { 1.33, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "2.9-V8", name = "2.9L V8 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 240, torque = 216, peak_kw = 166.9, cost = 11.5, size_in = { 29.16, 24.06, 32.71 }, eff = 0.304, idle = 1000, redline = 10000, model = "models/engines/v8s.mdl", lo_in = { -15.22, -12.03, -6.18 }, shaft = { pos = { -13.62, 0, 3.94 }, ang = { 0, 90, 90 } } },
		{ id = "3.8-I6", name = "3.8L I6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 240, torque = 242, peak_kw = 169.2, cost = 11.6, size_in = { 48.34, 16.59, 29.8 }, eff = 0.304, idle = 1100, redline = 9000, model = "models/engines/inline6m.mdl", lo_in = { -23.71, -8.31, 0.0 }, shaft = { pos = { -18, 0, 6.6 }, ang = { 0, 180, 90 } } },
		{ id = "11.0-R7", name = "11.0L R7 Petrol", type = "Radial", fuel = { "Petrol" }, mass = 460, torque = 647, peak_kw = 169.7, cost = 11.7, size_in = { 14.48, 38.27, 37.68 }, eff = 0.4, idle = 600, redline = 4000, model = "models/engines/radial7m.mdl", lo_in = { -8.0, -19.09, -19.62 }, shaft = { pos = { -8, 0, 0 }, ang = { 0, 180, 90 } } },
		{ id = "4.6-V12", name = "4.6L V12 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 250, torque = 275, peak_kw = 171.1, cost = 11.7, size_in = { 37.93, 24.06, 32.71 }, eff = 0.304, idle = 1000, redline = 8000, model = "models/engines/v12s.mdl", lo_in = { -19.61, -12.03, -6.18 }, shaft = { pos = { -18.09, 0, 3.88 }, ang = { 0, 90, 90 } } },
		{ id = "8.0-R7", name = "8.0L R7 Diesel", type = "GenericDiesel", fuel = { "Diesel", "Petrol" }, mass = 525, torque = 937, peak_kw = 171.7, cost = 11.7, size_in = { 14.48, 38.27, 37.68 }, eff = 0.243, idle = 400, redline = 2800, model = "models/engines/radial7m.mdl", lo_in = { -8.0, -19.09, -19.62 }, shaft = { pos = { -8, 0, 0 }, ang = { 0, 180, 90 } } },
		{ id = "6.5-I6", name = "6.5L I6 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 525, torque = 656, peak_kw = 172.0, cost = 11.7, size_in = { 48.34, 16.59, 29.8 }, eff = 0.243, idle = 600, redline = 4000, model = "models/engines/inline6m.mdl", lo_in = { -23.71, -8.31, 0.0 }, shaft = { pos = { -18, 0, 6.6 }, ang = { 0, 180, 90 } } },
		{ id = "4.8-I6", name = "4.8L I6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 375, torque = 416, peak_kw = 179.7, cost = 12.0, size_in = { 48.34, 16.59, 29.8 }, eff = 0.304, idle = 900, redline = 5500, model = "models/engines/inline6m.mdl", lo_in = { -23.71, -8.31, 0.0 }, shaft = { pos = { -18, 0, 6.6 }, ang = { 0, 180, 90 } } },
		{ id = "3.0-V12", name = "3.0L V12 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 235, torque = 268, peak_kw = 182.4, cost = 12.2, size_in = { 37.93, 24.06, 32.71 }, eff = 0.304, idle = 1100, redline = 8750, model = "models/engines/v12s.mdl", lo_in = { -19.61, -12.03, -6.18 }, shaft = { pos = { -18.09, 0, 3.88 }, ang = { 0, 90, 90 } } },
		{ id = "5.0-B6", name = "5.0L Flat 6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 310, torque = 366, peak_kw = 193.9, cost = 12.6, size_in = { 35.1, 43.0, 19.87 }, eff = 0.304, idle = 900, redline = 6800, model = "models/engines/b6med.mdl", lo_in = { -1.27, -22.0, -7.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "11.0-I3", name = "11.0L I3 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 705, torque = 1449, peak_kw = 198.0, cost = 12.8, size_in = { 48.49, 28.22, 50.06 }, eff = 0.243, idle = 550, redline = 2000, model = "models/engines/inline3b.mdl", lo_in = { -23.46, -13.63, 0.0 }, shaft = { pos = { -15, 0, 11 }, ang = { 0, 180, 90 } } },
		{ id = "Electric-Medium-NoBatt", name = "Medium Electric Standalone Motor", type = "Electric", fuel = { "Electric" }, mass = 640, torque = 1102, peak_kw = 202.0, cost = 12.9, size_in = { 35.22, 29.83, 25.81 }, eff = 0.85, idle = 0, redline = 7000, model = "models/engines/emotor-standalone-mid.mdl", lo_in = { -5.09, -14.92, -11.04 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, -90, 90 } } },
		{ id = "10.0-I2", name = "10.0L I2 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 835, torque = 2456, peak_kw = 202.9, cost = 13.0, size_in = { 44.37, 27.73, 49.76 }, eff = 0.243, idle = 350, redline = 1200, model = "models/engines/inline2b.mdl", lo_in = { -28.65, -13.92, 0.0 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 180, 90 } } },
		{ id = "7.8-V8", name = "7.8L V8 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 590, torque = 825, peak_kw = 206.7, cost = 13.1, size_in = { 36.39, 30.07, 40.89 }, eff = 0.243, idle = 650, redline = 3800, model = "models/engines/v8m.mdl", lo_in = { -18.96, -15.03, -7.73 }, shaft = { pos = { -17.02, 0, 4.92 }, ang = { 0, 90, 90 } } },
		{ id = "Turbine-Ground-Small", name = "Small Ground Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 285, torque = 1639, peak_kw = 210.0, cost = 13.2, size_in = { 46.75, 19.0, 25.03 }, eff = 0.375, idle = 450, redline = 4000, model = "models/engines/gasturbine_s.mdl", lo_in = { -21.31, -9.5, -8.45 }, shaft = { pos = { -21, 0, 0 }, ang = { 0, -180, 0 } } },
		{ id = "6.2-V6", name = "6.2L V6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 435, torque = 543, peak_kw = 213.0, cost = 13.4, size_in = { 29.8, 29.92, 39.05 }, eff = 0.304, idle = 800, redline = 5000, model = "models/engines/v6med.mdl", lo_in = { -0.99, -14.96, -12.57 }, shaft = { pos = { 1.33, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "2.6L-Wankel", name = "2.6L Rotary", type = "Wankel", fuel = { "Petrol" }, mass = 330, torque = 279, peak_kw = 213.3, cost = 13.4, size_in = { 29.59, 17.82, 19.0 }, eff = 0.335, idle = 1200, redline = 9500, model = "models/engines/wankel_4_med.mdl", lo_in = { -2.45, -8.31, -9.32 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "Turbine-Small", name = "Small Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 265, torque = 515, peak_kw = 228.3, cost = 14.0, size_in = { 46.75, 19.0, 25.03 }, eff = 0.375, idle = 1400, redline = 14000, model = "models/engines/gasturbine_s.mdl", lo_in = { -21.31, -9.5, -8.45 }, shaft = { pos = { -21, 0, 0 }, ang = { 0, -180, 0 } } },
		{ id = "9.0-V8", name = "9.0L V8 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 475, torque = 535, peak_kw = 228.9, cost = 14.0, size_in = { 36.39, 30.07, 40.89 }, eff = 0.304, idle = 700, redline = 5500, model = "models/engines/v8m.mdl", lo_in = { -18.96, -15.03, -7.73 }, shaft = { pos = { -17.02, 0, 4.92 }, ang = { 0, 90, 90 } } },
		{ id = "5.3-V10", name = "5.3L V10 Special", type = "GenericPetrol", fuel = { "Petrol" }, mass = 375, torque = 362, peak_kw = 253.2, cost = 14.9, size_in = { 32.86, 24.04, 32.59 }, eff = 0.304, idle = 1100, redline = 9000, model = "models/engines/v10sml.mdl", lo_in = { -19.19, -12.02, -6.06 }, shaft = { pos = { -17.56, 0, 3.83 }, ang = { 0, 0, 90 } } },
		{ id = "13.5-I3", name = "13.5L I3 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 570, torque = 844, peak_kw = 256.2, cost = 15.0, size_in = { 48.49, 28.22, 50.06 }, eff = 0.304, idle = 500, redline = 3900, model = "models/engines/inline3b.mdl", lo_in = { -23.46, -13.63, 0.0 }, shaft = { pos = { -15, 0, 11 }, ang = { 0, 180, 90 } } },
		{ id = "7.2-V8", name = "7.2L V8 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 475, torque = 394, peak_kw = 259.9, cost = 15.2, size_in = { 36.39, 30.07, 40.89 }, eff = 0.304, idle = 1000, redline = 8500, model = "models/engines/v8m.mdl", lo_in = { -18.96, -15.03, -7.73 }, shaft = { pos = { -17.02, 0, 4.92 }, ang = { 0, 90, 90 } } },
		{ id = "Electric-Medium", name = "Medium Electric Motor", type = "Electric", fuel = { "Electric" }, mass = 880, torque = 1422, peak_kw = 260.6, cost = 15.2, size_in = { 55.95, 50.56, 23.5 }, eff = 0.85, idle = 0, redline = 7000, model = "models/engines/emotormed.mdl", lo_in = { -3.52, -25.56, -9.44 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "Turbine-Medium-Trans", name = "Medium Transaxial Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 395, torque = 683, peak_kw = 271.9, cost = 15.7, size_in = { 69.79, 21.81, 21.48 }, eff = 0.375, idle = 1800, redline = 12000, model = "models/engines/turbine_m.mdl", lo_in = { -36.04, -11.07, -10.74 }, shaft = { pos = { 0, -11.25, 0 }, ang = { 0, -90, 0 } }, trans = true },
		{ id = "9.2-V12", name = "9.2L V12 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 660, torque = 1154, peak_kw = 275.1, cost = 15.8, size_in = { 47.34, 30.07, 40.89 }, eff = 0.243, idle = 675, redline = 3600, model = "models/engines/v12m.mdl", lo_in = { -24.45, -15.03, -7.73 }, shaft = { pos = { -22.61, 0, 4.85 }, ang = { 0, 90, 90 } } },
		{ id = "8.0-V10", name = "8.0L V10 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 375, torque = 554, peak_kw = 279.3, cost = 16.0, size_in = { 41.01, 29.92, 40.74 }, eff = 0.304, idle = 750, redline = 6500, model = "models/engines/v10med.mdl", lo_in = { -23.93, -14.96, -7.58 }, shaft = { pos = { -21.95, 0, 4.79 }, ang = { 0, 0, 90 } } },
		{ id = "15.0-I4", name = "15.0L I4 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 835, torque = 2024, peak_kw = 283.6, cost = 16.1, size_in = { 65.15, 27.66, 49.11 }, eff = 0.243, idle = 450, redline = 2100, model = "models/engines/inline4l.mdl", lo_in = { -34.97, -13.89, 0.0 }, shaft = { pos = { -15, 0, 10 }, ang = { 0, 180, 90 } } },
		{ id = "13.0-V12", name = "13.0L V12 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 590, torque = 884, peak_kw = 295.2, cost = 16.6, size_in = { 47.34, 30.07, 40.89 }, eff = 0.304, idle = 700, redline = 4250, model = "models/engines/v12m.mdl", lo_in = { -24.45, -15.03, -7.73 }, shaft = { pos = { -22.61, 0, 4.85 }, ang = { 0, 90, 90 } } },
		{ id = "16.0-I4", name = "16.0L I4 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 660, torque = 1118, peak_kw = 297.3, cost = 16.7, size_in = { 65.15, 27.66, 49.11 }, eff = 0.304, idle = 500, redline = 3400, model = "models/engines/inline4l.mdl", lo_in = { -34.97, -13.89, 0.0 }, shaft = { pos = { -15, 0, 10 }, ang = { 0, 180, 90 } } },
		{ id = "7.0-V12", name = "7.0L V12 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 435, torque = 668, peak_kw = 312.3, cost = 17.2, size_in = { 47.34, 30.07, 40.89 }, eff = 0.304, idle = 800, redline = 6000, model = "models/engines/v12m.mdl", lo_in = { -24.45, -15.03, -7.73 }, shaft = { pos = { -22.61, 0, 4.85 }, ang = { 0, 90, 90 } } },
		{ id = "14.5-B6", name = "14.5L Flat 6 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 1600, torque = 1995, peak_kw = 342.6, cost = 18.4, size_in = { 52.53, 64.0, 31.19 }, eff = 0.243, idle = 620, redline = 2550, model = "models/engines/b6large.mdl", lo_in = { -1.78, -32.0, -9.19 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "24.0-R7", name = "24.0L R7 Petrol", type = "Radial", fuel = { "Petrol" }, mass = 960, torque = 1982, peak_kw = 360.1, cost = 19.1, size_in = { 21.6, 57.4, 56.39 }, eff = 0.4, idle = 750, redline = 2650, model = "models/engines/radial7l.mdl", lo_in = { -12.0, -28.64, -29.43 }, shaft = { pos = { -12, 0, 0 }, ang = { 0, 180, 90 } } },
		{ id = "17.2-I6", name = "17.2L I6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 880, torque = 1738, peak_kw = 382.2, cost = 20.0, size_in = { 80.57, 27.66, 49.67 }, eff = 0.304, idle = 800, redline = 2700, model = "models/engines/inline6l.mdl", lo_in = { -39.52, -13.84, 0.0 }, shaft = { pos = { -30, 0, 11 }, ang = { 0, 180, 90 } } },
		{ id = "20.0-I6", name = "20.0L I6 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 1200, torque = 2490, peak_kw = 385.7, cost = 20.1, size_in = { 80.57, 27.66, 49.67 }, eff = 0.243, idle = 400, redline = 2350, model = "models/engines/inline6l.mdl", lo_in = { -39.52, -13.84, 0.0 }, shaft = { pos = { -30, 0, 11 }, ang = { 0, 180, 90 } } },
		{ id = "Electric-Large-NoBatt", name = "Large Electric Standalone Motor", type = "Electric", fuel = { "Electric" }, mass = 1500, torque = 3360, peak_kw = 395.9, cost = 20.5, size_in = { 44.02, 37.28, 32.27 }, eff = 0.85, idle = 0, redline = 4500, model = "models/engines/emotor-standalone-big.mdl", lo_in = { -6.36, -18.66, -13.8 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, -90, 90 } } },
		{ id = "18.0-V8", name = "18.0L V8 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 880, torque = 1824, peak_kw = 434.0, cost = 22.0, size_in = { 54.59, 45.22, 61.49 }, eff = 0.304, idle = 600, redline = 3000, model = "models/engines/v8l.mdl", lo_in = { -28.38, -22.61, -11.62 }, shaft = { pos = { -25.6, 0, 7.4 }, ang = { 0, 90, 90 } } },
		{ id = "Turbine-Ground-Medium", name = "Medium Ground Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 515, torque = 3312, peak_kw = 439.6, cost = 22.2, size_in = { 70.0, 28.5, 37.41 }, eff = 0.375, idle = 600, redline = 4000, model = "models/engines/gasturbine_m.mdl", lo_in = { -31.84, -14.25, -12.67 }, shaft = { pos = { -31.5, 0, 0 }, ang = { 0, -180, 0 } } },
		{ id = "15.0-V6", name = "15.0L V6 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 920, torque = 2190, peak_kw = 442.7, cost = 22.4, size_in = { 44.69, 44.74, 58.73 }, eff = 0.243, idle = 400, redline = 3100, model = "models/engines/v6large.mdl", lo_in = { -1.36, -22.37, -18.9 }, shaft = { pos = { 2, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "19.0-V8", name = "19.0L V8 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 1200, torque = 3308, peak_kw = 446.9, cost = 22.5, size_in = { 54.59, 45.22, 61.49 }, eff = 0.243, idle = 500, redline = 2000, model = "models/engines/v8l.mdl", lo_in = { -28.38, -22.61, -11.62 }, shaft = { pos = { -25.6, 0, 7.4 }, ang = { 0, 90, 90 } } },
		{ id = "22.0-V10", name = "22.0L V10 Multifuel", type = "GenericDiesel", fuel = { "Diesel", "Petrol" }, mass = 1600, torque = 3240, peak_kw = 479.1, cost = 23.8, size_in = { 61.54, 44.74, 61.26 }, eff = 0.243, idle = 525, redline = 2200, model = "models/engines/v10big.mdl", lo_in = { -35.85, -22.37, -11.39 }, shaft = { pos = { -33, 0, 7.2 }, ang = { 0, 0, 90 } } },
		{ id = "Turbine-Medium", name = "Medium Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 475, torque = 1218, peak_kw = 484.9, cost = 24.0, size_in = { 70.0, 28.5, 37.41 }, eff = 0.375, idle = 1800, redline = 12000, model = "models/engines/gasturbine_m.mdl", lo_in = { -31.84, -14.25, -12.67 }, shaft = { pos = { -31.5, 0, 0 }, ang = { 0, -180, 0 } } },
		{ id = "Electric-Large", name = "Large Electric Motor", type = "Electric", fuel = { "Electric" }, mass = 1900, torque = 4200, peak_kw = 494.8, cost = 24.4, size_in = { 78.1, 70.66, 32.84 }, eff = 0.85, idle = 0, redline = 4500, model = "models/engines/emotorlarge.mdl", lo_in = { -4.92, -35.59, -13.15 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "15.8-B6", name = "15.8L Flat 6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 770, torque = 1340, peak_kw = 510.8, cost = 25.0, size_in = { 52.53, 64.0, 31.19 }, eff = 0.304, idle = 620, redline = 4900, model = "models/engines/b6large.mdl", lo_in = { -1.78, -32.0, -9.19 }, shaft = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } } },
		{ id = "12.0-V6", name = "12.0L V6 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 730, torque = 1750, peak_kw = 521.5, cost = 25.5, size_in = { 44.69, 44.74, 58.73 }, eff = 0.304, idle = 600, redline = 3800, model = "models/engines/v6large.mdl", lo_in = { -1.36, -22.37, -18.9 }, shaft = { pos = { 2, 0, 0 }, ang = { 0, 90, 90 } } },
		{ id = "Turbine-Large-Ground-Trans", name = "Large Transaxial Ground Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 1100, torque = 4600, peak_kw = 521.8, cost = 25.5, size_in = { 92.96, 29.0, 28.47 }, eff = 0.375, idle = 650, redline = 3250, model = "models/engines/turbine_l.mdl", lo_in = { -47.96, -14.76, -14.24 }, shaft = { pos = { 0, -15, 0 }, ang = { 0, -90, 0 } }, trans = true },
		{ id = "21.0-V12", name = "21.0L V12 Diesel", type = "GenericDiesel", fuel = { "Diesel" }, mass = 1800, torque = 4325, peak_kw = 574.8, cost = 27.5, size_in = { 71.07, 45.22, 61.49 }, eff = 0.243, idle = 400, redline = 2000, model = "models/engines/v12l.mdl", lo_in = { -36.65, -22.6, -11.62 }, shaft = { pos = { -34, 0, 7.3 }, ang = { 0, 90, 90 } } },
		{ id = "Turbine-Large-Trans", name = "Large Transaxial Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 905, torque = 1693, peak_kw = 590.9, cost = 28.2, size_in = { 92.96, 29.0, 28.47 }, eff = 0.375, idle = 2000, redline = 10000, model = "models/engines/turbine_l.mdl", lo_in = { -47.96, -14.76, -14.24 }, shaft = { pos = { 0, -15, 0 }, ang = { 0, -90, 0 } }, trans = true },
		{ id = "23.0-V12", name = "23.0L V12 Petrol", type = "GenericPetrol", fuel = { "Petrol" }, mass = 1350, torque = 2436, peak_kw = 625.3, cost = 29.5, size_in = { 71.07, 45.22, 61.49 }, eff = 0.304, idle = 600, redline = 3250, model = "models/engines/v12l.mdl", lo_in = { -36.65, -22.6, -11.62 }, shaft = { pos = { -34, 0, 7.3 }, ang = { 0, 90, 90 } } },
		{ id = "Turbine-Ground-Large", name = "Large Ground Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 1300, torque = 9000, peak_kw = 1020.9, cost = 45.0, size_in = { 93.25, 38.0, 49.8 }, eff = 0.375, idle = 650, redline = 3250, model = "models/engines/gasturbine_l.mdl", lo_in = { -42.37, -19.0, -16.89 }, shaft = { pos = { -42, 0, 0 }, ang = { 0, -180, 0 } } },
		{ id = "Turbine-Large", name = "Large Gas Turbine", type = "Turbine", fuel = { "Diesel", "Petrol" }, mass = 1100, torque = 2500, peak_kw = 1082.3, cost = 47.4, size_in = { 93.25, 38.0, 49.8 }, eff = 0.375, idle = 2000, redline = 13000, model = "models/engines/gasturbine_l.mdl", lo_in = { -42.37, -19.0, -16.89 }, shaft = { pos = { -42, 0, 0 }, ang = { 0, -180, 0 } } },
	},
	gearboxes = {
		{ id = "Auto-T", name = "Automatic, Transaxial", mass = 60, max_torque = 900, size_in = { 12.0, 23.2, 8.27 }, model = "models/engines/transaxial_s.mdl", lo_in = { -4.0, -11.6, -0.48 }, attach = { input = { pos = { 8, 0, 3.2 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, -8, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "Auto-L", name = "Automatic, Inline", mass = 60, max_torque = 900, size_in = { 8.34, 23.2, 16.4 }, model = "models/engines/linear_s.mdl", lo_in = { -4.17, -11.6, -0.8 }, attach = { input = { pos = { 0, 1.6, 11.6 }, ang = { 0, -90, 90 } }, driveshaftL = { pos = { 0, -9.6, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "Clutch-S", name = "Clutch, Straight", mass = 5, max_torque = 3000, size_in = { 12.16, 6.57, 12.16 }, model = "models/engines/flywheelclutchs.mdl", lo_in = { -6.08, -2.83, -6.08 }, attach = { input = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, 3, 0 }, ang = { 0, 180, 90 } }, driveshaftR = { pos = { 0, 3, 0 }, ang = { 0, 180, 90 } } } },
		{ id = "CVT-T", name = "CVT, Transaxial", mass = 65, max_torque = 700, size_in = { 12.0, 23.2, 8.27 }, model = "models/engines/transaxial_s.mdl", lo_in = { -4.0, -11.6, -0.48 }, attach = { input = { pos = { 8, 0, 3.2 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, -8, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "CVT-L", name = "CVT, Inline", mass = 65, max_torque = 700, size_in = { 8.34, 23.2, 16.4 }, model = "models/engines/linear_s.mdl", lo_in = { -4.17, -11.6, -0.8 }, attach = { input = { pos = { 0, 1.6, 11.6 }, ang = { 0, -90, 90 } }, driveshaftL = { pos = { 0, -9.6, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "Manual-T", name = "Manual, Transaxial", mass = 50, max_torque = 1000, size_in = { 12.0, 23.2, 8.27 }, model = "models/engines/transaxial_s.mdl", lo_in = { -4.0, -11.6, -0.48 }, attach = { input = { pos = { 8, 0, 3.2 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, -8, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "1Gear-L", name = "Differential, Inline", mass = 10, max_torque = 6000, size_in = { 8.34, 23.2, 16.4 }, model = "models/engines/linear_s.mdl", lo_in = { -4.17, -11.6, -0.8 }, attach = { input = { pos = { 0, 1.6, 11.6 }, ang = { 0, -90, 90 } }, driveshaftL = { pos = { 0, -9.6, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "2Gear-T", name = "Transfer Case", mass = 20, max_torque = 6000, size_in = { 12.0, 23.2, 8.27 }, model = "models/engines/transaxial_s.mdl", lo_in = { -4.0, -11.6, -0.48 }, attach = { input = { pos = { 8, 0, 3.2 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, -8, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "2Gear-L", name = "Transfer Case, Inline", mass = 20, max_torque = 6000, size_in = { 8.34, 23.2, 16.4 }, model = "models/engines/linear_s.mdl", lo_in = { -4.17, -11.6, -0.8 }, attach = { input = { pos = { 0, 1.6, 11.6 }, ang = { 0, -90, 90 } }, driveshaftL = { pos = { 0, -9.6, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "Manual-ST", name = "Manual, Straight", mass = 37, max_torque = 1250, size_in = { 11.69, 20.33, 12.0 }, model = "models/engines/t5small.mdl", lo_in = { -5.89, -0.25, -6.0 }, attach = { input = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, 20, 0 }, ang = { 0, -180, 90 } }, driveshaftR = { pos = { 0, 20, 0 }, ang = { 0, -180, 90 } } } },
		{ id = "Manual-L", name = "Manual, Inline", mass = 50, max_torque = 1000, size_in = { 8.34, 23.2, 16.4 }, model = "models/engines/linear_s.mdl", lo_in = { -4.17, -11.6, -0.8 }, attach = { input = { pos = { 0, 1.6, 11.6 }, ang = { 0, -90, 90 } }, driveshaftL = { pos = { 0, -9.6, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "DoubleDiff-T", name = "Double Differential", mass = 45, max_torque = 4500, size_in = { 12.0, 23.2, 8.27 }, model = "models/engines/transaxial_s.mdl", lo_in = { -4.0, -11.6, -0.48 }, attach = { input = { pos = { 8, 0, 3.2 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, -8, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "1Gear-T", name = "Differential, Transaxial", mass = 10, max_torque = 6000, size_in = { 12.0, 23.2, 8.27 }, model = "models/engines/transaxial_s.mdl", lo_in = { -4.0, -11.6, -0.48 }, attach = { input = { pos = { 8, 0, 3.2 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, -8, 3.2 }, ang = { 0, -90, 90 } }, driveshaftR = { pos = { 0, 8, 3.2 }, ang = { 0, 90, 90 } } } },
		{ id = "Auto-ST", name = "Automatic, Straight", mass = 45, max_torque = 1125, size_in = { 11.69, 20.33, 12.0 }, model = "models/engines/t5small.mdl", lo_in = { -5.89, -0.25, -6.0 }, attach = { input = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, 20, 0 }, ang = { 0, -180, 90 } }, driveshaftR = { pos = { 0, 20, 0 }, ang = { 0, -180, 90 } } } },
		{ id = "CVT-ST", name = "CVT, Straight", mass = 48, max_torque = 875, size_in = { 11.69, 20.33, 12.0 }, model = "models/engines/t5small.mdl", lo_in = { -5.89, -0.25, -6.0 }, attach = { input = { pos = { 0, 0, 0 }, ang = { 0, 0, 90 } }, driveshaftL = { pos = { 0, 20, 0 }, ang = { 0, -180, 90 } }, driveshaftR = { pos = { 0, 20, 0 }, ang = { 0, -180, 90 } } } },
	},
	guns = {
		{ id = "Autocannon", name = "Autocannon", mass = 1953, cal = { Base = 50, Min = 20, Max = 60 }, scale_factor = 0.86, cost_scalar = 0.9, round = { MaxLength = 55, CaseScale = 1.37, PropLength = 35 }, size_in = { 169.0, 16.15, 20.99 }, lo_in = { -30.0, -8.08, -12.08 }, model = "models/autocannon/autocannon_50mm.mdl" },
		{ id = "Mortar", name = "Mortar", mass = 459, cal = { Base = 120, Min = 37, Max = 280 }, scale_factor = 0.84, cost_scalar = 0.348, round = { MaxLength = 70, CaseScale = 1, PropLength = 7 }, size_in = { 68.86, 10.61, 8.86 }, lo_in = { -49.81, -4.97, -4.43 }, model = "models/mortar/mortar_120mm.mdl", breech = { pos = { -97.4919, 0, 0.015625 }, caliber = 28.0 } },
		{ id = "Cannon", name = "Cannon", mass = 1229, cal = { Base = 100, Min = 20, Max = 170 }, scale_factor = 0.84, cost_scalar = 0.48, round = { MaxLength = 95, CaseScale = 1.33, PropLength = 59 }, size_in = { 216.75, 18.0, 14.25 }, lo_in = { -41.5, -9.0, -7.12 }, model = "models/tankgun_new/tankgun_100mm.mdl", breech = { pos = { -58.9363, 0, 0 }, caliber = 17.0 } },
		{ id = "SmokeLauncher", name = "Smoke Launcher", mass = 3.77, cal = { Base = 40, Min = 40, Max = 81 }, scale_factor = 0.96, cost_scalar = 0.024, round = { MaxLength = 17.5, CaseScale = 1, PropLength = 0.05 }, size_in = { 9.22, 4.13, 2.55 }, lo_in = { -3.9, -2.08, -1.37 }, model = "models/launcher/40mmsl.mdl", breech = { pos = { -7.09631, 0, -0.180664 }, caliber = 8.1 } },
		{ id = "ShortBarrelledCannon", name = "Short-Barrelled Cannon", mass = 723, cal = { Base = 100, Min = 20, Max = 170 }, scale_factor = 1.0, cost_scalar = 0.312, round = { Efficiency = 0.5, MaxLength = 80, CaseScale = 1.04, PropLength = 50 }, size_in = { 136.68, 18.08, 13.61 }, lo_in = { -32.62, -9.04, -6.8 }, model = "models/tankgun/tankgun_short_100mm.mdl", breech = { pos = { -40.8958, 0, 0.015625 }, caliber = 17.0 } },
		{ id = "SemiautomaticCannon", name = "Semiautomatic Cannon", mass = 453, cal = { Base = 45, Min = 20, Max = 90 }, scale_factor = 1.0, cost_scalar = 0.66, round = { MaxLength = 36, CaseScale = 1.54, PropLength = 22.5 }, size_in = { 112.11, 22.16, 17.41 }, lo_in = { -20.19, -14.85, -3.24 }, model = "models/autocannon/semiautocannon_45mm.mdl" },
		{ id = "GrenadeLauncher", name = "Grenade Launcher", mass = 101, cal = { Base = 40, Min = 25, Max = 40 }, scale_factor = 0.96, cost_scalar = 0.456, round = { MaxLength = 10, CaseScale = 1, PropLength = 1 }, size_in = { 30.21, 7.31, 8.05 }, lo_in = { -10.61, -3.66, -5.3 }, model = "models/launcher/40mmgl.mdl" },
		{ id = "Machinegun", name = "Machinegun", mass = 53, cal = { Base = 20, Min = 5.56, Max = 15 }, scale_factor = 1.0, cost_scalar = 0.48, round = { MaxLength = 22, CaseScale = 1.61, PropLength = 13 }, size_in = { 68.34, 7.26, 6.71 }, lo_in = { -14.09, -3.41, -4.89 }, model = "models/machinegun/machinegun_20mm.mdl" },
		{ id = "FlareLauncher", name = "Flare Launcher", cal = { Base = 40, Min = 40, Max = 40 }, scale_factor = 1, cost_scalar = 0.15, size_in = { 15.82, 15.86, 16.32 }, lo_in = { -9.82, -7.99, -8.65 }, model = "models/missiles/blackjellypod.mdl" },
		{ id = "Howitzer", name = "Howitzer", mass = 860, cal = { Base = 105, Min = 75, Max = 203 }, scale_factor = 0.84, cost_scalar = 0.384, round = { Efficiency = 0.65, MaxLength = 90, CaseScale = 1, PropLength = 42.39 }, size_in = { 168.36, 14.64, 22.11 }, lo_in = { -44.62, -7.32, -11.86 }, model = "models/howitzer/howitzer_105mm.mdl", breech = { pos = { -47.538, 0, -1.35938 }, caliber = 20.3 } },
		{ id = "LightAutocannon", name = "Light Autocannon", mass = 301, cal = { Base = 40, Min = 20, Max = 57 }, scale_factor = 0.81, cost_scalar = 0.6, round = { MaxLength = 32, CaseScale = 1.08, PropLength = 20 }, size_in = { 137.91, 16.02, 13.38 }, lo_in = { -22.29, -7.79, -7.62 }, model = "models/machinegun/machinegun_40mm_compact.mdl" },
		{ id = "RotaryAutocannon", name = "Rotary Autocannon", mass = 212, cal = { Base = 20, Min = 7.62, Max = 37 }, scale_factor = 1.0, cost_scalar = 3, round = { MaxLength = 20, CaseScale = 1.37, PropLength = 12 }, size_in = { 67.43, 11.85, 9.46 }, lo_in = { -7.4, -5.93, -4.55 }, model = "models/rotarycannon/kw/20mmrac.mdl" },
	},
	crew = {
		{ id = "Loader", mass = 80 },
		{ id = "Gunner", mass = 80 },
		{ id = "Driver", mass = 80 },
		{ id = "Commander", mass = 80 },
	},
	armor = {
		{ id = "Default", Density = 0.1, CostMul = 5.0, HealthMul = 0.0001, KineticMul = 0.0001, ChemicalMul = 0.0001, SpallMul = 0.0001, IsExplosive = false },
		{ id = "Flesh", Density = 1.1, CostMul = 4.5, HealthMul = 0.005, KineticMul = 0.03, ChemicalMul = 0.03, SpallMul = 0.2, IsExplosive = false },
		{ id = "Diesel", Density = 0.832, CostMul = 1.8, HealthMul = 0.00318878, KineticMul = 0.1, ChemicalMul = 0.3, SpallMul = 0.1, IsExplosive = false },
		{ id = "Petrol", Density = 0.745, CostMul = 2.07, HealthMul = 0.00255102, KineticMul = 0.1, ChemicalMul = 0.1, SpallMul = 0.1, IsExplosive = false },
		{ id = "LiIon", Density = 3.89, CostMul = 7.2, HealthMul = 0.00127551, KineticMul = 0.3, ChemicalMul = 0.3, SpallMul = 0.5, IsExplosive = false },
		{ id = "Wing", Density = 1.08, CostMul = 10.8, HealthMul = 0.055102, KineticMul = 0.2, ChemicalMul = 0.24, SpallMul = 0.2, IsExplosive = false },
		{ id = "Aluminum", Density = 2.7, CostMul = 27.0, HealthMul = 0.25, KineticMul = 0.5, ChemicalMul = 0.3, SpallMul = 0.5, IsExplosive = false },
		{ id = "RHA", Density = 7.84, CostMul = 38.7, HealthMul = 1.0, KineticMul = 1.0, ChemicalMul = 1.0, SpallMul = 1.0, IsExplosive = false },
		{ id = "HHRHA", Density = 7.85, CostMul = 59.4, HealthMul = 0.1325, KineticMul = 1.25, ChemicalMul = 1.15, SpallMul = 1.3, IsExplosive = false },
		{ id = "GunSteel", Density = 7.84, CostMul = 35.28, HealthMul = 1.0, KineticMul = 0.7, ChemicalMul = 0.7, SpallMul = 1.0, IsExplosive = false },
		{ id = "Component", Density = 2.7, CostMul = 16.11, HealthMul = 0.015, KineticMul = 0.1, ChemicalMul = 0.1, SpallMul = 1.0, IsExplosive = false },
		{ id = "Rubber", Density = 1.5, CostMul = 13.5, HealthMul = 0.35, KineticMul = 0.15, ChemicalMul = 0.35, SpallMul = 0.8, IsExplosive = false },
		{ id = "Textolite", Density = 1.8, CostMul = 31.5, HealthMul = 0.2, KineticMul = 0.5, ChemicalMul = 0.7, SpallMul = 0.3, IsExplosive = false },
		{ id = "Aramid", Density = 1.44, CostMul = 40.5, HealthMul = 0.085, KineticMul = 0.32, ChemicalMul = 0.4, SpallMul = 0.05, IsExplosive = false },
		{ id = "NERA", Density = 2.58, CostMul = 31.5, HealthMul = 0.125, KineticMul = 0.42, ChemicalMul = 1.0, SpallMul = 0.7, IsExplosive = false },
		{ id = "DU", Density = 19.05, CostMul = 62.37, HealthMul = 2.14668, KineticMul = 1.8, ChemicalMul = 1.3, SpallMul = 1.3, IsExplosive = false },
		{ id = "SiliconCarbide", Density = 3.21, CostMul = 72.0, HealthMul = 0.025, KineticMul = 2.2, ChemicalMul = 1.6, SpallMul = 1.5, IsExplosive = false },
		{ id = "LightERA", Density = 5.0, CostMul = 25.011, HealthMul = 0.115, KineticMul = 0.3, ChemicalMul = 2.0, SpallMul = 0.1, ExplosiveThreshold = 100.0, UnspentMul = 0.25, FlyerClearance = 1.5, IsExplosive = true },
		{ id = "HeavyERA", Density = 7.056, CostMul = 42.39, HealthMul = 0.275, KineticMul = 1.33, ChemicalMul = 2.0, SpallMul = 0.2, ExplosiveThreshold = 200.0, UnspentMul = 0.25, FlyerClearance = 1.5, IsExplosive = true },
		{ id = "ReinforcedConcrete", Density = 2.5, CostMul = 5.85, HealthMul = 0.1, KineticMul = 0.22, ChemicalMul = 0.3, SpallMul = 1.6, IsExplosive = false },
		{ id = "Wood", Density = 0.9, CostMul = 3.6, HealthMul = 0.04, KineticMul = 0.06, ChemicalMul = 0.07, SpallMul = 0.75, IsExplosive = false },
	},
	fuel = {
		{ id = "Electric", density = 3.89 },
		{ id = "Petrol", density = 0.745 },
		{ id = "FuelType", density = 0.832 },
		{ id = "Diesel", density = 0.832 },
	},
	globals = {
		FuelRate = 15.0,
		MinimumMass = 0.1,
		KwToHp = 1.341,
		MassToTime = 0.15,
		ArmorHealthScale = 0.1,
		AmmoCaseScale = 1.0,
		AmmoCaseFill = 0.75,
		AmmoMaxLength = 192.0,
		AmmoMaxWidth = 96.0,
		PDensity = 0.75,
		HEDensity = 1.65,
		CompBDensity = 1.72,
		OctolDensity = 1.83,
		SteelDensity = 7.9,
		RHADensity = 7.84,
		AluminumDensity = 2.7,
		CopperDensity = 8.96,
		TungstenDensity = 19.25,
		TungstenCarbideDensity = 12.5,
		SupplyMassRate = 0.007017,
		CrewFallbackCoef = 0.1,
		CrewCommanderCoef = 0.3,
		CrewSelfCoef = 1.0,
		LightweightTurretMassLimit = 300.0,
		LightweightTurretCaliberLimit = 90.0,
		CrewRepTimeBase = 3.0,
		CrewRepDistToTime = 0.05,
		CrewRepPrioMin = 1.0,
		CrewRepPrioMax = 10.0,
		CrewRegenFraction = 0.05,
		CrewMoraleDeathCount = 4.0,
		CrewSpaceLengthMod = 0.425,
		CrewSpaceCaliberMod = 1.0,
		CrewOxygen = 10.0,
		CrewOxygenLossRate = 1.0,
		CrewOxygenGainRate = 2.0,
		AmmoStageMin = 1.0,
		AmmoStageMax = 5.0,
		FuelPriorityMin = 1.0,
		FuelPriorityMax = 5.0,
		LoaderBestDist = 100.0,
		LoaderWorstDist = 300.0,
		LoaderMaxBonus = 2.0,
		MinAutoloaderCaliber = 60.0,
		MaxAutoloaderCaliber = 280.0,
		MinAutoloaderLength = 1.0,
		MaxAutoloaderLength = 200.0,
		AutoloaderMaxAngleDiff = 10.0,
		AutoloaderFallbackCoef = 0.1,
		AutoloaderMaxBonus = 4.0,
		AutoloaderBestDistHorizontal = 6.0,
		AutoloaderWorstDistHorizontal = 1000.0,
		AutoloaderBestDistVertical = 6.0,
		AutoloaderWorstDistVertical = 300.0,
		AutoloaderBestDistAngular = 0.1,
		AutoloaderWorstDistAngular = 90.0,
		EngineKwPerPoint = 25.5,
		GearboxMinSize = 0.75,
		GearboxMaxSize = 3.0,
		GearEfficiency = 0.95,
		GearboxMassScale = 3.0,
		GearboxTorqueScale = 3.0,
		MinGearRatio = -10.0,
		MaxGearRatio = 10.0,
		MinGearRatioLegacy = -10.0,
		MaxGearRatioLegacy = 10.0,
		GearRatioDecimals = 5.0,
	},
	source = "ACF-3 dev checkout (lua/acf/entities), engine power recomputed with ACF.AddEnginePerformanceData; sizes from model bounding boxes (inches); checked against the installed ACF-3 by dev/tests/toolkit_test.lua",
	torque_mult = 2.5,
	crew_models = {
		{ id = "Standing", name = "Standing Crew Member", model = "models/chairs_playerstart/standingpose.mdl", size_in = { 20.53, 27.93, 72.25 }, lo_in = { -10.53, -14.05, 0.0 }, scan = { 0, -8, 50 }, mouth = { 0, -7, 66 }, ergo = { Gunner = 0.85, Loader = 1, Driver = 0.5, Commander = 1, Pilot = 0.1 } },
		{ id = "Sitting", name = "Sitting Crew Member", model = "models/chairs_playerstart/sitpose.mdl", size_in = { 24.8, 38.29, 52.37 }, lo_in = { -12.41, -27.51, -0.29 }, scan = { 0, -22, 32 }, mouth = { 0, -18, 46 }, ergo = { Gunner = 1, Loader = 0.85, Driver = 1, Commander = 1, Pilot = 1 } },
		{ id = "SittingLarge", name = "Sitting Large Crew Member", model = "models/acf/core/c_seated_l.mdl", size_in = { 23.14, 30.39, 55.21 }, lo_in = { -11.57, -15.22, -0.25 }, scan = { 0, -10, 35 }, mouth = { 0, -5, 45 }, ergo = { Gunner = 1, Loader = 0.85, Driver = 1, Commander = 1, Pilot = 1 } },
		{ id = "SittingMedium", name = "Sitting Medium Crew Member", model = "models/acf/core/c_seated_m.mdl", size_in = { 23.14, 36.42, 46.23 }, lo_in = { -11.57, -18.18, -0.25 }, scan = { 0, -13, 25 }, mouth = { 0, -8, 37 }, ergo = { Gunner = 0.85, Loader = 0.65, Driver = 1, Commander = 1, Pilot = 1 } },
		{ id = "SittingSmall", name = "Sitting Small Crew Member", model = "models/acf/core/c_seated_s.mdl", size_in = { 23.14, 49.58, 33.24 }, lo_in = { -11.57, -25.17, -0.24 }, scan = { 0, -18, 17 }, mouth = { 0, -16, 25 }, ergo = { Gunner = 0.65, Loader = 0.45, Driver = 1, Commander = 1, Pilot = 1 } },
		{ id = "StandingLarge", name = "Standing Large Crew Member", model = "models/acf/core/c_standing_l.mdl", size_in = { 23.06, 24.4, 73.34 }, lo_in = { -11.53, -12.21, -0.25 }, scan = { 0, -7, 52 }, mouth = { 0, -4, 64 }, ergo = { Gunner = 0.85, Loader = 1, Driver = 0.1, Commander = 1, Pilot = 0.1 } },
		{ id = "StandingMedium", name = "Standing Medium Crew Member", model = "models/acf/core/c_standing_m.mdl", size_in = { 23.06, 24.39, 67.49 }, lo_in = { -11.53, -12.21, -0.25 }, scan = { 0, -6, 46 }, mouth = { 0, 0, 58 }, ergo = { Gunner = 0.75, Loader = 0.85, Driver = 0.1, Commander = 1, Pilot = 0.1 } },
		{ id = "StandingSmall", name = "Standing Small Crew Member", model = "models/acf/core/c_standing_s.mdl", size_in = { 23.06, 24.4, 61.4 }, lo_in = { -11.53, -12.17, -0.25 }, scan = { 0, -5, 41 }, mouth = { 0, 2, 52 }, ergo = { Gunner = 0.65, Loader = 0.75, Driver = 0.1, Commander = 1, Pilot = 0.1 } },
	},
	turret = {
		drives = {
			{ id = "Horizontal", ID = "Turret-H", name = "Horizontal Turret", model = "models/acf/core/t_ring.mdl", size_in = { 96.5, 96.5, 10.5 }, lo_in = { -48.25, -48.25, -5.25 }, Mass = 30, Size = { Base = 60, Min = 2, Max = 512, Ratio = 0.1 }, Teeth = { Min = 12, Max = 2304 }, MassLimit = { Min = 16, Max = 1024 } },
			{ id = "Vertical", ID = "Turret-V", name = "Vertical Turret", model = "models/acf/core/t_trun.mdl", size_in = { 10.86, 22.71, 20.36 }, lo_in = { -5.22, -11.36, -10.18 }, Mass = 24, Size = { Base = 12, Min = 4, Max = 48, Ratio = 1 }, Teeth = { Min = 8, Max = 768 }, MassLimit = { Min = 16, Max = 256 } },
		},
		motors = {
			{ id = "Electric", ID = "Motor-ELC", name = "Electric Motor", model = "models/acf/core/t_drive_e.mdl", size_in = { 9.34, 9.34, 15.28 }, lo_in = { -4.67, -4.67, -7.59 }, Mass = 60, Speed = 720, Efficiency = 0.9, Accel = 2, ScaleLimit = { Min = 0.5, Max = 6 }, Teeth = { Base = 12, Min = 8, Max = 48 }, Torque = { Min = 20, Max = 400 } },
			{ id = "Hydraulic", ID = "Motor-HYD", name = "Hydraulic Motor", model = "models/acf/core/t_drive_h.mdl", size_in = { 11.34, 11.34, 20.18 }, lo_in = { -5.67, -5.67, -12.58 }, Mass = 80, Speed = 360, Efficiency = 0.98, Accel = 8, ScaleLimit = { Min = 0.5, Max = 6 }, Teeth = { Base = 12, Min = 8, Max = 48 }, Torque = { Min = 50, Max = 1000 } },
		},
		gyros = {
			{ id = "Single", ID = "1-Gyro", name = "Single Axis Turret Gyro", model = "models/bull/various/gyroscope.mdl", Mass = 75, IsDual = false },
			{ id = "Dual", ID = "2-Gyro", name = "Dual Axis Turret Gyro", model = "models/acf/core/t_gyro.mdl", size_in = { 12.46, 12.46, 4.64 }, lo_in = { -6.23, -6.23, -1.42 }, Mass = 150, IsDual = true },
		},
		autoloader = {
			model = "models/acf/autoloader_tractorbeam.mdl",
			ref_size = { 43.233333587646, 7.2349619865417, 7.2349619865417 },
			size_in = { 44.1, 13.45, 11.45 },
			lo_in = { -23.05, -6.72, -5.15 },
		},
	},
	containers = {
		ContainerMinSize = 6,
		ContainerMaxSize = 96,
	},
}
