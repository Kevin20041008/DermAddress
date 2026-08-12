function cfg = sdt_config()
%SDT_CONFIG Central configuration for Skin Digital Twin experiments.
%
% Current test subject:
%   F_Age18_Casey Bridge
%
% Raw data are read only.
% All generated caches / reports / figures are written to workRoot.

%% =========================================================
% 1. USER SETTINGS
% ==========================================================

% Raw dataset root
cfg.dataRoot = 'D:/data';

% Subject folder
cfg.caseName = 'F_Age18_Casey Bridge';

% Scan folder
cfg.scanFolderName = 'f-age18-casey-bridge-01-Neutral';

% OBJ subfolder
cfg.objFolderName = 'OBJ';

% Scan basename
cfg.scanBase = '01-Neutral';

% Experiment output root
cfg.workRoot = 'D:/skin_dt_work';

% Source coordinate unit:
%   'auto'
%   'm'
%   'cm'
%   'mm'
cfg.sourceUnit = 'auto';

%% =========================================================
% 2. OBJ / TEXTURE SETTINGS
% ==========================================================

cfg.flipTextureV = true;

cfg.useBilinearTextureSampling = true;

cfg.faceBlockSize = 250000;

cfg.progressLineInterval = 500000;

%% =========================================================
% 3. CACHE SETTINGS
% ==========================================================

cfg.forceReparseOBJ = false;

cfg.forceRebuildFeatureCache = false;

%% =========================================================
% 4. PREVIEW SETTINGS
% ==========================================================

cfg.previewMaxFaces = 120000;

cfg.randomSeed = 20260810;

%% =========================================================
% 5. RAW DATA PATHS
% ==========================================================

% D:/data/F_Age18_Casey Bridge
cfg.caseFolder = fullfile( ...
    cfg.dataRoot, ...
    cfg.caseName);

% D:/data/F_Age18_Casey Bridge/
% f-age18-casey-bridge-01-Neutral
cfg.scanFolder = fullfile( ...
    cfg.caseFolder, ...
    cfg.scanFolderName);

% .../f-age18-casey-bridge-01-Neutral/OBJ
cfg.objFolder = fullfile( ...
    cfg.scanFolder, ...
    cfg.objFolderName);

% .../OBJ/01-Neutral.obj
cfg.objFile = fullfile( ...
    cfg.objFolder, ...
    [cfg.scanBase '.obj']);

% .../OBJ/01-Neutral.png
cfg.textureFile = fullfile( ...
    cfg.objFolder, ...
    [cfg.scanBase '.png']);

% .../OBJ/01-Neutral.obj.rcInfo
cfg.rcInfoFile = fullfile( ...
    cfg.objFolder, ...
    [cfg.scanBase '.obj.rcInfo']);

%% =========================================================
% 6. OUTPUT PATHS
% ==========================================================

% Output structure:
%
% D:/skin_dt_work/
%   F_Age18_Casey Bridge/
%     01-Neutral/
%       cache/
%       reports/
%       figures/

cfg.scanWorkFolder = fullfile( ...
    cfg.workRoot, ...
    cfg.caseName, ...
    cfg.scanBase);

cfg.cacheFolder = fullfile( ...
    cfg.scanWorkFolder, ...
    'cache');

cfg.reportFolder = fullfile( ...
    cfg.scanWorkFolder, ...
    'reports');

cfg.figureFolder = fullfile( ...
    cfg.scanWorkFolder, ...
    'figures');

%% =========================================================
% 7. CACHE FILES
% ==========================================================

cfg.geometryCacheFile = fullfile( ...
    cfg.cacheFolder, ...
    'geometry_cache.mat');

cfg.textureCacheFile = fullfile( ...
    cfg.cacheFolder, ...
    'texture_cache.mat');

cfg.featureCacheFile = fullfile( ...
    cfg.cacheFolder, ...
    'surface_feature_cache.mat');

%% =========================================================
% 8. REPORT FILES
% ==========================================================

cfg.buildReportFile = fullfile( ...
    cfg.reportFolder, ...
    'reference_cache_build_report.txt');

cfg.verifyReportFile = fullfile( ...
    cfg.reportFolder, ...
    'reference_cache_verify_report.txt');

cfg.previewFigureFile = fullfile( ...
    cfg.figureFolder, ...
    'reference_surface_preview.png');

end