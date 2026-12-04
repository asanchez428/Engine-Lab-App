function D = engine_sweep(P, rpmList, progressFcn)
%ENGINE_SWEEP  Run the engine model over a range of speeds (a "dyno pull").
%   D = engine_sweep(P)                       1000:500:6000 rpm
%   D = engine_sweep(P, rpmList, progressFcn) progressFcn(fraction) is optional
%   All other operating conditions come from P.

if nargin < 2 || isempty(rpmList), rpmList = 1000:500:6000; end
if nargin < 3, progressFcn = []; end
n = numel(rpmList);
D.rpm = rpmList(:).';
fields = {'torque','hp','kW','bsfc','pmax','KI','Tcool','Texh','VE','etaB','bmep'};
for f = fields, D.(f{1}) = zeros(1, n); end
for i = 1:n
    Pi = P;  Pi.rpm = rpmList(i);
    R = engine_model(Pi);
    D.torque(i) = 8*R.Tb*0.73756;          % lb-ft (whole engine)
    D.hp(i)     = R.Pb8*1.341;             % hp
    D.kW(i)     = R.Pb8;
    D.bsfc(i)   = R.bsfc;      D.pmax(i)  = R.pmax;   D.KI(i)   = R.KI;
    D.Tcool(i)  = R.Tcool;     D.Texh(i)  = R.Texh;   D.VE(i)   = R.VE;
    D.etaB(i)   = R.etaB;      D.bmep(i)  = R.bmep;
    if ~isempty(progressFcn), progressFcn(i/n); end
end
end
