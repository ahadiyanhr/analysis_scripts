%% BTC_RTD_ADE.m
% Washout breakthrough curves (BTC), residence-time distributions (RTD) and
% 1-D ADE fits for the bare and biofilm micromodels, in one script.
%
% Tracer files are 2 x nT cells: row 1 = snapshot time (s), row 2 = 2-D
% concentration map.
%
% Steps:
%   1. find the tracer tests (biofilm folders + bare folder)
%   2. Q from the velocity field, flux-weighted outlet C*(t), PV and moments
%   3. pooled curve per experiment type (bare runs stay separate per Q)
%   4. ADE fit of every run and every pooled curve -> Pe, D_L, alpha_L
%   5. save every run and every pooled curve (CSV + MAT) for later analysis
%   6. plot the pooled BTC and RTD of every experiment type with their ADE fits
%
% ADE model (flux-averaged outlet, washout of an initially full domain):
%   C*(t) = 1 - F(t/t0; Pe)
%   F(T)  = 1/2 erfc((1-T) sqrt(Pe/4T)) + 1/2 exp(Pe) erfc((1+T) sqrt(Pe/4T))
%   fitted: t0 = L/v and Pe = v L / D_L

clear; clc; close all;


%% 1. Settings

% --- data ---
folders.cP      = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\20260212 - cP (1st)';
folders.cQ_high = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\20260730 - cQhigh (1st)';
folders.cQ_low  = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\all cQlow PSS';
% FIX: one folder per bare model; the field name (Low / High) is its tag.
% Delete a line to skip that bare model.
bareFolders.Low  = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulation\0 - Simulations data\cQlow - bare model (no biofilm)';
bareFolders.High = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulation\0 - Simulations data\cQhigh - bare model (no biofilm)';   % FIX: check this path

tracerSubfolder     = 'Conservative Transport';   % cP and cQ folders
bareTracerSubfolder = 'Conservative Transport';   % bare folders (falls back to the main folder)

% Tracer times (hr) per condition: 'all' or a list
useTimes.cP      = [123 124 128 129];
useTimes.cQ_high = [13 14 15 16];
useTimes.cQ_low  = [16 17 152 153];

% Nominal Q, only to compare with the field Q: [time (hr), Q (uL/min)]
Qnominal.cP      = [123, 0.72];
Qnominal.cQ_high = [0, 11.28];
Qnominal.cQ_low  = [0, 0.94];
QnominalBare.Low  = 0.94;
QnominalBare.High = 11.28;

% --- geometry and tracer ---
pixelSize = 6e-6;    % m
depth     = 30e-6;   % m
C0        = 1;       % initial concentration in the domain

% Pore volume for PV = Q t / Vp
%   'all'             -> every non-grain pixel
%   'biofilmExcluded' -> biofilm pixels count by their water fraction B
poreVolumeMode = 'all';

% FIX: clean zone at the reactor front. The script takes the outlet as the
% last row, so the inlet is the first row and the strip is the first rows.
%   'none'    : whole domain, as before
%   'exclude' : BTC of the section downstream of the strip. Outlet stays at
%               the last row; the curve at the strip boundary is the input,
%               so its moments are subtracted and the ADE fit convolves the
%               model with it (the strip is not a clean step input).
%   'only'    : BTC of the strip alone, read at the strip boundary
cleanZoneMode = 'exclude';
% FIX: strip length as a fraction (0 to 1) of the reactor length, from the inlet
cleanZone.cP      = 0;
cleanZone.cQ_high = 0.2;
cleanZone.cQ_low  = 0.24;
cleanZone.bare    = 0;   % both bare runs (set 0 to keep them whole)

% --- ADE fit ---
L  = 2700 * 6e-6;          % m, travel length (whole image); 15e-3 for the porous section only
Dm = 1e-9;                 % m^2/s, tracer diffusion (for comparison only)
fitWeighting = 'linear';   % 'linear' (main drop) or 'log' (tail)
minCforLog   = 1e-4;       % points below this are ignored in 'log' mode

% --- checks ---
maxFluxVariation  = 0.05;  % Q differs by >5% between cross-sections
maxQmismatch      = 0.05;  % nominal and field Q differ by >5%
maxSpacingPV      = 0.25;  % snapshots further apart than this in the main drop
maxPeDisagreement = 0.20;  % fitted and moment Pe differ by >20%

% --- pooled curves ---
pooledBare   = true;       % each bare run (low Q, high Q) as its own pooled curve
pooledSpread = 'std';      % band around the pooled mean: 'minmax', 'std' or 'none'
plotRangePV  = 4;          % pooled PV grid and x axis of the plots

% --- output ---
outFolder     = fullfile(pwd, 'BTC_RTD_ADE_results');
saveFigures   = true;
figResolution = 300;       % dpi; 150 is enough while testing
showFigures   = true;      % FIX: keep the figures open in MATLAB after the run

% Cache: the tracer files hold every 2-D snapshot, but only the outlet row
% and the domain mean are used. The first run saves those small curves;
% later runs read them unless the tracer file is newer.
useCache    = true;
cacheFolder = fullfile(pwd, 'BTC_cache');

% --- plot style ---
% one fixed color per experiment type, black for the bare models
typeColor.cP      = [0.0000 0.2667 0.5333];   % dark blue
typeColor.cQ_high = [0.7333 0.3333 0.4000];   % rose
typeColor.cQ_low  = [0.8667 0.6667 0.2000];   % gold
typeColor.bare    = [0 0 0];                  % black

% bare models: black, line style by flow rate (ADE fit line)
bareStyle.Low  = ':';
bareStyle.High = '--';

% FIX: line style of the ADE fit per biofilm type (low Q dotted, high Q dashed,
% the same code as the bare models)
typeStyle.cP      = '-';
typeStyle.cQ_high = '--';
typeStyle.cQ_low  = ':';

% marker of the pooled data, per group (bare groups are 'bareLow', 'bareHigh')
groupMarker.cP       = 'o';
groupMarker.cQ_high  = 's';
groupMarker.cQ_low   = '^';
groupMarker.bareLow  = 'd';
groupMarker.bareHigh = 'v';
markerStep = 10;           % every Nth point of the pooled curve as a marker

typeLabel.cP      = 'cP';
typeLabel.cQ_high = 'cQ_{high}';
typeLabel.cQ_low  = 'cQ_{low}';

fmt.figSize     = [7 6];   % in
fmt.fontSize    = 12;
fmt.legFontSize = 12;
fmt.visible     = showFigures;

xPV = 'Dimensionless Time (\theta)';   % FIX: theta = Qt/V_p = PV
yC  = 'Normalized Concentration, C/C_0';

% fit settings passed to fitAdeCurve
opt.L                 = L;
opt.Dm                = Dm;
opt.fitWeighting      = fitWeighting;
opt.minCforLog        = minCforLog;
opt.maxPeDisagreement = maxPeDisagreement;


%% 2. Find the tracer tests

runs = struct('label', {}, 'name', {}, 'type', {}, 'group', {}, 'tracerFile', {}, ...
              'biomassFile', {}, 'velXFile', {}, 'velYFile', {}, 'Qnominal', {}, ...
              'color', {}, 'lineStyle', {}, 'time', {}, 'cleanFrac', {});   % FIX

typeNames = {'cP', 'cQ_high', 'cQ_low'};

