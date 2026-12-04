function P = engine_defaults()
%ENGINE_DEFAULTS  Hardware and default operating point for the 5.7 L (350 CID)
%   small-block V8 used in the Virtual Thermodynamics Lab.
%
%   DATA SOURCES
%   [MAN] = "Engine Mechanical - 5.7L" service manual (L31, 2001 Marine/
%           Industrial), Engine Mechanical Specifications, pp. 6-4 and 6-5,
%           and component description p. 6-164.
%   [ASM] = assumption / typical value NOT found in that manual - verify
%           against your own sources before quoting it in the report.
%
%   Units are SI unless noted. Crank angle theta = 0 deg is TDC at the start
%   of the intake stroke (gas-exchange TDC); 360 deg is firing TDC.

% ---------------- hardware ----------------
P.name   = '5.7 L (350 CID) small-block V8';
P.nCyl   = 8;                       % [MAN] V8
P.bore   = 0.10163;                 % [MAN] 101.63 mm (4.0012 in)
P.stroke = 0.08839;                 % [MAN] 88.39 mm (3.480 in)
P.CR     = 9.4;                     % [MAN] 9.4:1
P.rod    = 0.1448;                  % [ASM] 5.70 in - rod length is not in the manual
P.firingOrder = [1 8 4 3 6 5 7 2];  % [MAN] 1-8-4-3-6-5-7-2

% valve train: cam lobe lift x rocker ratio [MAN: lobe lift 6.97-7.07 mm
% intake, 7.20-7.30 mm exhaust (mid-points used); rocker ratio 1.5:1]
P.rocker = 1.5;                                  % [MAN]
P.Li = 0.00702*P.rocker;                         % intake valve lift, ~10.5 mm
P.Le = 0.00725*P.rocker;                         % exhaust valve lift, ~10.9 mm
P.Di = 0.0493;  P.De = 0.0381;                   % [ASM] valve head dia 1.94 / 1.50 in
P.ivo = -5;  P.idur = 225;                       % [ASM] cam timing is NOT in the manual:
P.evo = 490; P.edur = 235;                       %       intake 5 BTDC -> 40 ABDC, exhaust 50 BBDC -> 5 ATDC
P.Cd  = 0.70;                                    % [ASM] valve curtain-area discharge coefficient

% ---------------- operating point (user adjustable in the app) ----------------
P.rpm       = 3000;      % engine speed [rev/min]
P.MAP       = 101e3;     % intake manifold pressure [Pa] (wide-open throttle ~ ambient)
P.spark     = 30;        % spark advance [deg BTDC]
P.AFR       = 14.7;      % air/fuel mass ratio (stoichiometric gasoline ~14.7)
P.liftScale = 1.0;       % multiplier on valve lift (cam / head upgrade)
P.Tamb      = 298;       % ambient air temperature [K]
P.Tin       = P.Tamb + 12;   % intake charge temperature [K] (ambient + heat soak)
P.coolCap   = 1.0;       % cooling-system capacity multiplier (radiator / fan)

% ---------------- environment and sub-models [ASM] ----------------
P.Pex      = 105e3;      % exhaust manifold pressure [Pa]
P.Tex      = 900;        % exhaust manifold gas temperature [K] (used only for back-flow)
P.Twall    = 450;        % mean combustion-chamber wall temperature [K]
P.LHV      = 44e6;       % gasoline lower heating value [J/kg]
P.etaC     = 0.93;       % combustion efficiency
P.xRes     = 0.05;       % residual-gas mass fraction at IVC
P.wiebeA   = 5;          % Wiebe efficiency parameter
P.wiebeM   = 2;          % Wiebe shape factor
P.burnDur  = 55;         % 0-100 % burn duration [deg CA] at stoichiometric
P.htMult   = 1.8;        % multiplier on the Woschni-type wall heat transfer (calibration)

% knock (Douaud-Eyzat ignition-delay correlation, Livengood-Wu integral)
P.ON       = 91;         % fuel octane rating (pump premium, (R+M)/2)
P.knockCal = 0.229;      % calibration so the stock tune at 3000 rpm WOT is ~0.55

% cooling-system estimate (lumped, steady state)
P.kCool    = 1.6;        % coolant heat / cylinder-wall heat (ports, oil, friction)
P.UA0      = 1600;       % radiator conductance at 3000 rpm, capacity 1.0 [W/K]
P.Tthermo  = 363;        % thermostat temperature [K] (~90 C)
P.portLoss = 0.20;       % fraction of exhaust-gas temperature excess lost in the port

% ---------------- numerics ----------------
P.ncyc     = 5;          % cycles simulated (last one is reported)
P.dth      = 0.5;        % RK4 step [deg CA] (must divide 90 evenly)
end
