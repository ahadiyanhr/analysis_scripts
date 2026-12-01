%% Shear stress at proximate biomass: pooled PDF, CDF, and box plot
%
% Writes only these files to folder_plots:
%   pdf_shear_proximate   (.png + .pdf)
%   cdf_shear_proximate   (.png + .pdf)
%   sensitivity_boxplot_proximity           (.png + .pdf)
%   boxplot_shear_proximate_r<box_radius>px (.png + .pdf): tau x 10 and dP bars [Pa],
%                                           dP/tau bars on the right axis [-]
%   boxplot_shear_proximate_r<box_radius>px.mat        (shear, dP and ratio data)
%   boxplot_shear_proximate_r<box_radius>px_stats.csv  (box-plot summary)
%
% The console also prints mean shear vs proximity radius, with a check
% of whether cQ high stays highest and cP lowest at every radius.

clear; clc; close all;

%% ---------------- User input ----------------

root = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data';
folder_plots = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\pooled_shear_stress_PDF_CDF_at_proximate_biomass';

darkBlue = [0.0000 0.2667 0.5333];
rose     = [0.7333 0.3333 0.4000];
gold     = [0.8667 0.6667 0.2000];

% One entry per experiment, listed in the order they appear in the box plot
% (left to right) and in the legends.
exps = struct( ...
    'folder', {fullfile(root, '20260212 - cP (1st)'), ...
               fullfile(root, 'all cQlow PSS (just last two images)'), ...
               fullfile(root, '20260730 - cQhigh (1st)')}, ...
    'label',  {'cP', 'cQ low', 'cQ high'}, ...
    'key',    {'cP', 'cQlow', 'cQhigh'}, ...
    'color',  {darkBlue, gold, rose});

% Timepoints (hr) to use per experiment: 'all' or a list. They select the
% shear, biomass and pressure files by their T## tag, for every plot.
exps(1).times = [123 124 128 129];   % cP
exps(2).times = [16 17 152 153];     % cQ low
exps(3).times = [13 14 15 16];       % cQ high

% High-shear threshold, computed per file
% FIX: pixels at or above this percentile of the file's shear count as high shear
%      (80 -> top 20%, 99 -> top 1%)
high_shear_pct = 50;

% Proximity
proximity_px = 2;                      % radius used for the PDF and CDF
box_radius   = 2;                      % radius used for the box plot
radii_test   = [1 2 3 5 8 10 15 20];   % radii for the console sensitivity table