for iType = 1:numel(typeNames)
    typeName     = typeNames{iType};
    flowFolder   = folders.(typeName);
    tracerFolder = fullfile(flowFolder, tracerSubfolder);

    if ~isfolder(tracerFolder)
        warning('No tracer folder for %s: %s', typeName, tracerFolder);
        continue
    end

    velXFiles = listFiles(flowFolder, 'Ufx');
    velYFiles = listFiles(flowFolder, 'Ufy');
    bioFiles  = listFiles(flowFolder, 'biomass');
    velXTimes = timeFromFlowName(velXFiles);
    velYTimes = timeFromFlowName(velYFiles);
    bioTimes  = timeFromFlowName(bioFiles);

    tracerFiles = listFiles(tracerFolder, 'C_');

    for iFile = 1:numel(tracerFiles)
        tracerTime = timeFromTracerName(tracerFiles{iFile});
        if isnan(tracerTime)
            continue
        end

        selected = useTimes.(typeName);
        if ~ischar(selected) && ~ismember(tracerTime, selected)
            continue
        end

        % latest velocity field at or before the tracer time
        earlier = find(velXTimes <= tracerTime);
        if isempty(earlier)
            fprintf('Skipped %s: no velocity field before %g hr\n', tracerFiles{iFile}, tracerTime);
            continue
        end
        [flowTime, k] = max(velXTimes(earlier));
        iVelX = earlier(k);
        iVelY = find(velYTimes == flowTime, 1);
        iBio  = find(bioTimes  == flowTime, 1);
        if isempty(iVelY)
            fprintf('Skipped %s: no Ufy file for T%g\n', tracerFiles{iFile}, flowTime);
            continue
        end

        QnominalTable = Qnominal.(typeName);
        row = find(QnominalTable(:, 1) == tracerTime, 1);
        if isempty(row)
            QnominalRun = NaN;
            fprintf('No nominal Q for %s at %g hr (add a row to Qnominal.%s)\n', ...
                    typeName, tracerTime, typeName);
        else
            QnominalRun = QnominalTable(row, 2);
        end

        n = numel(runs) + 1;
        runs(n).label      = sprintf('%s, t = %g hr', strrep(typeName, '_', ' '), tracerTime);
        runs(n).name       = sprintf('%s, %g hr', typeLabel.(typeName), tracerTime);   % legend text
        runs(n).type       = typeName;
        runs(n).group      = typeName;
        runs(n).tracerFile = fullfile(tracerFolder, tracerFiles{iFile});
        runs(n).velXFile   = fullfile(flowFolder, velXFiles{iVelX});
        runs(n).velYFile   = fullfile(flowFolder, velYFiles{iVelY});
        runs(n).biomassFile = '';
        if ~isempty(iBio)
            runs(n).biomassFile = fullfile(flowFolder, bioFiles{iBio});
        end
        runs(n).Qnominal  = QnominalRun;
        runs(n).time      = tracerTime;
        runs(n).color     = typeColor.(typeName);
        runs(n).lineStyle = typeStyle.(typeName);   % FIX
        runs(n).cleanFrac = cleanFraction(cleanZone, typeName);   % FIX

        fprintf('%-28s uses %s\n', tracerFiles{iFile}, velXFiles{iVelX});
    end
end

% Bare runs: one per folder in bareFolders.
% FIX: the folder's field name (Low / High) is the tag. If a folder holds
% more than one file of a kind, the Low/High tag in the file name picks it.
bareTags = fieldnames(bareFolders);

for iBare = 1:numel(bareTags)
    tag        = bareTags{iBare};   % 'Low' or 'High'
    thisFolder = bareFolders.(tag);

    if ~isfolder(thisFolder)
        warning('No bare folder for %s Q: %s', lower(tag), thisFolder);
        continue
    end

    tracerFolder = fullfile(thisFolder, bareTracerSubfolder);
    if ~isfolder(tracerFolder)
        tracerFolder = thisFolder;   % tracer files sit in the main folder
    end

    bareTracers = listFiles(tracerFolder, 'C_');
    bareVelX    = listFiles(thisFolder, 'Ufx');
    bareVelY    = listFiles(thisFolder, 'Ufy');
    bareBio     = listFiles(thisFolder, 'biomass');
    iTracer = matchFile(bareTracers, tag);
    iVelX   = matchFile(bareVelX, tag);
    iVelY   = matchFile(bareVelY, tag);
    iBio    = matchFile(bareBio,  tag);

    if isempty(iTracer) || isempty(iVelX) || isempty(iVelY)
        fprintf('Skipped bare %s Q: no tracer/Ufx/Ufy set in %s\n', lower(tag), thisFolder);
        continue
    end

    QnominalRun = NaN;
    if isfield(QnominalBare, tag)
        QnominalRun = QnominalBare.(tag);
    end

    n = numel(runs) + 1;
    runs(n).label      = sprintf('Bare, %s Q', lower(tag));
    runs(n).name       = runs(n).label;
    runs(n).type       = 'bare';
    runs(n).group      = ['bare' tag];   % 'bareLow' / 'bareHigh', never pooled together
    runs(n).tracerFile = fullfile(tracerFolder, bareTracers{iTracer});
    runs(n).velXFile   = fullfile(thisFolder, bareVelX{iVelX});
    runs(n).velYFile   = fullfile(thisFolder, bareVelY{iVelY});
    runs(n).biomassFile = '';
    if ~isempty(iBio)
        runs(n).biomassFile = fullfile(thisFolder, bareBio{iBio});
    end
    runs(n).Qnominal = QnominalRun;
    runs(n).time     = NaN;
    runs(n).color    = typeColor.bare;
    if isfield(bareStyle, tag)
        runs(n).lineStyle = bareStyle.(tag);   % ':' low Q, '--' high Q
    else
        runs(n).lineStyle = '-.';
    end
    runs(n).cleanFrac = cleanFraction(cleanZone, 'bare');   % FIX

    fprintf('%-28s uses %s  (bare, %s Q)\n', bareTracers{iTracer}, bareVelX{iVelX}, lower(tag));
end

if isempty(runs)
    error('No tracer tests found. Check the folders in Section 1.');
end
fprintf('\n%d tracer tests found.\n', numel(runs));


%% 3. BTC and RTD of each test

timer = tic;   % FIX: time each step, to see where the run time goes

if useCache && ~isfolder(cacheFolder)
    mkdir(cacheFolder);
end

% FIX: velocity and biomass maps stay in memory, so runs that share a
% field do not load it again from the network drive
fieldCache = containers.Map();

results = [];

