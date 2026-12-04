function [stage, blurb, story] = engine_phase(th, P, R)
%ENGINE_PHASE  Name and briefly explain what the engine is doing at each crank angle.
%   [stage, blurb, story] = engine_phase(th, P, R)
%     stage - short label (e.g. "COMBUSTION")
%     blurb - one short sentence (hover data-tips)
%     story - one or two sentences (animation narrator)
%   th may be a scalar or a vector of crank angles [deg, 0..720]. R must
%   contain liftI, liftE (mm, same length as th), ivc, thSpark, burnEff, thPmax, pmax.

n = numel(th);
stage = strings(1, n);  blurb = strings(1, n);  story = strings(1, n);
thS = R.thSpark;  thE = thS + R.burnEff;
for k = 1:n
    t = th(k);
    iOpen = R.liftI(k) > 0.05;
    eOpen = R.liftE(k) > 0.05;
    if iOpen && eOpen
        stage(k) = "OVERLAP";
        blurb(k) = "Both valves open: exhaust helps pull fresh charge in";
        story(k) = "Valve overlap: both valves are open, so leaving exhaust gas helps draw fresh mixture in.";
    elseif iOpen && t < 180
        stage(k) = "INTAKE";
        blurb(k) = "Piston falls; manifold pressure pushes fresh charge in";
        story(k) = "Intake: the piston moves down and manifold pressure pushes air and fuel into the cylinder.";
    elseif iOpen
        stage(k) = "INTAKE (LATE)";
        blurb(k) = "Piston rising but intake valve still open";
        story(k) = "Late intake: the piston is rising, but the valve is still open, so charge momentum keeps filling.";
    elseif eOpen && t < 540
        stage(k) = "BLOWDOWN";
        blurb(k) = "Exhaust valve opens early: high-pressure gas rushes out";
        story(k) = "Blowdown: the exhaust valve opens early and the high-pressure gas escapes.";
    elseif eOpen
        stage(k) = "EXHAUST";
        blurb(k) = "Piston rises and pushes burnt gas out";
        story(k) = "Exhaust: the rising piston pushes the burnt gas out of the cylinder.";
    elseif t >= thS && t < thE
        stage(k) = "COMBUSTION";
        blurb(k) = sprintf("Spark fired at %.0f deg BTDC: flame burns, pressure peaks", P.spark);
        story(k) = sprintf("Combustion: the spark fired %.0f deg before TDC; the flame releases heat and pressure peaks near %.0f bar.", P.spark, R.pmax);
    elseif t >= R.ivc && t < thS
        stage(k) = "COMPRESSION";
        blurb(k) = "Both valves closed: charge heats up as volume shrinks";
        story(k) = "Compression: both valves are closed and the piston squeezes the charge, raising pressure and temperature.";
    elseif t >= thE
        stage(k) = "EXPANSION";
        blurb(k) = "Hot gas pushes the piston down: this is the power stroke";
        story(k) = "Power stroke: hot, high-pressure gas pushes the piston down. This is where the work comes from.";
    else
        stage(k) = "TRANSITION";
        blurb(k) = "Valves opening or closing";
        story(k) = "Transition between strokes.";
    end
end
end
