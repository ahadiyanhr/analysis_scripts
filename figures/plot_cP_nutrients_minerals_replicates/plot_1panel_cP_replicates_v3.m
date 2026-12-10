% plot_1panel_cP_replicates.m
%
% Single-panel overlay of the hydraulic response of up to 4 experiments
% (cP replicates). Same figure size, fonts and legend placement as
% plot_1panel_for_manuscripts_v3.m; the panel is wider because there are
% no right axes.
%   Left axis : flowrate (or dP), black; one color per experiment
%   No right axes (no biomass, no bulk DO), no panel note
%
% t = 0 is the early peak in bulk permeability (k ~ Q/dP) of EACH
% experiment, same rule as v3; data before each peak are dropped.
%
% Folder layout (the script finds its own folder, wherever it sits):
%
%   <combined_folder>\
%       plot_1panel_cP_replicates.m       <- this script
%       exp1\  *__reader_flowrate*.txt  *__ob1_pressures*.txt  [sensor_offset.xlsx]
%       exp2\  ...
%       exp3\  ...
%       exp4\  ...
%       plots\                            <- created; PDF + TIF go here
%
% Each subfolder holds the two raw sensor txt files of one experiment, named
% as in pq_cleaning.m. sensor_offset.xlsx (copied from that experiment's
% logs\ folder) is optional; without it the offsets in the settings are used.
%
% Export: PDF (vector) + TIF (600 dpi).

clear; clc; close all;

%% ---- Settings: experiments  <-- edit here --------------------------------

% subfolder names, one per experiment (in plotting order; 1 to 4 entries)
expFolders = {'cP LB 5_1', 'cP LB 20_1', 'cP Ca amend', 'cP Mg amend'};

% legend labels, one per experiment (TeX allowed, e.g. '12 \muL min^{-1}')
expLabels  = {'LB Broth (5:1)', 'LB Broth (20:1)', 'Ca amendment', 'Mg amendment'};

% colors, one per experiment: black, blue, rose, gold (Paul Tol high-contrast)
black    = [0      0      0     ];
darkBlue = [0.0000 0.2667 0.5333];
rose     = [0.7333 0.3333 0.4000];
gold     = [0.8667 0.6667 0.2000];
expColors = {black, darkBlue, rose, gold};

% sensor offsets used when a subfolder has no sensor_offset.xlsx
% (one value per experiment; 0 = no correction)
flowrateOffset = [0 0 0 0];   % uL/min
dPOffset       = [0 0 0 0];   % mbar

% what to plot on the left axis: 'flowrate' (cP response) or 'deltaP'
PLOT_VAR = 'flowrate';

% end of the x-axis in plotted (shifted) hours; [] = longest experiment
X_MAX_H = [];

%% ---- Settings: processing (same as pq_cleaning.m and v3) -----------------

SMOOTH_WINDOW   = 20;     % samples, movmean on Q and dP (pq_cleaning.m)
DT_TOL          = 0.15;   % s, tolerance for detecting 1 s logging

SHIFT_TO_PEAK   = true;
K_SMOOTH_WINDOW = 5000;   % samples
DP_MIN_MBAR     = 0.1;    % dP below this -> k undefined
PEAK_SEARCH_H   = 30;     % search the peak only in the first 30 h

% FIX: spike removal (Hampel filter) on the raw data, before smoothing.
% A sample is a spike when it lies more than DESPIKE_NSIGMA robust standard
% deviations (1.4826*MAD) from the median of a window of DESPIKE_WIN samples
% around it; it is then replaced by that median. Spikes shorter than about
% half the window are removed; changes that last longer than that are kept.
DESPIKE_Q     = true;     % flowrate
DESPIKE_DP    = true;     % dP
DESPIKE_WIN   = 10000;      % samples (1 Hz logging -> 5 min); must exceed 2x the longest spike
DESPIKE_NSIGMA = 1;       % lower = more aggressive
DESPIKE_FLOOR_Q  = 0.2;   % uL/min, minimum spread; stops a flat signal (MAD ~ 0) from flagging everything
DESPIKE_FLOOR_DP = 0.2;   % mbar, same for dP
CHECK_DESPIKE = false;    % true: one figure per experiment, raw vs despiked, to tune the settings

%% ---- Settings: figure (copied from v3) -------------------------------------

% event markers above the panel; leave empty for none
eventTimes   = [];               % plotted hours, e.g. [5.5 20 37]
eventLabels  = {};               % e.g. {' ', ' ', ' '}
eventColor   = [1 0 0];
eventTickLW  = 2.5;              % pt
eventTickLen = 0.1;              % fraction of panel height

LEG_LOCATION = 'northoutside';   % 'northoutside' = above the panel; any other value = inside
LEG_GAP_IN   = 0.15;             % inches between panel top and legend bottom
LEG_BAND_IN  = 0.20;             % extra top margin reserved for the legend row
lgndfontsize = 10;