% Pressure drop (right axis of the box plot).
% P files are matched to shear files by timepoint (T##). Inlet and outlet
% pressures are the mean over the first and last n_edge fluid columns.
% EDIT flow_axis if flow in your domain does not run left -> right.
p_prefix  = 'P_';
flow_axis = 2;    % 2 = along columns (left = inlet), 1 = along rows (top = inlet)
n_edge    = 3;    % fluid columns (or rows) averaged at each end

% Shear bars are multiplied by this factor so they sit at the same scale
% as dP on the shared [Pa] axis. The dP/tau ratio always uses the true tau.
tau_scale = 1000;

% Error bar on the shear bar (bar height = mean tau of the proximate pixels)
%   'timepoints' : std of the per-timepoint mean tau (same basis as the dP std)
%   'pixels'     : std over all proximate pixels (spatial spread, much wider)
tau_err_mode = 'timepoints';

% PDF binning
n_bins  = 60;
use_log = true;    % log-spaced bins and log axes

% Figure size and export
fig_w = 7;   % in
fig_h = 4;   % in
dpi   = 300;
save_vector_pdf = true;

% Style
font     = 'Helvetica';
fs       = 12;
fs_inset = 12;
lw       = 1.2;
lw_inset = 1.2;
axlw     = 0.75;

% PDF inset (zoom). inset_pos is [left bottom width height] as a fraction of the main axes.
inset_on   = true;
inset_xlim = [0.00025 0.1];   % Pa
inset_ylim = [0 140];         % Pa^-1, or [] for auto
inset_pos  = [0.08 0.08 0.34 0.34];


%% ---------------- Load data ----------------

if ~exist(folder_plots, 'dir'), mkdir(folder_plots); end

radii_test = unique([radii_test proximity_px box_radius]);
r_max = max(radii_test);

% Keep every biomass pixel within r_max of high shear, together with its
% distance. Any smaller radius is then just a filter on that distance,
% so bwdist runs only once per timepoint.
for k = 1:numel(exps)
    exps(k).tau  = [];
    exps(k).dist = [];
    exps(k).tidx = [];   % which timepoint each pixel came from (index into used_times)
    exps(k).dP   = [];   % one pressure drop per timepoint (Pa), NaN if no P file
end

for k = 1:numel(exps)
    if ~isfolder(exps(k).folder)
        error('Folder not found for "%s":\n  %s', exps(k).label, exps(k).folder);
    end

    files = dir(fullfile(exps(k).folder, '*.mat'));
    names = {files.name};
    shear_files = names(strncmpi(names, 'shear', 5));
    bio_files   = names(strncmpi(names, 'biomass', 7));
    p_files     = names(strncmp(names, p_prefix, numel(p_prefix)));
    fprintf('\n%s: %d shear, %d biomass, %d pressure files\n', exps(k).label, ...
        numel(shear_files), numel(bio_files), numel(p_files));

    used_times = [];
    for i = 1:numel(shear_files)
        token = regexp(shear_files{i}, 'T\d+', 'match', 'once');
        if isempty(token)
            continue
        end
        time = str2double(token(2:end));
        if ~ischar(exps(k).times) && ~ismember(time, exps(k).times)
            continue   % not one of the selected timepoints
        end

        bio_name = find_by_token(bio_files, token);
        if isempty(token) || isempty(bio_name)
            fprintf('  [skip] %s: no matching biomass file\n', shear_files{i});
            continue
        end

        tau     = abs(load_first_var(fullfile(exps(k).folder, shear_files{i})));
        biomass = load_first_var(fullfile(exps(k).folder, bio_name));
        valid   = isfinite(tau) & tau > 0;

        thresh = prctile(tau(valid), high_shear_pct);   % FIX: top (100 - high_shear_pct)% of pixels
        dist   = bwdist(valid & tau >= thresh);

        is_bio = biomass >= 0 & biomass < 1 & ~isnan(biomass);
        sel    = is_bio & valid & dist <= r_max;

        exps(k).tau  = [exps(k).tau;  tau(sel)];
        exps(k).dist = [exps(k).dist; dist(sel)];
        exps(k).tidx = [exps(k).tidx; repmat(uint16(numel(used_times) + 1), nnz(sel), 1)];
        used_times(end+1) = time; %#ok<SAGROW>
        fprintf('  %s: %d px within %d px of high shear', token, nnz(sel & dist <= proximity_px), proximity_px);

        % Pressure drop for the same timepoint
        p_name = find_by_token(p_files, token);
        if isempty(p_name)
            exps(k).dP(end+1, 1) = NaN;   % keeps dP aligned with used_times
            fprintf('  | no pressure file\n');
        else
            P = load_first_var(fullfile(exps(k).folder, p_name));
            dP = pressure_drop(P, valid, flow_axis, n_edge);
            exps(k).dP(end+1, 1) = dP;
            fprintf('  | dP = %.4g Pa\n', dP);
        end
    end

    exps(k).used_times = sort(used_times);
    if ~ischar(exps(k).times)
        missing = setdiff(exps(k).times, used_times);
        if ~isempty(missing)
            warning('%s: no shear + biomass files for T = %s hr', exps(k).label, num2str(missing));
        end
    end
    fprintf('  Timepoints used: %s\n', num2str(exps(k).used_times));

    if numel(proximate_tau(exps(k), proximity_px)) < 5
        error('Too few proximate pixels for "%s". Check file names.', exps(k).label);
    end
end

% 1st and 99th percentiles taken straight from the sorted sample, so each
% marker sits exactly on the plotted empirical CDF (F = i/n)
for k = 1:numel(exps)
    v = sort(proximate_tau(exps(k), proximity_px));
    n = numel(v);
    exps(k).p01 = v(max(1, round(0.01*n)));
    exps(k).p99 = v(max(1, round(0.99*n)));
    fprintf('%-10s n = %9d   1st pct = %.4g Pa   99th pct = %.4g Pa\n', ...
        exps(k).label, n, exps(k).p01, exps(k).p99);
end


%% ---------------- Figure 1: PDF ----------------

fig = new_figure(fig_w, fig_h);
ax  = axes(fig); hold(ax, 'on');

h = gobjects(1, numel(exps));
pdf_xy = cell(1, numel(exps));
for k = 1:numel(exps)
    [x, f] = pdf_shear(proximate_tau(exps(k), proximity_px), n_bins, use_log);
    pdf_xy{k} = [x(:) f(:)];
    h(k) = plot(ax, x, f, '-', 'Color', exps(k).color, 'LineWidth', lw);
end

if use_log
    set(ax, 'XScale', 'log', 'YScale', 'log');
end
xlabel(ax, 'Shear stress \tau (Pa)');
ylabel(ax, 'Probability density (Pa^{-1})');
title(ax, 'PDF of shear stress at proximate biomass', 'FontWeight', 'bold');

yl = ylim(ax);
for k = 1:numel(exps)
    plot(ax, exps(k).p01*[1 1], yl, '-', 'Color', exps(k).color, 'LineWidth', 0.75, 'HandleVisibility', 'off');
    plot(ax, exps(k).p99*[1 1], yl, '-', 'Color', exps(k).color, 'LineWidth', 0.75, 'HandleVisibility', 'off');
end
ylim(ax, yl);

legend(ax, h, {exps.label}, 'Location', 'northeast', 'Box', 'off', 'Interpreter', 'none');
style_axes(ax, font, fs, axlw);

if inset_on
    % Box on the main plot marking the zoom window
    if isempty(inset_ylim)
        rect_y = yl;
    else
        rect_y = inset_ylim;
    end
    rect_y(1) = max(rect_y(1), yl(1));   % FIX: y = 0 cannot be drawn on a log axis, so the box vanished
    rectangle(ax, 'Position', [inset_xlim(1), rect_y(1), diff(inset_xlim), diff(rect_y)], ...
        'EdgeColor', [0.3 0.3 0.3], 'LineWidth', 0.75);

    p = get(ax, 'Position');
    ax_in = axes(fig, 'Position', [p(1) + inset_pos(1)*p(3), p(2) + inset_pos(2)*p(4), ...
                                   inset_pos(3)*p(3),        inset_pos(4)*p(4)]);
    hold(ax_in, 'on');
    for k = 1:numel(exps)
        plot(ax_in, pdf_xy{k}(:,1), pdf_xy{k}(:,2), '-', 'Color', exps(k).color, 'LineWidth', lw_inset);
    end
    xlim(ax_in, inset_xlim);
    if ~isempty(inset_ylim), ylim(ax_in, inset_ylim); end
    if use_log, set(ax_in, 'XScale', 'log'); end
    style_axes(ax_in, font, fs_inset, axlw*0.85);
    ax_in.Box = 'on';
end

save_figure(fig, fullfile(folder_plots, 'pdf_shear_proximate'), dpi, save_vector_pdf);


%% ---------------- Figure 2: CDF ----------------

fig = new_figure(fig_w, fig_h);
ax  = axes(fig); hold(ax, 'on');

h = gobjects(1, numel(exps));
for k = 1:numel(exps)
    v = sort(proximate_tau(exps(k), proximity_px));
    F = (1:numel(v))' / numel(v);
    h(k) = plot(ax, v, F, '-', 'Color', exps(k).color, 'LineWidth', lw);
end

if use_log, set(ax, 'XScale', 'log'); end
ylim(ax, [0 1]);
xlabel(ax, 'Shear stress \tau (Pa)');
ylabel(ax, 'Cumulative probability');
title(ax, 'CDF of shear stress at proximate biomass', 'FontWeight', 'bold');

for k = 1:numel(exps)
    plot(ax, exps(k).p01*[1 1], [0 1], '-', 'Color', exps(k).color, 'LineWidth', 0.75, 'HandleVisibility', 'off');
    plot(ax, exps(k).p99*[1 1], [0 1], '-', 'Color', exps(k).color, 'LineWidth', 0.75, 'HandleVisibility', 'off');
end

if use_log
    xl = xlim(ax);
    set(ax, 'XTick', 10.^(floor(log10(xl(1))):ceil(log10(xl(2)))));   % FIX: was 100.^, which skipped every other decade
end

legend(ax, h, {exps.label}, 'Location', 'southeast', 'Box', 'off', 'Interpreter', 'none');
style_axes(ax, font, fs, axlw);

save_figure(fig, fullfile(folder_plots, 'cdf_shear_proximate'), dpi, save_vector_pdf);


%% ---------------- Console: sensitivity to proximity radius ----------------

iP = find(strcmp({exps.key}, 'cP'));
iH = find(strcmp({exps.key}, 'cQhigh'));

fprintf('\nMean shear (Pa) at proximate biomass vs proximity radius\n');
fprintf('%8s', 'r (px)'); fprintf('%12s', exps.label); fprintf('   cQ high max & cP min?\n');
for r = radii_test
    mu = arrayfun(@(e) mean(proximate_tau(e, r)), exps);
    fprintf('%8d', r); fprintf('%12.4g', mu);
    fprintf('   %s\n', string(mu(iH) == max(mu) && mu(iP) == min(mu)));
end


%% ---------------- Figure 3: sensitivity box plot vs proximity radius ----------------
% One group of boxes per radius, ordered cP, cQ low, cQ high within each group.
% Box = 25th-75th percentile, centre line = median, whiskers = 5th-95th
% percentile, open circle = mean. Grey band marks proximity_px.

fig = new_figure(fig_w, fig_h);
ax  = axes(fig); hold(ax, 'on');

nr = numel(radii_test);
ne = numel(exps);
box_w   = 0.8 / ne;
offsets = ((1:ne) - (ne + 1)/2) * box_w;

h = gobjects(1, ne);
for k = 1:ne
    for ir = 1:nr
        draw_box(ax, ir + offsets(k), 0.8*box_w, proximate_tau(exps(k), radii_test(ir)), exps(k).color);
    end
    h(k) = patch(ax, NaN, NaN, exps(k).color, 'FaceAlpha', 0.35, 'EdgeColor', exps(k).color);
end

set(ax, 'YScale', 'log', 'XTick', 1:nr, 'XTickLabel', string(radii_test));
xlim(ax, [0.5 nr + 0.5]);

yl = ylim(ax);
ir0 = find(radii_test == proximity_px);
band = patch(ax, ir0 + 0.45*[-1 1 1 -1], yl([1 1 2 2]), [0.92 0.92 0.92], ...
    'EdgeColor', 'none', 'HandleVisibility', 'off');
uistack(band, 'bottom');
ylim(ax, yl);

xlabel(ax, 'Proximity radius (px)');
ylabel(ax, 'Shear stress \tau (Pa)');
title(ax, 'Shear at proximate biomass vs proximity radius', 'FontWeight', 'bold');
legend(ax, h, {exps.label}, 'Location', 'northwest', 'Box', 'off', 'Interpreter', 'none');
style_axes(ax, font, fs, axlw);

save_figure(fig, fullfile(folder_plots, 'sensitivity_boxplot_proximity'), dpi, save_vector_pdf);


%% ---------------- Figure 4: shear, pressure drop, and their ratio ----------------
% Three bars per experiment, all in the experiment's colour:
%   left axis [Pa]
%     tau x tau_scale : solid bar.  Mean of the pooled pixels, error bar = std
%                       (over timepoints or pixels, see tau_err_mode)
%     dP              : light bar.  Mean over timepoints, error bar = std
%   right axis [-]
%     dP / tau        : white bar, dashed outline.
%                       mean(dP) / mean(tau), with tau = all proximate pixels.
%                       Error bar: the relative errors of both means added
%                       in quadrature. For dP that is its std over timepoints;
%                       for tau it is the std of the per-timepoint mean tau
%                       (timepoint-to-timepoint variation, not the pixel spread).

ne = numel(exps);
tau_mean    = zeros(1, ne);  tau_std = zeros(1, ne);
dP_mean     = zeros(1, ne);  dP_std  = zeros(1, ne);
dP_over_tau = zeros(1, ne);  dP_over_tau_err = zeros(1, ne);

for k = 1:ne
    v = proximate_tau(exps(k), box_radius);
    tau_mean(k) = mean(v);

    dP_mean(k) = mean(exps(k).dP, 'omitnan');
    dP_std(k)  = std(exps(k).dP, 'omitnan');

    % FIX: ratio of the means, mean(dP) / mean(tau), instead of the mean of
    % per-timepoint dP / median(tau)
    dP_over_tau(k) = dP_mean(k) / tau_mean(k);

    exps(k).tau_mean_t = mean_per_timepoint(exps(k), box_radius);
    rel_dP  = dP_std(k) / dP_mean(k);
    rel_tau = std(exps(k).tau_mean_t, 'omitnan') / mean(exps(k).tau_mean_t, 'omitnan');
    dP_over_tau_err(k) = dP_over_tau(k) * sqrt(rel_dP^2 + rel_tau^2);

    switch tau_err_mode
        case 'timepoints', tau_std(k) = std(exps(k).tau_mean_t, 'omitnan');
        case 'pixels',     tau_std(k) = std(v);
        otherwise, error('tau_err_mode must be ''timepoints'' or ''pixels''.');
    end
end

fig = new_figure(fig_w, fig_h);
ax  = axes(fig); hold(ax, 'on');

w = 0.24;                    % bar width
x_tau   = (1:ne) - 0.27;
x_dP    = (1:ne);
x_ratio = (1:ne) + 0.27;
grey    = [0.45 0.45 0.45];  % colour of the legend keys

% Left axis: tau x scale and dP, both in Pa
yyaxis(ax, 'left');
for k = 1:ne
    c = exps(k).color;
    draw_bar(ax, x_tau(k), w, tau_scale*tau_mean(k), 'FaceColor', c, 'EdgeColor', c, 'LineWidth', 1.2);
    draw_bar(ax, x_dP(k),  w, dP_mean(k), 'FaceColor', c, 'FaceAlpha', 0.3, 'EdgeColor', c, 'LineWidth', 1.2);
end
% bars start at 0, so clip the lower error bar there (only matters for 'pixels')
tau_err_lo = min(tau_std, tau_mean);
errorbar(ax, x_tau, tau_scale*tau_mean, tau_scale*tau_err_lo, tau_scale*tau_std, ...
    'k', 'LineStyle', 'none', 'LineWidth', 0.9, 'CapSize', 5, 'HandleVisibility', 'off');
errorbar(ax, x_dP, dP_mean, dP_std, ...
    'k', 'LineStyle', 'none', 'LineWidth', 0.9, 'CapSize', 5, 'HandleVisibility', 'off');

ylim(ax, [0 1.15*max([tau_scale*(tau_mean + tau_std), dP_mean + dP_std], [], 'omitnan')]);
ylabel(ax, 'Stress [Pa]');

h_tau = patch(ax, NaN, NaN, 'w', 'FaceColor', grey, 'EdgeColor', grey, 'LineWidth', 1.2);
h_dP  = patch(ax, NaN, NaN, 'w', 'FaceColor', grey, 'FaceAlpha', 0.3, 'EdgeColor', grey, 'LineWidth', 1.2);

% Right axis: dP / tau, unitless
yyaxis(ax, 'right');
for k = 1:ne
    c = exps(k).color;
    draw_bar(ax, x_ratio(k), w, dP_over_tau(k), 'FaceColor', 'w', 'EdgeColor', c, ...
        'LineWidth', 1.4, 'LineStyle', '--');
end
errorbar(ax, x_ratio, dP_over_tau, dP_over_tau_err, ...
    'k', 'LineStyle', 'none', 'LineWidth', 0.9, 'CapSize', 5, 'HandleVisibility', 'off');
ratio_top = max(dP_over_tau + dP_over_tau_err, [], 'omitnan');
if isempty(ratio_top) || isnan(ratio_top) || ratio_top <= 0
    ratio_top = 1;   % no pressure data: keep a valid y-limit
end
ylim(ax, [0 1.15*ratio_top]);
ylabel(ax, '\DeltaP / \tau [-]');

h_ratio = patch(ax, NaN, NaN, 'w', 'FaceColor', 'w', 'EdgeColor', grey, 'LineWidth', 1.4, 'LineStyle', '--');

set(ax, 'XTick', 1:ne, 'XTickLabel', {exps.label}, 'TickLabelInterpreter', 'none');
xlim(ax, [0.5 ne + 0.5]);
% Two columns so the entries fit above a 7 in wide figure
legend(ax, [h_tau h_dP h_ratio], ...
    {sprintf('\\tau \\times %g (left axis)', tau_scale), ...
     '\DeltaP (left axis)', ...
     '\DeltaP / \tau (right axis)'}, ...
    'Location', 'northoutside', 'NumColumns', 2, 'Box', 'off');
style_axes(ax, font, fs, axlw);

save_figure(fig, fullfile(folder_plots, sprintf('boxplot_shear_proximate_r%dpx', box_radius)), ...
    dpi, save_vector_pdf);

% Save the box-plot data for later use.
%   box_results(k).tau  -> raw shear values (Pa) behind each box, so any
%                          statistic or plot can be rebuilt later
%   box_stats           -> one-row-per-experiment summary table (also as .csv)
box_results = struct('label', {exps.label}, 'key', {exps.key}, 'color', {exps.color});
for k = 1:numel(exps)
    v = proximate_tau(exps(k), box_radius);
    q = prctile(v, [5 25 50 75 95]);

    box_results(k).radius_px = box_radius;
    box_results(k).times_hr  = exps(k).used_times;
    box_results(k).tau    = v;
    box_results(k).n      = numel(v);
    box_results(k).mean   = mean(v);
    box_results(k).std    = std(v);
    box_results(k).p05    = q(1);
    box_results(k).p25    = q(2);
    box_results(k).median = q(3);
    box_results(k).p75    = q(4);
    box_results(k).p95    = q(5);

    % per timepoint, aligned with times_hr (NaN where no P file)
    box_results(k).dP         = exps(k).dP;          % Pa
    box_results(k).tau_mean_t = exps(k).tau_mean_t;  % Pa, mean tau of each timepoint

    box_results(k).tau_err_plot    = tau_std(k);   % error bar shown on the shear bar (Pa)
    box_results(k).dP_n            = nnz(~isnan(exps(k).dP));
    box_results(k).dP_mean         = dP_mean(k);
    box_results(k).dP_std          = dP_std(k);
    box_results(k).dP_over_tau     = dP_over_tau(k);       % mean(dP) / mean(tau), unitless
    box_results(k).dP_over_tau_err = dP_over_tau_err(k);
end

box_stats = table(string({box_results.label})', [box_results.n]', [box_results.mean]', ...
    [box_results.std]', [box_results.p05]', [box_results.p25]', [box_results.median]', ...
    [box_results.p75]', [box_results.p95]', ...
    [box_results.dP_n]', [box_results.dP_mean]', [box_results.dP_std]', ...
    [box_results.dP_over_tau]', [box_results.dP_over_tau_err]', ...
    'VariableNames', {'experiment', 'n_px', 'mean_Pa', 'std_Pa', 'p05_Pa', 'p25_Pa', ...
                      'median_Pa', 'p75_Pa', 'p95_Pa', 'n_timepoints_dP', 'dP_mean_Pa', 'dP_std_Pa', ...
                      'dP_over_tau', 'dP_over_tau_err'});
disp(box_stats);

% Settings used, so the saved results can be traced back to this run
box_settings = struct('box_radius_px', box_radius, 'high_shear_pct', high_shear_pct, ...   % FIX
    'flow_axis', flow_axis, 'n_edge', n_edge, 'times_hr', {{exps.used_times}}, ...
    'tau_scale_in_plot', tau_scale, 'tau_err_mode', tau_err_mode, ...
    'folders', {{exps.folder}}, 'date', string(datetime('now')));   % FIX: clim_tau removed

box_file = fullfile(folder_plots, sprintf('boxplot_shear_proximate_r%dpx', box_radius));
save([box_file '.mat'], 'box_results', 'box_stats', 'box_settings', '-v7.3');   % -v7.3 handles large tau vectors
writetable(box_stats, [box_file '_stats.csv']);
fprintf('  Saved: %s.mat and %s_stats.csv\n', box_file, box_file);

fprintf('\nDone. Plots saved in:\n  %s\n', folder_plots);


%% ---------------- Local functions ----------------

function v = proximate_tau(e, r)
    % Shear at biomass pixels within r px of high shear
    v = e.tau(e.dist <= r);
end

function m = mean_per_timepoint(e, r)
    % Mean shear at proximate biomass for each timepoint separately
    nt = numel(e.used_times);
    m  = nan(nt, 1);
    for t = 1:nt
        v = e.tau(e.tidx == t & e.dist <= r);
        if ~isempty(v)
            m(t) = mean(v);
        end
    end
end

function draw_bar(ax, x, w, y, varargin)
    % One bar from 0 to y, centred on x. Fill and outline style come in as
    % patch name-value pairs, e.g. 'FaceColor', c, 'FaceAlpha', 0.3
    if isnan(y), return; end
    patch(ax, x + w/2*[-1 1 1 -1], [0 0 y y], 'w', varargin{:}, 'HandleVisibility', 'off');
end

function dP = pressure_drop(P, fluid, flow_axis, n_edge)
    % Mean pressure over the first n_edge fluid columns minus the mean over
    % the last n_edge fluid columns. 'fluid' comes from the shear map, so
    % solid pixels are excluded whether they hold NaN or 0 in P.
    if ~isequal(size(P), size(fluid))
        error('Pressure map and shear map have different sizes.');
    end
    if flow_axis == 1
        P = P.';
        fluid = fluid.';
    end
    fluid = fluid & isfinite(P);
    cols  = find(any(fluid, 1));
    in_cols  = cols(1:n_edge);
    out_cols = cols(end-n_edge+1:end);

    P_in  = P(:, in_cols);   m_in  = fluid(:, in_cols);
    P_out = P(:, out_cols);  m_out = fluid(:, out_cols);
    dP = mean(P_in(m_in)) - mean(P_out(m_out));
end

function out = load_first_var(filepath)
    S = load(filepath);
    f = fieldnames(S);
    out = S.(f{1});
end

function name = find_by_token(file_list, token)
    name = '';
    if isempty(token), return; end
    for i = 1:numel(file_list)
        % FIX: the (?!\d) stops 'T1' from also matching 'T10', 'T11', ...
        if ~isempty(regexp(file_list{i}, [token '(?!\d)'], 'once'))
            name = file_list{i};
            return
        end
    end
end

function [x, f] = pdf_shear(v, n_bins, use_log)
    % Normalised histogram. With log bins, density per log10(tau) is
    % converted to density per Pa: f(x) = f_log / (x ln10).
    v = v(isfinite(v) & v > 0);
    n = numel(v);
    if n < 2, x = []; f = []; return; end

    if use_log
        u = log10(v);
        edges = linspace(min(u), max(u), n_bins + 1);
        counts = histcounts(u, edges);
        x = 10.^(0.5*(edges(1:end-1) + edges(2:end)));
        f = counts / (n * (edges(2) - edges(1))) ./ (x * log(10));
    else
        edges = linspace(min(v), max(v), n_bins + 1);
        counts = histcounts(v, edges);
        x = 0.5*(edges(1:end-1) + edges(2:end));
        f = counts / (n * (edges(2) - edges(1)));
    end

    x = x(counts > 0);
    f = f(counts > 0);
end

function draw_box(ax, x, w, v, c)
    q = prctile(v, [5 25 50 75 95]);
    patch(ax, x + w/2*[-1 1 1 -1], q([2 2 4 4]), c, 'FaceAlpha', 0.35, ...
        'EdgeColor', c, 'LineWidth', 0.9);
    plot(ax, x + w/2*[-1 1], q([3 3]), 'Color', c, 'LineWidth', 1.6);
    plot(ax, [x x], q([1 2]), 'Color', c, 'LineWidth', 0.9);
    plot(ax, [x x], q([4 5]), 'Color', c, 'LineWidth', 0.9);
    plot(ax, x + w/4*[-1 1], q([1 1]), 'Color', c, 'LineWidth', 0.9);
    plot(ax, x + w/4*[-1 1], q([5 5]), 'Color', c, 'LineWidth', 0.9);
    plot(ax, x, mean(v), 'o', 'MarkerSize', 5, 'MarkerFaceColor', 'w', 'MarkerEdgeColor', c);
end

function fig = new_figure(w, h)
    % Screen size and paper size both set in inches, so the saved PNG/PDF is exactly w x h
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
    % FIX: set() instead of dot assignment, because with yyaxis ax.YAxis holds two axes
    set(ax.XAxis, 'Color', [0.15 0.15 0.15]);
    set(ax.YAxis, 'Color', [0.15 0.15 0.15]);
    grid(ax, 'off');
end