%% velocity_variance_dispersivity.m
% Standalone: reads the velocity and tracer files directly, fits the 1-D ADE
% to each washout curve, and plots per experiment type
%
%   left y-axis : sigma^2 of ln(v/<v>) of the velocity field
%                 (solid bars = mean over flow fields, error bar = std)
%   right y-axis: alpha_L / alpha_L,bare, the dispersivity relative to the
%                 bare model with the closest Q
%                 (white bars with a thick coloured outline)
%   The bare models are only the reference for alpha_L,bare; they get no bars.
%
% Nothing from BTC_RTD_ADE.m is needed. The BTC, moments and ADE model are
% the same as in that script:
%   C*(t) = 1 - F(t/t0; Pe), alpha_L = L/Pe
%
% Layout, size, colours and bar style follow the shear + dP figure of the
% proximate-shear script.
%
% Writes to folder_plots:
%   var_lnv_alphaL_ratio            (.png + .pdf)
%   var_lnv_alphaL_ratio.mat        (runs, fits, groups, stats, settings)
%   var_lnv_alphaL_ratio_stats.csv  (one row per experiment type)
%   var_lnv_alphaL_ratio_runs.csv   (one row per tracer run)

clear; clc; close all;

%% ---------------- User input ----------------

% Data folders. If a folder is not found, the script also tries the other
% spelling of "transport and simulation(s)" and reports which one it used.
folders.cP       = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\20260212 - cP (1st)';
folders.cQ_low   = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\all cQlow PSS';
folders.cQ_high = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\20260730 - cQhigh (1st)';
folders.bareLow  = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\cQlow - bare model (no biofilm)';
folders.bareHigh = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data\cQhigh - bare model (no biofilm)';

tracerSubfolder = 'Conservative Transport';   % tracer files; falls back to the main folder

folder_plots = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\velocity_variance_dispersivity';

darkBlue = [0.0000 0.2667 0.5333];
rose     = [0.7333 0.3333 0.4000];
gold     = [0.8667 0.6667 0.2000];
black    = [0 0 0];

% One entry per group, in plot order (left to right).
%   times : tracer times (hr) of a biofilm group, or 'all'
%   tag   : 'Low' / 'High' for a bare group (picks the file if a folder holds several)
groups = struct( ...
    'key',    {'cP',         'cQ_low',      'cQ_high',      'bareLow',     'bareHigh'}, ...
    'label',  {'cP',         'cQ low',      'cQ high',      'Bare low Q',  'Bare high Q'}, ...
    'folder', {folders.cP,   folders.cQ_low, folders.cQ_high, folders.bareLow, folders.bareHigh}, ...
    'times',  {[123 124 128 129], [16 17 152 153], [13 14 15 16], [], []}, ...
    'isBare', {false,        false,         false,          true,          true}, ...
    'tag',    {'',           '',            '',             'Low',         'High'}, ...
    'color',  {darkBlue,     gold,          rose,           black,         black});

% Geometry
pixelSize = 6e-6;          % m
depth     = 30e-6;         % m
L         = 2700 * 6e-6;   % m, travel length (whole image)
C0        = 1;             % initial tracer concentration

% Velocity statistics
exclude_biofilm = false;   % true = drop biofilm pixels (biomass < 1) from v
v_floor_frac    = 1e-6;    % drop pixels with v < v_floor_frac*<v> (no-slip zeros, ln -> -Inf)

% FIX: clean zone at the reactor front. The outlet is the last row, so the
% inlet is the first row and the strip is the first rows.
%   'none'    : whole domain, as before
%   'exclude' : velocity statistics and BTC of the section downstream of the
%               strip. Outlet stays at the last row; the curve at the strip
%               boundary is the input, so its moments are subtracted and the
%               ADE fit convolves the model with it.
%   'only'    : velocity statistics and BTC of the strip alone (BTC read at
%               the strip boundary)
% alpha_L = L_region / Pe, with L_region the length of the region analysed.
cleanZoneMode = 'exclude';
% FIX: strip length as a fraction (0 to 1) of the reactor length, from the inlet
cleanZone.cP      = 0;
cleanZone.cQ_high = 0.2;
cleanZone.cQ_low  = 0.24;
cleanZone.bare    = 0;   % both bare groups

% Dispersivity ratio on the right axis
%   'pooled' : ADE fit of the mean curve of each group, error bar = 95% interval
%   'runs'   : ADE fit of each run, bar = mean ratio, error bar = std over runs
alpha_source = 'pooled';
plotRangePV  = 4;          % PV grid of the pooled curves

% Cache of the outlet curves (the tracer files are large; only the outlet
% row is needed). Rebuilt when a tracer file is newer than its cache.
useCache    = true;
cacheFolder = fullfile(pwd, 'BTC_cache_standalone');

