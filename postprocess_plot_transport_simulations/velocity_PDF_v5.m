% Velocity PDFs for the bare and biofilm micromodels.
% One PDF per run (type + time) and one pooled PDF per experiment type.
%
% Velocity files hold a 2-D map of one velocity component (m/s); grains are NaN.

clear; clc; close all;


%% 1. Settings

% Experiment folders (Ufx, Ufy and biomass files sit directly inside)
folders.cP      = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\20260212 - cP (1st)';
folders.cQ_high = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\20260730 - cQhigh (1st)';
folders.cQ_low  = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\all cQlow PSS';

% Bare models, one folder per flow rate (delete a line to skip it)
bareFolders.Low  = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\cQlow - bare model (no biofilm)';
bareFolders.High = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\cQhigh - bare model (no biofilm)';

% Times (hr) per condition: 'all' or a list. Each time takes the latest
% velocity field at or before it.
useTimes.cP      = [123 124 128 129];
useTimes.cQ_high = [13 14 15 16];
useTimes.cQ_low  = [16 17 152 153];

velocityQuantity = 'magnitude';  % 'magnitude' (|U|, log bins) or 'ux' (linear bins)
normalizeByMean  = true;         % true: U/<U>, false: mm/s

% Common bins for every run
nBins             = 100;
binRangeMagnitude = [1e-4 1e2];
binRangeUx        = [-2 10];

includeBiofilm = true;      % keep biofilm pixels (B < 1) in the PDF
pdfWeighting   = 'pixel';   % 'pixel' (Eulerian) or 'flux' (weighted by speed)
stagnantLevel  = 0.01;      % |U|/<|U|> below this counts as stagnant

plotPooled   = true;
pooledBare   = true;        % draw each bare run as its own pooled curve
pooledSpread = 'std';      % 'minmax', 'std' or 'none'

pixelSize = 6e-6;   % m
depth     = 30e-6;  % m
maxOutside = 0.01;  % warn if >1% of the weight falls outside the bins

% FIX: clean zone at the reactor front (inlet, left side)
%   'none'    : use the whole field
%   'exclude' : drop the front strip and build the PDF from the rest
%   'only'    : build the PDF from the front strip alone
cleanZoneMode = 'exclude';
% FIX: strip length as a fraction (0 to 1) of the reactor length, from the left
cleanZone.cP      = 0;
cleanZone.cQ_high = 0.2;
cleanZone.cQ_low  = 0.24;
cleanZone.bare    = 0;   % applies to both bare runs (set 0 to keep them whole)
% FIX: array direction that runs inlet -> outlet
%   2: along the columns (inlet = first columns = left side in imagesc)
%   1: along the rows    (inlet = first rows)
flowAxis = 1;
showCleanZoneCheck = true;  % FIX: map of |U| with the clean-zone boundary for every run

% FIX: one fixed color per experiment type, black for the bare models
typeColor.cP      = [0.0000 0.2667 0.5333];   % dark blue
typeColor.cQ_high = [0.7333 0.3333 0.4000];   % rose
typeColor.cQ_low  = [0.8667 0.6667 0.2000];   % gold
typeColor.bare    = [0 0 0];                  % black

% FIX: bare models differ by line style, not color
bareStyle.Low  = ':';
bareStyle.High = '--';

% Names used in the legends
typeLabel.cP      = 'cP';
typeLabel.cQ_high = 'cQ_{high}';
typeLabel.cQ_low  = 'cQ_{low}';
legFontSize = 13;

% FIX: figure size and font
figSize  = [7 6];   % in
fontSize = 12;

showMeanLines = false;
pdfFloor = 1e-7;        % only used to clip the 'std' band (no axis limits)

outFolder = fullfile(pwd, 'velocity_PDF_results');


%% 2. Find the velocity fields

runs = struct('label', {}, 'type', {}, 'group', {}, 'biomassFile', {}, ...
              'velXFile', {}, 'velYFile', {}, 'color', {}, 'lineStyle', {}, 'time', {}, ...
              'cleanFrac', {});   % FIX: clean-zone fraction per run

