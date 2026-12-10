%% plot_window_mean_std.m
%
% Bar chart of the mean ± SD of total biomass, bulk DO, and the hydraulic
% response over one or more time windows of ONE experiment, with the value
% and the number of data points (n) printed on every bar.
%
% Input:  processed_data/plots/replicate_data/<experiment>_manuscript_data.mat
%         written by figures/plot_1panel_for_manuscripts_v2.m (run it first).
%         Times are on the same axis as that figure: if it shifted the data,
%         t = 0 h is the peak bulk permeability.
%
% The script checks which signals the experiment has:
%   - Total biomass (%)      if biomass was saved
%   - Bulk DO (mg/L)         if the experiment had optodes (repData.hasDO)
%   - Hydraulic response     flowrate (µL/min) for cP, ΔP (mbar) for cQ
%
% Statistics, per signal and window: mean, SD, and n of the values with
% WINDOW_START <= t <= WINDOW_END. SD describes how much the signal varies
% over time inside the window. The hydraulic values are the smoothed series
% (q_smooth, dP_smooth), so their SD is smaller than the SD of the raw
% sensor readings, and their n counts sensor samples (about 1 per second),
% which are not independent.
%
% Output (processed_data/plots/):
%   <experiment>_window_mean_std_<windows>.png   300 dpi
%   <experiment>_window_mean_std_<windows>.csv   the numbers on the bars

clear; clc; close all;

%% ---- User settings -----------------------------------------------------

% Time window(s) in hours, one row per window: [start end]
% e.g. [10 20] or [0 10; 30 40; 60 70]. Leave [] to be asked.
WINDOWS = [];

% Hydraulic signal: 'auto' (flowrate for cP, ΔP for cQ), 'flowrate',
% 'deltaP', or 'both'
HYDRAULICS = 'auto';

% Number format of the mean ± SD labels
VALUE_FMT = '%.2f';

% Colors (hydraulics follow the manuscript convention)
colBiomass  = [0.25 0.25 0.25];
colDO       = [0.10 0.40 0.45];
colFlowrate = [0 0.2667 0.5333];        % darkBlue, cP flowrate
colDeltaP   = [0.8667 0.6667 0.2];      % gold, cQ ΔP

panelW_in = 2.4;    % width of one panel (inches)
figH_in   = 3.2;    % figure height (inches)
fontSize  = 9;

%% ---- Paths -------------------------------------------------------------

% This script sits one folder below analysis_scripts (analysis_scripts\figures\).
thisScriptDir = fileparts(mfilename('fullpath'));
if isempty(thisScriptDir) || contains(thisScriptDir, 'LiveEditorEvaluationHelper')
    thisScriptDir = pwd;   % Run Section: assumes MATLAB is in this script's folder
end
mainPath    = fileparts(thisScriptDir);   % ...\<experiment>\analysis_scripts
projectPath = fileparts(mainPath);        % ...\<experiment>
plotPath    = fullfile(projectPath, 'processed_data', 'plots');
repDataPath = fullfile(plotPath, 'replicate_data');
[~, expLabel] = fileparts(projectPath);

repFile = fullfile(repDataPath, sprintf('%s_manuscript_data.mat', expLabel));
if ~isfile(repFile)
    % Fall back to the only file in the folder, if there is exactly one
    cand = dir(fullfile(repDataPath, '*_manuscript_data.mat'));
    if numel(cand) == 1
        repFile = fullfile(repDataPath, cand(1).name);
    else
        error(['Not found: %s\n' ...
               'Run figures/plot_1panel_for_manuscripts_v2.m for this experiment first.'], repFile);
    end
end
L = load(repFile, 'repData');
R = L.repData;
fprintf('Loaded %s\n', repFile);
fprintf('Experiment: %s (%s)\n', R.expLabel, R.exp_type);

%% ---- Time windows --------------------------------------------------------

if isempty(WINDOWS)
    if isfield(R, 'shiftedToPeak') && R.shiftedToPeak
        fprintf('Time axis: t = 0 h at peak bulk permeability.\n');
    end
    if isfield(R, 'xMax_h')
        fprintf('Data run to t = %.1f h.\n', R.xMax_h);
    end
    WINDOWS = input('Time window(s) in hours, [start end] or [s1 e1; s2 e2]: ');