% Layout, as in the shear + dP figure
%   'dualaxis' : one axes, variance on the left y-axis, alpha ratio on the right
%   'twopanel' : (A) variance and (B) alpha ratio side by side
bar_layout = 'dualaxis';

% Figure size and export
fig_w = 7;   % in
fig_h = 4;   % in
dpi   = 300;
save_vector_pdf = true;

% Style
font = 'Helvetica';
fs   = 12;
axlw = 0.75;


%% ---------------- Find the tracer runs ----------------

if ~exist(folder_plots, 'dir'), mkdir(folder_plots); end
if useCache && ~exist(cacheFolder, 'dir'), mkdir(cacheFolder); end

runs = struct('group', {}, 'label', {}, 'time', {}, 'tracerFile', {}, ...
              'velXFile', {}, 'velYFile', {}, 'bioFile', {});

for g = 1:numel(groups)
    folder = resolveFolder(groups(g).folder);
    if isempty(folder)
        error('Folder not found for "%s":\n  %s', groups(g).label, groups(g).folder);
    end
    groups(g).folder = folder;

    tracerFolder = fullfile(folder, tracerSubfolder);
    if ~isfolder(tracerFolder), tracerFolder = folder; end

    velX   = listFiles(folder, 'Ufx');
    velY   = listFiles(folder, 'Ufy');
    bio    = listFiles(folder, 'biomass');
    tracer = listFiles(tracerFolder, 'C_');

    if groups(g).isBare
        % one run per bare folder; Low/High in the file name picks the file
        iC = matchFile(tracer, groups(g).tag);
        iX = matchFile(velX, groups(g).tag);
        iY = matchFile(velY, groups(g).tag);
        iB = matchFile(bio,  groups(g).tag);
        if isempty(iC) || isempty(iX) || isempty(iY)
            error('%s: no tracer/Ufx/Ufy set found in\n  %s', groups(g).label, folder);
        end
        runs(end+1) = makeRun(g, groups(g).label, NaN, fullfile(tracerFolder, tracer{iC}), ...
            fullfile(folder, velX{iX}), fullfile(folder, velY{iY}), pickFile(folder, bio, iB)); %#ok<SAGROW>
        fprintf('%-12s %-30s uses %s\n', groups(g).label, tracer{iC}, velX{iX});
        continue
    end

    velXTimes = timeFromFlowName(velX);
    velYTimes = timeFromFlowName(velY);
    bioTimes  = timeFromFlowName(bio);

    for i = 1:numel(tracer)
        tTracer = timeFromTracerName(tracer{i});
        if isnan(tTracer), continue; end
        if ~ischar(groups(g).times) && ~ismember(tTracer, groups(g).times), continue; end

        % latest flow field at or before the tracer time
        earlier = velXTimes(velXTimes <= tTracer);
        if isempty(earlier)
            fprintf('  [skip] %s: no velocity field before %g hr\n', tracer{i}, tTracer);
            continue
        end
        tFlow = max(earlier);
        iX = find(velXTimes == tFlow, 1);
        iY = find(velYTimes == tFlow, 1);
        iB = find(bioTimes  == tFlow, 1);
        if isempty(iY)
            fprintf('  [skip] %s: no Ufy file for T%g\n', tracer{i}, tFlow);
            continue
        end

        runs(end+1) = makeRun(g, sprintf('%s, %g hr', groups(g).label, tTracer), tTracer, ...
            fullfile(tracerFolder, tracer{i}), fullfile(folder, velX{iX}), ...
            fullfile(folder, velY{iY}), pickFile(folder, bio, iB)); %#ok<SAGROW>
        fprintf('%-12s %-30s uses %s\n', groups(g).label, tracer{i}, velX{iX});
    end

    if ~ischar(groups(g).times)
        found   = [runs([runs.group] == g).time];
        missing = setdiff(groups(g).times, found);
        if ~isempty(missing)
            warning('%s: no tracer file for T = %s hr', groups(g).label, num2str(missing));
        end
    end
end

for g = 1:numel(groups)
    if ~any([runs.group] == g)
        error('No tracer runs for "%s". Check its folder and times.', groups(g).label);
    end
end


%% ---------------- Each run: velocity statistics, BTC and ADE fit ----------------

fieldCache = containers.Map();   % velocity and biomass maps stay in memory
for g = 1:numel(groups)
    groups(g).fields  = {};
    groups(g).var_lnv = [];
    groups(g).vmean   = [];
end