typeNames = {'cP', 'cQ_high', 'cQ_low'};

for iType = 1:numel(typeNames)
    typeName   = typeNames{iType};
    flowFolder = folders.(typeName);

    if ~isfolder(flowFolder)
        warning('No folder for %s: %s', typeName, flowFolder);
        continue
    end

    velXFiles = listFiles(flowFolder, 'Ufx');
    velYFiles = listFiles(flowFolder, 'Ufy');
    bioFiles  = listFiles(flowFolder, 'biomass');
    velXTimes = timeFromFlowName(velXFiles);
    velYTimes = timeFromFlowName(velYFiles);
    bioTimes  = timeFromFlowName(bioFiles);

    if isempty(velXFiles)
        warning('No Ufx files for %s in %s', typeName, flowFolder);
        continue
    end

    % pick the field times
    selected = useTimes.(typeName);
    if ischar(selected)
        flowTimes = unique(velXTimes(~isnan(velXTimes)));
    else
        flowTimes = [];
        for requested = selected(:)'
            earlier = velXTimes(velXTimes <= requested);
            if isempty(earlier)
                fprintf('Skipped %s at %g hr: no field at or before it\n', typeName, requested);
                continue
            end
            flowTimes(end+1) = max(earlier); %#ok<AGROW>
            if flowTimes(end) ~= requested
                fprintf('%s: %g hr uses the field at T%g\n', typeName, requested, flowTimes(end));
            end
        end
        flowTimes = unique(flowTimes);
    end

    for flowTime = flowTimes
        iVelX = find(velXTimes == flowTime, 1);
        iVelY = find(velYTimes == flowTime, 1);
        iBio  = find(bioTimes  == flowTime, 1);
        if isempty(iVelY)
            fprintf('Skipped %s T%g: no Ufy file\n', typeName, flowTime);
            continue
        end

        n = numel(runs) + 1;
        runs(n).label    = sprintf('%s, %g hr', typeLabel.(typeName), flowTime);
        runs(n).type     = typeName;
        runs(n).group    = typeName;
        runs(n).velXFile = fullfile(flowFolder, velXFiles{iVelX});
        runs(n).velYFile = fullfile(flowFolder, velYFiles{iVelY});
        runs(n).biomassFile = '';
        if ~isempty(iBio)
            runs(n).biomassFile = fullfile(flowFolder, bioFiles{iBio});
        end
        runs(n).time      = flowTime;
        runs(n).color     = typeColor.(typeName);   % FIX: same color for every time (no shading)
        runs(n).lineStyle = '-';
        runs(n).cleanFrac = cleanFraction(cleanZone, typeName);   % FIX

        fprintf('%-28s + %s\n', velXFiles{iVelX}, velYFiles{iVelY});
    end
end

% Bare runs, one per folder
bareTags = fieldnames(bareFolders);

for iBare = 1:numel(bareTags)
    tag        = bareTags{iBare};   % 'Low' or 'High'
    thisFolder = bareFolders.(tag);

    if ~isfolder(thisFolder)
        warning('No bare folder for %s Q: %s', lower(tag), thisFolder);
        continue
    end

    bareVelX = listFiles(thisFolder, 'Ufx');
    bareVelY = listFiles(thisFolder, 'Ufy');
    bareBio  = listFiles(thisFolder, 'biomass');
    iVelX = matchFile(bareVelX, tag);
    iVelY = matchFile(bareVelY, tag);
    iBio  = matchFile(bareBio,  tag);

    if isempty(iVelX) || isempty(iVelY)
        fprintf('Skipped bare %s Q: no Ufx/Ufy pair in %s\n', lower(tag), thisFolder);
        continue
    end

    n = numel(runs) + 1;
    runs(n).label    = sprintf('Bare, %s Q', lower(tag));
    runs(n).type     = 'bare';
    runs(n).group    = ['bare' tag];   % low and high Q are never averaged together
    runs(n).velXFile = fullfile(thisFolder, bareVelX{iVelX});
    runs(n).velYFile = fullfile(thisFolder, bareVelY{iVelY});
    runs(n).biomassFile = '';
    if ~isempty(iBio)
        runs(n).biomassFile = fullfile(thisFolder, bareBio{iBio});
    end
    runs(n).time  = NaN;
    runs(n).color = typeColor.bare;     % FIX: black for both bare runs
    if isfield(bareStyle, tag)          % FIX: ':' for low Q, '--' for high Q
        runs(n).lineStyle = bareStyle.(tag);
    else
        runs(n).lineStyle = '-.';
    end
    runs(n).cleanFrac = cleanFraction(cleanZone, 'bare');   % FIX

    fprintf('%-28s + %s  (bare, %s Q)\n', bareVelX{iVelX}, bareVelY{iVelY}, lower(tag));
