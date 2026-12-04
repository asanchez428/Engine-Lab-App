function R = engine_model(P)
%ENGINE_MODEL  Open-system (variable-mass) single-cylinder SI engine model.
%
%   Control volume = gas inside the cylinder. Mass crosses the boundary
%   through the intake and exhaust valves (compressible orifice flow, with
%   reverse flow allowed). The piston is crank-driven (slider-crank).
%
%   State y = [m; T; W; Qc; Qw; H; Mi; Me]   (all "per crank-degree" ODEs)
%     m  - cylinder gas mass [kg]            T  - gas temperature [K]
%     W  - cumulative boundary work int(p dV) [J]
%     Qc - cumulative combustion heat release [J]
%     Qw - cumulative wall heat loss [J]
%     H  - cumulative enthalpy carried IN by flows (signed) [J]
%     Mi, Me - cumulative mass into cylinder via intake / exhaust valve [kg]
%
%   Governing equations (ideal gas, u(T) with temperature-dependent cv):
%     dm/dt      = mdot_i + mdot_e
%     d(mu)/dt   = Qdot_c - Qdot_w - p dV/dt + sum(mdot_k * h_upstream,k)
%     =>  m cv dT/dt = Qdot_c - Qdot_w - p dV/dt + sum(mdot_k (h_up,k - u))
%
%   Post-processing adds: brake performance (Chen-Flynn friction), a knock
%   index (Livengood-Wu integral of the Douaud-Eyzat ignition delay), an
%   exhaust-gas temperature and a lumped coolant-temperature estimate.
%   No plotting or UI code lives here.

Rg = 287;  gF = 1.35;                       % gas constant, flow gamma
cvf = @(T) 718 + 0.21*(T-300);              % cv(T)  [J/kg/K]
uf  = @(T) 718*(T-300) + 0.105*(T-300).^2;  % u(T)   [J/kg]  (integral of cv)
hf  = @(T) uf(T) + Rg*T;                    % h(T)

w   = 2*pi*P.rpm/60;                        % crank speed [rad/s]
a   = P.stroke/2;   l = P.rod;
Ap  = pi*P.bore^2/4;
Vd  = Ap*P.stroke;  Vc = Vd/(P.CR-1);
Sp  = 2*P.stroke*P.rpm/60;                  % mean piston speed [m/s]
dth = P.dth;  n = round(720/dth);
dtPerDeg = (pi/180)/w;                      % seconds per crank degree
ivc = mod(P.ivo + P.idur, 720);
mfuel = 0;                                  % set at IVC (shared with rates)

% Mixture strength: rich mixtures leave fuel unburned (partly CO), lean
% mixtures burn slower and eventually misfire.
lam = P.AFR/14.7;
if lam < 1, fr = lam + 0.28*(1 - lam); else, fr = 1; end
if lam <= 1.1, gl = 1; else, gl = max(0.5, 1 - 1.5*(lam - 1.1)); end
heatFac = fr*gl;                            % fraction of fuel energy released
burnEff = P.burnDur*(1 + 2*max(0, lam - 1.05));   % burn duration [deg]
thS = 360 - P.spark;                        % start of combustion [deg]

[~, V0] = geometry(0);
y = [P.Pex*V0/(Rg*1000); 1000; 0; 0; 0; 0; 0; 0];  % start: exhaust residual
aux = zeros(n+1, 9);                        % [m T p mi mo V x Qcdot Qwdot]
ths = (0:n)*dth;

for c = 1:P.ncyc
    y(3:8) = 0;  m0 = y(1);  T0 = y(2);
    for i = 0:n-1
        th = i*dth;
        if th <= ivc && ivc < th + dth
            mfuel = y(1)*(1 - P.xRes)/(P.AFR + 1);   % port-injected charge
        end
        [k1, ax] = rates(th, y);
        aux(i+1,:) = [y(1) y(2) ax];
        k2 = rates(th + dth/2, y + dth/2*k1);
        k3 = rates(th + dth/2, y + dth/2*k2);
        k4 = rates(th + dth,   y + dth*k3);
        y  = y + dth/6*(k1 + 2*k2 + 2*k3 + k4);
    end
end
[~, ax] = rates(720, y);  aux(n+1,:) = [y(1) y(2) ax];

% ------------------------------------------------------------------
% Post-processing (last simulated cycle)
% ------------------------------------------------------------------
p = aux(:,3);  V = aux(:,6);  [~, ~, dVda] = geometry(ths);
R.th = ths;  R.m = aux(:,1);  R.T = aux(:,2);  R.p = p;  R.V = V;
R.mi = aux(:,4);  R.mo = aux(:,5);  R.x = aux(:,7);
R.Qcdot = aux(:,8);  R.Qwdot = aux(:,9);
R.liftI = valveLift(ths, P.ivo, P.idur, P.Li*P.liftScale)*1e3;   % mm
R.liftE = valveLift(ths, P.evo, P.edur, P.Le*P.liftScale)*1e3;   % mm
R.geo = struct('a',a,'rod',l,'bore',P.bore,'Vc',Vc,'Ap',Ap,'Vd',Vd);
R.mfuel = mfuel;  R.ivc = ivc;  R.burnEff = burnEff;  R.thSpark = thS;
R.lambda = lam;  R.heatFac = heatFac;