end
if isempty(WINDOWS) || size(WINDOWS, 2) ~= 2 || any(WINDOWS(:,2) <= WINDOWS(:,1))
    error('WINDOWS must be [start end] rows with end > start, e.g. [10 20; 40 50].');
end
nW = size(WINDOWS, 1);

%% ---- Find the available signals -------------------------------------------

sig = struct('name', {}, 'unit', {}, 't', {}, 'y', {}, 'color', {});

if isfield(R, 'hours_img_bio') && ~isempty(R.hours_img_bio) && any(~isnan(R.biomass_plot))
    sig(end+1) = makeSignal('Total biomass', '%', R.hours_img_bio, R.biomass_plot, colBiomass);
else
    fprintf('No biomass data: skipped.\n');
end

if isfield(R, 'hasDO') && R.hasDO
    if isfield(R, 'DO_mgpl_plot')
        doVals = R.DO_mgpl_plot;
    else
        doVals = R.DO_pct_plot / 100 * R.DO_MAX_MGPL;   % older files saved % only
    end
    sig(end+1) = makeSignal('Bulk DO', 'mg/L', R.hours_img_DO, doVals, colDO);
else
    fprintf('No DO data (no optode in this experiment): skipped.\n');
end

switch lower(HYDRAULICS)
    case 'auto'
        if R.flag_cP, hyd = {'flowrate'}; else, hyd = {'deltap'}; end
    case 'both'
        hyd = {'flowrate', 'deltap'};
    case {'flowrate', 'deltap'}
        hyd = {lower(HYDRAULICS)};
    otherwise
        error('HYDRAULICS must be ''auto'', ''flowrate'', ''deltaP'', or ''both''.');
end
for k = 1:numel(hyd)
    if strcmp(hyd{k}, 'flowrate') && isfield(R, 'q_smooth') && ~isempty(R.q_smooth)
        sig(end+1) = makeSignal('Flowrate', '\muL/min', R.hours_q, R.q_smooth, colFlowrate); %#ok<SAGROW>
    elseif strcmp(hyd{k}, 'deltap') && isfield(R, 'dp_smooth') && ~isempty(R.dp_smooth)
        sig(end+1) = makeSignal('\DeltaP', 'mbar', R.hours_p, R.dp_smooth, colDeltaP); %#ok<SAGROW>
    else
        fprintf('No %s data: skipped.\n', hyd{k});
    end
end

nS = numel(sig);
if nS == 0
    error('No biomass, DO, or hydraulic data found in %s.', repFile);
end

%% ---- Statistics ---------------------------------------------------------

M  = nan(nS, nW);   % mean
SD = nan(nS, nW);   % standard deviation
N  = zeros(nS, nW); % number of data points