end

if isempty(runs)
    error('No velocity fields found. Check the folders in Section 1.');
end
fprintf('\n%d velocity fields found.\n', numel(runs));


%% 3. Process each field

isMagnitude = strcmp(velocityQuantity, 'magnitude');
if isMagnitude
    edges   = logspace(log10(binRangeMagnitude(1)), log10(binRangeMagnitude(2)), nBins + 1);
    centers = sqrt(edges(1:end-1) .* edges(2:end));   % geometric bin center
else
    edges   = linspace(binRangeUx(1), binRangeUx(2), nBins + 1);
    centers = (edges(1:end-1) + edges(2:end)) / 2;
end

% FIX: x label and the symbol used for the mean in the legends
if isMagnitude && normalizeByMean
    xText = 'Normalized Velocity';
elseif isMagnitude
    xText = 'Velocity |U| (mm/s)';
elseif normalizeByMean
    xText = 'Normalized Velocity';
else
    xText = 'Velocity U_x (mm/s)';
end
if isMagnitude
    meanSym = '\mu';
else
    meanSym = '\mu';
end

results = [];

% FIX: check figure for the clean-zone cut
fig0 = [];
if showCleanZoneCheck && ~strcmp(cleanZoneMode, 'none')
    fig0 = newFigure(sprintf('Clean zone check (%s)', cleanZoneMode), figSize);
    tlCheck = tiledlayout(fig0, 'flow', 'TileSpacing', 'compact');
end