for i = 1:numel(runs)
    r = runs(i);
    g = r.group;
    fprintf('\n--- %s ---\n', r.label);

    Ux = loadCached(fieldCache, r.velXFile);
    Uy = loadCached(fieldCache, r.velYFile);
    [nRows, nCols] = size(Ux);
    isFluid = isfinite(Ux) & isfinite(Uy);

    B = [];
    if ~isempty(r.bioFile)
        B = loadCached(fieldCache, r.bioFile);
        B = B(1:nRows, 1:nCols);
    end

    % FIX: region analysed after the clean-zone cut (Q below uses the full field)
    frac = cleanFraction(cleanZone, groups(g));
    [inRegion, inletRow, outletRow, nCut] = cleanZoneRegion(nRows, nCols, frac, cleanZoneMode);
    if ~any(isFluid(:) & inRegion(:))
        error('%s: nothing left after the clean-zone cut (%s, %.2f).', r.label, cleanZoneMode, frac);
    end
    Lrun = L * nnz(any(inRegion, 2)) / nRows;   % travel length of the region
    fprintf('Clean zone: %s, %.2f of the length (%d rows), L = %.2f mm\n', ...
        cleanZoneMode, frac, nCut, 1e3 * Lrun);

    % velocity heterogeneity, once per flow field (two tracer times can share one)
    if ~ismember(r.velXFile, groups(g).fields)
        [s2, vmean, dropped] = lnvVariance(Ux, Uy, B, exclude_biofilm && ~groups(g).isBare, ...
            v_floor_frac, inRegion);   % FIX: region only
        groups(g).fields{end+1}  = r.velXFile;
        groups(g).var_lnv(end+1) = s2;
        groups(g).vmean(end+1)   = vmean;
        [~, name] = fileparts(r.velXFile);
        fprintf('%s: Var[ln(v/<v>)] = %.3f, <v> = %.3e m/s, dropped %.2f%% px\n', ...
            name, s2, vmean, 100 * dropped);
    end

    % flow rate and pore volume
    UxZero = Ux; UxZero(isnan(UxZero)) = 0;
    Q   = median(depth * pixelSize * sum(UxZero, 2));   % m^3/s
    Vp  = nnz(isFluid & inRegion) * pixelSize^2 * depth;   % m^3  FIX: region only
    tau = Vp / Q;
    if Q <= 0
        warning('%s: net flux is not positive along the rows.', r.label);
    end

    % flux-weighted outlet concentration
    % FIX: outlet row is the strip boundary in 'only' mode; in 'exclude' mode
    % the strip boundary is also read, as the input to the section
    outletVelocity = rowWeights(Ux, outletRow);
    inletVelocity  = [];
    if ~isempty(inletRow)
        inletVelocity = rowWeights(Ux, inletRow);
    end

    [~, cBase] = fileparts(r.tracerFile);
    [~, vBase] = fileparts(r.velXFile);
    cutTag     = sprintf('%s%d', cleanZoneMode, nCut);   % FIX: one cache per cut
    cacheFile  = fullfile(cacheFolder, sprintf('%s__%s__%s__%s.mat', groups(g).key, cBase, vBase, cutTag));
    if useCache && isCacheFresh(cacheFile, r.tracerFile)
        S = load(cacheFile);  t = S.t;  Cout = S.Cout;  Cin = S.Cin;
    else
        [t, Cout, Cin] = readOutletCurve(r.tracerFile, outletRow, outletVelocity, ...
            inletRow, inletVelocity, nRows, nCols);   % FIX
        if useCache, save(cacheFile, 't', 'Cout', 'Cin'); end
    end
    if t(1) > 0
        t = [0, t];  Cout = [C0, Cout];
        if ~isempty(Cin), Cin = [C0, Cin]; end   % FIX
    end
    Cstar = Cout / C0;
    Cin   = Cin / C0;   % FIX: [] unless 'exclude' cuts a strip
    PV    = Q * t / Vp;

    if Cstar(end) > 1e-3
        warning('%s: C* is still %.1e at the last snapshot; the tail is cut off.', r.label, Cstar(end));
    end

    % ADE fit, started from the moments of the curve
    % FIX: input moments subtracted and the model convolved with the input
    inlet = inletCurve(t, Cin);
    [t0Guess, PeGuess] = momentGuess(t, Cstar, Cin, r.label);
    f = fitAde(t(:), Cstar(:), t0Guess, PeGuess, r.label, inlet);

    runs(i).Q_uLmin = Q * 1e9 * 60;
    runs(i).tau     = tau;
    runs(i).PV      = PV;
    runs(i).Cstar   = Cstar;
    runs(i).t0      = f.t0;
    runs(i).Pe      = f.Pe;
    runs(i).PeCI    = f.PeCI;
    runs(i).alphaL  = Lrun / f.Pe;   % FIX: length of the region
    runs(i).R2      = f.R2;
    runs(i).Cin       = Cin;         % FIX
    runs(i).Lrun      = Lrun;        % FIX: m
    runs(i).cleanFrac = frac;        % FIX
    fprintf('Q = %.3f uL/min, tau = %.1f s, t0/tau = %.3f, Pe = %.2f [%.2f, %.2f], alpha_L = %.3f mm, R^2 = %.4f\n', ...
        runs(i).Q_uLmin, tau, f.t0 / tau, f.Pe, f.PeCI, 1e3 * runs(i).alphaL, f.R2);