for iRun = 1:numel(runs)
    run = runs(iRun);
    fprintf('\n--- %s ---\n', run.label);

    % velocity field and measured Q
    Ux = loadCached(fieldCache, run.velXFile);   % FIX
    Uy = loadCached(fieldCache, run.velYFile);   % FIX
    [nRows, nCols] = size(Ux);
    isFluid = ~isnan(Ux) & ~isnan(Uy);

    UxZero = Ux;
    UxZero(isnan(UxZero)) = 0;
    fluxPerRow    = depth * pixelSize * sum(UxZero, 2);   % m^3/s through each row
    Qfield        = median(fluxPerRow);
    fluxVariation = std(fluxPerRow) / abs(Qfield);

    if Qfield <= 0
        warning('%s: net flux is not positive along the rows. Check the flow direction.', run.label);
    end
    if fluxVariation > maxFluxVariation
        warning('%s: flux varies by %.1f%% between rows.', run.label, 100 * fluxVariation);
    end

    QfieldULmin = Qfield * 1e9 * 60;
    fprintf('Q from velocity field: %.3f uL/min\n', QfieldULmin);
    if ~isnan(run.Qnominal)
        mismatch = abs(run.Qnominal - QfieldULmin) / QfieldULmin;
        fprintf('Q nominal:             %.3f uL/min (%.1f%% off)\n', run.Qnominal, 100 * mismatch);
        if mismatch > maxQmismatch
            warning('%s: nominal Q is %.1f%% off the field Q.', run.label, 100 * mismatch);
        end
    end

    % FIX: region analysed after the clean-zone cut (Q above uses the full field)
    [inRegion, inletRow, outletRow, nCut] = cleanZoneRegion(nRows, nCols, run.cleanFrac, cleanZoneMode);
    if ~any(inRegion(:) & isFluid(:))
        warning('%s: nothing left after the clean-zone cut. Skipped.', run.label);
        continue
    end
    isFluidRegion = isFluid & inRegion;
    Lrun = L * nnz(any(inRegion, 2)) / nRows;   % FIX: travel length of the region
    fprintf('Clean zone: %s, %.2f of the length (%d rows), L = %.2f mm\n', ...
            cleanZoneMode, run.cleanFrac, nCut, Lrun * 1e3);

    % outlet weights: streamwise velocity in the outlet row, no backflow
    % FIX: the outlet row is the strip boundary in 'only' mode
    outletVelocity = rowWeights(Ux, outletRow);
    inletVelocity  = [];
    if ~isempty(inletRow)
        inletVelocity = rowWeights(Ux, inletRow);   % FIX: input plane in 'exclude' mode
    end

    % pore volume (FIX: of the region only)
    pixelVolume = pixelSize^2 * depth;
    VpAll = nnz(isFluidRegion) * pixelVolume;

    VpBiofilmExcluded = NaN;
    if ~isempty(run.biomassFile) && isfile(run.biomassFile)
        B = loadCached(fieldCache, run.biomassFile);   % FIX
        B = B(1:nRows, 1:nCols);
        fluidFraction = double(isFluid);
        isBiofilm = isFluid & ~isnan(B) & B < 1;
        fluidFraction(isBiofilm) = B(isBiofilm);
        VpBiofilmExcluded = sum(fluidFraction(inRegion)) * pixelVolume;   % FIX
    end

    if strcmp(poreVolumeMode, 'all') || strcmp(run.type, 'bare')
        Vp = VpAll;
    else
        Vp = VpBiofilmExcluded;
    end
    if isnan(Vp) || Vp <= 0
        Vp = VpAll;   % no biomass file
    end

    tau = Vp / Qfield;
    fprintf('Pore volume: %.3f uL, tau = %.1f s\n', Vp * 1e9, tau);

    % outlet concentration over time
    % FIX: from the cache when the tracer file has not changed since
    [~, tracerBase] = fileparts(run.tracerFile);
    [~, velBase]    = fileparts(run.velXFile);
    % FIX: the cut is part of the cache name, so each cut has its own cache
    cutTag    = sprintf('%s%d', cleanZoneMode, nCut);
    cacheFile = fullfile(cacheFolder, sprintf('%s__%s__%s__%s.mat', run.group, tracerBase, velBase, cutTag));

    if useCache && isCacheFresh(cacheFile, run.tracerFile)
        S = load(cacheFile);
        t = S.t;  Coutlet = S.Coutlet;  Cresident = S.Cresident;  Cdomain = S.Cdomain;
        Cinlet = S.Cinlet;   % FIX
        fprintf('Outlet curve read from the cache\n');
    else
        [t, Coutlet, Cresident, Cdomain, Cinlet] = readOutletCurves(run.tracerFile, ...
            outletRow, outletVelocity, inletRow, inletVelocity, isFluidRegion, nRows, nCols);   % FIX
        if useCache
            save(cacheFile, 't', 'Coutlet', 'Cresident', 'Cdomain', 'Cinlet');
        end
    end

    % add the starting state if the file does not have it
    if t(1) > 0
        t         = [0, t];
        Coutlet   = [C0, Coutlet];
        Cresident = [C0, Cresident];
        Cdomain   = [C0, Cdomain];
        if ~isempty(Cinlet)
            Cinlet = [C0, Cinlet];   % FIX
        end
    end

    % pore volumes and moments
    Cstar = Coutlet / C0;
    Cin   = Cinlet / C0;   % FIX: [] unless 'exclude' cuts a strip
    PV    = Qfield * t / Vp;

    % FIX: moments of the region; in 'exclude' mode the input moments at the
    % strip boundary are subtracted (means and variances add in series)
    [tMean, sigma2] = sectionMoments(t, Cstar, Cin, run.label);
    sigma2Theta = sigma2 / tMean^2;
    PeMoment    = 2 / sigma2Theta;

    PV95 = pvWhereCrosses(PV, Cstar, 0.95);
    PV50 = pvWhereCrosses(PV, Cstar, 0.50);
    PV05 = pvWhereCrosses(PV, Cstar, 0.05);

    % RTD between snapshots: E = -dC*/dPV
    PVmid = (PV(1:end-1) + PV(2:end)) / 2;
    E     = -diff(Cstar) ./ diff(PV);

    % checks
    if Cstar(end) > 1e-3
        warning('%s: C* is still %.1e at the last snapshot; the tail is cut off.', run.label, Cstar(end));
    end

    inDrop = find(PV >= PV95 & PV <= PV05);
    spacingInDrop = NaN;
    if ~isempty(inDrop)
        inDrop = max(inDrop(1) - 1, 1) : min(inDrop(end) + 1, numel(PV));
        spacingInDrop = max(diff(PV(inDrop)));
    end
    if spacingInDrop > maxSpacingPV
        warning('%s: snapshots are %.2f PV apart in the main drop; save more between %.2f and %.2f PV.', ...
                run.label, spacingInDrop, PV95, PV05);
    end

    massOut = Qfield * trapz(t, Coutlet);
    if ~isempty(Cinlet)
        massOut = Qfield * trapz(t, Coutlet - Cinlet);   % FIX: net mass leaving the region
    end
    massLost    = VpAll * (Cdomain(1) - Cdomain(end));
    massBalance = massOut / massLost;
    if abs(massBalance - 1) > 0.05
        warning('%s: outlet and domain mass differ by %.1f%%.', run.label, 100 * abs(massBalance - 1));
    end

    fprintf('t_mean = %.1f s, t_mean/tau = %.3f, sigma2_theta = %.3f, Pe = %.1f\n', ...
            tMean, tMean / tau, sigma2Theta, PeMoment);
    fprintf('C* = 0.95 / 0.50 / 0.05 at %.2f / %.2f / %.2f PV\n', PV95, PV50, PV05);
    fprintf('Mass balance = %.3f\n', massBalance);

    r = struct();
    r.label         = run.label;
    r.name          = run.name;
    r.type          = run.type;
    r.group         = run.group;
    r.time          = run.time;
    r.color         = run.color;
    r.lineStyle     = run.lineStyle;
    r.Qfield        = QfieldULmin;
    r.Qnominal      = run.Qnominal;
    r.Vp            = Vp * 1e9;
    r.VpBioExcl     = VpBiofilmExcluded * 1e9;
    r.tau           = tau;
    r.t             = t;
    r.PV            = PV;
    r.Cstar         = Cstar;
    r.Cresident     = Cresident / C0;
    r.Cdomain       = Cdomain / C0;
    r.PVmid         = PVmid;
    r.E             = E;
    r.tMean         = tMean;
    r.tMeanOverTau  = tMean / tau;
    r.sigma2Theta   = sigma2Theta;
    r.Pe            = PeMoment;
    r.PV95          = PV95;
    r.PV50          = PV50;
    r.PV05          = PV05;
    r.spacingInDrop = spacingInDrop;
    r.massBalance   = massBalance;
    r.cleanFrac     = run.cleanFrac;   % FIX
    r.Lfit          = Lrun;            % FIX: m
    r.Cinlet        = Cin;             % FIX: input curve at the strip boundary ([] if none)

    results = [results, r]; %#ok<AGROW>