for iRun = 1:numel(runs)
    run = runs(iRun);
    fprintf('\n--- %s ---\n', run.label);

    Ux = loadFirstVariable(run.velXFile);
    Uy = loadFirstVariable(run.velYFile);
    [nRows, nCols] = size(Ux);
    isFluid = ~isnan(Ux) & ~isnan(Uy);

    % flow rate from the flux through each cross-section
    UxZero = Ux;
    UxZero(isnan(UxZero)) = 0;
    fluxPerRow  = depth * pixelSize * sum(UxZero, 2);   % m^3/s
    QfieldULmin = median(fluxPerRow) * 1e9 * 60;        % uL/min
    fprintf('Q from velocity field: %.3f uL/min\n', QfieldULmin);

    % biofilm pixels
    isBiofilm = false(nRows, nCols);
    if ~isempty(run.biomassFile) && isfile(run.biomassFile)
        B = loadFirstVariable(run.biomassFile);
        B = B(1:nRows, 1:nCols);
        isBiofilm = isFluid & ~isnan(B) & B < 1;
    end

    % FIX: region kept after the clean-zone cut (Q above still uses the full field)
    [inClean, nCut] = cleanZoneMask(nRows, nCols, run.cleanFrac, flowAxis);
    switch cleanZoneMode
        case 'exclude'
            inRegion = ~inClean;
        case 'only'
            inRegion = inClean;
        otherwise
            inRegion = true(nRows, nCols);
    end
    fprintf('clean zone: %s, %.2f of the length (%d px)\n', cleanZoneMode, run.cleanFrac, nCut);

    % FIX: biofilm fraction inside the kept region only
    biofilmFraction = nnz(isBiofilm & inRegion) / nnz(isFluid & inRegion);

    usePixel = isFluid & inRegion;   % FIX: was isFluid
    if ~includeBiofilm
        usePixel = usePixel & ~isBiofilm;
    end
    if ~any(usePixel(:))
        warning('%s: no fluid pixels left after the clean-zone cut. Skipped.', run.label);
        continue
    end

    % FIX: show the cut on a |U| map
    if ~isempty(fig0)
        nexttile(tlCheck)
        imagesc(log10(sqrt(Ux.^2 + Uy.^2)), 'AlphaData', isFluid);
        axis image off
        hold on
        if flowAxis == 2
            xline(nCut + 0.5, 'r-', 'LineWidth', 1.5);
        else
            yline(nCut + 0.5, 'r-', 'LineWidth', 1.5);
        end
        title(run.label, 'FontSize', fontSize - 3);
    end

    speed = sqrt(Ux(usePixel).^2 + Uy(usePixel).^2);   % m/s
    ux    = Ux(usePixel);
    meanSpeed = mean(speed);
    meanUx    = mean(ux);

    if isMagnitude
        values = speed;
        scale  = meanSpeed;
    else
        values = ux;
        scale  = meanUx;
    end
    if normalizeByMean
        values = values / scale;
    else
        values = values * 1e3;   % mm/s
    end

    if strcmp(pdfWeighting, 'flux')
        weights = speed;
    else
        weights = ones(size(values));
    end

    [pdf, fractionOutside] = weightedPdf(values, weights, edges);
    if fractionOutside > maxOutside
        warning('%s: %.1f%% of the weight falls outside the bins. Widen the bin range.', ...
                run.label, 100 * fractionOutside);
    end

    % mean and variance in mm/s, from the pixel values (not the bins)
    if isMagnitude
        physValues = 1e3 * speed;
    else
        physValues = 1e3 * ux;
    end
    velMeanPhys = sum(weights .* physValues) / sum(weights);
    velVarPhys  = sum(weights .* (physValues - velMeanPhys).^2) / sum(weights);
    velMeanAxis = sum(weights .* values) / sum(weights);   % for the dotted mean line

    fprintf('mean = %.4g mm/s, variance = %.4g (mm/s)^2\n', velMeanPhys, velVarPhys);

    % simple descriptors (per pixel)
    speedNorm        = speed / meanSpeed;
    stagnantFraction = mean(speedNorm < stagnantLevel);
    backflowFraction = mean(ux < 0);
    cvSpeed          = std(speed) / meanSpeed;
    medianSpeedNorm  = median(speedNorm);

    fprintf('mu = %.3f mm/s, <ux> = %.3f mm/s, CV = %.2f\n', 1e3*meanSpeed, 1e3*meanUx, cvSpeed);
    fprintf('biofilm %.1f%%, stagnant %.1f%%, backflow %.1f%%\n', ...
            100*biofilmFraction, 100*stagnantFraction, 100*backflowFraction);

    r = struct();
    r.label            = run.label;
    r.type             = run.type;
    r.group            = run.group;
    r.time             = run.time;
    r.color            = run.color;
    r.lineStyle        = run.lineStyle;
    r.Qfield           = QfieldULmin;
    r.cleanFrac        = run.cleanFrac;   % FIX
    r.nPixels          = numel(values);
    r.meanSpeed        = 1e3 * meanSpeed;
    r.meanUx           = 1e3 * meanUx;
    r.cvSpeed          = cvSpeed;
    r.medianSpeedNorm  = medianSpeedNorm;
    r.biofilmFraction  = biofilmFraction;
    r.stagnantFraction = stagnantFraction;
    r.backflowFraction = backflowFraction;
    r.fractionOutside  = fractionOutside;
    r.velMean          = velMeanPhys;
    r.velVar           = velVarPhys;
    r.velMeanAxis      = velMeanAxis;
    r.pdf              = pdf;

    results = [results, r]; %#ok<AGROW>
end


%% 4. Plots