Wnet = y(3);
g = ths >= 180 & ths <= 540;
Wgross = trapz(V(g), p(g));
R.imep = Wnet/Vd/1e5;  R.imepG = Wgross/Vd/1e5;  R.pmep = -(Wnet-Wgross)/Vd/1e5;
[R.pmax, ip] = max(p);  R.pmax = R.pmax/1e5;  R.thPmax = ths(ip);
R.Tmax = max(R.T);

rhoMan = P.MAP/(Rg*P.Tin);
R.VE = y(7)/(rhoMan*Vd);                         % net intake-valve mass / ideal
R.etaI = Wnet/(mfuel*P.LHV);
fmep = (0.4 + 0.005*R.pmax + 0.09*Sp + 0.0009*Sp^2)*1e5;  % Chen-Flynn [Pa]
R.fmep = fmep/1e5;
R.bmep = R.imep - R.fmep;
Tb = R.bmep*1e5*Vd/(4*pi);  Pb = Tb*w;
R.Tb = Tb;  R.Pb = Pb/1e3;  R.Pb8 = P.nCyl*Pb/1e3;  R.Pi = Wnet*P.rpm/120/1e3;
if Pb > 0
    R.bsfc = mfuel*(P.rpm/120)/Pb*3.6e9;          % g/kWh
else
    R.bsfc = NaN;
end
R.etaB = Pb/(mfuel*P.LHV*P.rpm/120);

% Energy ledger for the last cycle [J]
R.E = struct('Qc',y(4),'W',y(3),'Qw',y(5),'Hnet',y(6), ...
             'dU', y(1)*uf(y(2)) - m0*uf(T0));

% Torque (gas torque on crank) and V8 superposition (identical cylinders)
R.Tq = p.*dVda(:);                                % N*m (column)
Tq1 = R.Tq(1:n).';                                % row vector, 1 x n
Tsum = zeros(1,n);  R.TqEach = zeros(P.nCyl, n);
shift = round(720/P.nCyl/dth);
for k = 0:P.nCyl-1
    R.TqEach(k+1,:) = circshift(Tq1, k*shift);
    Tsum = Tsum + R.TqEach(k+1,:);
end
R.TqSum = Tsum;
R.rip1 = (max(Tq1)-min(Tq1))/max(mean(Tq1),eps);
R.rip8 = (max(Tsum)-min(Tsum))/max(mean(Tsum),eps);

% ---------------- knock index (Livengood-Wu / Douaud-Eyzat) ----------------
% End gas is compressed isentropically from its state at IVC. Ignition delay
% tau [ms] = 17.68 (ON/100)^3.402 p[atm]^-1.7 exp(3800/T). Knock when the
% integral of dt/tau reaches 1 before the end gas is consumed (~90 % burned).
k0 = round(ivc/dth) + 1;
thEnd = thS + 0.772*burnEff;
k1 = min(n+1, round(thEnd/dth) + 1);
idx = k0:k1;
Tu  = R.T(k0)*(p(idx)/p(k0)).^((gF-1)/gF);
tau = 17.68*(P.ON/100)^3.402*(p(idx)/101325).^(-1.7).*exp(3800./Tu);   % ms
R.KI = P.knockCal*sum(dth*dtPerDeg*1000./tau);
R.TuMax = max(Tu);

% ---------------- exhaust gas temperature ----------------
mask = R.mo > 0;
if any(mask)
    TexCyl = sum(R.mo(mask).*R.T(mask))/sum(R.mo(mask));   % flow-weighted [K]
else
    TexCyl = R.T(end);
end
R.TexhCyl = TexCyl;
R.Texh = P.Tamb + (1 - P.portLoss)*(TexCyl - P.Tamb);       % manifold estimate

% ---------------- coolant temperature (lumped, steady state) ----------------
R.Qcool = P.kCool*y(5)*(P.rpm/120)*P.nCyl/1e3;              % kW to coolant
UA = P.UA0*P.coolCap*(P.rpm/3000)^0.3;                      % W/K
R.Tcool = max(P.Tthermo, P.Tamb + R.Qcool*1e3/UA);          % K

% Validation residuals
Qref = max(abs(y(4)), abs(y(3)));
R.val.massErr   = ((y(1)-m0) - (y(7)+y(8)))/m0;
R.val.energyErr = (R.E.dU - (R.E.Qc - R.E.Qw - R.E.W + R.E.Hnet))/Qref;
R.val.cycleConv = max(abs(y(2)-T0)/T0, abs(y(1)-m0)/m0);