end
clear fieldCache   % free the maps
fprintf('\n[BTC and RTD: %.0f s]\n', toc(timer));


%% 4. Pooled curve per experiment type

pooled = struct('type', {}, 'group', {}, 'n', {}, 'times', {}, 'PV', {}, ...
                'Cmean', {}, 'Clow', {}, 'Chigh', {}, 'color', {}, 'lineStyle', {}, ...
                'marker', {}, 'name', {}, 'CinMean', {});   % FIX: pooled input curve
pooledPV = linspace(0, plotRangePV, 400);

% biofilm types listed in useTimes, then each bare run on its own
typeList   = fieldnames(useTimes);
isUsed     = ~cellfun(@isempty, struct2cell(useTimes));
poolGroups = typeList(isUsed)';
if pooledBare
    bareGroups = unique({results(strcmp({results.type}, 'bare')).group}, 'stable');
    poolGroups = [poolGroups, bareGroups];
end

for iGroup = 1:numel(poolGroups)
    group = poolGroups{iGroup};
    idx = find(strcmp({results.group}, group));
    if isempty(idx)
        continue
    end

    % every run on the same PV grid
    hasInlet = ~isempty(results(idx(1)).Cinlet);   % FIX
    Cgrid    = nan(numel(idx), numel(pooledPV));
    CinGrid  = nan(numel(idx), numel(pooledPV));   % FIX
    for j = 1:numel(idx)
        r = results(idx(j));
        [PVsorted, keep] = unique(r.PV);   % interp1 needs increasing PV
        Cgrid(j, :) = interp1(PVsorted, r.Cstar(keep), pooledPV, 'linear', NaN);
        if hasInlet
            CinGrid(j, :) = interp1(PVsorted, r.Cinlet(keep), pooledPV, 'linear', NaN);   % FIX
        end
    end

    % average only where every run has data
    allCovered = all(~isnan(Cgrid), 1);
    if hasInlet
        allCovered = allCovered & all(~isnan(CinGrid), 1);   % FIX
    end
    Cmean = mean(Cgrid, 1);
    switch pooledSpread
        case 'minmax'
            Clow  = min(Cgrid, [], 1);
            Chigh = max(Cgrid, [], 1);
        case 'std'
            Clow  = Cmean - std(Cgrid, 0, 1);
            Chigh = Cmean + std(Cgrid, 0, 1);
        otherwise
            Clow  = Cmean;
            Chigh = Cmean;
    end
    Cmean(~allCovered) = NaN;
    Clow(~allCovered)  = NaN;
    Chigh(~allCovered) = NaN;

    first = results(idx(1));
    n = numel(pooled) + 1;
    pooled(n).type      = first.type;
    pooled(n).group     = group;
    pooled(n).n         = numel(idx);
    pooled(n).times     = [results(idx).time];
    pooled(n).PV        = pooledPV;
    pooled(n).Cmean     = Cmean;
    pooled(n).Clow      = Clow;
    pooled(n).Chigh     = Chigh;
    pooled(n).CinMean   = [];   % FIX
    if hasInlet
        CinMean = mean(CinGrid, 1);
        CinMean(~allCovered) = NaN;
        pooled(n).CinMean = CinMean;
    end
    pooled(n).color     = first.color;
    pooled(n).lineStyle = first.lineStyle;
    if isfield(groupMarker, group)
        pooled(n).marker = groupMarker.(group);
    else
        pooled(n).marker = 'o';
    end
    if strcmp(first.type, 'bare')
        pooled(n).name = first.name;
    else
        pooled(n).name = typeLabel.(group);
    end
end


%% 5. ADE fits

timer = tic;

% 5a. single runs
fits = [];

for i = 1:numel(results)
    r = results(i);
    fprintf('\n--- ADE fit: %s ---\n', r.label);

    % start from the moments: t0 = first moment, sigma2_theta = 2/Pe
    % FIX: travel length and input curve of this run's region
    optRun       = opt;
    optRun.L     = r.Lfit;
    optRun.inlet = inletCurve(r.t, r.Cinlet);
    f = fitAdeCurve(r.t(:), r.Cstar(:), r.tau, r.tMean, 2 / r.sigma2Theta, r.label, optRun);

    f.label     = r.label;
    f.name      = r.name;
    f.type      = r.type;
    f.group     = r.group;
    f.color     = r.color;
    f.lineStyle = r.lineStyle;
    f.Qfield    = r.Qfield;

    fits = [fits, f]; %#ok<AGROW>
end

% 5b. pooled curves
% PV goes back to time with the mean tau of the pooled runs. alpha_L = L/Pe
% does not depend on that choice; t0, v and D_L do, so read them as values
% for an "average" run of that type.
pooledFits = [];

for i = 1:numel(pooled)
    p = pooled(i);
    label = sprintf('Pooled %s', strrep(p.group, '_', ' '));
    fprintf('\n--- ADE fit: %s ---\n', label);

    keep = ~isnan(p.Cmean);
    PV   = p.PV(keep)';
    C    = p.Cmean(keep)';

    inPool = strcmp({results.group}, p.group);
    tau    = mean([results(inPool).tau]);

    % FIX: same moment subtraction and input convolution as the single runs
    Cin = [];
    if ~isempty(p.CinMean)
        Cin = p.CinMean(keep)';
    end
    [PVmean, sigma2PV] = sectionMoments(PV, C, Cin, label);
    sigma2Theta = sigma2PV / PVmean^2;

    optPool       = opt;
    optPool.L     = mean([results(inPool).Lfit]);
    optPool.inlet = inletCurve(PV * tau, Cin);
    f = fitAdeCurve(PV * tau, C, tau, PVmean * tau, 2 / sigma2Theta, label, optPool);

    f.label     = label;
    f.name      = p.name;
    f.type      = p.type;
    f.group     = p.group;
    f.color     = p.color;
    f.lineStyle = p.lineStyle;
    f.marker    = p.marker;
    f.Qfield    = mean([results(inPool).Qfield]);
    f.nRuns     = p.n;
    f.Clow      = p.Clow(keep)';
    f.Chigh     = p.Chigh(keep)';

    pooledFits = [pooledFits, f]; %#ok<AGROW>
end

% 5c. dispersion relative to the bare run with the closest Q
ratios       = table();
runRatios    = table();
pooledRatios = table();
isBareFit    = strcmp({fits.type}, 'bare');

if any(isBareFit) && any(~isBareFit)
    bareFits  = fits(isBareFit);
    runRatios = ratioToBare(fits(~isBareFit), bareFits, false);

    if ~isempty(pooledFits)
        isBarePool = strcmp({pooledFits.type}, 'bare');
        if any(~isBarePool)
            pooledRatios = ratioToBare(pooledFits(~isBarePool), bareFits, true);
        end
    end
    if isempty(pooledRatios)
        ratios = runRatios;
    else
        ratios = [runRatios; pooledRatios];
    end

    fprintf('\nDispersion relative to the bare model (closest Q):\n');
    disp(ratios(:, {'Run', 'Q_uLmin', 'BareRun', 'Qbare_uLmin', 'Pe_ratio', 'DL_ratio', 'alphaL_ratio'}))
end
fprintf('\n[ADE fits: %.0f s]\n', toc(timer));


%% 6. Save the results

timer = tic;
runFolder = fullfile(outFolder, 'runs');
if ~isfolder(runFolder)
    mkdir(runFolder);
end