% 4a. all runs together
fig1 = newFigure('Velocity PDF, all runs', figSize);   % FIX: 3.5 x 3.5 in
hold on
for i = 1:numel(results)
    r = results(i);
    plot(centers, positiveOnly(r.pdf), r.lineStyle, 'Color', r.color, 'LineWidth', 1.2, ...
         'DisplayName', legendText(r.label, meanSym, r.velMean, r.velVar));
    if showMeanLines
        xline(r.velMeanAxis, ':', 'Color', r.color, 'HandleVisibility', 'off');
    end
end
formatPdfAxes(isMagnitude, normalizeByMean, xText, fontSize);
legend('Location', 'southwest', 'FontSize', legFontSize, 'Box', 'off', 'FontWeight','bold');

% 4b. one panel per type. All times share the type color, so the line
% style tells the times apart.
plotTypes = [typeNames, {'bare'}];
plotTypes = plotTypes(ismember(plotTypes, {results.type}));
timeStyles = {'-', '--', '-.', ':'};

fig2 = newFigure('Velocity PDF per type', figSize);   % FIX: 3.5 x 3.5 in
tiledlayout('flow', 'TileSpacing', 'compact');

for iType = 1:numel(plotTypes)
    typeName = plotTypes{iType};
    idx = find(strcmp({results.type}, typeName));
    [~, order] = sort([results(idx).time]);
    idx = idx(order);

    nexttile
    hold on
    for k = 1:numel(idx)
        r = results(idx(k));
        if strcmp(typeName, 'bare')
            style = r.lineStyle;
        else
            style = timeStyles{mod(k - 1, numel(timeStyles)) + 1};
        end
        plot(centers, positiveOnly(r.pdf), style, 'Color', r.color, 'LineWidth', 1.2, ...
             'DisplayName', legendText(r.label, meanSym, r.velMean, r.velVar));
    end
    formatPdfAxes(isMagnitude, normalizeByMean, xText, fontSize - 2);
    legend('Location', 'southwest', 'FontSize', legFontSize, 'Box', 'off', 'FontWeight','bold');
end

% 4c. pooled PDF per experiment type
fig3   = [];
pooled = struct('type', {}, 'n', {}, 'pdfMean', {}, 'pdfLow', {}, 'pdfHigh', {}, ...
                'velMean', {}, 'velVar', {}, 'color', {}, 'name', {});

typeList    = fieldnames(useTimes);
isUsed      = ~cellfun(@isempty, struct2cell(useTimes));
pooledTypes = typeList(isUsed)';
if pooledBare
    bareGroups  = unique({results(strcmp({results.type}, 'bare')).group}, 'stable');
    pooledTypes = [pooledTypes, bareGroups];
end

