clear; clc; close all;

%% Single-panel PNAS timeseries figure
%
% LEFT  y-axis : hydraulic parameter (auto-detected, see AUTO-DETECT section)
%                  cP experiment (constant pressure) → flowrate (µL/min),  blue
%                  cQ experiment (constant flowrate) → ΔP (mbar),          red
%
% RIGHT y-axis : unified 0–100 % scale
%                  Biomass occupation (olive, solid line + shaded ±1σ)
%                  DO rescaled: 0 mg/L → 0 %, DO_MAX_MGPL mg/L → 100 %
%                              (teal, solid line + shaded ±1σ)
%                  DO is plotted only up to t_DO_end_h (hours)
%
% No legend — axis label colors identify each variable.
% Right ylabel: two-color text annotation (olive = biomass, teal = DO).
%
% Vertical event lines + labels above the panel.
% Export: 7" × 2.5"  PDF (vector) + TIF (300 dpi)
%
% Also saves a *_manuscript_data.mat file (processed_data/plots/replicate_data/)
% with everything needed to overlay this experiment with its replicates later
% using plot_for_manuscripts_1panel_replicates.m

%% =========================================================
%  USER SETTINGS  ← edit here
%% =========================================================

% --- Hydraulic flag ---
% flag_cP is now AUTO-DETECTED below (see "AUTO-DETECT EXPERIMENT TYPE"),
% using the same file-naming strategy as pq_cleaning.m. No need to set it here.

% --- Event lines ---
eventTimes  = [];          % <-- edit: e.g. [24, 48, 72]
eventLabels = {};          % <-- edit: e.g. {'PSS onset', 'Sloughing', 'Re-clogging'}
eventColor  = [0.85 0.0 0.0];   % dark charcoal (label text)
eventLW     = 1;
% FIX: short red tick marks at the top spine replace full-height dashed lines
eventTickColor = [0.85 0.0 0.0];   % red tick under each label
eventTickLW    = 3;              % tick line width (pt)
eventTickLen   = 0.1;             % tick length as fraction of panel height

% --- Data truncation ---
% FIX: hours on the PLOTTED x-axis (t = 0 at peak permeability). DO and
% biomass points after these times are removed. inf = no truncation.
t_DO_end_h  = 121.8;        % DO truncation [h]
t_bio_end_h = 121.8;        % Biomass truncation [h]

% --- DO physical scale for right-axis normalisation ---
DO_MAX_MGPL = 8;         % 100 % on the right axis = this many mg/L

% --- FIX: new t = 0 at peak bulk permeability (same rule as perm_calc_new.m) ---
% k is computed under the hood only to locate its early peak; it is NOT
% plotted. All data before the peak are removed and every time series is
% shifted left so the peak falls on t = 0 h.
SHIFT_TO_PEAK   = true;    % false → original experiment time (old behavior)
K_SMOOTH_WINDOW = 2000;    % [samples] movmean for k (as in perm_calc_new.m)
% FIX: same threshold as perm_calc_new.m, so both figures put t = 0 at the
% same peak. ΔP below this (after offset), including negative ΔP → k = NaN.
DP_MIN_MBAR     = 0.1;
PEAK_SEARCH_H   = 12;      % [h] peak searched only in the first PEAK_SEARCH_H h

% FIX: true → eventTimes above are entered in ORIGINAL experiment time and
% get shifted by t_peak automatically. false → already in shifted time.
% (t_DO_end_h and t_bio_end_h are always in plotted, shifted time.)
USER_TIMES_IN_EXPERIMENT_TIME = true;

% --- Axis-side assignment ---
% Hydraulic parameter (flowrate for cP, ΔP for cQ) always on LEFT,
% biomass/DO always on RIGHT, so both experiment types share the same layout.
hydraulicAxis = 'left';
bioDOAxis     = 'right';

%% =========================================================
%  PATHS
%% =========================================================
% FIX: new layout. This script now sits one folder below analysis_scripts
% (for example analysis_scripts\figures\). mainPath must still point to
% analysis_scripts itself, so every relative path below works as before.
thisScriptDir = fileparts(mfilename('fullpath'));
if isempty(thisScriptDir) || contains(thisScriptDir, 'LiveEditorEvaluationHelper')
    thisScriptDir = pwd;   % Run Section: assumes MATLAB is in this script's folder