% 6a. curves of every run (data and ADE fit): one CSV per run, plus one
% long CSV with all runs (filter by Run, Type, Group or Time_hr)
allCurves = table();
for i = 1:numel(results)
    T = runCurveTable(results(i), fits(i));
    writetable(T, fullfile(runFolder, [fileSafe(results(i).label) '.csv']));
    allCurves = [allCurves; T]; %#ok<AGROW>
end
writetable(allCurves, fullfile(outFolder, 'curves_all_runs.csv'));

% 6b. pooled curves (one fit per pooled curve, same order)
pooledCurves = table();
for i = 1:numel(pooled)
    pooledCurves = [pooledCurves; pooledCurveTable(pooled(i), pooledFits(i))]; %#ok<AGROW>
end
writetable(pooledCurves, fullfile(outFolder, 'curves_pooled.csv'));

% 6c. one row per run: moments of the BTC
btcSummary = table( ...
    string({results.label})', string({results.type})', string({results.group})', [results.time]', ...
    [results.Qfield]', [results.Qnominal]', ...
    [results.Vp]', [results.VpBioExcl]', ...
    [results.tau]', [results.tMean]', [results.tMeanOverTau]', ...
    [results.PV95]', [results.PV50]', [results.PV05]', ...
    [results.sigma2Theta]', [results.Pe]', ...
    [results.spacingInDrop]', [results.massBalance]', ...
    [results.cleanFrac]', ([results.Lfit] * 1e3)', ...   % FIX
    'VariableNames', {'Run', 'Type', 'Group', 'Time_hr', ...
                      'Qfield_uLmin', 'Qnominal_uLmin', ...
                      'Vp_uL', 'VpBiofilmExcl_uL', ...
                      'tau_s', 'tMean_s', 'tMean_over_tau', ...
                      'PV_C095', 'PV_C050', 'PV_C005', ...
                      'sigma2_theta', 'Pe_moment', ...
                      'maxSpacing_PV', 'massBalance', ...
                      'cleanZoneFraction', 'L_mm'});   % FIX

% 6d. one row per run and per pooled curve: ADE fit
adeSummary = makeAdeSummary(fits, Dm);
adeSummary = addvars(adeSummary, string({fits.type})', string({fits.group})', [results.time]', ...
                     'After', 'Run', 'NewVariableNames', {'Type', 'Group', 'Time_hr'});

adePooledSummary = makeAdeSummary(pooledFits, Dm);
adePooledSummary = addvars(adePooledSummary, string({pooledFits.type})', string({pooledFits.group})', ...
                           [pooledFits.nRuns]', string(arrayfun(@(p) strjoin(string(p.times), ' '), pooled, 'UniformOutput', false))', ...
                           'After', 'Run', 'NewVariableNames', {'Type', 'Group', 'nRuns', 'Times_hr'});

disp(btcSummary)
disp(adeSummary)
disp(adePooledSummary)

writetable(btcSummary,       fullfile(outFolder, 'summary_BTC_RTD_runs.csv'));
writetable(adeSummary,       fullfile(outFolder, 'summary_ADE_runs.csv'));
writetable(adePooledSummary, fullfile(outFolder, 'summary_ADE_pooled.csv'));
if ~isempty(ratios)
    writetable(removevars(ratios, 'color'), fullfile(outFolder, 'dispersion_ratio_to_bare.csv'));
end

% 6e. everything in one MAT file, with the settings that produced it
settings = struct('L', L, 'Dm', Dm, 'C0', C0, 'pixelSize', pixelSize, 'depth', depth, ...
                  'poreVolumeMode', poreVolumeMode, 'fitWeighting', fitWeighting, ...
                  'pooledSpread', pooledSpread, 'plotRangePV', plotRangePV, ...
                  'cleanZoneMode', cleanZoneMode);   % FIX
settings.cleanZone = cleanZone;   % FIX
settings.useTimes  = useTimes;
settings.typeColor = typeColor;
settings.typeLabel = typeLabel;

save(fullfile(outFolder, 'BTC_RTD_ADE_results.mat'), ...
     'results', 'fits', 'pooled', 'pooledFits', 'ratios', ...
     'allCurves', 'pooledCurves', 'btcSummary', 'adeSummary', 'adePooledSummary', 'settings');
fprintf('\n[saving: %.0f s]\n', toc(timer));


%% 7. Plots: pooled BTC and RTD with their ADE fits
% markers = pooled data, lines = ADE fit. Each legend entry shows the line
% style, color and marker of one curve. Biofilm entries give Pe and D_L
% relative to the bare model with the closest Q; bare entries give the name.

timer = tic;
figOpt.save       = saveFigures;
figOpt.resolution = figResolution;
figOpt.keepOpen   = showFigures;

PVfine = linspace(1e-3, plotRangePV, 400)';

% FIX: bare reference for the legend ratios (pooled bare curves, else the bare runs)
bareRef = pooledFits(strcmp({pooledFits.type}, 'bare'));
if isempty(bareRef)
    bareRef = fits(strcmp({fits.type}, 'bare'));
end

% 7a. BTC
fig = newFigure('Pooled BTC and ADE fit', fmt);
hold on
for i = 1:numel(pooledFits)
    f  = pooledFits(i);
    PV = f.t / f.tau;
    if f.nRuns > 1 && ~strcmp(pooledSpread, 'none')
        plotBand(PV, f.Clow, f.Chigh, f.color);
    end
    use = 1:markerStep:numel(PV);
    plot(PV(use), f.Cdata(use), f.marker, 'Color', f.color, 'MarkerFaceColor', f.color, ...
         'MarkerSize', 5, 'HandleVisibility', 'off');
    plot(PVfine, modelWashout(PVfine * f.tau, f.t0, f.Pe, f.inlet), f.lineStyle, 'Color', f.color, ...   % FIX
         'LineWidth', 1.5, 'HandleVisibility', 'off');
    legendEntry(f, fitLegend(f, bareRef));   % FIX: line + marker in one entry
end
xline(1, '--', 'Color', [0.5 0.5 0.5], 'HandleVisibility', 'off');
xlim([0 plotRangePV]);
ylim([0 1.05]);
formatAxes(xPV, yC, fmt.fontSize);
addLegend('northeast', fmt.legFontSize);
saveFigure(fig, 'pooled_BTC_ADE', outFolder, figOpt);

% 7b. RTD: E = -dC*/dPV of the pooled data (thinned first, so the finite
% differences are not noise) against the ADE residence-time density
fig = newFigure('Pooled RTD and ADE fit', fmt);
hold on
for i = 1:numel(pooledFits)
    f  = pooledFits(i);
    PV = f.t / f.tau;
    use = 1:markerStep:numel(PV);
    PVuse = PV(use);
    Cuse  = f.Cdata(use);
    PVmid = (PVuse(1:end-1) + PVuse(2:end)) / 2;
    Edata = -diff(Cuse) ./ diff(PVuse);

    plot(PVmid, Edata, f.marker, 'Color', f.color, 'MarkerFaceColor', f.color, ...
         'MarkerSize', 5, 'HandleVisibility', 'off');
    plot(PVfine, modelRTD(PVfine * f.tau, f.t0, f.Pe, f.inlet) * f.tau, f.lineStyle, 'Color', f.color, ...   % FIX
         'LineWidth', 1.5, 'HandleVisibility', 'off');
    legendEntry(f, fitLegend(f, bareRef));   % FIX
end
xline(1, '--', 'Color', [0.5 0.5 0.5], 'HandleVisibility', 'off');
xlim([0 plotRangePV]);
formatAxes(xPV, 'Dimensionless RTD, E(\theta)', fmt.fontSize);   % FIX
addLegend('northeast', fmt.legFontSize);
saveFigure(fig, 'pooled_RTD_ADE', outFolder, figOpt);