if plotPooled
    fig3 = newFigure('Pooled velocity PDF', figSize);   % FIX: 3.5 x 3.5 in
    hold on

    for iType = 1:numel(pooledTypes)
        typeName = pooledTypes{iType};
        idx = find(strcmp({results.group}, typeName));
        if isempty(idx)
            continue
        end
        isBareGroup = strcmp(results(idx(1)).type, 'bare');

        % same bins for every run, so average bin by bin (each run counts equally)
        pdfStack = vertcat(results(idx).pdf);
        pdfMean  = mean(pdfStack, 1);

        switch pooledSpread
            case 'minmax'
                pdfLow  = min(pdfStack, [], 1);
                pdfHigh = max(pdfStack, [], 1);
            case 'std'
                pdfLow  = pdfMean - std(pdfStack, 0, 1);
                pdfHigh = pdfMean + std(pdfStack, 0, 1);
            otherwise
                pdfLow  = pdfMean;
                pdfHigh = pdfMean;
        end

        % equal-weight mix: mean of the means, variance = mean variance + spread of the means
        runMeans   = [results(idx).velMean];
        runVars    = [results(idx).velVar];
        pooledMean = mean(runMeans);
        pooledVar  = mean(runVars) + mean((runMeans - pooledMean).^2);
        pooledMeanAxis = mean([results(idx).velMeanAxis]);

        color     = results(idx(1)).color;
        lineStyle = results(idx(1)).lineStyle;   % FIX: ':' / '--' for the bare runs, '-' otherwise
        if isBareGroup
            name = results(idx(1)).label;        % 'Bare, low Q' / 'Bare, high Q'
        else
            name = typeLabel.(typeName);
        end

        if numel(idx) > 1 && ~strcmp(pooledSpread, 'none')
            bandLow = max(pdfLow, pdfFloor);
            ok = pdfHigh > pdfFloor;
            fill([centers(ok), fliplr(centers(ok))], [bandLow(ok), fliplr(pdfHigh(ok))], color, ...
                 'FaceAlpha', 0.2, 'EdgeColor', 'none', 'HandleVisibility', 'off');
        end

        % FIX: legend = color + type + <|U|> + sigma^2
        legendName = legendText(name, meanSym, pooledMean, pooledVar);
        plot(centers, positiveOnly(pdfMean), lineStyle, 'Color', color, 'LineWidth', 1.5, ...
             'DisplayName', legendName);
        if showMeanLines
            xline(pooledMeanAxis, ':', 'Color', color, 'HandleVisibility', 'off');
        end

        n = numel(pooled) + 1;
        pooled(n).type    = typeName;
        pooled(n).n       = numel(idx);
        pooled(n).pdfMean = pdfMean;
        pooled(n).pdfLow  = pdfLow;
        pooled(n).pdfHigh = pdfHigh;
        pooled(n).velMean = pooledMean;
        pooled(n).velVar  = pooledVar;
        pooled(n).color   = color;
        pooled(n).name    = legendName;
    end

    formatPdfAxes(isMagnitude, normalizeByMean, xText, fontSize);
    legend('Location', 'southwest', 'FontSize', legFontSize, 'Box', 'off', 'FontWeight','bold');
end


%% 5. Tables and output

summary = table( ...
    string({results.label})', string({results.type})', [results.time]', ...
    [results.Qfield]', [results.cleanFrac]', [results.nPixels]', ...
    [results.meanSpeed]', [results.meanUx]', ...
    [results.cvSpeed]', [results.medianSpeedNorm]', ...
    [results.biofilmFraction]', [results.stagnantFraction]', [results.backflowFraction]', ...
    [results.fractionOutside]', ...
    [results.velMean]', [results.velVar]', ...
    'VariableNames', {'Run', 'Type', 'Time_hr', ...
                      'Qfield_uLmin', 'cleanZoneFraction', 'nPixels', ...   % FIX
                      'meanSpeed_mm_s', 'meanUx_mm_s', ...
                      'CV_speed', 'medianSpeed_over_mean', ...
                      'biofilmFraction', 'stagnantFraction', 'backflowFraction', ...
                      'fractionOutsideBins', ...
                      'velocityMean_mm_s', 'velocityVariance_mm2_s2'});
disp(summary)

if ~isempty(pooled)
    pooledSummary = table(string({pooled.type})', [pooled.n]', [pooled.velMean]', [pooled.velVar]', ...
        'VariableNames', {'Type', 'nRuns', 'velocityMean_mm_s', 'velocityVariance_mm2_s2'});
    disp(pooledSummary)
end

if ~isfolder(outFolder)
    mkdir(outFolder);
end
writetable(summary, fullfile(outFolder, 'velocity_PDF_summary.csv'));
if ~isempty(pooled)
    writetable(pooledSummary, fullfile(outFolder, 'velocity_PDF_pooled_summary.csv'));
end

pdfTable = array2table([centers', vertcat(results.pdf)'], ...
    'VariableNames', [{'binCenter'}, matlab.lang.makeUniqueStrings( ...
                      matlab.lang.makeValidName({results.label}))]);
writetable(pdfTable, fullfile(outFolder, 'velocity_PDF_curves.csv'));

