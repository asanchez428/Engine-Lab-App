function M = engine_map(P, rpmList, sparkList, progressFcn)
%ENGINE_MAP  Brake power and knock index over a grid of engine speed and spark advance.
%   M = engine_map(P) uses 7 speeds x 8 spark settings. All other operating
%   conditions come from P. M.hp and M.KI are (spark x rpm) matrices.

if nargin < 2 || isempty(rpmList),   rpmList = [1500 2250 3000 3750 4500 5250 6000]; end
if nargin < 3 || isempty(sparkList), sparkList = 10:5:45; end
if nargin < 4, progressFcn = []; end
nr = numel(rpmList);  ns = numel(sparkList);
M.rpm = rpmList(:).';  M.spark = sparkList(:);
M.hp = zeros(ns, nr);  M.KI = zeros(ns, nr);
k = 0;
for j = 1:nr
    for i = 1:ns
        Pi = P;  Pi.rpm = rpmList(j);  Pi.spark = sparkList(i);
        R = engine_model(Pi);
        M.hp(i,j) = R.Pb8*1.341;
        M.KI(i,j) = R.KI;
        k = k + 1;
        if ~isempty(progressFcn), progressFcn(k/(nr*ns)); end
    end
end
end