fprintf('[plots: %.0f s]\n', toc(timer));
fprintf('Saved to %s\n', outFolder);


%% Local functions: files

function X = loadFirstVariable(filePath)
% first variable in a .mat file, whatever its name
    if ~isfile(filePath)
        error('File not found: %s', filePath);
    end
    S = load(filePath);
    names = fieldnames(S);
    X = S.(names{1});
end

function X = loadCached(cache, filePath)
% FIX: load a map once and keep it in cache (a containers.Map, so the
% change is seen by the caller)
    if isKey(cache, filePath)
        X = cache(filePath);
    else
        X = loadFirstVariable(filePath);
        cache(filePath) = X; %#ok<NASGU>
    end
end

function fresh = isCacheFresh(cacheFile, sourceFile)
% FIX: true if the cache exists and is newer than the file it came from
    fresh = false;
    if isfile(cacheFile) && isfile(sourceFile)
        cacheInfo  = dir(cacheFile);
        sourceInfo = dir(sourceFile);
        fresh = cacheInfo.datenum >= sourceInfo.datenum;
    end
end

function [t, Coutlet, Cresident, Cdomain, Cinlet] = readOutletCurves(tracerFile, ...
             outletRow, outletVelocity, inletRow, inletVelocity, isFluid, nRows, nCols)
% Outlet and domain curves from a tracer file (2 x nT cell: time, 2-D map).
% This is the slow step: the whole file has to be read.
% FIX: outlet row, optional input row and the region (isFluid) are inputs now
    tracer = loadFirstVariable(tracerFile);
    nSnap  = size(tracer, 2);

    t         = zeros(1, nSnap);
    Coutlet   = zeros(1, nSnap);   % flux-weighted
    Cresident = zeros(1, nSnap);   % plain mean over the outlet row
    Cdomain   = zeros(1, nSnap);   % mean over the fluid region
    Cinlet    = [];                % FIX: flux-weighted, at the strip boundary
    if ~isempty(inletRow)
        Cinlet = zeros(1, nSnap);
    end

    for k = 1:nSnap
        t(k) = tracer{1, k};
        C = tracer{2, k};
        C = C(1:nRows, 1:nCols);   % tracer grid is one row and column larger

        Crow = C(outletRow, :);   % FIX: was C(end, :)
        Coutlet(k)   = fluxMean(Crow, outletVelocity);
        Cresident(k) = mean(Crow, 'omitnan');
        Cdomain(k)   = mean(C(isFluid), 'omitnan');
        if ~isempty(inletRow)
            Cinlet(k) = fluxMean(C(inletRow, :), inletVelocity);   % FIX
        end
    end
end

function c = fluxMean(Crow, velocity)
% FIX: flux-weighted mean concentration over one row
    valid = ~isnan(Crow) & velocity > 0;
    c = sum(Crow(valid) .* velocity(valid)) / sum(velocity(valid));
end

function w = rowWeights(Ux, row)
% FIX: streamwise velocity in one row, grains and backflow set to 0
    w = Ux(row, :);
    w(isnan(w)) = 0;
    w = max(w, 0);
end

function frac = cleanFraction(cleanZone, typeName)
% FIX: clean-zone fraction for one type (0 if not set), clipped to [0 1]
    frac = 0;
    if isfield(cleanZone, typeName)
        frac = min(max(cleanZone.(typeName), 0), 1);
    end
end

function [inRegion, inletRow, outletRow, nCut] = cleanZoneRegion(nRows, nCols, frac, mode)
% FIX: rows analysed, input row (strip boundary, 'exclude' only) and outlet row.
% The strip is the first nCut rows (inlet side).
    nCut      = round(frac * nRows);
    inRegion  = true(nRows, nCols);
    inletRow  = [];
    outletRow = nRows;
    switch mode
        case 'exclude'
            inRegion(1:nCut, :) = false;
            if nCut > 0
                inletRow = nCut;
            end
        case 'only'
            inRegion(nCut+1:end, :) = false;
            outletRow = max(nCut, 1);
        case 'none'
            nCut = 0;
        otherwise
            error('cleanZoneMode must be ''none'', ''exclude'' or ''only''.');
    end
end

function names = listFiles(folder, prefix)
    d = dir(fullfile(folder, [prefix '*.mat']));
    names = {d.name};
end

function times = timeFromFlowName(names)
% Ufx_CP_T123.mat -> 123
    times = nan(1, numel(names));
    for i = 1:numel(names)
        token = regexp(names{i}, 'T(\d+)', 'tokens', 'once');
        if ~isempty(token)
            times(i) = str2double(token{1});
        end
    end
end

function time = timeFromTracerName(name)
% C_CP_123.mat -> 123
    [~, base] = fileparts(name);
    token = regexp(base, '_T?(\d+)(?=_|$)', 'tokens', 'once');
    if isempty(token)
        time = NaN;
    else
        time = str2double(token{1});
    end
end

function tag = flowTag(name)
% 'High' or 'Low' from a file name (lookbehind so "Flow" is not "Low")
    if ~isempty(regexpi(name, '(?<![a-z])high', 'once'))
        tag = 'High';
    elseif ~isempty(regexpi(name, '(?<![a-z])low', 'once'))
        tag = 'Low';
    else
        tag = '';
    end
end

function idx = matchFile(names, tag)
% file with the same Low/High tag; a single file matches any tag
    idx = [];
    if numel(names) == 1
        idx = 1;
        return
    end
    for i = 1:numel(names)
        if strcmp(flowTag(names{i}), tag)
            idx = i;
            return
        end
    end
end


%% Local functions: BTC and ADE

function pv = pvWhereCrosses(PV, C, level)
% PV where a falling curve first drops below level (linear interpolation)
    i = find(C < level, 1);
    if isempty(i) || i == 1
        pv = NaN;
        return
    end
    fraction = (C(i-1) - level) / (C(i-1) - C(i));
    pv = PV(i-1) + fraction * (PV(i) - PV(i-1));
end