for s = 1:nS
    for w = 1:nW
        in = sig(s).t >= WINDOWS(w,1) & sig(s).t <= WINDOWS(w,2) & ~isnan(sig(s).y);
        N(s,w) = sum(in);
        if N(s,w) >= 1
            M(s,w) = mean(sig(s).y(in));
        end
        if N(s,w) >= 2
            SD(s,w) = std(sig(s).y(in));
        end
        if N(s,w) == 0
            fprintf('  %s: no data in %g-%g h\n', strrep(sig(s).name, '\', ''), WINDOWS(w,1), WINDOWS(w,2));
        end
    end
end

%% ---- Table: Command Window and CSV ---------------------------------------

rows = nS * nW;
T = table('Size', [rows 7], ...
    'VariableTypes', {'string','string','double','double','double','double','double'}, ...
    'VariableNames', {'Signal','Unit','Start_h','End_h','Mean','SD','N'});
r = 0;
for s = 1:nS
    for w = 1:nW
        r = r + 1;
        T.Signal(r)  = plainText(sig(s).name);
        T.Unit(r)    = plainText(sig(s).unit);
        T.Start_h(r) = WINDOWS(w,1);
        T.End_h(r)   = WINDOWS(w,2);
        T.Mean(r)    = M(s,w);
        T.SD(r)      = SD(s,w);
        T.N(r)       = N(s,w);
    end
end
disp(T);

winTag = strjoin(arrayfun(@(a, b) sprintf('%s-%sh', numTag(a), numTag(b)), ...
                 WINDOWS(:,1), WINDOWS(:,2), 'UniformOutput', false), '_');
outBase = fullfile(plotPath, sprintf('%s_window_mean_std_%s', expLabel, winTag));
writetable(T, [outBase '.csv']);

%% ---- Figure -------------------------------------------------------------

winLabels = arrayfun(@(a, b) sprintf('%g–%g h', a, b), WINDOWS(:,1), WINDOWS(:,2), ...
                     'UniformOutput', false);

fig = figure('Units', 'inches', 'Position', [1 1 panelW_in*nS figH_in], 'Color', 'w');
tl  = tiledlayout(fig, 1, nS, 'TileSpacing', 'compact', 'Padding', 'compact');

titleStr = sprintf('%s (%s)', expLabel, R.exp_type);
if isfield(R, 'shiftedToPeak') && R.shiftedToPeak
    titleStr = {titleStr, 't = 0 h at peak bulk permeability'};
end
title(tl, titleStr, 'FontSize', fontSize, 'Interpreter', 'none');

for s = 1:nS
    ax = nexttile(tl);
    hold(ax, 'on');

    x = 1:nW;
    b = bar(ax, x, M(s,:), 0.6, 'FaceColor', sig(s).color, 'EdgeColor', 'none');
    if nW == 1, b.BarWidth = 0.5; end
    errorbar(ax, x, M(s,:), SD(s,:), 'k', 'LineStyle', 'none', ...
             'LineWidth', 0.8, 'CapSize', 6);

    % y range with room for the labels
    SDz = SD(s,:);  SDz(isnan(SDz)) = 0;     % windows with n = 1 have no SD
    top = max(M(s,:) + SDz, [], 'omitnan');
    bot = min([0, min(M(s,:) - SDz, [], 'omitnan')]);
    if isempty(top) || isnan(top), top = 1; end
    span = max(top - bot, eps);
    ylim(ax, [bot, top + 0.35*span]);

    % value and n on every bar
    for w = 1:nW
        if N(s,w) == 0
            text(ax, w, bot + 0.05*span, 'no data', 'HorizontalAlignment', 'center', ...
                 'VerticalAlignment', 'bottom', 'FontSize', fontSize-1, 'Color', [0.5 0.5 0.5]);
            continue
        end
        yLab = M(s,w);
        if ~isnan(SD(s,w)), yLab = yLab + SD(s,w); end
        if isnan(SD(s,w))
            valStr = sprintf(VALUE_FMT, M(s,w));
        else
            valStr = sprintf([VALUE_FMT ' ± ' VALUE_FMT], M(s,w), SD(s,w));
        end
        text(ax, w, yLab + 0.03*span, {valStr, sprintf('n = %s', commaInt(N(s,w)))}, ...
             'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
             'FontSize', fontSize-1);
    end

    xlim(ax, [0.4, nW + 0.6]);
    set(ax, 'XTick', x, 'XTickLabel', winLabels, 'FontSize', fontSize, ...
            'TickDir', 'out', 'Box', 'off', 'LineWidth', 0.6);
    if nW > 2, xtickangle(ax, 30); end
    ylabel(ax, sprintf('%s (%s)', sig(s).name, sig(s).unit), 'FontSize', fontSize);
    hold(ax, 'off');
end

exportgraphics(fig, [outBase '.png'], 'Resolution', 300);
fprintf('Saved %s.png\n', outBase);
fprintf('Saved %s.csv\n', outBase);

%% ---- Local functions ----------------------------------------------------

function s = makeSignal(name, unit, t, y, color)
    s = struct('name', name, 'unit', unit, 't', t(:), 'y', y(:), 'color', color);
end

function out = plainText(str)
    % TeX names for the figure, plain text for the CSV
    out = string(strrep(strrep(str, '\DeltaP', 'deltaP'), '\mu', 'u'));
end

function out = numTag(v)
    % 12.5 -> '12p5' so the file name has no extra dots
    out = strrep(sprintf('%g', v), '.', 'p');
end

function out = commaInt(n)
    % 36001 -> '36,001'
    s = sprintf('%d', n);
    k = numel(s) - 3;
    while k > 0
        s = [s(1:k) ',' s(k+1:end)];
        k = k - 3;
    end
    out = s;
end