save(fullfile(outFolder, 'velocity_PDF_results.mat'), 'results', 'summary', 'pooled', ...
     'edges', 'centers', 'velocityQuantity', 'normalizeByMean', 'pdfWeighting', 'includeBiofilm', ...
     'cleanZoneMode', 'cleanZone', 'flowAxis');   % FIX

figs      = {fig0, fig1, fig2, fig3};   % FIX: clean-zone check added
fileNames = {'clean_zone_check', 'velocity_PDF_all', 'velocity_PDF_per_type', 'velocity_PDF_pooled'};
for i = 1:numel(figs)
    if ~isempty(figs{i})
        exportgraphics(figs{i}, fullfile(outFolder, [fileNames{i} '.png']), 'Resolution', 300);
    end
end


%% Local functions

function fig = newFigure(name, figSize)
% FIX: white figure of a fixed size in inches
    fig = figure('Name', name, 'Color', 'w', 'Units', 'inches');
    fig.Position(3:4) = figSize;
end

function frac = cleanFraction(cleanZone, typeName)
% FIX: clean-zone fraction for one type (0 if not set), clipped to [0 1]
    frac = 0;
    if isfield(cleanZone, typeName)
        frac = min(max(cleanZone.(typeName), 0), 1);
    end
end

function [mask, nCut] = cleanZoneMask(nRows, nCols, frac, flowAxis)
% FIX: true over the first frac of the reactor length, counted from the inlet
    mask = false(nRows, nCols);
    if flowAxis == 2
        nCut = round(frac * nCols);
        mask(:, 1:nCut) = true;
    else
        nCut = round(frac * nRows);
        mask(1:nCut, :) = true;
    end
end

function X = loadFirstVariable(filePath)
% first variable in a .mat file, whatever its name
    if ~isfile(filePath)
        error('File not found: %s', filePath);
    end
    S = load(filePath);
    names = fieldnames(S);
    X = S.(names{1});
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

function [pdf, fractionOutside] = weightedPdf(values, weights, edges)
% weighted PDF on fixed bins; values outside the bins (and zeros on log
% bins) go into fractionOutside
    bin    = discretize(values, edges);
    inside = ~isnan(bin);
    totalWeight = sum(weights);
    binWeight = accumarray(bin(inside), weights(inside), [numel(edges) - 1, 1])';
    pdf = binWeight ./ (totalWeight * diff(edges));
    fractionOutside = 1 - sum(binWeight) / totalWeight;
end

function y = positiveOnly(y)
% empty bins become gaps on the log axis
    y(y <= 0) = NaN;
end

function formatPdfAxes(isMagnitude, normalizeByMean, xText, fontSize)
    ax = gca;
    if isMagnitude
        ax.XScale = 'log';
    end
    ax.YScale = 'log';
    % FIX: no ylim -> both axes autoscale to the data

    % if normalizeByMean
    %     xline(1, '--', 'Color', [0.5 0.5 0.5], 'HandleVisibility', 'off');
    % end
    xlabel(xText, 'FontWeight','bold');
    ylabel('PDF', 'FontWeight','bold');
    ax.FontSize = fontSize;
    box on

    % FIX: grid lines only at the decades (10^n), no minor grid
    grid on
    ax.XMinorGrid = 'off';
    ax.YMinorGrid = 'off';
    ax.YTick = decadeTicks(ax.YLim);
    if isMagnitude
        ax.XTick = decadeTicks(ax.XLim);
    end
end

function ticks = decadeTicks(lims)
% one tick per order of magnitude across the current axis range
    ticks = 10.^(floor(log10(lims(1))):ceil(log10(lims(2))));
end

function txt = legendText(name, meanSym, meanVel, varVel)
% FIX: "type: <|U|> = ... mm/s, sigma^2 = ... mm^2/s^2"
    % txt = sprintf('%s: %s = %.3g mm/s, \\sigma^2 = %.3g mm^2/s^2', ...
    %               name, meanSym, meanVel, varVel);
    txt = sprintf('%s, %s = %.3g mm/s', ...
                  name, meanSym, meanVel);
end