% Warnings
wr = {};
if R.KI >= 1,     wr{end+1} = 'KNOCK: end gas auto-ignites. Retard spark, lower CR, cool the charge or enrich.'; end
if R.Tcool > 388, wr{end+1} = 'OVERHEAT: coolant above 115 C. Add cooling capacity or reduce load.'; end
if R.Texh > 1175, wr{end+1} = 'Exhaust gas above 900 C: valve / manifold damage risk.'; end
if R.pmax > 85,   wr{end+1} = 'Peak pressure > 85 bar: exceeds structural limit.'; end
if R.Tmax > 3000, wr{end+1} = 'Peak gas temperature > 3000 K: ideal-gas model unreliable (dissociation).'; end
if P.AFR < 11 || P.AFR > 17.5, wr{end+1} = 'AFR outside practical flammability range (11-17.5).'; end
if R.Pb <= 0,     wr{end+1} = 'Brake power <= 0: engine cannot sustain this operating point.'; end
if abs(R.val.energyErr) > 1e-3, wr{end+1} = 'Energy-balance residual > 0.1 %: reduce step size.'; end
if R.val.cycleConv > 0.02, wr{end+1} = 'Cycle not converged (>2 %): increase number of cycles.'; end
if P.MAP < P.Pex*0.25, wr{end+1} = 'Very low MAP: heavy back-flow / unstable combustion expected.'; end
R.warn = wr;

% Stage labels and short explanations for every crank-angle sample
[R.stage, R.blurb, R.story] = engine_phase(ths, P, R);

% ==================================================================
%  Nested helpers (share P, mfuel, constants)
% ==================================================================
    function [x, Vv, dVda] = geometry(th)
        al = th*pi/180;
        s  = sqrt(l^2 - a^2*sin(al).^2);
        x  = a + l - (a*cos(al) + s);              % piston distance below TDC
        Vv = Vc + Ap*x;
        dVda = Ap*(a*sin(al) + a^2*sin(al).*cos(al)./s);   % dV/d(alpha) [m^3/rad]
    end

    function [dy, axo] = rates(th, yy)
        m = yy(1);  T = yy(2);
        [x, Vv, dVda_] = geometry(th);
        dVdt = dVda_*w;
        pp = m*Rg*T/Vv;
        Li = valveLift(th, P.ivo, P.idur, P.Li*P.liftScale);
        Le = valveLift(th, P.evo, P.edur, P.Le*P.liftScale);
        CdAi = P.Cd*min(pi*P.Di*Li, pi*P.Di^2/4);
        CdAe = P.Cd*min(pi*P.De*Le, pi*P.De^2/4);
        mi = orifice(CdAi, P.MAP, P.Tin, pp, T, gF, Rg);   % + into cylinder
        if mi >= 0, hi = hf(P.Tin); else, hi = hf(T); end
        mo = orifice(CdAe, pp, T, P.Pex, P.Tex, gF, Rg);   % + out of cylinder
        if mo >= 0, he = hf(T); else, he = hf(P.Tex); end
        me = -mo;
        % Wiebe heat release
        dxb = 0;
        if th >= thS && th <= thS + burnEff
            z = (th - thS)/burnEff;
            dxb = P.wiebeA*(P.wiebeM+1)/burnEff * z^P.wiebeM * exp(-P.wiebeA*z^(P.wiebeM+1));
        end
        Qc = mfuel*P.LHV*P.etaC*heatFac*dxb*(180/pi)*w;    % [W]
        % Woschni-type convective wall loss
        hc = P.htMult*3.26*P.bore^-0.2*(pp/1e3)^0.8*T^-0.55*(2.28*Sp)^0.8;
        Aw = 2*Ap + pi*P.bore*(x + Vc/Ap);
        Qw = hc*Aw*(T - P.Twall);                          % [W]
        dm = mi + me;
        dT = (Qc - Qw - pp*dVdt + mi*(hi - uf(T)) + me*(he - uf(T)))/(m*cvf(T));
        dy = dtPerDeg*[dm; dT; pp*dVdt; Qc; Qw; mi*hi + me*he; mi; me];
        axo = [pp mi mo Vv x Qc Qw];
    end
end

% ------------------------------------------------------------------
function L = valveLift(th, op, dur, Lmax)
% Smooth sin^2 lift profile; zero outside [op, op+dur] (mod 720).
x = mod(th - op, 720);
L = Lmax*sin(pi*min(x, dur)/dur).^2 .* (x < dur);
end

function md = orifice(CdA, pu, Tu, pd, Td, g, Rg)
% Compressible orifice flow, positive from "u" to "d"; reverses if pd > pu.
if CdA <= 0, md = 0; return; end
if pu >= pd
    md = nozzle(CdA, pu, Tu, pd, g, Rg);
else
    md = -nozzle(CdA, pd, Td, pu, g, Rg);
end
end

function m = nozzle(CdA, p0, T0, p, g, Rg)
pr = max(p/p0, 0);
crit = (2/(g+1))^(g/(g-1));
if pr <= crit      % choked
    m = CdA*p0/sqrt(Rg*T0)*sqrt(g)*(2/(g+1))^((g+1)/(2*(g-1)));
else
    m = CdA*p0/sqrt(Rg*T0)*sqrt(2*g/(g-1)*(pr^(2/g) - pr^((g+1)/g)));
end
end