function f = fitAdeCurve(t, Cdata, tau, t0Guess, PeGuess, label, opt)
% Fit one curve, with p = [log(t0), log(Pe)] to keep both positive
    switch opt.fitWeighting
        case 'linear'
            residual = @(p) Cdata - modelWashout(t, exp(p(1)), exp(p(2)), opt.inlet);   % FIX
        case 'log'
            keep = Cdata > opt.minCforLog;
            residual = @(p) log(Cdata(keep)) - ...
                            log(max(modelWashout(t(keep), exp(p(1)), exp(p(2)), opt.inlet), 1e-12));   % FIX
        otherwise
            error('fitWeighting must be ''linear'' or ''log''.');
    end
    objective = @(p) sum(residual(p).^2);

    options = optimset('TolX', 1e-8, 'TolFun', 1e-12, 'MaxFunEvals', 1e4, 'MaxIter', 1e4);
    [pBest, sse, exitFlag] = fminsearch(objective, log([t0Guess, PeGuess]), options);
    if exitFlag ~= 1
        warning('%s: the fit did not converge (exit flag %d).', label, exitFlag);
    end

    t0 = exp(pBest(1));
    Pe = exp(pBest(2));

    % 95% intervals from the linearized model
    [se, cov] = logParamErrors(residual, pBest);
    t0CI = exp(pBest(1) + [-1.96, 1.96] * se(1));
    PeCI = exp(pBest(2) + [-1.96, 1.96] * se(2));

    % goodness of fit on the linear C* scale
    Cfit = modelWashout(t, t0, Pe, opt.inlet);   % FIX
    rmse = sqrt(mean((Cdata - Cfit).^2));
    R2   = 1 - sum((Cdata - Cfit).^2) / sum((Cdata - mean(Cdata)).^2);

    L      = opt.L;
    v      = L / t0;       % m/s
    DL     = v * L / Pe;   % m^2/s
    alphaL = L / Pe;       % m

    % log(DL) = 2 log(L) - log(t0) - log(Pe)
    seLogDL = sqrt(cov(1,1) + cov(2,2) + 2 * cov(1,2));
    DLCI    = DL * exp([-1.96, 1.96] * seLogDL);

    PeMoment     = PeGuess;
    disagreement = abs(Pe - PeMoment) / PeMoment;

    fprintf('t0 = %.1f s (tau = %.1f s, t0/tau = %.3f)\n', t0, tau, t0 / tau);
    fprintf('Pe = %.2f  [%.2f, %.2f]   moment Pe = %.2f\n', Pe, PeCI, PeMoment);
    fprintf('v = %.3e m/s, D_L = %.3e m^2/s [%.2e, %.2e], alpha_L = %.3f mm\n', ...
            v, DL, DLCI, alphaL * 1e3);
    fprintf('D_L / D_m = %.0f, R^2 = %.4f, RMSE = %.4f\n', DL / opt.Dm, R2, rmse);
    if disagreement > opt.maxPeDisagreement
        fprintf('NOTE: fitted and moment Pe differ by %.0f%% (early arrival, heavy tail,\n', ...
                100 * disagreement);
        fprintf('      or snapshots too sparse).\n');
    end

    f = struct();
    f.tau      = tau;
    f.t        = t;
    f.Cdata    = Cdata;
    f.t0       = t0;
    f.t0CI     = t0CI;
    f.Pe       = Pe;
    f.PeCI     = PeCI;
    f.PeMoment = PeMoment;
    f.v        = v;
    f.DL       = DL;
    f.DLCI     = DLCI;
    f.alphaL   = alphaL;
    f.R2       = R2;
    f.rmse     = rmse;
    f.sse      = sse;
    f.inlet    = opt.inlet;   % FIX: kept for plotting the model
    f.L        = L;           % FIX: travel length used for v, D_L, alpha_L
end

function [tMean, sigma2] = sectionMoments(t, Cout, Cin, label)
% FIX: first moment and variance of the region's RTD from washout curves.
% With an input curve (strip boundary), its moments are subtracted.
    tMean  = trapz(t, Cout);
    sigma2 = 2 * trapz(t, t .* Cout) - tMean^2;
    if isempty(Cin)
        return
    end
    tIn = trapz(t, Cin);
    s2In = 2 * trapz(t, t .* Cin) - tIn^2;
    if tMean - tIn > 0 && sigma2 - s2In > 0
        tMean  = tMean - tIn;
        sigma2 = sigma2 - s2In;
    else
        warning('%s: input moments larger than outlet moments; the fit starts from the whole curve.', label);
    end
end

function inlet = inletCurve(t, Cin)
% FIX: input curve as the fraction that has entered, F_in(t) = 1 - C_in(t)
    if isempty(Cin)
        inlet = [];
    else
        inlet = struct('t', t(:), 'F', 1 - Cin(:));
    end
end

function C = modelWashout(t, t0, Pe, inlet)
% FIX: ADE washout of the region. Without an input curve this is adeWashout;
% with one, the region's response is convolved with the measured input:
% F_out(t) = sum_k dF_in(s_k) * F_ADE(t - s_k)
    if isempty(inlet)
        C = adeWashout(t, t0, Pe);
        return
    end
    s   = linspace(0, max(inlet.t), 600)';
    Fin = interp1(inlet.t, inlet.F, s, 'linear', inlet.F(end));
    Fin = cummax(min(max(Fin, 0), 1));   % monotonic, 0 to 1
    dF   = diff(Fin);
    sMid = (s(1:end-1) + s(2:end)) / 2;

    tc   = t(:);
    lag  = tc - sMid';                   % nT x nS
    Fade = 1 - adeWashout(lag, t0, Pe);
    Fade(lag <= 0) = 0;
    C = reshape(1 - Fade * dF, size(t));
end

function E = modelRTD(t, t0, Pe, inlet)
% FIX: RTD (1/s) of the model; numerical derivative when an input is convolved
    if isempty(inlet)
        E = adeRTD(t, t0, Pe);
        return
    end
    tf = linspace(0, max(t(:)), 2000)';
    Ef = -gradient(modelWashout(tf, t0, Pe, inlet), tf);
    E  = reshape(interp1(tf, Ef, t(:), 'linear', 0), size(t));
end

function C = adeWashout(t, t0, Pe)
% Flux-averaged outlet C/C0 for the washout of a full 1-D ADE column.
% exp(Pe)*erfc(z) is written as exp(Pe - z^2)*erfcx(z) to avoid overflow.
    T = max(t / t0, 1e-12);
    a = sqrt(Pe ./ (4 * T));
    F = 0.5 * erfc((1 - T) .* a) + ...
        0.5 * exp(-Pe * (1 - T).^2 ./ (4 * T)) .* erfcx((1 + T) .* a);
    C = 1 - F;
end

function E = adeRTD(t, t0, Pe)
% RTD (1/s): inverse Gaussian with mean t0 and variance 2 t0^2 / Pe
    T = max(t / t0, 1e-12);
    E = sqrt(Pe ./ (4 * pi * T.^3)) .* exp(-Pe * (1 - T).^2 ./ (4 * T)) / t0;
end