end
clear fieldCache


%% ---------------- Pooled curve and ADE fit per group ----------------
% Pooled in PV, so the fit gives t0 in PV and Pe directly; alpha_L = L/Pe
% does not depend on the time scale.

pooledPV = linspace(0, plotRangePV, 400);

for g = 1:numel(groups)
    idx   = find([runs.group] == g);
    hasInlet = ~isempty(runs(idx(1)).Cin);        % FIX
    Cgrid    = nan(numel(idx), numel(pooledPV));
    CinGrid  = nan(numel(idx), numel(pooledPV));  % FIX
    for j = 1:numel(idx)
        [PVs, keep] = unique(runs(idx(j)).PV);
        Cgrid(j, :) = interp1(PVs, runs(idx(j)).Cstar(keep), pooledPV, 'linear', NaN);
        if hasInlet
            CinGrid(j, :) = interp1(PVs, runs(idx(j)).Cin(keep), pooledPV, 'linear', NaN);   % FIX
        end
    end
    covered = all(~isnan(Cgrid), 1);   % average only where every run has data
    if hasInlet
        covered = covered & all(~isnan(CinGrid), 1);   % FIX
    end
    Cmean   = mean(Cgrid(:, covered), 1);
    PVg     = pooledPV(covered);
    CinMean = [];   % FIX: pooled input curve at the strip boundary
    if hasInlet
        CinMean = mean(CinGrid(:, covered), 1);
    end

    label = ['Pooled ' groups(g).label];
    [x0, Pe0] = momentGuess(PVg, Cmean, CinMean, label);                  % FIX
    f = fitAde(PVg(:), Cmean(:), x0, Pe0, label, inletCurve(PVg, CinMean));   % FIX

    groups(g).Q_uLmin   = mean([runs(idx).Q_uLmin]);
    groups(g).nRuns     = numel(idx);
    groups(g).Pe_pool   = f.Pe;
    groups(g).PeCI_pool = f.PeCI;
    groups(g).Lrun      = mean([runs(idx).Lrun]);   % FIX
    groups(g).alphaL    = groups(g).Lrun / f.Pe;    % FIX
    fprintf('\nPooled %-12s n = %d, Pe = %.2f [%.2f, %.2f], alpha_L = %.3f mm, R^2 = %.4f\n', ...
        groups(g).label, numel(idx), f.Pe, f.PeCI, 1e3 * groups(g).alphaL, f.R2);
end


%% ---------------- Dispersivity relative to the bare model with the closest Q ----------------

ng     = numel(groups);
isBare = [groups.isBare];
iBare  = find(isBare);
if isempty(iBare)
    error('No bare group: the dispersivity ratio needs at least one bare model.');
end

a_mid = nan(1, ng); a_lo = nan(1, ng); a_hi = nan(1, ng); a_n = zeros(1, ng);
a_ref = strings(1, ng);

for g = find(~isBare)
    [~, k] = min(abs(log([groups(iBare).Q_uLmin]) - log(groups(g).Q_uLmin)));
    b = groups(iBare(k));
    a_ref(g) = b.label;

    switch alpha_source
        case 'pooled'
            % alpha_L = L/Pe, so the log error of the ratio is that of Pe
            a_mid(g) = groups(g).alphaL / b.alphaL;
            se = sqrt(logSE(groups(g).PeCI_pool)^2 + logSE(b.PeCI_pool)^2);
            a_lo(g) = a_mid(g) * exp(-1.96 * se);
            a_hi(g) = a_mid(g) * exp( 1.96 * se);
            a_n(g)  = 1;
        case 'runs'
            ratio    = [runs([runs.group] == g).alphaL] / b.alphaL;
            a_mid(g) = mean(ratio);
            a_lo(g)  = a_mid(g) - std(ratio);
            a_hi(g)  = a_mid(g) + std(ratio);
            a_n(g)   = numel(ratio);
        otherwise
            error('alpha_source must be ''pooled'' or ''runs''.');
    end
    fprintf('%-12s Q = %.2f uL/min vs %s (Q = %.2f): alpha_L/alpha_L,bare = %.2f [%.2f, %.2f]\n', ...
        groups(g).label, groups(g).Q_uLmin, b.label, b.Q_uLmin, a_mid(g), a_lo(g), a_hi(g));
end

