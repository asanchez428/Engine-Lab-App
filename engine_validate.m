function T = engine_validate()
%ENGINE_VALIDATE  Quantitative validation evidence for the project report.
%   Runs the model at several RK4 step sizes and operating points and
%   reports (1) step-size independence, (2) mass and energy balance residuals,
%   (3) sanity checks of the new knock / thermal estimates, and (4) an
%   optional ideal-gas check against CoolProp.
%   Paste the printed tables into the Validation section of the report.

P0 = engine_defaults();
fprintf('\n=== Validation: %s ===\n', P0.name);

% ---- 1) step-size independence (WOT, 3000 rpm) ----
steps = [2 1 0.5 0.25];
rows = zeros(numel(steps), 7);
for i = 1:numel(steps)
    P = P0;  P.dth = steps(i);
    R = engine_model(P);
    rows(i,:) = [steps(i) R.imep R.pmax R.KI R.val.massErr R.val.energyErr R.val.cycleConv];
end
T = array2table(rows, 'VariableNames', ...
    {'dTheta_deg','IMEP_bar','Pmax_bar','KnockIdx','massErr','energyErr','cycleConv'});
disp(T);
ref = rows(end,2);
fprintf('IMEP change, 0.5 deg -> 0.25 deg : %.3f %%\n', 100*abs(rows(end-1,2)-ref)/ref);

% ---- 2) conservation across the operating map ----
fprintf('\nOperating-map conservation check (dTheta = 0.5 deg)\n');
fprintf('%8s %8s | %10s %10s\n','rpm','MAP kPa','massErr','energyErr');
for rpm = [1000 3000 6000]
    for MAP = [30 60 101]
        P = P0;  P.rpm = rpm;  P.MAP = MAP*1e3;
        R = engine_model(P);
        fprintf('%8d %8d | %10.2e %10.2e\n', rpm, MAP, R.val.massErr, R.val.energyErr);
    end
end

% ---- 3) physical sanity checks of the response to the controls ----
fprintf('\nTrend checks (each line should move in the physically expected direction)\n');
base = engine_model(P0);
P = P0; P.CR = 11;      r = engine_model(P);
fprintf('  CR 9.4 -> 11     : knock index %.2f -> %.2f (should rise), IMEP %.2f -> %.2f bar\n', base.KI, r.KI, base.imep, r.imep);
P = P0; P.spark = 15;   r = engine_model(P);
fprintf('  spark 30 -> 15   : peak p %.1f -> %.1f bar (should fall), exhaust T %.0f -> %.0f K (should rise)\n', base.pmax, r.pmax, base.Texh, r.Texh);
P = P0; P.rpm = 5000;   r = engine_model(P);
fprintf('  3000 -> 5000 rpm : coolant %.0f -> %.0f K (should rise), VE %.2f -> %.2f\n', base.Tcool, r.Tcool, base.VE, r.VE);
P = P0; P.Tamb = 315; P.Tin = 327; r = engine_model(P);
fprintf('  ambient 25 -> 42C: coolant %.0f -> %.0f K, knock %.2f -> %.2f (both should rise)\n', base.Tcool, r.Tcool, base.KI, r.KI);
P = P0; P.AFR = 18;     r = engine_model(P);
fprintf('  AFR 14.7 -> 18   : IMEP %.2f -> %.2f bar (lean misfire: should fall)\n', base.imep, r.imep);

% ---- 4) optional: ideal-gas assumption vs CoolProp real-fluid air ----
try
    Z = py.CoolProp.CoolProp.PropsSI('Z','T',310,'P',101e3,'Air');
    fprintf('\nCoolProp air compressibility at 310 K, 101 kPa : Z = %.5f\n', Z);
    Z2 = py.CoolProp.CoolProp.PropsSI('Z','T',700,'P',3e6,'Air');
    fprintf('CoolProp air compressibility at 700 K, 30 bar  : Z = %.5f  (ideal gas: 1)\n', Z2);
catch
    fprintf('\n(CoolProp via MATLAB-Python bridge not available; skipped.)\n');
end
end
