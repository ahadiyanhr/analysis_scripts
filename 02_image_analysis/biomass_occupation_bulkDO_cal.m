%% -------- Setup --------
% This script sits one folder below analysis_scripts
% (analysis_scripts\02_image_analysis\). mainPath points to analysis_scripts
% itself, so every relative path below works whichever folder MATLAB is in.
thisScriptDir = fileparts(mfilename('fullpath'));
if isempty(thisScriptDir) || contains(thisScriptDir, 'LiveEditorEvaluationHelper')
    thisScriptDir = pwd;   % Run Section: assumes MATLAB is in this script's folder
end
mainPath = fileparts(thisScriptDir);   % ...\<experiment>\analysis_scripts
cd(mainPath);                          % FIX: removed a duplicated cd(mainPath)
cd('../');
projectPath = pwd;

cd(projectPath);
cd('processed_images\thresholded_images\');
threshRootPath = pwd;
mainResultsFolder = dir(fullfile(threshRootPath, '*_main_results'));
mainThreshPath = fullfile(threshRootPath, mainResultsFolder(1).name);

cd(projectPath);
cd('processed_data\do_mapped\');
doMappedPath = pwd;

cd(projectPath);
cd('processed_data\biomass_occupation_bulkDO\');
biomassDataPath = pwd;

cd(projectPath);
cd('logs\');
logsPath = pwd;

%% -------- CONFIG --------
nPatches = 10;   % number of column strips for spatial std estimation

% FIX: reactor section now comes from logs\reactor_crop.xlsx, in pixels of
% the reference grain mask (mask_long_hip.tif, 6710 x 4332 px). It replaces
% the old crop (centred, 1.5 x image height wide), which gave about the
% same columns (106 to 6604) but could not be changed.
% These defaults are used only when logs\reactor_crop.xlsx is missing.
DEFAULT_X_LEFT_PX    = 105;
DEFAULT_X_RIGHT_PX   = 6605;
DEFAULT_REF_WIDTH_PX = 6710;

crop = read_reactor_crop(fullfile(logsPath, 'reactor_crop.xlsx'), ...
    DEFAULT_X_LEFT_PX, DEFAULT_X_RIGHT_PX, DEFAULT_REF_WIDTH_PX);

%% -------- LOAD MASK FILE --------
alignmentFile = fullfile(logsPath, 'manual_alignment.mat');
load(alignmentFile, 'GM_Final');
disp('Loaded final Grain Mask from logs folder.');

% FIX: helper functions moved to the end of the file (MATLAB before R2024a
% accepts local functions in a script only at the end)

%% -------- File sorting --------
matFiles = dir(fullfile(mainThreshPath, 'thresholded_*.mat'));
nFiles   = length(matFiles);
if nFiles == 0
    warning('No .mat files in: %s', mainThreshPath);
    return;
end
matFiles = matFiles(~[matFiles.isdir]);
matNums  = arrayfun(@(f) sscanf(f.name, 'thresholded_%d.mat'), matFiles);
[~, idx] = sort(matNums);
matFiles = matFiles(idx);

% --- DO data: check availability, don't assume it exists ---
mapped_files = dir(fullfile(doMappedPath, '*.mat'));
mapped_files = mapped_files(~[mapped_files.isdir]);

hasDO = ~isempty(mapped_files) && length(mapped_files) >= nFiles + 1;
if isempty(mapped_files)
    warning('No DO files found in: %s. Proceeding without DO data.', doMappedPath);
elseif length(mapped_files) < nFiles + 1
    warning(['Found %d DO file(s) but expected at least %d (nFiles+1 for t0 baseline). ' ...
             'Proceeding without DO data.'], length(mapped_files), nFiles + 1);
end

if hasDO
    mapNums  = arrayfun(@(f) sscanf(f.name, 'do_mapped_t%d.mat'), mapped_files);
    [~, idx] = sort(mapNums);
    mapped_files = mapped_files(idx);
end

%% -------- t=0 initialization --------
data = struct();
data.biomass_occupation     = 0;
data.biomass_occupation_std = 0;
data.image_names            = {};

% FIX: record the reactor section used, so every result file says which
% part of the reactor it describes
data.reactor_crop = crop;

if hasDO
    mappedFile_t0 = load(fullfile(doMappedPath, mapped_files(1).name));
    do_map_t0     = mappedFile_t0.mapped;
    [cs0, ce0]    = reactor_cols(size(do_map_t0, 2), crop);   % FIX: crop from reactor_crop.xlsx
    do_reactor_t0 = do_map_t0(:, cs0:ce0);

    data.bulk_do     = mean(do_reactor_t0(:));
    data.bulk_do_std = std(do_reactor_t0(:));
else
    data.bulk_do     = NaN;
    data.bulk_do_std = NaN;
end

fprintf('\n--- Processing %d frames ---\n', nFiles);

%% -------- Main loop --------
for k = 1:nFiles
    % Load thresholded biomass image
    matData = load(fullfile(mainThreshPath, matFiles(k).name));
    fields  = fieldnames(matData);
    mat     = matData.(fields{1});

    % --- Crop to reactor section ---
    [col_start, col_end] = reactor_cols(size(mat, 2), crop);   % FIX: crop from reactor_crop.xlsx
    if k == 1
        fprintf('Biomass images: %d px wide -> columns %d to %d (%.1f%% of the width)\n', ...
            size(mat, 2), col_start, col_end, 100*(col_end - col_start + 1)/size(mat, 2));
    end

    mat_reactor = mat(:,      col_start:col_end);
    gm_reactor  = GM_Final(:, col_start:col_end);

    % --- Patch-based biomass occupation (reactor only) ---
    [bm_mean, bm_std] = patch_biomass(mat_reactor, gm_reactor, nPatches);

    data.biomass_occupation(end+1)     = bm_mean;
    data.biomass_occupation_std(end+1) = bm_std;
    data.image_names{end+1}            = matFiles(k).name;

    % --- Bulk DO (reactor only), only if DO data is available ---
    if hasDO
        mappedFile = load(fullfile(doMappedPath, mapped_files(k+1).name));
        do_map     = mappedFile.mapped;

        [cs_do, ce_do] = reactor_cols(size(do_map, 2), crop);   % FIX: crop from reactor_crop.xlsx
        if k == 1
            fprintf('DO maps: %d px wide -> columns %d to %d\n', size(do_map, 2), cs_do, ce_do);
        end
        do_reactor     = do_map(:, cs_do:ce_do);

        data.bulk_do(end+1)     = mean(do_reactor(:));
        data.bulk_do_std(end+1) = std(do_reactor(:));

        fprintf('Processed %s | biomass: %.2f%% ± %.2f%%  |  bulk DO: %.4f ± %.4f\n', ...
            matFiles(k).name, bm_mean, bm_std, mean(do_reactor(:)), std(do_reactor(:)));
    else
        data.bulk_do(end+1)     = NaN;
        data.bulk_do_std(end+1) = NaN;

        fprintf('Processed %s | biomass: %.2f%% ± %.2f%%  |  bulk DO: n/a (no DO data)\n', ...
            matFiles(k).name, bm_mean, bm_std);
    end
end

%% -------- Save --------
save_path = fullfile(biomassDataPath, [mainResultsFolder(1).name, '.mat']);
save(save_path, 'data');
fprintf(['\nSaved to %s\n  Fields: biomass_occupation, biomass_occupation_std, ' ...
         'bulk_do, bulk_do_std, reactor_crop\n'], save_path);
if ~hasDO
    fprintf('Note: bulk_do / bulk_do_std are all NaN — no DO data was available for this run.\n');
end


%% ======== Local functions ========

function crop = read_reactor_crop(xlsxFile, defLeft, defRight, defRefW)
% FIX: new. Reads x_left_px, x_right_px and reference_width_px from the
% first sheet of logs\reactor_crop.xlsx; falls back to the defaults.
    crop = struct('x_left_px', defLeft, 'x_right_px', defRight, ...
                  'reference_width_px', defRefW, 'source', 'default');
    if isfile(xlsxFile)
        T = readtable(xlsxFile, 'Sheet', 1);
        need = {'x_left_px', 'x_right_px', 'reference_width_px'};
        if ~all(ismember(need, T.Properties.VariableNames)) || height(T) < 1
            error(['%s needs the columns x_left_px, x_right_px and reference_width_px ' ...
                   'with values in row 2 (see templates\\reactor_crop.xlsx).'], xlsxFile);
        end
        crop.x_left_px          = T.x_left_px(1);
        crop.x_right_px         = T.x_right_px(1);
        crop.reference_width_px = T.reference_width_px(1);
        crop.source             = xlsxFile;
    else
        warning(['No reactor_crop.xlsx in the logs folder; using the default crop ' ...
                 '%d to %d of %d px. Copy templates\\reactor_crop.xlsx into logs\\ to change it.'], ...
                 defLeft, defRight, defRefW);
    end

    if any(isnan([crop.x_left_px, crop.x_right_px, crop.reference_width_px])) || ...
       crop.x_left_px < 1 || crop.x_right_px > crop.reference_width_px || ...
       crop.x_right_px <= crop.x_left_px
        error(['Reactor crop must satisfy 1 <= x_left_px < x_right_px <= reference_width_px; ' ...
               'got %g, %g, %g.'], crop.x_left_px, crop.x_right_px, crop.reference_width_px);
    end
    fprintf('Reactor crop: x = %g to %g of %g px (%.1f%% of the reference width), from %s\n', ...
        crop.x_left_px, crop.x_right_px, crop.reference_width_px, ...
        100*(crop.x_right_px - crop.x_left_px + 1)/crop.reference_width_px, crop.source);
end

function [col_start, col_end] = reactor_cols(img_width, crop)
% FIX: columns of the reactor section in an image img_width px wide. The
% crop is given in reference-mask pixels and scaled by img_width /
% reference_width_px, so it matches the thresholded images (mask resized
% to the brightfield width) and the blockwise DO maps alike.
    scale     = img_width / crop.reference_width_px;
    col_start = max(1,         round(crop.x_left_px  * scale));
    col_end   = min(img_width, round(crop.x_right_px * scale));
    if col_end <= col_start
        error('Reactor crop leaves no columns in an image %d px wide.', img_width);
    end
end

function [bm_mean, bm_std] = patch_biomass(mat_reactor, gm_reactor, nPatches)
% Patch-based biomass occupation (unchanged)
    cols = round(linspace(1, size(mat_reactor, 2)+1, nPatches+1));
    patch_occ = zeros(1, nPatches);
    for i = 1:nPatches
        patch    = mat_reactor(:, cols(i):cols(i+1)-1);
        gm_patch = gm_reactor(:,  cols(i):cols(i+1)-1);
        pore_px  = sum(gm_patch(:) == 0);
        if pore_px == 0
            patch_occ(i) = NaN;
        else
            biomass_px   = sum(patch(:) < 1 & ~isnan(patch(:)));
            patch_occ(i) = biomass_px / pore_px * 100;
        end
    end
    patch_occ = patch_occ(~isnan(patch_occ));
    bm_mean   = mean(patch_occ);
    bm_std    = std(patch_occ);
end