lwHyd = 2;
clrAxis = [0 0 0];               % left axis is black: colors code experiments, not variables

% figure layout (inches) -- same figure size and left/bottom/top margins as v3
figW_in   = 8;
figH_in   = 3.14;
marginL   = 0.60;
marginR   = 0.25;   % FIX: was 1.15 (room for v3's two right axes); now only a
                    % small gap for the box edge and the last x tick label
marginB   = 0.45;
marginT   = 0.30;
lablefontsize = 11;

if strcmpi(LEG_LOCATION, 'northoutside')
    marginT = marginT + LEG_BAND_IN;
end

%% ---- Paths -------------------------------------------------------------

rootPath = fileparts(mfilename('fullpath'));
if isempty(rootPath) || contains(rootPath, 'LiveEditorEvaluationHelper')
    rootPath = pwd;   % Run Section: assumes MATLAB is in this script's folder
end
plotPath = fullfile(rootPath, 'plots');
if ~exist(plotPath, 'dir')
    mkdir(plotPath);
end

nExp = numel(expFolders);
if nExp > 4 || numel(expLabels) ~= nExp
    error('expFolders and expLabels need the same number of entries (1 to 4).');
end
flag_Q = strcmpi(PLOT_VAR, 'flowrate');

%% ---- Load and process each experiment ------------------------------------

exps = struct('h', {}, 'y', {});
for e = 1:nExp
    expPath = fullfile(rootPath, expFolders{e});
    fprintf('\n[%d] %s\n', e, expFolders{e});
    [h_q, q_s, h_p, dp_s, q_raw, dp_raw] = loadHydraulics(expPath, flowrateOffset(e), dPOffset(e), ...
        SMOOTH_WINDOW, DT_TOL);

    % FIX: remove spikes from the raw aligned data, then smooth as before
    if DESPIKE_Q
        [q_clean, nQ] = despikeHampel(q_raw, DESPIKE_WIN, DESPIKE_NSIGMA, DESPIKE_FLOOR_Q);
        fprintf('    Q spikes replaced: %d (%.2f%%)\n', nQ, 100*nQ/numel(q_raw));
    else
        q_clean = q_raw;
    end
    if DESPIKE_DP
        [dp_clean, nP] = despikeHampel(dp_raw, DESPIKE_WIN, DESPIKE_NSIGMA, DESPIKE_FLOOR_DP);
        fprintf('    dP spikes replaced: %d (%.2f%%)\n', nP, 100*nP/numel(dp_raw));
    else
        dp_clean = dp_raw;
    end
    if CHECK_DESPIKE
        figure('Name', ['Despike check: ' expFolders{e}], 'Color', 'w');
        subplot(2,1,1); plot(h_q, q_raw, 'Color', [0.7 0.7 0.7]); hold on;
        plot(h_q, q_clean, 'k'); ylabel('Q (\muL min^{-1})'); legend('raw', 'despiked');
        title(expFolders{e}, 'Interpreter', 'none');
        subplot(2,1,2); plot(h_p, dp_raw, 'Color', [0.7 0.7 0.7]); hold on;
        plot(h_p, dp_clean, 'k'); ylabel('\DeltaP (mbar)'); xlabel('Time (h)');
    end
    q_s  = movmean(q_clean,  SMOOTH_WINDOW);
    dp_s = movmean(dp_clean, SMOOTH_WINDOW);

    if SHIFT_TO_PEAK
        % k ~ Q/dP; q and dP are already aligned, so h_q == h_p
        q_k  = movmean(q_s,  K_SMOOTH_WINDOW);
        dp_k = movmean(dp_s, K_SMOOTH_WINDOW);
        k    = q_k ./ dp_k;
        k(dp_k < DP_MIN_MBAR | k <= 0) = NaN;
        k(h_q > h_q(1) + PEAK_SEARCH_H) = NaN;

        [kMax, iPeak] = max(k, [], 'omitnan');
        if isnan(kMax)
            error('[%s] No measurable k (dP > %.2f mbar) in the first %.1f h.', ...
                expFolders{e}, DP_MIN_MBAR, PEAK_SEARCH_H);
        end
        t_peak_h = h_q(iPeak);
        fprintf('    Peak k at %.2f h -> t = 0\n', t_peak_h);

        h_q = h_q - t_peak_h;
        h_p = h_p - t_peak_h;
        keep = h_q >= 0;   h_q = h_q(keep);   q_s  = q_s(keep);
        keep = h_p >= 0;   h_p = h_p(keep);   dp_s = dp_s(keep);
    end

    if flag_Q
        exps(e).h = h_q;   exps(e).y = q_s;
    else
        exps(e).h = h_p;   exps(e).y = dp_s;
    end
end

if isempty(X_MAX_H)
    xMax_h = max(cellfun(@max, {exps.h}));
else
    xMax_h = X_MAX_H;
end

%% ---- Figure and axis -----------------------------------------------------

fig = figure('Color', 'w', 'Units', 'inches', 'Position', [1 1 figW_in figH_in]);

axW = figW_in - marginL - marginR;
axH = figH_in - marginB - marginT;
pos = [marginL/figW_in, marginB/figH_in, axW/figW_in, axH/figH_in];

axHyd = axes(fig, 'Units', 'normalized', 'Position', pos);
set(axHyd, 'PositionConstraint', 'innerposition', ...
    'FontName', 'helvetica', 'FontSize', 10, 'FontWeight', 'bold', ...
    'LineWidth', 0.8, 'TickDir', 'in', 'NextPlot', 'add');

%% ---- Left axis: hydraulics, one line per experiment ---------------------

hLines = gobjects(nExp, 1);   % handles for the legend
for e = 1:nExp
    hLines(e) = plot(axHyd, exps(e).h, exps(e).y, '-', ...
        'Color', expColors{e}, 'LineWidth', lwHyd);
end

axHyd.YColor = clrAxis;
if flag_Q
    ylabel(axHyd, 'Flowrate (\muL min^{-1})', 'Color', clrAxis, 'FontSize', lablefontsize);
    ylim(axHyd, [-0.5 12.5]);
    axHyd.YTick = 0:2:12;
    yline(axHyd, 0, '--', 'Color', clrAxis, 'LineWidth', 0.9, 'Alpha', 0.5, ...
        'HandleVisibility', 'off');
else
    ylabel(axHyd, '\DeltaP (mbar)', 'Color', clrAxis, 'FontSize', lablefontsize);
    yMax = max(cellfun(@max, {exps.y}));
    ylim(axHyd, [0, yMax*1.15 + eps]);
end

xlim(axHyd, [0 xMax_h]);
xt = axHyd.XTick;
axHyd.XTick = xt(xt > 0 & xt < xMax_h);   % no labels on the limits
xlabel(axHyd, 'Experiment time (h)', 'FontSize', lablefontsize);
grid(axHyd, 'on');
axHyd.GridAlpha = 0.15;
box(axHyd, 'on');

%% ---- Legend (same placement code as v3) -----------------------------------

legOutside = strcmpi(LEG_LOCATION, 'northoutside');
if legOutside
    legLoc = 'none';
else
    legLoc = LEG_LOCATION;
end

lgd = legend(axHyd, hLines, expLabels, 'Location', legLoc, ...
    'Orientation', 'horizontal', 'Box', 'off', 'FontName', 'helvetica', ...
    'FontSize', lgndfontsize, 'FontWeight', 'bold', 'AutoUpdate', 'off', ...
    'Interpreter', 'tex');
lgd.ItemTokenSize = [18 8];

if legOutside
    drawnow;                                   % legend size is known only after rendering
    lgd.Units = 'inches';
    lp = lgd.Position;
    lgd.Position = [marginL + (axW - lp(3))/2, ...   % centred over the panel
                    marginB + axH + LEG_GAP_IN, ...  % above the event labels
                    lp(3), lp(4)];
    axHyd.InnerPosition = pos;                 % guard against any layout shift
end

%% ---- Event markers above the panel (optional) -----------------------------

if ~isempty(eventTimes)
    axEvt = axes(fig, 'Units', 'normalized', 'Position', pos, ...
        'Color', 'none', 'XLim', [0 xMax_h], 'YLim', [0 1], ...
        'XColor', 'none', 'YColor', 'none', 'HitTest', 'off', ...
        'HandleVisibility', 'off', 'NextPlot', 'add');
    for i = 1:numel(eventTimes)
        line(axEvt, eventTimes(i)*[1 1], [1-eventTickLen 1], ...
            'Color', eventColor, 'LineWidth', eventTickLW, 'Clipping', 'off');
        text(axEvt, eventTimes(i), 1.01, eventLabels{i}, ...
            'Color', eventColor, 'FontName', 'helvetica', 'FontSize', 11, ...
            'FontWeight', 'bold', 'HorizontalAlignment', 'center', ...
            'VerticalAlignment', 'bottom', 'Interpreter', 'none', 'Clipping', 'off');
    end
end

%% ---- Export ---------------------------------------------------------------

pdfOut = fullfile(plotPath, 'timeseries_1panel_cP_replicates.pdf');
tifOut = fullfile(plotPath, 'timeseries_1panel_cP_replicates.tif');
exportgraphics(fig, pdfOut, 'ContentType', 'vector');
exportgraphics(fig, tifOut, 'Resolution', 600);
fprintf('\nSaved:\n  %s\n  %s\n', pdfOut, tifOut);


%% ==== Local function ========================================================

function [h_q, q_s, h_p, dp_s, q_raw, dp_raw] = loadHydraulics(expPath, qOff, dpOff, win, tol)
% Reads the raw sensor txt files in expPath and repeats pq_cleaning.m:
% offsets, 1 s logging start, time normalisation, alignment, smoothing.
% Returns hours from the first aligned sample (h_q == h_p after alignment).

    files = dir(fullfile(expPath, '*.txt'));
    flowrate_file = '';  pressure_file = '';  exp_type = '';
    for i = 1:numel(files)
        fname = files(i).name;
        if contains(fname, '__ob1_flowrate')
            flowrate_file = fname;
        elseif contains(fname, '__reader_pressures')
            pressure_file = fname;  exp_type = 'ConstantFlowRate';
        elseif contains(fname, '__ob1_pressures')
            pressure_file = fname;
        elseif contains(fname, '__reader_flowrate')
            flowrate_file = fname;  exp_type = 'ConstantPressure';
        end
    end
    if isempty(exp_type) || isempty(flowrate_file) || isempty(pressure_file)
        error('Flowrate/pressure txt files not found or not named as expected in:\n%s', expPath);
    end
    fprintf('    Experiment type: %s\n', exp_type);

    % offsets: sensor_offset.xlsx in the subfolder wins over the settings
    offFile = fullfile(expPath, 'sensor_offset.xlsx');
    if isfile(offFile)
        T = readtable(offFile);
        qOff  = T.flowrate(1);
        dpOff = T.pressure_diff(1);
        fprintf('    Offsets from sensor_offset.xlsx: Q %.3f, dP %.3f\n', qOff, dpOff);
    else
        fprintf('    Offsets from settings: Q %.3f, dP %.3f\n', qOff, dpOff);
    end

    % pressure
    p_raw      = readtable(fullfile(expPath, pressure_file), ...
                     'Delimiter', '\t', 'ReadVariableNames', false);
    time_str_p = p_raw{:,1};
    time_sec_p = p_raw{:,2};
    switch exp_type
        case 'ConstantFlowRate'
            p1 = p_raw{:,4};  p2 = p_raw{:,6};
        case 'ConstantPressure'
            p1 = p_raw{:,8};  p2 = p_raw{:,10};
    end
    deltaP = p1 - p2 - dpOff;

    % flowrate
    q_raw      = readtable(fullfile(expPath, flowrate_file), ...
                     'Delimiter', '\t', 'ReadVariableNames', false);
    time_str_q = q_raw{:,1};
    time_sec_q = q_raw{:,2};
    switch exp_type
        case 'ConstantFlowRate'
            q = q_raw{:,8};
        case 'ConstantPressure'
            q = q_raw{:,4};
    end
    q = q - qOff;

    % first index where logging is at 1 s
    i_p = find(abs(diff(time_sec_p) - 1) <= tol, 1, 'first');
    i_q = find(abs(diff(time_sec_q) - 1) <= tol, 1, 'first');
    if isempty(i_p) || isempty(i_q)
        error('No 1 s logging interval found in:\n%s', expPath);
    end
    s = max(i_p, i_q) + 1;

    time_sec_p = time_sec_p(s:end);  deltaP = deltaP(s:end);  time_str_p = time_str_p(s:end);
    time_sec_q = time_sec_q(s:end);  q      = q(s:end);       time_str_q = time_str_q(s:end);

    % normalised time and datetime vectors
    t_p = datetime(time_str_p(1), 'InputFormat', 'dd/MM/yyyy_HH:mm:ss') ...
          + seconds([0; cumsum(round(diff(time_sec_p)))]);
    t_q = datetime(time_str_q(1), 'InputFormat', 'dd/MM/yyyy_HH:mm:ss') ...
          + seconds([0; cumsum(round(diff(time_sec_q)))]);

    % align on matching time points, then smooth
    [t_al, ip, iq] = intersect(t_p, t_q);
    dp_raw = deltaP(ip);
    q_raw  = q(iq);
    dp_s = movmean(dp_raw, win);
    q_s  = movmean(q_raw,  win);

    h_q = hours(t_al - t_al(1));
    h_p = h_q;
    fprintf('    %d aligned samples, %.1f h\n', numel(h_q), h_q(end));
end


function [y, nOut] = despikeHampel(x, win, nSigma, floorSigma)
% Hampel filter without the Signal Processing Toolbox.
% Replaces samples farther than nSigma robust SDs from the moving median.
    x     = x(:);
    med   = movmedian(x, win, 'omitnan');
    sigma = 1.4826 * movmedian(abs(x - med), win, 'omitnan');
    sigma = max(sigma, floorSigma);
    isOut = abs(x - med) > nSigma * sigma;
    y = x;
    y(isOut) = med(isOut);
    nOut = sum(isOut);
end