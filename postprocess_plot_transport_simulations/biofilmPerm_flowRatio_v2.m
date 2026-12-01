%% biofilm_permeability_bars.m
% Per experiment type, on one axes:
%   left y-axis : biofilm permeability relative to the bare model,
%                 k_b/k_bare (%), from Biofilm_Permeability_Calibrated_Guide.xlsx
%                 (solid bars = mean over timeframes, error bar = std)
%   right y-axis: flow through biomass, from the velocity fields
%                 'share' -> Q_bio / (Q_bio + Q_pore) in %
%                 'ratio' -> Q_bio / Q_pore
%                 (white bars with a thick coloured outline, mean +/- std
%                 over flow fields)
%
% Flow partition (as in the biomass flux-map script):
%   q_i = streamwise velocity u_x of pixel i (depth and pixel width cancel)
%   Q_bio  = sum of q_i over biomass pixels   (0 <= biomass < 1)
%   Q_pore = sum of q_i over open-pore pixels (biomass >= 1)
%   Only the reactor rows (x_cut) are used, minus the clean zone.
%   vel_filter = 'below_mean' keeps only pixels with u_x below the mean
%   u_x of the fluid in that image, so the share describes the slow part
%   of the flow field.
%
% Timepoints: the same tracer-time lists as velocity_variance_dispersivity.m.
% Each time uses the latest flow field at or before it; a field shared by
% two times counts once.
%
% Writes to folder_plots:
%   permeability_flow_biomass            (.png + .pdf)
%   permeability_flow_biomass.mat        (values per timeframe / flow field)
%   permeability_flow_biomass_stats.csv  (one row per experiment type)
%   permeability_flow_biomass_fields.csv (one row per flow field)

clear; clc; close all;

%% ---------------- User input ----------------

root = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\0 - Simulations data';
folder_plots = 'Z:\Microfluidics\Roche-2026\Ahadiyan_2026\Postprocess - transport and simulations\biofilm_permeability';

perm_file = 'Biofilm_Permeability_Calibrated_Guide.xlsx';   % same name in every folder

darkBlue = [0.0000 0.2667 0.5333];
rose     = [0.7333 0.3333 0.4000];
gold     = [0.8667 0.6667 0.2000];

% One entry per experiment, in plot order (left to right).
%   clean_zone: biofilm-free inlet section, fraction of the reactor rows
%               (same values as the flux-map script)
exps = struct( ...
    'folder',     {fullfile(root, '20260212 - cP (1st)'), ...
                   fullfile(root, 'all cQlow PSS (just last two images)'), ...
                   fullfile(root, '20260730 - cQhigh (1st)')}, ...
    'label',      {'cP', 'cQ low', 'cQ high'}, ...
    'clean_zone', {0,    0.24,      0.2}, ...
    'color',      {darkBlue, gold, rose});

% Timepoints (hr) per experiment: 'all' or a list. Used for both the
% permeability rows and the flow fields.
exps(1).times = [123 124 128 129];   % cP
exps(2).times = [16 17 152 153];     % cQ low
exps(3).times = [13 14 15 16];       % cQ high

% Flow partition (settings of the flux-map script)
right_quantity = 'share';      % 'share' = Q_bio/Q_total (%) | 'ratio' = Q_bio/Q_pore
vel_filter     = 'all'; % 'below_mean' = pixels with u_x < mean u_x | 'all'
x_cut          = [101, 2600];  % reactor rows; 'auto' = first to last row with grains
inlet_side     = 'start';      % inlet at row 1 ('start') or at the last row ('end')
flow_component = 'Ufx';        % file with the velocity along the rows
flow_sign      = 'auto';       % downstream sign: 'auto', +1 or -1
discharge_mode = 'net';        % 'net' = signed u_x | 'forward' = max(u_x, 0)
pore_val_min   = 1.0;          % biomass >= this -> open pore

show_points = false;    % dots for the single timeframes / flow fields

% Figure size and export
fig_w = 7;   % in
fig_h = 4;   % in
dpi   = 300;
save_vector_pdf = true;

% Style
font = 'Helvetica';
fs   = 12;
axlw = 0.75;


%% ---------------- Permeability from the spreadsheets ----------------

