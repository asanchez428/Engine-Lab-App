function S = engine_score(R, P, objective)
%ENGINE_SCORE  Score an engine build from physical results (not arbitrary points).
%   S = engine_score(R, P, objective)
%   objective: 'balanced' (default) | 'power' | 'economy' | 'survivor'
%
%   Four sub-scores (each 0-100) come from engineering limits:
%     Performance : V8 brake power vs a reference (or load delivered for economy)
%     Efficiency  : brake thermal efficiency, 15 % -> 0, 32 % -> 100
%     Thermal     : worst of coolant temperature (368 K -> 100, 395 K -> 0)
%                   and exhaust-gas temperature (1100 K -> 100, 1200 K -> 0)
%     Safety      : worst of knock index (0.7 -> 100, 1.0 -> 0) and
%                   peak pressure (75 bar -> 100, 100 bar -> 0)
%   The total is a weighted sum; failures (knock, overheating, over-pressure,
%   no net power) apply multiplicative penalties.

if nargin < 3, objective = 'balanced'; end
clamp = @(x) min(max(x, 0), 1);

Pref = 250;                       % reference V8 power [kW]
perfLabel = 'Performance';
switch objective
    case 'power',    w = [0.55 0.10 0.15 0.20];  Pref = 250;
    case 'economy',  w = [0.20 0.50 0.10 0.20];
    case 'survivor', w = [0.30 0.10 0.40 0.20];  Pref = 200;
    otherwise,       w = [0.30 0.30 0.20 0.20];
end

if strcmp(objective, 'economy')
    perf = 100*clamp(R.bmep/4.0);           % must still deliver 4 bar BMEP
    perfLabel = 'Load (4 bar)';
else
    perf = 100*clamp(R.Pb8/Pref);
end
eff    = 100*clamp((R.etaB - 0.15)/(0.32 - 0.15));
sCool  = clamp((395 - R.Tcool)/(395 - 368));
sExh   = clamp((1200 - R.Texh)/(1200 - 1100));
therm  = 100*min(sCool, sExh);
sKnock = clamp((1.0 - R.KI)/(1.0 - 0.7));
sPress = clamp((100 - R.pmax)/(100 - 75));
safe   = 100*min(sKnock, sPress);

sub = [perf eff therm safe];
total = sum(w.*sub);

flags = {};
if R.KI >= 1,                       flags{end+1} = 'KNOCK';          total = total*0.6; end
if R.Tcool > 388 || R.Texh > 1175,  flags{end+1} = 'OVERHEAT';       total = total*0.6; end
if R.pmax > 85,                     flags{end+1} = 'OVER-PRESSURE';  total = total*0.7; end
if R.Pb <= 0,                       flags{end+1} = 'NO NET POWER';   total = 0;         end
total = min(max(total, 0), 100);

if total >= 85, grade = 'A'; elseif total >= 70, grade = 'B';
elseif total >= 55, grade = 'C'; elseif total >= 40, grade = 'D'; else, grade = 'F'; end

tips = {};
if perf < 60 && ~strcmp(objective,'economy')
    tips{end+1} = 'More power: open the throttle, tick Performance cam, or raise the compression ratio.';
end
if strcmp(objective,'economy') && perf < 100
    tips{end+1} = 'Not enough load: open the throttle more until the engine delivers 4 bar BMEP.';
end
if eff < 60
    tips{end+1} = 'Low efficiency: keep the mixture near 14.7, spark near 20-25 degrees, and raise the compression ratio.';
end
if therm < 60
    if sCool <= sExh
        tips{end+1} = 'Coolant is running hot: tick Big radiator, or close the throttle a little.';
    else
        tips{end+1} = 'Exhaust is very hot: move the spark toward 20-25 degrees and keep the mixture near 14.7.';
    end
end
if safe < 60
    if sKnock <= sPress
        tips{end+1} = 'Knock risk: reduce the spark advance or the compression ratio (hot days make knock worse).';
    else
        tips{end+1} = 'Peak pressure is high: reduce the spark advance or the compression ratio.';
    end
end
if isempty(tips), tips{end+1} = 'Balanced build. Fine-tune the spark and mixture for the last few points.'; end

S.labels = {perfLabel, 'Efficiency', 'Thermal', 'Safety'};
S.sub = sub;  S.weights = w;  S.total = total;  S.grade = grade;
S.flags = flags;  S.tips = tips;  S.objective = objective;
end