function [se, cov] = logParamErrors(residual, p)
% standard errors of the log-parameters: cov = s^2 (J'J)^-1
    r = residual(p);
    n = numel(r);
    J = zeros(n, numel(p));
    h = 1e-6;
    for j = 1:numel(p)
        dp = zeros(size(p));
        dp(j) = h;
        J(:, j) = (residual(p + dp) - residual(p - dp)) / (2 * h);
    end
    s2  = sum(r.^2) / (n - numel(p));
    cov = s2 * ((J' * J) \ eye(numel(p)));
    se  = sqrt(diag(cov))';
end

function summary = makeAdeSummary(fits, Dm)
    PeCIs = reshape([fits.PeCI], 2, [])';
    DLCIs = reshape([fits.DLCI], 2, [])';

    summary = table( ...
        string({fits.label})', [fits.Qfield]', [fits.tau]', [fits.t0]', ([fits.t0] ./ [fits.tau])', ...
        [fits.Pe]', PeCIs(:, 1), PeCIs(:, 2), [fits.PeMoment]', ...
        [fits.v]', [fits.DL]', DLCIs(:, 1), DLCIs(:, 2), ([fits.alphaL] * 1e3)', ...
        ([fits.DL] / Dm)', [fits.R2]', [fits.rmse]', ...
        'VariableNames', {'Run', 'Q_uLmin', 'tau_s', 't0_s', 't0_over_tau', ...
                          'Pe', 'Pe_lo95', 'Pe_hi95', 'Pe_moment', ...
                          'v_ms', 'DL_m2s', 'DL_lo95', 'DL_hi95', 'alphaL_mm', ...
                          'DL_over_Dm', 'R2', 'RMSE'});
end

function T = ratioToBare(numFits, bareFits, isPooled)
% D_L and alpha_L over those of the bare run with the closest Q (log scale).
% The 95% intervals combine the log errors of both fits.
    Qbare = [bareFits.Qfield];
    n = numel(numFits);

    bareLabel = strings(n, 1);
    QbareRun  = zeros(n, 1);
    DLratio   = zeros(n, 1);  DLlo = zeros(n, 1);  DLhi = zeros(n, 1);
    aRatio    = zeros(n, 1);  aLo  = zeros(n, 1);  aHi  = zeros(n, 1);
    colors    = zeros(n, 3);
    PeRatio   = zeros(n, 1);

    for i = 1:n
        f = numFits(i);
        [~, k] = min(abs(log(Qbare) - log(f.Qfield)));
        b = bareFits(k);

        bareLabel(i) = b.label;
        QbareRun(i)  = b.Qfield;
        colors(i, :) = f.color;

        PeRatio(i) = f.Pe / b.Pe;   % FIX: same ratio as in the legends

        DLratio(i) = f.DL / b.DL;
        se = sqrt(logSE(f.DLCI)^2 + logSE(b.DLCI)^2);
        DLlo(i) = DLratio(i) * exp(-1.96 * se);
        DLhi(i) = DLratio(i) * exp( 1.96 * se);

        % alpha_L = L/Pe, so its log error is that of Pe
        aRatio(i) = f.alphaL / b.alphaL;
        se = sqrt(logSE(f.PeCI)^2 + logSE(b.PeCI)^2);
        aLo(i) = aRatio(i) * exp(-1.96 * se);
        aHi(i) = aRatio(i) * exp( 1.96 * se);
    end

    T = table(string({numFits.label})', string({numFits.type})', [numFits.Qfield]', ...
              bareLabel, QbareRun, PeRatio, DLratio, DLlo, DLhi, aRatio, aLo, aHi, ...
              repmat(isPooled, n, 1), colors, ...
              'VariableNames', {'Run', 'Type', 'Q_uLmin', 'BareRun', 'Qbare_uLmin', ...
                                'Pe_ratio', 'DL_ratio', 'DL_ratio_lo95', 'DL_ratio_hi95', ...
                                'alphaL_ratio', 'alphaL_ratio_lo95', 'alphaL_ratio_hi95', ...
                                'isPooled', 'color'});
end

function se = logSE(ci)
% log-scale standard error from a 95% interval [lo, hi]
    se = (log(ci(2)) - log(ci(1))) / (2 * 1.96);
end


%% Local functions: output tables

function T = runCurveTable(r, f)
% One run as a table: BTC data and ADE fit at the snapshot times, and the
% RTD between snapshots (E_data sits at PVmid; its last row is NaN).
    n = numel(r.t);
    t = r.t(:);
    Cin = nan(n, 1);   % FIX: input curve at the strip boundary
    if ~isempty(r.Cinlet)
        Cin = r.Cinlet(:);
    end
    T = table(repmat(string(r.label), n, 1), repmat(string(r.type), n, 1), ...
              repmat(string(r.group), n, 1), repmat(r.time, n, 1), ...
              t, r.PV(:), r.Cstar(:), r.Cresident(:), r.Cdomain(:), Cin, ...
              modelWashout(t, f.t0, f.Pe, f.inlet), ...                    % FIX
              [r.PVmid(:); NaN], [r.E(:); NaN], modelRTD(t, f.t0, f.Pe, f.inlet) * r.tau, ...   % FIX
              'VariableNames', {'Run', 'Type', 'Group', 'Time_hr', ...
                                't_s', 'PV', 'Cstar', 'Cresident', 'Cdomain', 'Cinlet', ...
                                'Cstar_ADE', 'PVmid', 'E_data', 'E_ADE'});
end

function T = pooledCurveTable(p, f)
% One pooled curve on its PV grid: mean, band, ADE fit and RTD
    PV = p.PV(:);
    n  = numel(PV);
    C  = p.Cmean(:);
    Cin = nan(n, 1);   % FIX
    if ~isempty(p.CinMean)
        Cin = p.CinMean(:);
    end
    T = table(repmat(string(p.group), n, 1), repmat(string(p.type), n, 1), repmat(p.n, n, 1), ...
              PV, C, p.Clow(:), p.Chigh(:), Cin, modelWashout(PV * f.tau, f.t0, f.Pe, f.inlet), ...   % FIX
              [(PV(1:end-1) + PV(2:end)) / 2; NaN], [-diff(C) ./ diff(PV); NaN], ...
              modelRTD(PV * f.tau, f.t0, f.Pe, f.inlet) * f.tau, ...   % FIX
              'VariableNames', {'Group', 'Type', 'nRuns', 'PV', 'Cmean', 'Clow', 'Chigh', 'CinMean', ...
                                'Cstar_ADE', 'PVmid', 'E_data', 'E_ADE'});
end

function name = fileSafe(label)
% 'cQ high, t = 54 hr' -> 'cQ_high_t_54_hr'
    name = regexprep(label, '[^A-Za-z0-9]+', '_');
    name = regexprep(name, '^_|_$', '');
end


%% Local functions: plotting

function fig = newFigure(name, fmt)
% white figure of a fixed size in inches, off-screen unless fmt.visible
    if fmt.visible
        vis = 'on';
    else
        vis = 'off';
    end
    fig = figure('Name', name, 'Color', 'w', 'Units', 'inches', 'Visible', vis);
    fig.Position(3:4) = fmt.figSize;
end

function saveFigure(fig, fileName, outFolder, figOpt)
% save as PNG, then close unless it should stay on screen
    drawnow
    if figOpt.save
        exportgraphics(fig, fullfile(outFolder, [fileName '.png']), 'Resolution', figOpt.resolution);
    end
    if ~figOpt.keepOpen
        close(fig);
    end
end

function formatAxes(xText, yText, fontSize)
% bold labels, box, grid only at the major ticks
    ax = gca;
    xlabel(xText, 'FontWeight', 'bold');
    ylabel(yText, 'FontWeight', 'bold');
    ax.FontSize = fontSize;
    box on
    grid on
    ax.XMinorGrid = 'off';
    ax.YMinorGrid = 'off';
end

function addLegend(location, legFontSize)
    legend('Location', location, 'FontSize', legFontSize, 'Box', 'off', 'FontWeight', 'bold');
end

function legendEntry(f, txt)
% FIX: invisible point that carries the curve's line style, color and marker
% into the legend (the real line and markers are hidden from it)
    plot(NaN, NaN, f.lineStyle, 'Color', f.color, 'LineWidth', 1.5, ...
         'Marker', f.marker, 'MarkerFaceColor', f.color, 'MarkerSize', 6, ...
         'DisplayName', txt);
end

function plotBand(x, lo, hi, color)
% shaded band between lo and hi (NaN gaps skipped)
    x = x(:);  lo = lo(:);  hi = hi(:);
    ok = ~isnan(lo) & ~isnan(hi);
    fill([x(ok); flipud(x(ok))], [lo(ok); flipud(hi(ok))], color, ...
         'FaceAlpha', 0.2, 'EdgeColor', 'none', 'HandleVisibility', 'off');
end

function txt = fitLegend(f, bareRef)
% FIX: bare models -> name only. Biofilm -> Pe and D_L over those of the
% bare model with the closest Q (absolute values if there is no bare model).
    if strcmp(f.type, 'bare')
        txt = f.name;
        return
    end
    if isempty(bareRef)
        txt = sprintf('%s: Pe = %.1f, D_L = %s m^2/s', f.name, f.Pe, sciTex(f.DL));
        return
    end
    [~, k] = min(abs(log([bareRef.Qfield]) - log(f.Qfield)));
    b = bareRef(k);
    txt = sprintf('%s: Pe/Pe_{bare} = %.2f, D_L/D_{L,bare} = %.2f', ...
                  f.name, f.Pe / b.Pe, f.DL / b.DL);
end

function txt = sciTex(x)
% 1.23e-08 -> '1.23\times10^{-8}' for TeX legends
    e = floor(log10(abs(x)));
    txt = sprintf('%.2f\\times10^{%d}', x / 10^e, e);
end