if ~exist(folder_plots, 'dir'), mkdir(folder_plots); end

for k = 1:numel(exps)
    if ~isfolder(exps(k).folder)
        error('Folder not found for "%s":\n  %s', exps(k).label, exps(k).folder);
    end
    f = fullfile(exps(k).folder, perm_file);
    if ~isfile(f)
        error('No %s for "%s":\n  %s', perm_file, exps(k).label, f);
    end

    T = readtable(f, 'VariableNamingRule', 'preserve');
    t_all = timeFromLabel(T{:, 1});   % 'T16' -> 16
    k_all = double(T{:, 2});          % k_b/k_bare in %
    ok = ~isnan(t_all) & isfinite(k_all);
    t_all = t_all(ok);  k_all = k_all(ok);

    if ischar(exps(k).times)
        use = true(size(t_all));
    else
        use = ismember(t_all, exps(k).times);
        missing = setdiff(exps(k).times, t_all);
        if ~isempty(missing)
            warning('%s: no row for T = %s in %s', exps(k).label, num2str(missing), perm_file);
        end
    end

    % a timeframe listed twice is usually a typo in the sheet; both rows are kept
    [u, ~, j] = unique(t_all(use));
    dup = u(accumarray(j, 1) > 1);
    if ~isempty(dup)
        warning('%s: T = %s appears more than once in %s; all rows are used.', ...
            exps(k).label, num2str(dup'), perm_file);
    end

    exps(k).perm_t = t_all(use);
    exps(k).perm   = k_all(use);
    if isempty(exps(k).perm)
        error('%s: none of the selected timeframes is in %s.', exps(k).label, perm_file);
    end
    fprintf('%-8s k_b/k_bare:', exps(k).label);
    fprintf('  T%g = %.3g%%', [exps(k).perm_t(:)'; exps(k).perm(:)']);
    fprintf('\n');
end


%% ---------------- Flow through biomass from the velocity fields ----------------

fieldRows = table();

for k = 1:numel(exps)
    folder = exps(k).folder;
    velX = listFiles(folder, flow_component);
    bio  = listFiles(folder, 'biomass');
    if strcmpi(flow_component, 'Ufx'), other = 'Ufy'; else, other = 'Ufx'; end
    velO = listFiles(folder, other);
    velXTimes = timeFromFlowName(velX);
    % FIX: match the other files by their time NUMBER, not by the text
    % 'T54', so T054, T54.mat or T54_... all match the Ufx time 54
    velOTimes = timeFromFlowName(velO);
    bioTimes  = timeFromFlowName(bio);
    fprintf('%s: %d %s, %d %s, %d biomass files\n', exps(k).label, ...
        numel(velX), flow_component, numel(velO), other, numel(bio));

    % latest flow field at or before each selected time (as in the
    % velocity/dispersivity script); a shared field counts once
    if ischar(exps(k).times)
        flowTimes = unique(velXTimes(~isnan(velXTimes)));
    else
        flowTimes = nan(1, numel(exps(k).times));
        for i = 1:numel(exps(k).times)
            earlier = velXTimes(velXTimes <= exps(k).times(i));
            if isempty(earlier)
                fprintf('  [skip] %s, %g hr: no velocity field before this time\n', ...
                    exps(k).label, exps(k).times(i));
                continue
            end
            flowTimes(i) = max(earlier);
        end
        flowTimes = unique(flowTimes(~isnan(flowTimes)));
    end

    exps(k).flow_t = [];
    exps(k).share  = [];
    exps(k).ratio  = [];
    for i = 1:numel(flowTimes)
        token = sprintf('T%g', flowTimes(i));
        % FIX: find each file by its parsed time; say which one is missing
        nX = pickByTime(velX, velXTimes, flowTimes(i));
        nO = pickByTime(velO, velOTimes, flowTimes(i));
        nB = pickByTime(bio,  bioTimes,  flowTimes(i));
        miss = {};
        if isempty(nX), miss{end+1} = flow_component; end
        if isempty(nO), miss{end+1} = other; end
        if isempty(nB), miss{end+1} = 'biomass'; end
        if ~isempty(miss)
            fprintf('  [skip] %s %s: no %s file with time %g\n', exps(k).label, token, ...
                strjoin(miss, ' / '), flowTimes(i));
            showNames(miss, flow_component, other, velX, velO, bio);
            continue
        end

        Us = load_first_var(fullfile(folder, nX));   % velocity along the rows
        Ut = load_first_var(fullfile(folder, nO));
        B  = load_first_var(fullfile(folder, nB));
        if ~isequal(size(B), size(Us)) || ~isequal(size(B), size(Ut))
            warning('[skip] %s %s: size mismatch, biomass %s vs velocity %s', ...
                exps(k).label, token, mat2str(size(B)), mat2str(size(Us)));
            continue
        end

        rows = reactorRows(B, x_cut, exps(k).clean_zone, inlet_side);
        P = flowPartition(B(rows(1):rows(2), :), Us(rows(1):rows(2), :), ...
            Ut(rows(1):rows(2), :), pore_val_min, flow_sign, discharge_mode, vel_filter);

        exps(k).flow_t(end+1) = flowTimes(i);
        exps(k).share(end+1)  = P.share;
        exps(k).ratio(end+1)  = P.ratio;
        fprintf('  %-8s %-5s rows %d-%d | <u_x> = %.3g m/s | kept %.1f%% of fluid px | Q_bio/Q_total = %.2f%% | Q_bio/Q_pore = %.4g\n', ...
            exps(k).label, token, rows(1), rows(2), P.u_mean, 100 * P.kept_frac, P.share, P.ratio);

        fieldRows = [fieldRows; table(string(exps(k).label), string(token), flowTimes(i), ...
            rows(1), rows(2), P.u_mean, P.kept_frac, P.share, P.ratio, ...
            'VariableNames', {'experiment', 'token', 'time_hr', 'row_start', 'row_end', ...
                              'u_mean_mps', 'kept_fraction', 'Q_share_bio_pct', 'Q_ratio_bio_pore'})]; %#ok<AGROW>
    end

    if isempty(exps(k).share)
        error('%s: no flow field could be processed. Check file names and times.', exps(k).label);
    end
end

ne     = numel(exps);
p_mean = arrayfun(@(e) mean(e.perm), exps);
p_std  = arrayfun(@(e) std(e.perm),  exps);   % 0 for a single value
p_n    = arrayfun(@(e) numel(e.perm), exps);

switch right_quantity
    case 'share'
        flowVals = {exps.share};
        ylab_r   = 'Q_{bio} / Q_{total} (%)';
        leg_r    = 'Q_{bio}/Q_{total}';
    case 'ratio'
        flowVals = {exps.ratio};
        ylab_r   = 'Q_{bio} / Q_{pore}';
        leg_r    = 'Q_{bio}/Q_{pore}';
    otherwise
        error('right_quantity must be ''share'' or ''ratio''.');
end
if strcmp(vel_filter, 'below_mean')
    ylab_r = [ylab_r ', u_x < \langle u_x\rangle'];
end
q_mean = cellfun(@mean, flowVals);
q_std  = cellfun(@std,  flowVals);
q_n    = cellfun(@numel, flowVals);


%% ---------------- Figure: permeability and flow-through-biomass bars ----------------

fig = new_figure(fig_w, fig_h);
ax  = axes(fig); hold(ax, 'on');
w     = 0.34;
x_p   = (1:ne) - 0.19;
x_q   = (1:ne) + 0.19;

yyaxis(ax, 'left');
for k = 1:ne
    patch(ax, x_p(k) + w/2*[-1 1 1 -1], [0 0 p_mean(k) p_mean(k)], exps(k).color, ...
        'EdgeColor', 'none', 'HandleVisibility', 'off');
    if p_n(k) > 1
        errorbar(ax, x_p(k), p_mean(k), p_std(k), 'k', 'LineStyle', 'none', ...
            'LineWidth', 0.9, 'CapSize', 6, 'HandleVisibility', 'off');
    end
    if show_points, draw_points(ax, x_p(k), exps(k).perm); end
end
ylim(ax, [0 1.15*max([p_mean + p_std, cellfun(@max, {exps.perm})])]);
ylabel(ax, '\kappa_{b} / \kappa_{h} (%)');
h_p = patch(ax, NaN, NaN, [0.5 0.5 0.5], 'EdgeColor', 'none');

yyaxis(ax, 'right');
for k = 1:ne
    patch(ax, x_q(k) + w/2*[-1 1 1 -1], [0 0 q_mean(k) q_mean(k)], 'w', ...
        'EdgeColor', exps(k).color, 'LineWidth', 1.6, 'HandleVisibility', 'off');
    if q_n(k) > 1
        errorbar(ax, x_q(k), q_mean(k), q_std(k), 'k', 'LineStyle', 'none', ...
            'LineWidth', 0.9, 'CapSize', 6, 'HandleVisibility', 'off');
    end
    if show_points, draw_points(ax, x_q(k), flowVals{k}); end
end
ylim(ax, [0 1.15*max([q_mean + q_std, cellfun(@max, flowVals)])]);
ylabel(ax, ylab_r);
h_q = patch(ax, NaN, NaN, 'w', 'EdgeColor', [0.5 0.5 0.5], 'LineWidth', 1.6);

set(ax, 'XTick', 1:ne, 'XTickLabel', {exps.label}, 'TickLabelInterpreter', 'none');
xlim(ax, [0.4 ne + 0.6]);

h_leg = [h_p h_q];
txt   = {'\kappa_{b}/\kappa_{h}, mean \pm std (left axis)', ...
         sprintf('%s, mean \\pm std (right axis)', leg_r)};
if show_points
    h_leg(end+1) = plot(ax, NaN, NaN, 'o', 'MarkerSize', 5, 'MarkerFaceColor', 'w', ...
        'MarkerEdgeColor', [0.15 0.15 0.15], 'LineWidth', 0.75);
    txt{end+1} = 'single timepoint';
end
legend(ax, h_leg, txt, 'Location', 'northwest', 'Box', 'off');
style_axes(ax, font, fs, axlw);

out_file = fullfile(folder_plots, 'permeability_flow_biomass');
save_figure(fig, out_file, dpi, save_vector_pdf);


%% ---------------- Save the data ----------------

stats = table(string({exps.label})', ...
    p_n', p_mean', p_std', ...
    q_n', cellfun(@mean, {exps.share})', cellfun(@std, {exps.share})', ...
    cellfun(@mean, {exps.ratio})', cellfun(@std, {exps.ratio})', ...
    string(arrayfun(@(e) strjoin(string(e.flow_t), ' '), exps, 'UniformOutput', false))', ...
    'VariableNames', {'experiment', 'n_perm', 'perm_ratio_mean_pct', 'perm_ratio_std_pct', ...
                      'n_fields', 'Q_share_bio_mean_pct', 'Q_share_bio_std_pct', ...
                      'Q_ratio_bio_pore_mean', 'Q_ratio_bio_pore_std', 'flow_fields_hr'});
disp(fieldRows);
disp(stats);

results = rmfield(exps, 'color');
settings = struct('perm_file', perm_file, 'times_hr', {{exps.times}}, ...
    'folders', {{exps.folder}}, 'right_quantity', right_quantity, ...
    'vel_filter', vel_filter, 'x_cut', x_cut, 'clean_zone', [exps.clean_zone], ...
    'inlet_side', inlet_side, 'flow_component', flow_component, ...
    'discharge_mode', discharge_mode, 'date', string(datetime('now')));

save([out_file '.mat'], 'results', 'stats', 'fieldRows', 'settings');
writetable(stats,     [out_file '_stats.csv']);
writetable(fieldRows, [out_file '_fields.csv']);
fprintf('  Saved: %s (.mat, _stats.csv, _fields.csv)\n', out_file);
fprintf('\nDone. Plot saved in:\n  %s\n', folder_plots);


%% ---------------- Local functions: flow partition ----------------

function rows = reactorRows(B, x_cut, clean_frac, inlet_side)
    % reactor rows (x_cut) minus the clean zone, measured on the reactor rows
    Nx = size(B, 1);
    if ischar(x_cut) && strcmpi(x_cut, 'auto')
        has_grain = any(isnan(B), 2);
        r = [find(has_grain, 1, 'first'), find(has_grain, 1, 'last')];
        if isempty(r), r = [1 Nx]; end
    else
        r = [max(1, x_cut(1)), min(Nx, x_cut(2))];
    end
    n_clean = round(clean_frac * (r(2) - r(1) + 1));
    rows = r;
    if strcmpi(inlet_side, 'start'), rows(1) = r(1) + n_clean;
    else,                            rows(2) = r(2) - n_clean; end
    if rows(1) > rows(2)
        error('Reactor rows and clean zone leave no rows.');
    end
end

function P = flowPartition(B, Us, Ut, pore_val_min, flow_sign, discharge_mode, vel_filter)
    % Discharge through biomass and open pores from the streamwise velocity
    grain = isnan(B);
    pore  = ~grain & B >= pore_val_min;
    bio   = ~grain & ~pore & B >= 0;
    fluid = ~grain;

    % downstream sign from the net flow
    if ischar(flow_sign) && strcmpi(flow_sign, 'auto')
        s = sign(sum(Us(fluid), 'omitnan'));
        if s == 0, s = 1; end
    else
        s = flow_sign;
    end
    u = s * Us;
    if sum(abs(Ut(fluid)), 'omitnan') > sum(abs(Us(fluid)), 'omitnan')
        warning('Transverse velocity exceeds streamwise velocity. Check flow_component.');
    end

    if strcmpi(discharge_mode, 'net'), q = u; else, q = max(u, 0); end
    q(isnan(q)) = 0;   % NaN velocity inside fluid adds nothing to a sum

    % velocity range: pixels slower than the mean streamwise velocity
    P.u_mean = mean(u(fluid), 'omitnan');
    switch vel_filter
        case 'below_mean', keep = fluid & isfinite(u) & u < P.u_mean;
        case 'all',        keep = fluid;
        otherwise, error('vel_filter must be ''below_mean'' or ''all''.');
    end
    P.kept_frac = nnz(keep) / nnz(fluid);

    % summing over all rows = summing the row discharges (length average)
    Qb = sum(q(bio  & keep));
    Qp = sum(q(pore & keep));
    P.share = NaN;  P.ratio = NaN;
    if (Qb + Qp) > 0, P.share = 100 * Qb / (Qb + Qp); end
    if Qp > 0,        P.ratio = Qb / Qp; end
end


%% ---------------- Local functions: files ----------------

function t = timeFromLabel(c)
    % 'T16', "T16", 16 or '16' -> 16
    if isnumeric(c), t = double(c); return; end
    c = string(c);
    t = nan(numel(c), 1);
    for i = 1:numel(c)
        tok = regexp(c(i), '(\d+(\.\d+)?)', 'tokens', 'once');
        if ~isempty(tok), t(i) = str2double(tok{1}); end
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

function name = pickByTime(names, times, t)
    % FIX: first file whose parsed T-number equals t ('' if none)
    i = find(times == t, 1);
    if isempty(i), name = ''; else, name = names{i}; end
end

function showNames(miss, flowComp, other, velX, velO, bio)
    % FIX: print a few file names of each missing kind, to see why they
    % did not match (no file, other prefix, or no T<number> in the name)
    lists = struct('a', {velX}, 'b', {velO}, 'c', {bio});
    kinds = {flowComp, other, 'biomass'};
    vals  = {lists.a, lists.b, lists.c};
    for j = 1:3
        if ~ismember(kinds{j}, miss), continue; end
        v = vals{j};
        if isempty(v)
            fprintf('           no %s*.mat file in the folder\n', kinds{j});
        else
            fprintf('           %s files: %s\n', kinds{j}, strjoin(v(1:min(4, end)), ', '));
        end
    end
end

function out = load_first_var(filepath)
    S = load(filepath);
    f = fieldnames(S);
    out = S.(f{1});
end


%% ---------------- Local functions: plotting ----------------

function draw_points(ax, xc, v)
    % open dots spread evenly across the middle of a bar
    v = v(:)';
    if numel(v) > 1, xj = xc + linspace(-0.08, 0.08, numel(v)); else, xj = xc; end
    plot(ax, xj, v, 'o', 'MarkerSize', 5, 'MarkerFaceColor', 'w', ...
        'MarkerEdgeColor', [0.15 0.15 0.15], 'LineWidth', 0.75, 'HandleVisibility', 'off');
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