var_mean = arrayfun(@(e) mean(e.var_lnv), groups);
var_std  = arrayfun(@(e) std(e.var_lnv),  groups);   % 0 for a single field
var_n    = arrayfun(@(e) numel(e.var_lnv), groups);

if strcmp(alpha_source, 'pooled')
    alpha_err_txt = '95% CI';
else
    alpha_err_txt = 'mean \pm std';
end


%% ---------------- Figure: variance and dispersivity-ratio bars ----------------
% FIX: biofilm types only. The bare models serve as the reference for
% alpha_L,bare but get no bars and no ratio = 1 line.

show = find(~isBare);
G    = groups(show);
nb   = numel(show);

% FIX: axis labels written with symbols
ylab_var = '\sigma^2_{ln(v/\langle v\rangle)}';
ylab_a   = '\alpha_L / \alpha_{L,bare}';

fig = new_figure(fig_w, fig_h);

switch bar_layout
    case 'dualaxis'
        ax = axes(fig); hold(ax, 'on');
        w = 0.34;
        x_var = (1:nb) - 0.19;
        x_a   = (1:nb) + 0.19;

        yyaxis(ax, 'left');
        draw_solid_bars(ax, x_var, w, var_mean(show), var_std(show), var_n(show), G);
        ylim(ax, [0 1.15*max(var_mean(show) + var_std(show))]);
        ylabel(ax, ylab_var);
        h_var = patch(ax, NaN, NaN, [0.5 0.5 0.5], 'EdgeColor', 'none');

        yyaxis(ax, 'right');
        a_top = draw_open_bars(ax, x_a, w, a_mid(show), a_lo(show), a_hi(show), G);
        ylim(ax, [0 1.15*a_top]);
        ylabel(ax, ylab_a);
        h_a = patch(ax, NaN, NaN, 'w', 'EdgeColor', [0.5 0.5 0.5], 'LineWidth', 1.6);

        set(ax, 'XTick', 1:nb, 'XTickLabel', {G.label}, 'TickLabelInterpreter', 'none');
        xlim(ax, [0.4 nb + 0.6]);
        legend(ax, [h_var h_a], ...
            {'\sigma^2_{ln(v/\langle v\rangle)}, mean \pm std (left axis)', ...
             sprintf('\\alpha_L/\\alpha_{L,bare}, %s (right axis)', alpha_err_txt)}, ...
            'Location', 'northwest', 'Box', 'off');
        style_axes(ax, font, fs, axlw);

    case 'twopanel'
        tl = tiledlayout(fig, 1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
        w = 0.6;

        ax1 = nexttile(tl); hold(ax1, 'on');
        draw_solid_bars(ax1, 1:nb, w, var_mean(show), var_std(show), var_n(show), G);
        ylim(ax1, [0 1.15*max(var_mean(show) + var_std(show))]);
        ylabel(ax1, ylab_var);
        title(ax1, 'A   Velocity heterogeneity', 'FontWeight', 'bold', ...
            'HorizontalAlignment', 'left', 'Units', 'normalized', 'Position', [0 1.01]);

        ax2 = nexttile(tl); hold(ax2, 'on');
        a_top = draw_open_bars(ax2, 1:nb, w, a_mid(show), a_lo(show), a_hi(show), G);
        ylim(ax2, [0 1.15*a_top]);
        ylabel(ax2, ylab_a);
        title(ax2, 'B   Dispersivity relative to bare', 'FontWeight', 'bold', ...
            'HorizontalAlignment', 'left', 'Units', 'normalized', 'Position', [0 1.01]);

        for ax = [ax1 ax2]
            set(ax, 'XTick', 1:nb, 'XTickLabel', {G.label}, 'TickLabelInterpreter', 'none');
            xlim(ax, [0.4 nb + 0.6]);
            style_axes(ax, font, fs, axlw);
        end

    otherwise
        error('bar_layout must be ''dualaxis'' or ''twopanel''.');
end

out_file = fullfile(folder_plots, 'var_lnv_alphaL_ratio');
save_figure(fig, out_file, dpi, save_vector_pdf);


%% ---------------- Save the data ----------------

stats = table(string({groups.label})', isBare', [groups.Q_uLmin]', ...
    var_n', var_mean', var_std', ...
    [groups.nRuns]', 1e3 * [groups.Lrun]', 1e3 * [groups.alphaL]', ...   % FIX: L_mm
    a_n', a_mid', a_lo', a_hi', a_ref', ...
    'VariableNames', {'experiment', 'isBare', 'Q_uLmin', ...
                      'n_fields', 'var_lnv_mean', 'var_lnv_std', ...
                      'n_runs', 'L_mm', 'alphaL_pooled_mm', ...
                      'n_alpha', 'alphaL_ratio', 'alphaL_ratio_lo', 'alphaL_ratio_hi', 'bare_reference'});

runTable = table(string({runs.label})', string({groups([runs.group]).label})', [runs.time]', ...
    [runs.Q_uLmin]', [runs.tau]', [runs.t0]' ./ [runs.tau]', [runs.Pe]', ...
    1e3 * [runs.alphaL]', [runs.R2]', [runs.cleanFrac]', 1e3 * [runs.Lrun]', ...   % FIX
    'VariableNames', {'run', 'experiment', 'time_hr', 'Q_uLmin', 'tau_s', ...
                      't0_over_tau', 'Pe', 'alphaL_mm', 'R2', 'cleanZoneFraction', 'L_mm'});
disp(runTable);
disp(stats);

settings = struct('L', L, 'pixelSize', pixelSize, 'depth', depth, ...
    'exclude_biofilm', exclude_biofilm, 'v_floor_frac', v_floor_frac, ...
    'alpha_source', alpha_source, 'plotRangePV', plotRangePV, ...
    'cleanZoneMode', cleanZoneMode, 'cleanZone', cleanZone, ...   % FIX
    'folders', {{groups.folder}}, 'times_hr', {{groups.times}}, ...
    'date', string(datetime('now')));

runs = rmfield(runs, {'PV', 'Cstar', 'Cin'});   % curves are large; keep the fitted values (FIX: + Cin)
save([out_file '.mat'], 'runs', 'groups', 'stats', 'runTable', 'settings');
writetable(stats,    [out_file '_stats.csv']);
writetable(runTable, [out_file '_runs.csv']);
fprintf('  Saved: %s (.mat, _stats.csv, _runs.csv)\n', out_file);
fprintf('\nDone. Plots saved in:\n  %s\n', folder_plots);


%% ---------------- Local functions: files ----------------

function folder = resolveFolder(folder)
    % the folder as given, or with "simulation(s)" spelled the other way
    if isfolder(folder), return; end
    alt = regexprep(folder, 'transport and simulations(?=\\)', 'transport and simulation');
    if strcmp(alt, folder)
        alt = regexprep(folder, 'transport and simulation(?=\\)', 'transport and simulations');
    end
    if isfolder(alt)
        fprintf('Note: using\n  %s\n', alt);
        folder = alt;
    else
        folder = '';
    end
end

function r = makeRun(g, label, time, tracerFile, velXFile, velYFile, bioFile)
    r = struct('group', g, 'label', label, 'time', time, 'tracerFile', tracerFile, ...
               'velXFile', velXFile, 'velYFile', velYFile, 'bioFile', bioFile);
end

function p = pickFile(folder, names, i)
    if isempty(i), p = ''; else, p = fullfile(folder, names{i}); end
end

function X = loadFirstVariable(filePath)
    if ~isfile(filePath)
        error('File not found: %s', filePath);
    end
    S = load(filePath);
    names = fieldnames(S);
    X = S.(names{1});
end

function X = loadCached(cache, filePath)
    if isKey(cache, filePath)
        X = cache(filePath);
    else
        X = loadFirstVariable(filePath);
        cache(filePath) = X; %#ok<NASGU>
    end
end

function fresh = isCacheFresh(cacheFile, sourceFile)
    fresh = false;
    if isfile(cacheFile) && isfile(sourceFile)
        cacheInfo  = dir(cacheFile);
        sourceInfo = dir(sourceFile);
        fresh = cacheInfo.datenum >= sourceInfo.datenum;
    end
end

function [t, Cout, Cin] = readOutletCurve(tracerFile, outletRow, outletVelocity, ...
                                          inletRow, inletVelocity, nRows, nCols)
    % flux-weighted outlet C from a 2 x nT cell (row 1 = time, row 2 = map)
    % FIX: outlet row as input, plus the input row (strip boundary) if given
    tracer = loadFirstVariable(tracerFile);
    nSnap  = size(tracer, 2);
    t    = zeros(1, nSnap);
    Cout = zeros(1, nSnap);
    Cin  = [];
    if ~isempty(inletRow), Cin = zeros(1, nSnap); end
    for k = 1:nSnap
        t(k) = tracer{1, k};
        C    = tracer{2, k};
        C    = C(1:nRows, 1:nCols);   % tracer grid is one row and column larger
        Cout(k) = fluxMean(C(outletRow, :), outletVelocity);   % FIX: was row nRows
        if ~isempty(inletRow)
            Cin(k) = fluxMean(C(inletRow, :), inletVelocity);   % FIX
        end
    end
end

function c = fluxMean(Crow, velocity)
    % FIX: flux-weighted mean concentration over one row
    ok = ~isnan(Crow) & velocity > 0;
    c  = sum(Crow(ok) .* velocity(ok)) / sum(velocity(ok));
end

function w = rowWeights(Ux, row)
    % FIX: streamwise velocity in one row, grains and backflow set to 0
    w = Ux(row, :);
    w(isnan(w)) = 0;
    w = max(w, 0);
end

function frac = cleanFraction(cleanZone, group)
    % FIX: clean-zone fraction of a group ('bare' for the bare groups), clipped to [0 1]
    key = group.key;
    if group.isBare, key = 'bare'; end
    frac = 0;
    if isfield(cleanZone, key)
        frac = min(max(cleanZone.(key), 0), 1);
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
            if nCut > 0, inletRow = nCut; end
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
        if ~isempty(token), times(i) = str2double(token{1}); end
    end
end

function time = timeFromTracerName(name)
    % C_CP_123.mat -> 123
    [~, base] = fileparts(name);
    token = regexp(base, '_T?(\d+)(?=_|$)', 'tokens', 'once');
    if isempty(token), time = NaN; else, time = str2double(token{1}); end
end

function idx = matchFile(names, tag)
    % file with the same Low/High tag; a single file matches any tag
    idx = [];
    if numel(names) == 1, idx = 1; return; end
    for i = 1:numel(names)
        if ~isempty(regexpi(names{i}, ['(?<![a-z])' tag], 'once'))
            idx = i;
            return
        end
    end
end


%% ---------------- Local functions: velocity and ADE ----------------

function [s2, vmean, dropped] = lnvVariance(Ux, Uy, B, excludeBiofilm, vFloorFrac, inRegion)
    % Var[ln(v/<v>)] over the fluid pixels; <v> = arithmetic mean of |U|
    % FIX: only the pixels inside the clean-zone region
    fluid = isfinite(Ux) & isfinite(Uy) & inRegion;
    if excludeBiofilm && ~isempty(B)
        fluid = fluid & ~(~isnan(B) & B < 1);
    end
    v       = hypot(Ux(fluid), Uy(fluid));
    vmean   = mean(v);
    keep    = v > vFloorFrac * vmean;   % ln(0) = -Inf at no-slip pixels
    s2      = var(log(v(keep) / vmean));
    dropped = mean(~keep);
end

function [x0, Pe] = momentGuess(x, C, Cin, label)
    % first moment and Pe = 2/sigma2_theta of a washout curve
    % FIX: with an input curve (strip boundary), its mean and variance are
    % subtracted (they add in series), so the guess describes the section
    x0  = trapz(x, C);
    sig2 = 2 * trapz(x, x .* C) - x0^2;
    if ~isempty(Cin)
        xIn   = trapz(x, Cin);
        varIn = 2 * trapz(x, x .* Cin) - xIn^2;
        if x0 - xIn > 0 && sig2 - varIn > 0
            x0  = x0 - xIn;
            sig2 = sig2 - varIn;
        else
            warning('%s: input moments larger than outlet moments; the fit starts from the whole curve.', label);
        end
    end
    Pe = 2 * x0^2 / sig2;
    if ~isfinite(Pe) || Pe <= 0, Pe = 10; end
end

function inlet = inletCurve(x, Cin)
    % FIX: input curve as the fraction that has entered, F_in = 1 - C_in
    if isempty(Cin)
        inlet = [];
    else
        inlet = struct('t', x(:), 'F', 1 - Cin(:));
    end
end

function C = modelWashout(t, t0, Pe, inlet)
    % FIX: ADE washout of the region. Without an input curve this is adeWashout;
    % with one, the region's response is convolved with the measured input:
    % F_out(t) = sum_k dF_in(s_k) * F_ADE(t - s_k). Works in s or in PV.
    if isempty(inlet)
        C = adeWashout(t, t0, Pe);
        return
    end
    s    = linspace(0, max(inlet.t), 600)';
    Fin  = interp1(inlet.t, inlet.F, s, 'linear', inlet.F(end));
    Fin  = cummax(min(max(Fin, 0), 1));   % monotonic, 0 to 1
    dF   = diff(Fin);
    sMid = (s(1:end-1) + s(2:end)) / 2;
    lag  = t(:) - sMid';                  % nT x nS
    Fade = 1 - adeWashout(lag, t0, Pe);
    Fade(lag <= 0) = 0;
    C = reshape(1 - Fade * dF, size(t));
end

function f = fitAde(x, C, x0Guess, PeGuess, label, inlet)
    % least-squares fit of C* = 1 - F(x/x0; Pe) with p = [log x0, log Pe]
    % FIX: model convolved with the input curve when one is given
    residual  = @(p) C - modelWashout(x, exp(p(1)), exp(p(2)), inlet);
    objective = @(p) sum(residual(p).^2);
    options   = optimset('TolX', 1e-8, 'TolFun', 1e-12, 'MaxFunEvals', 1e4, 'MaxIter', 1e4);
    [p, ~, flag] = fminsearch(objective, log([x0Guess, PeGuess]), options);
    if flag ~= 1
        warning('%s: the ADE fit did not converge (exit flag %d).', label, flag);
    end

    se = logParamErrors(residual, p);   % 95% interval from the linearized model
    Cfit = modelWashout(x, exp(p(1)), exp(p(2)), inlet);   % FIX

    f.t0   = exp(p(1));
    f.Pe   = exp(p(2));
    f.PeCI = exp(p(2) + [-1.96, 1.96] * se(2));
    f.R2   = 1 - sum((C - Cfit).^2) / sum((C - mean(C)).^2);
end

function C = adeWashout(t, t0, Pe)
    % flux-averaged outlet C/C0, washout of a full 1-D ADE column
    % (exp(Pe)*erfc(z) written as exp(Pe - z^2)*erfcx(z) to avoid overflow)
    T = max(t / t0, 1e-12);
    a = sqrt(Pe ./ (4 * T));
    F = 0.5 * erfc((1 - T) .* a) + ...
        0.5 * exp(-Pe * (1 - T).^2 ./ (4 * T)) .* erfcx((1 + T) .* a);
    C = 1 - F;
end

function se = logParamErrors(residual, p)
    % standard errors of the log-parameters: cov = s^2 (J'J)^-1
    r = residual(p);
    n = numel(r);
    J = zeros(n, numel(p));
    h = 1e-6;
    for j = 1:numel(p)
        dp = zeros(size(p)); dp(j) = h;
        J(:, j) = (residual(p + dp) - residual(p - dp)) / (2 * h);
    end
    cov = sum(r.^2) / (n - numel(p)) * ((J' * J) \ eye(numel(p)));
    se  = sqrt(diag(cov))';
end

function se = logSE(ci)
    % log-scale standard error from a 95% interval [lo, hi]
    se = (log(ci(2)) - log(ci(1))) / (2 * 1.96);
end


%% ---------------- Local functions: plotting (style of the shear + dP figure) ----------------

function draw_solid_bars(ax, x, w, m, s, n, groups)
    % solid bars at the mean, error bars = std over flow fields
    for k = 1:numel(x)
        patch(ax, x(k) + w/2*[-1 1 1 -1], [0 0 m(k) m(k)], groups(k).color, ...
            'EdgeColor', 'none', 'HandleVisibility', 'off');
        if n(k) > 1
            errorbar(ax, x(k), m(k), s(k), 'k', 'LineStyle', 'none', ...
                'LineWidth', 0.9, 'CapSize', 6, 'HandleVisibility', 'off');
        end
    end
end

function top = draw_open_bars(ax, x, w, m, lo, hi, groups)
    % open bars (white fill, thick coloured outline), error bars from lo to hi;
    % returns the highest value drawn for the y-limit
    top = 0;   % FIX: no ratio = 1 line any more, so no floor at 1
    for k = 1:numel(x)
        if isnan(m(k)), continue; end
        patch(ax, x(k) + w/2*[-1 1 1 -1], [0 0 m(k) m(k)], 'w', 'EdgeColor', groups(k).color, ...
            'LineWidth', 1.6, 'HandleVisibility', 'off');
        if ~isnan(lo(k)) && ~isnan(hi(k)) && hi(k) > lo(k)
            errorbar(ax, x(k), m(k), m(k) - lo(k), hi(k) - m(k), 'k', 'LineStyle', 'none', ...
                'LineWidth', 0.9, 'CapSize', 6, 'HandleVisibility', 'off');
            top = max(top, hi(k));
        else
            top = max(top, m(k));
        end
    end
    if top == 0, top = 1; end   % no ratio data: keep a valid y-limit
end

function fig = new_figure(w, h)
    fig = figure('Units', 'inches', 'Position', [1 1 w h], 'Color', 'w', ...
        'PaperUnits', 'inches', 'PaperSize', [w h], 'PaperPosition', [0 0 w h]);
end

function save_figure(fig, fpath, dpi, save_vector)
    print(fig, [fpath '.png'], '-dpng', sprintf('-r%d', dpi));
    if save_vector
        print(fig, [fpath '.pdf'], '-dpdf', '-vector');
    end
    fprintf('  Saved: %s\n', fpath);
end

function style_axes(ax, font, fsize, axlw)
    set(ax, 'FontName', font, 'FontSize', fsize, 'TickDir', 'out', ...
        'LineWidth', axlw, 'Box', 'off', 'Layer', 'top');
    set(ax.XAxis, 'Color', [0.15 0.15 0.15]);
    set(ax.YAxis, 'Color', [0.15 0.15 0.15]);   % with yyaxis this sets both y-axes
    grid(ax, 'off');
end