end
% FIX: walk up from this script until a folder holds raw_data\ (= project).
% Works whether the script sits in analysis_scripts\ or analysis_scripts\figures\.
% mainPath = the folder just below the project on the way up (analysis_scripts).
projectPath = thisScriptDir;
mainPath    = thisScriptDir;
while ~isfolder(fullfile(projectPath, 'raw_data'))
    parentPath = fileparts(projectPath);
    if strcmp(parentPath, projectPath)   % reached the drive root
        error('No raw_data folder found above %s', thisScriptDir);
    end
    mainPath    = projectPath;
    projectPath = parentPath;
end
fprintf('Project folder: %s\n', projectPath);
cd(mainPath);
cd(mainPath); cd('../');
projectPath = pwd;

cd(projectPath); cd('processed_data\pq_cleaned_data\');
pdCleanedPath = pwd;

cd(projectPath); cd('logs\');
logsPath = pwd;

cd(projectPath); cd('processed_data\biomass_occupation_bulkDO\');
bioDOPath = pwd;

cd(projectPath); cd('processed_data\plots\');
plotPath = pwd;

cd(projectPath); cd('processed_data\plots\replicate_data\');
if ~exist(pwd, 'dir')
    mkdir(pwd);
end
repDataPath = pwd;

cd(projectPath); cd('raw_data\sensor_readings\');
sensorReadingPath = pwd;

cd(projectPath);
[~, expLabel] = fileparts(projectPath);   % experiment/replicate label = project folder name

%% =========================================================
%  AUTO-DETECT EXPERIMENT TYPE  (same strategy as pq_cleaning.m)
%% =========================================================
files = dir(fullfile(sensorReadingPath, '*.txt'));

exp_type = '';
for i = 1:length(files)
    fname = files(i).name;
    if contains(fname, '__reader_pressures')
        exp_type = 'ConstantFlowRate';
    elseif contains(fname, '__reader_flowrate')
        exp_type = 'ConstantPressure';
    end
end

if isempty(exp_type)
    error('Experiment type not recognized from raw_data\\sensor_readings\\*.txt.\nMake sure files are named as in pq_cleaning.m (__reader_pressures / __reader_flowrate).');
end

flag_cP = strcmp(exp_type, 'ConstantPressure');   % true → flowrate on left axis (cP)
                                                   % false → ΔP on left axis (cQ)
fprintf('Detected experiment type: %s (flag_cP = %d)\n', exp_type, flag_cP);

%% =========================================================
%  FILE NAMES
%% =========================================================
flowrateFile = 'cleaned_flowrate.csv';
pressFile    = 'cleaned_pressures.csv';
timeFile     = 'imaging_timestamp.xlsx';
 
listing = dir(fullfile(bioDOPath, '*_main_results.mat'));
if isempty(listing)
    error('No matching *_main_results.mat file found in:\n%s', bioDOPath);
end
bioMatFile = listing(1).name;
 
%% =========================================================
%  LOAD DATA
%% =========================================================
 
TTq = readtable(fullfile(pdCleanedPath, flowrateFile), 'TextType', 'string');
TTq.datetime = datetime(TTq.datetime, 'InputFormat', 'MM/dd/yyyy hh:mm:ss a');
t_q      = TTq.datetime(:);
q_smooth = TTq.q_smooth(:);
 
TTp = readtable(fullfile(pdCleanedPath, pressFile), 'TextType', 'string');
TTp.datetime = datetime(TTp.datetime, 'InputFormat', 'MM/dd/yyyy hh:mm:ss a');
t_p       = TTp.datetime(:);
dp_smooth = TTp.dP_smooth(:);
 
imagingTime = readtable(fullfile(logsPath, timeFile), 'TextType', 'string');
t_img = datetime(imagingTime.Datetime, 'InputFormat', 'yyyy-MM-dd HH:mm:ss');
t_img = t_img(:);
 
S = load(fullfile(bioDOPath, bioMatFile));

biomass_occ     = S.data.biomass_occupation(:);
biomass_occ_std = S.data.biomass_occupation_std(:);

hasDO = isfield(S.data, 'bulk_do') && isfield(S.data, 'bulk_do_std') ...
        && any(~isnan(S.data.bulk_do));
if hasDO
    bulk_DO     = S.data.bulk_do(:);
    bulk_DO_std = S.data.bulk_do_std(:);
end
if length(biomass_occ) ~= length(t_img)
    error('Length of biomass_occ does not match imaging timestamps.');
end
if hasDO && length(bulk_DO) ~= length(t_img)
    error('Length of bulk_DO does not match imaging timestamps.');
end
 
%% =========================================================
%  TIME ALIGNMENT
%% =========================================================
t0        = min([t_q; t_p; t_img]);
hours_q   = hours(t_q   - t0);
hours_p   = hours(t_p   - t0);
hours_img = hours(t_img - t0);

%% =========================================================
%  FIX: PEAK BULK PERMEABILITY → NEW t = 0
%  Darcy: k = Q*mu*L/(A*dP). mu, L, A are constant, so k ∝ Q/dP and the
%  peak location does not need the geometry. k is never plotted.
%% =========================================================
t_peak_h = 0;
if SHIFT_TO_PEAK
    [t_k, iq, ip] = intersect(t_q, t_p);
    q_k   = movmean(q_smooth(iq),  K_SMOOTH_WINDOW);
    dp_k  = movmean(dp_smooth(ip), K_SMOOTH_WINDOW);
    k_rel = q_k ./ dp_k;                              % ∝ k  [arbitrary units]
    k_rel(dp_k < DP_MIN_MBAR | k_rel <= 0) = NaN;     % unmeasurable ΔP / noise

    h_k = hours(t_k - t0);
    k_rel(h_k > h_k(1) + PEAK_SEARCH_H) = NaN;        % early peak only

    [k_max, iPeak] = max(k_rel, [], 'omitnan');
    if isnan(k_max)
        error(['No measurable permeability (ΔP > %.2f mbar) in the first %.1f h.\n' ...
               'Lower DP_MIN_MBAR or raise PEAK_SEARCH_H.'], DP_MIN_MBAR, PEAK_SEARCH_H);
    end
    t_peak_h = h_k(iPeak);
    % FIX: print the peak as a clock time too, to compare with imaging times
    fprintf('Peak permeability at %.2f h (experiment time, %s) → new t = 0 h\n', ...
        t_peak_h, string(t_k(iPeak)));
    fprintf('   Sensor log starts %s | imaging starts %s\n', ...
        string(min([t_q; t_p])), string(t_img(1)));

    % Shift every time axis left, then drop everything before the peak
    hours_q   = hours_q   - t_peak_h;
    hours_p   = hours_p   - t_peak_h;
    hours_img = hours_img - t_peak_h;

    keep_q = hours_q >= 0;
    hours_q  = hours_q(keep_q);   q_smooth  = q_smooth(keep_q);
    keep_p = hours_p >= 0;
    hours_p  = hours_p(keep_p);   dp_smooth = dp_smooth(keep_p);

    keep_img = hours_img >= 0;
    % FIX: report what the shift removed, so you can verify that biomass
    % and DO were cut at the same peak as the hydraulic data
    fprintf(['   Removed before peak: %d flowrate, %d ΔP, %d imaging points ' ...
             '(biomass/DO)\n'], sum(~keep_q), sum(~keep_p), sum(~keep_img));
    if any(keep_img)
        fprintf('   First kept image: %s (t = %.2f h after peak)\n', ...
            string(t_img(find(keep_img, 1))), hours_img(find(keep_img, 1)));
    end
    hours_img       = hours_img(keep_img);
    biomass_occ     = biomass_occ(keep_img);
    biomass_occ_std = biomass_occ_std(keep_img);
    if hasDO
        bulk_DO     = bulk_DO(keep_img);
        bulk_DO_std = bulk_DO_std(keep_img);
    end

    % Shift user-entered event times the same way
    if USER_TIMES_IN_EXPERIMENT_TIME
        eventTimes  = eventTimes  - t_peak_h;
        % FIX: truncation times are no longer shifted; they are entered
        % directly in plotted time (see "Data truncation" above).
    end
    dropEv = eventTimes < 0;
    if any(dropEv)
        fprintf('⚠  Event(s) %s fall before the peak and are not drawn.\n', ...
            strjoin(eventLabels(dropEv), ', '));
    end
    eventTimes  = eventTimes(~dropEv);
    eventLabels = eventLabels(~dropEv);
end

%% =========================================================
%  DO RESCALING  (mg/L → %)
%% =========================================================
if hasDO
    DO_pct     = (bulk_DO     / DO_MAX_MGPL) * 100;
    DO_pct_std = (bulk_DO_std / DO_MAX_MGPL) * 100;

    mask_DO      = hours_img <= t_DO_end_h;
    hours_img_DO = hours_img(mask_DO);
    DO_pct_plot  = DO_pct(mask_DO);
    DO_std_plot  = DO_pct_std(mask_DO);
end

%% =========================================================
%  BIOMASS TRUNCATION
%% =========================================================
mask_bio       = hours_img <= t_bio_end_h;
hours_img_bio  = hours_img(mask_bio);
biomass_plot   = biomass_occ(mask_bio);
biomass_std_plot = biomass_occ_std(mask_bio);

%% =========================================================
%  SAVE DATA FOR REPLICATE / MULTI-EXPERIMENT COMBINING
%  Everything needed by plot_for_manuscripts_1panel_replicates.m
%  to overlay this experiment with its replicates later.
%% =========================================================
repData = struct();
repData.expLabel     = expLabel;
repData.exp_type     = exp_type;
repData.flag_cP      = flag_cP;
repData.DO_MAX_MGPL  = DO_MAX_MGPL;
repData.t_peak_h     = t_peak_h;        % FIX: shift applied (h, experiment time)
repData.shiftedToPeak = SHIFT_TO_PEAK;  % FIX: all hours_* below are peak-shifted

repData.hours_q   = hours_q;
repData.q_smooth  = q_smooth;
repData.hours_p   = hours_p;
repData.dp_smooth = dp_smooth;

repData.hours_img_bio    = hours_img_bio;
repData.biomass_plot     = biomass_plot;
repData.biomass_std_plot = biomass_std_plot;

repData.hasDO = hasDO;
if hasDO
    repData.hours_img_DO = hours_img_DO;
    repData.DO_pct_plot  = DO_pct_plot;
    repData.DO_std_plot  = DO_std_plot;
end

repData.eventTimes  = eventTimes;
repData.eventLabels = eventLabels;
repData.xMax_h      = max([hours_q(:); hours_p(:); hours_img(:)]);

repMatOut = fullfile(repDataPath, sprintf('%s_manuscript_data.mat', expLabel));
save(repMatOut, 'repData');
fprintf('Saved replicate data:\n  %s\n', repMatOut);

%% =========================================================
%  COLORS
%% =========================================================
clrBio = [0.483  0.619  0.243];   % olive       — biomass
clrDO  = [0.004  0.400  0.369];   % teal        — dissolved oxygen
clrQ   = [0.129  0.400  0.675];   % steel blue  — flowrate
clrDP  = [0.698  0.094  0.169];   % crimson     — pressure
 
%% =========================================================
%  FIGURE SETUP  — 7" × 2.5" PNAS single-column
%% =========================================================
figW_in = 8;
figH_in = 2.5;
 
fig = figure('Color', 'w', ...
    'Units',    'inches', ...
    'Position', [1  1  figW_in  figH_in]);
 
ax = axes(fig);
hold(ax, 'on');
 
%% =========================================================
%  LEFT Y-AXIS — hydraulic parameter
%% =========================================================
yyaxis(ax, hydraulicAxis);

% Annotation positions (right-side, since biomass/DO axis is always RIGHT now).
% Positions calibrated from MATLAB auto-generated figure code (29-Jun-2026).
biomass_occ_ant_loc = [0.994474206349205 0.0208333333333336 0.350051587301587 0.0972222222222222];
bulk_do_ant_loc = [0.975128968253961 0.2075 0.225694444444444 0.0972222222222222];

if flag_cP
    hydraulicColor = clrQ;
    plot(ax, hours_q, q_smooth, '-', ...
        'Color', hydraulicColor, 'LineWidth', 1.5);
    ylabel(ax, 'Flowrate (\muL min^{-1})', ...
        'Color', hydraulicColor, 'FontSize', 10, 'FontWeight', 'bold');
    ax.YColor = hydraulicColor;
    ylim(ax, [-0.5  12.5]);
    ax.YTick      = 0:2:12;
    ax.YTickLabel = arrayfun(@num2str, 0:2:12, 'UniformOutput', false);
    hZ = yline(ax, 0, '--', 'Color', hydraulicColor, 'LineWidth', 0.9, 'Alpha', 0.5);
    hZ.Annotation.LegendInformation.IconDisplayStyle = 'off';
else
    hydraulicColor = clrDP;
    plot(ax, hours_p, dp_smooth, '-', ...
        'Color', hydraulicColor, 'LineWidth', 1.5);
    ylabel(ax, '\DeltaP (mbar)', ...
        'Color', hydraulicColor, 'FontSize', 10, 'FontWeight', 'bold');
    ax.YColor = hydraulicColor;
    ylim(ax, [0  max(dp_smooth)*1.15 + eps]);
end
 
%% =========================================================
%  RIGHT Y-AXIS — Biomass (%) and DO (rescaled %)
%% =========================================================
yyaxis(ax, bioDOAxis);
 
% DO: shaded band first, then line (behind biomass)
if hasDO
    xFill_DO = [hours_img_DO(:); flipud(hours_img_DO(:))];
    yFill_DO = [DO_pct_plot(:) + DO_std_plot(:); ...
                flipud(DO_pct_plot(:) - DO_std_plot(:))];
    yFill_DO = max(yFill_DO, 0);
    hDOband = fill(ax, xFill_DO, yFill_DO, clrDO, ...
        'FaceAlpha', 0.15, 'EdgeColor', 'none');
    hDOband.Annotation.LegendInformation.IconDisplayStyle = 'off';

    plot(ax, hours_img_DO, DO_pct_plot, '-', ...
        'Color', clrDO, 'LineWidth', 2);
end

% Biomass: shaded band first, then line
plot(ax, hours_img_bio, biomass_plot, '-', ...
    'Color', clrBio, 'LineWidth', 2);

ylim(ax, [0  100]);
ax.YTick      = 0:20:100;
ax.YTickLabel = arrayfun(@(v) sprintf('%d%%', v), 0:20:100, 'UniformOutput', false);
ax.YColor     = [0.25 0.25 0.25];
ylabel(ax, '');                    % suppress default ylabel text
 
%% =========================================================
%  X-AXIS
%% =========================================================
xMax_h = max([hours_q(:); hours_p(:); hours_img(:)]);
xlim(ax, [0  xMax_h]);
xTicks = ax.XTick;
% FIX: drop only ticks that sit ON the axis limits (0 and xMax_h).
% The old xTicks(2:end-1) always removed the last tick, even when it was
% interior (e.g. 100 h on a 0–114 h axis), so labels stopped at 80 h.
ax.XTick = xTicks(xTicks > 0 & xTicks < xMax_h);
xlabel(ax, 'Experiment time (h)', 'FontSize', 10, 'FontWeight', 'bold');
 
%% =========================================================
%  NO LEGEND — axis colors identify variables
%% =========================================================
 
%% =========================================================
%  GRID + BOX
%% =========================================================
grid(ax, 'on');
box(ax, 'on');
ax.GridAlpha  = 0.15;
ax.LineWidth  = 0.8;
ax.FontSize   = 9;
ax.FontWeight = 'bold';
 
%% =========================================================
%  VERTICAL EVENT LINES
%% =========================================================
% FIX: full-height dashed xline() removed; short red ticks are drawn
% in the event-label overlay axis below (see "OVERLAY AXIS FOR EVENT LABELS").
% for ev = 1:length(eventTimes)
%     h1 = xline(ax, eventTimes(ev), '--', ...
%         'Color', eventColor, 'LineWidth', eventLW, 'Alpha', 0.75);
%     h1.Annotation.LegendInformation.IconDisplayStyle = 'off';
% end
 
% Force layout so positions are finalised
drawnow;
 
%% =========================================================
%  TWO-COLOR RIGHT YLABEL via annotation('textbox')
%  annotation() works in figure-normalized units and supports rotation.
%  Each label is a zero-size textbox centred on the right spine.
%  Line 1 (top):    "Biomass occ. (%)"      — olive
%  Line 2 (bottom): "DO (%, 100% = X mg/L)" — teal
%% =========================================================
 
% Positions calibrated from MATLAB auto-generated figure code (29-Jun-2026).
% If you change figW_in / figH_in or margins, re-run the figure tool to update them.
 
% DO (teal) — position from auto-generated code
doLabel = sprintf('Bulk DO concentration', DO_MAX_MGPL);
annotation(fig, 'textbox', ...
    bulk_do_ant_loc, ...
    'String',              doLabel, ...
    'Color',               clrDO, ...
    'FontSize',            9, ...
    'FontWeight',          'bold', ...
    'HorizontalAlignment', 'center', ...
    'VerticalAlignment',   'middle', ...
    'Rotation',            90, ...
    'EdgeColor',           'none', ...
    'BackgroundColor',     'none', ...
    'Interpreter',         'none');
 
% Biomass (olive) — position from auto-generated code
annotation(fig, 'textbox', ...
    biomass_occ_ant_loc, ...
    'String',              'Biomass occupation', ...
    'Color',               clrBio, ...
    'FontSize',            9, ...
    'FontWeight',          'bold', ...
    'HorizontalAlignment', 'center', ...
    'VerticalAlignment',   'middle', ...
    'Rotation',            90, ...
    'EdgeColor',           'none', ...
    'BackgroundColor',     'none', ...
    'Interpreter',         'none');
 
%% =========================================================
%  OVERLAY AXIS FOR EVENT LABELS (above panel)
%% =========================================================
axEvt = axes('Units',            'normalized', ...
             'Position',         ax.Position, ...
             'Color',            'none', ...
             'XLim',             ax.XLim, ...
             'YLim',             [0  0.99], ...
             'XColor',           'none', ...
             'YColor',           'none', ...
             'Box',              'off', ...
             'HitTest',          'off', ...
             'HandleVisibility', 'off');
 
yTop = axEvt.YLim(2);   % top spine of the panel in overlay-axis units
for ev = 1:length(eventTimes)
    % FIX: short red tick hanging down from the top spine under each label
    line(axEvt, [eventTimes(ev) eventTimes(ev)], ...
        [yTop - eventTickLen*diff(axEvt.YLim), yTop], ...
        'Color',     eventTickColor, ...
        'LineWidth', eventTickLW, ...
        'LineStyle', '-', ...
        'Clipping',  'off', ...
        'HitTest',   'off');

    text(axEvt, eventTimes(ev), 1, eventLabels{ev}, ...
        'Units',               'data', ...
        'Color',               eventColor, ...
        'FontSize',            9, ...
        'FontWeight',          'bold', ...
        'HorizontalAlignment', 'center', ...
        'VerticalAlignment',   'bottom', ...
        'Rotation',            0, ...
        'Interpreter',         'none', ...
        'Clipping',            'off');
end
 
lPos = addlistener(ax, 'Position', 'PostSet', ...
    @(~,~) set(axEvt, 'Position', ax.Position, 'XLim', ax.XLim));
lLim = addlistener(ax, 'XLim', 'PostSet', ...
    @(~,~) set(axEvt, 'XLim', ax.XLim));
setappdata(fig, 'ListenerEvtPos', lPos);
setappdata(fig, 'ListenerEvtLim', lLim);
 
%% =========================================================
%  EXPORT  — 7" × 2.5", PDF vector + TIF 300 dpi
%% =========================================================
fig.Units    = 'inches';
fig.Position = [1  1  figW_in  figH_in];
 
pdfOut = fullfile(plotPath, 'timeseries_1panel_PNAS.pdf');
tifOut = fullfile(plotPath, 'timeseries_1panel_PNAS.tif');
 
exportgraphics(fig, pdfOut, 'ContentType', 'vector');
exportgraphics(fig, tifOut, 'Resolution', 300);
 
fprintf('Saved:\n  %s\n  %s\n', pdfOut, tifOut);
