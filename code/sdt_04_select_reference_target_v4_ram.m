function target = sdt_04_select_reference_target_v4_ram()
%SDT_04_SELECT_REFERENCE_TARGET
% Interactive selection of one reference skin-surface target for Stage 1.
% V4 loads CenterXYZ/Area/RGB into RAM to avoid MATLAB matfile indexing issues.
%
% Purpose
% -------
% 1) Display a sampled, textured 3-D surface.
% 2) Let the user click one stable surface element as the target centre.
% 3) Build a local tangent-plane neighbourhood around that centre.
% 4) Construct a fixed baseline target patch with a prescribed true
%    3-D surface area.
% 5) Save stable face IDs and all local data needed by later Stage 1 scripts.
%
% This script DOES NOT yet create the 1.50x follow-up or run
% Blind/Prior/Temporal recovery. It only fixes the reference target.
%
% Recommended click location
% --------------------------
% Choose a relatively smooth, exposed skin region such as cheek, forehead,
% or neck. Avoid hair, eyes, lips, nostrils, clothing, and mesh boundaries.
%
% Output
% ------
%   <scanWorkFolder>/stage1/reference_target/reference_target.mat
%   <scanWorkFolder>/stage1/reference_target/reference_target_faces.csv
%   <scanWorkFolder>/stage1/reference_target/reference_target_report.txt
%   <scanWorkFolder>/stage1/reference_target/reference_target_local_preview.png

clc;
close all;

fprintf('\n============================================================\n');
fprintf('SDT Stage 1A target selector V4 - RAM feature-cache mode\n');
fprintf('============================================================\n');

cfg = sdt_config();
rng(cfg.randomSeed);

%% ============================================================
% USER-LEVEL TARGET SETTINGS
% =============================================================

% Baseline target true 3-D surface area.
targetAreaCm2 = 0.20;

% Radius of the local neighbourhood used for later Stage 1 experiments.
localRadiusCm = 1.20;

% Reject points too far away from the tangent plane. This helps prevent
% nearby but unrelated surface layers from entering the local patch.
normalThicknessCm = 0.30;

% Maximum number of points shown in the interactive global preview.
previewMaxFaces = min(cfg.previewMaxFaces, 120000);

% Streaming block size for the 9M-face feature cache.
blockSize = cfg.faceBlockSize;

%% ============================================================
% PATHS
% =============================================================

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');
targetFolder = fullfile(stage1Folder, 'reference_target');

if ~isfolder(stage1Folder)
    mkdir(stage1Folder);
end
if ~isfolder(targetFolder)
    mkdir(targetFolder);
end

targetMatFile = fullfile(targetFolder, 'reference_target.mat');
targetCsvFile = fullfile(targetFolder, 'reference_target_faces.csv');
targetReportFile = fullfile(targetFolder, 'reference_target_report.txt');
targetPreviewFile = fullfile(targetFolder, 'reference_target_local_preview.png');

%% ============================================================
% INPUT CHECKS
% =============================================================

assert(isfile(cfg.geometryCacheFile), ...
    'Missing geometry cache: %s', cfg.geometryCacheFile);

assert(isfile(cfg.featureCacheFile), ...
    'Missing feature cache: %s', cfg.featureCacheFile);

featureInfo = whos('-file', cfg.featureCacheFile);
featureNames = {featureInfo.name};

requiredFeatureVars = {'CenterXYZ','Area','RGB','featureMeta'};
assert(all(ismember(requiredFeatureVars, featureNames)), ...
    'Feature cache is incomplete.');

centerInfo = featureInfo(strcmp(featureNames, 'CenterXYZ'));
nFaces = centerInfo.size(1);

fprintf('Loading CenterXYZ, Area and RGB into RAM...\n');
featureData = load(cfg.featureCacheFile, 'CenterXYZ', 'Area', 'RGB');
geometryMat = matfile(cfg.geometryCacheFile);

% Defensive shape checks.
assert(size(featureData.CenterXYZ,1) == nFaces && size(featureData.CenterXYZ,2) == 3, ...
    'CenterXYZ has unexpected dimensions.');
assert(numel(featureData.Area) == nFaces, ...
    'Area has unexpected dimensions.');
assert(size(featureData.RGB,1) == nFaces && size(featureData.RGB,2) == 3, ...
    'RGB has unexpected dimensions.');

% Normalize Area to an N-by-1 in-memory vector.
featureData.Area = featureData.Area(:);

fprintf('Feature arrays loaded into RAM successfully.\n');
fprintf('  CenterXYZ: %d x %d (%s)\n', ...
    size(featureData.CenterXYZ,1), size(featureData.CenterXYZ,2), class(featureData.CenterXYZ));
fprintf('  Area     : %d x %d (%s)\n', ...
    size(featureData.Area,1), size(featureData.Area,2), class(featureData.Area));
fprintf('  RGB      : %d x %d (%s)\n\n', ...
    size(featureData.RGB,1), size(featureData.RGB,2), class(featureData.RGB));

fprintf('\n============================================================\n');
fprintf('STAGE 1A: SELECT REFERENCE TARGET\n');
fprintf('Case : %s\n', cfg.caseName);
fprintf('Scan : %s\n', cfg.scanBase);
fprintf('Faces: %d\n', nFaces);
fprintf('Target area: %.4f cm^2\n', targetAreaCm2);
fprintf('============================================================\n\n');

%% ============================================================
% 1. GLOBAL SAMPLED PREVIEW
% =============================================================

sampleTarget = min(previewMaxFaces, nFaces);
sampleStride = max(1, ceil(double(nFaces) / double(sampleTarget)));
sampleIDs = 1:sampleStride:nFaces;

fprintf('Loading %d sampled surface elements for interactive selection...\n', ...
    numel(sampleIDs));

sampleCenters = featureData.CenterXYZ(sampleIDs, :);
sampleRGB = featureData.RGB(sampleIDs, :);

fig = figure( ...
    'Name', 'Select Stage 1 reference target', ...
    'Color', 'w', ...
    'NumberTitle', 'off');

ax = axes(fig);

hScatter = scatter3( ...
    ax, ...
    double(sampleCenters(:,1)), ...
    double(sampleCenters(:,2)), ...
    double(sampleCenters(:,3)), ...
    8, ...
    double(sampleRGB) ./ 255, ...
    'filled');

axis(ax, 'equal');
grid(ax, 'on');
xlabel(ax, 'X (cm)');
ylabel(ax, 'Y (cm)');
zlabel(ax, 'Z (cm)');

title(ax, { ...
    sprintf('%s / %s', cfg.caseName, cfg.scanBase), ...
    'Rotate first, then click ONE smooth exposed skin location with Data Cursor'});

view(ax, 3);
rotate3d(fig, 'on');

fprintf('\nINTERACTIVE STEP\n');
fprintf('1. The figure is currently in ROTATE mode.\n');
fprintf('2. Rotate the model to a useful view.\n');
fprintf('3. Return to the Command Window and press ENTER.\n\n');

input('After finishing rotation, press ENTER here: ', 's');

% Switch from rotate mode to data-cursor mode.
rotate3d(fig, 'off');
dcm = datacursormode(fig);
dcm.Enable = 'on';

fprintf('\n4. The figure is now in DATA CURSOR mode.\n');
fprintf('5. Click ONE point on smooth exposed skin.\n');
fprintf('6. Return to the Command Window and press ENTER.\n\n');

input('After selecting ONE point in the figure, press ENTER here: ', 's');

cursorInfo = getCursorInfo(dcm);

if isempty(cursorInfo)
    close(fig);
    error(['No point was selected. Run the script again and use the ' ...
        'Data Cursor tool to click one sampled surface point.']);
end

% If multiple points were accidentally selected, keep the most recent one.
cursorInfo = cursorInfo(1);

if isfield(cursorInfo, 'DataIndex') && ~isempty(cursorInfo.DataIndex)
    sampledIndex = cursorInfo.DataIndex;
else
    clickedPosition = cursorInfo.Position;
    delta = double(sampleCenters) - double(clickedPosition(:).');
    [~, sampledIndex] = min(sum(delta .* delta, 2));
end

seedFaceID = double(sampleIDs(sampledIndex));
seedCenter = double(featureData.CenterXYZ(seedFaceID, :));
seedRGB = double(featureData.RGB(seedFaceID, :));

fprintf('\nSelected seed face ID: %d\n', seedFaceID);
fprintf('Seed center (cm): %.6f %.6f %.6f\n', seedCenter);
fprintf('Seed RGB: %.0f %.0f %.0f\n', seedRGB);

close(fig);

%% ============================================================
% 2. SEED FACE NORMAL AND LOCAL BASIS
% =============================================================

seedFace = geometryMat.F(seedFaceID, :);

v1 = double(geometryMat.V(double(seedFace(1)), :));
v2 = double(geometryMat.V(double(seedFace(2)), :));
v3 = double(geometryMat.V(double(seedFace(3)), :));

normalVector = cross(v2 - v1, v3 - v1);
normalNorm = norm(normalVector);

if normalNorm < 1e-12
    error('Selected seed triangle is degenerate. Please choose another point.');
end

normalVector = normalVector ./ normalNorm;

% Construct a stable orthonormal tangent basis.
[~, leastAlignedAxis] = min(abs(normalVector));

referenceAxis = zeros(1,3);
referenceAxis(leastAlignedAxis) = 1;

basisU = cross(normalVector, referenceAxis);
basisU = basisU ./ norm(basisU);

basisV = cross(normalVector, basisU);
basisV = basisV ./ norm(basisV);

%% ============================================================
% 3. STREAM LOCAL NEIGHBOURHOOD FROM THE 9M-FACE CACHE
% =============================================================

fprintf('\nBuilding local neighbourhood around the selected seed...\n');

idParts = cell(0,1);
centerParts = cell(0,1);
areaParts = cell(0,1);
rgbParts = cell(0,1);
uParts = cell(0,1);
vParts = cell(0,1);
normalDistanceParts = cell(0,1);

partCount = 0;
numberBlocks = ceil(nFaces / blockSize);

timerValue = tic;

for blockIndex = 1:numberBlocks

    firstFace = (blockIndex - 1) * blockSize + 1;
    lastFace = min(blockIndex * blockSize, nFaces);

    rows = firstFace:lastFace;

    % V4 RAM MODE:
    % All feature arrays are ordinary in-memory MATLAB arrays here.
    % Therefore logical or arbitrary indexing is safe and MATFILE indexing
    % restrictions cannot occur in this stage.
    centersBlock = double(featureData.CenterXYZ(rows, :));
    areaBlock = double(featureData.Area(rows, :));
    rgbBlock = double(featureData.RGB(rows, :));

    displacement = centersBlock - seedCenter;

    normalDistance = displacement * normalVector.';
    localU = displacement * basisU.';
    localV = displacement * basisV.';

    tangentRadius = sqrt(localU.^2 + localV.^2);

    keep = tangentRadius <= localRadiusCm & ...
        abs(normalDistance) <= normalThicknessCm;

    if any(keep)

        selectedRows = rows(keep);

        partCount = partCount + 1;

        idParts{partCount,1} = selectedRows(:);
        centerParts{partCount,1} = centersBlock(keep, :);
        areaParts{partCount,1} = areaBlock(keep, :);
        rgbParts{partCount,1} = rgbBlock(keep, :);
        uParts{partCount,1} = localU(keep);
        vParts{partCount,1} = localV(keep);
        normalDistanceParts{partCount,1} = normalDistance(keep);
    end

    elapsed = toc(timerValue);
    fraction = lastFace / nFaces;
    remaining = elapsed / max(fraction, eps) - elapsed;

    fprintf('\rLocal scan %6.2f%% | %d/%d | remaining %.1f s', ...
        100 * fraction, lastFace, nFaces, remaining);
end

fprintf('\n');

if partCount == 0
    error('No local surface elements were found around the selected seed.');
end

localFaceIDs = vertcat(idParts{:});
localCenters = vertcat(centerParts{:});
localArea = vertcat(areaParts{:});
localRGB = vertcat(rgbParts{:});
localU = vertcat(uParts{:});
localV = vertcat(vParts{:});
localNormalDistance = vertcat(normalDistanceParts{:});

localRadius = sqrt(localU.^2 + localV.^2);

fprintf('Local candidate faces: %d\n', numel(localFaceIDs));
fprintf('Local integrated area: %.6f cm^2\n', sum(localArea));

if sum(localArea) < targetAreaCm2
    error(['The local neighbourhood contains only %.4f cm^2, smaller than ' ...
        'the requested target area %.4f cm^2. Increase localRadiusCm or ' ...
        'choose another surface point.'], sum(localArea), targetAreaCm2);
end

%% ============================================================
% 4. CREATE FIXED BASELINE TARGET BY TRUE 3-D AREA
% =============================================================

% The baseline target is the set of locally valid faces closest to the
% selected centre in tangent-plane radius. The stopping criterion is true
% integrated 3-D triangle area, not face count.
[sortedRadius, order] = sort(localRadius, 'ascend');
sortedArea = localArea(order);

cumulativeArea = cumsum(sortedArea);

[~, stopIndex] = min(abs(cumulativeArea - targetAreaCm2));

targetLocalRows = order(1:stopIndex);

targetFaceIDs = localFaceIDs(targetLocalRows);
targetCenters = localCenters(targetLocalRows, :);
targetAreaValues = localArea(targetLocalRows);
targetRGB = localRGB(targetLocalRows, :);
targetU = localU(targetLocalRows);
targetV = localV(targetLocalRows);

achievedTargetAreaCm2 = sum(targetAreaValues);
targetEquivalentRadiusCm = max(sortedRadius(1:stopIndex));

relativeAreaDiscretizationError = ...
    abs(achievedTargetAreaCm2 - targetAreaCm2) / targetAreaCm2;

fprintf('\nBaseline target created.\n');
fprintf('Target faces: %d\n', numel(targetFaceIDs));
fprintf('Requested area: %.6f cm^2\n', targetAreaCm2);
fprintf('Achieved area : %.6f cm^2\n', achievedTargetAreaCm2);
fprintf('Discrete area error: %.4f %%\n', ...
    100 * relativeAreaDiscretizationError);
fprintf('Equivalent local radius: %.6f cm\n', targetEquivalentRadiusCm);

%% ============================================================
% 5. SAVE TARGET OBJECT
% =============================================================

target = struct();

target.caseName = cfg.caseName;
target.scanBase = cfg.scanBase;

target.seedFaceID = seedFaceID;
target.seedCenterCm = seedCenter;
target.seedRGB = seedRGB;

target.normalVector = normalVector;
target.basisU = basisU;
target.basisV = basisV;

target.targetAreaRequestedCm2 = targetAreaCm2;
target.targetAreaAchievedCm2 = achievedTargetAreaCm2;
target.targetAreaDiscretizationError = relativeAreaDiscretizationError;
target.targetEquivalentRadiusCm = targetEquivalentRadiusCm;

target.localRadiusCm = localRadiusCm;
target.normalThicknessCm = normalThicknessCm;

target.localFaceIDs = localFaceIDs;
target.localCentersCm = localCenters;
target.localAreaCm2 = localArea;
target.localRGB = localRGB;
target.localUcm = localU;
target.localVcm = localV;
target.localNormalDistanceCm = localNormalDistance;

target.targetFaceIDs = targetFaceIDs;
target.targetCentersCm = targetCenters;
target.targetAreaValuesCm2 = targetAreaValues;
target.targetRGB = targetRGB;
target.targetUcm = targetU;
target.targetVcm = targetV;

target.createdTime = char(datetime('now', ...
    'Format', 'yyyy-MM-dd HH:mm:ss'));

save(targetMatFile, 'target', '-v7.3');

%% ============================================================
% 6. CSV OF STABLE TARGET IDS
% =============================================================

targetTable = table( ...
    uint32(targetFaceIDs), ...
    targetCenters(:,1), ...
    targetCenters(:,2), ...
    targetCenters(:,3), ...
    targetAreaValues, ...
    targetRGB(:,1), ...
    targetRGB(:,2), ...
    targetRGB(:,3), ...
    targetU, ...
    targetV, ...
    'VariableNames', { ...
        'FaceID', ...
        'X_cm', ...
        'Y_cm', ...
        'Z_cm', ...
        'Area_cm2', ...
        'R', ...
        'G', ...
        'B', ...
        'LocalU_cm', ...
        'LocalV_cm'});

writetable(targetTable, targetCsvFile);

%% ============================================================
% 7. LOCAL PREVIEW
% =============================================================

previewFigure = figure( ...
    'Color', 'w', ...
    'Name', 'Reference target local preview', ...
    'NumberTitle', 'off');

axLocal = axes(previewFigure);

scatter( ...
    axLocal, ...
    localU, ...
    localV, ...
    8, ...
    localRGB ./ 255, ...
    'filled');

hold(axLocal, 'on');

scatter( ...
    axLocal, ...
    targetU, ...
    targetV, ...
    18, ...
    'o', ...
    'MarkerEdgeColor', [0.85 0.15 0.15], ...
    'LineWidth', 0.8);

plot(axLocal, 0, 0, '+', ...
    'MarkerSize', 12, ...
    'LineWidth', 1.5, ...
    'Color', [0.10 0.10 0.10]);

axis(axLocal, 'equal');
grid(axLocal, 'on');

xlabel(axLocal, 'Local U (cm)');
ylabel(axLocal, 'Local V (cm)');

title(axLocal, { ...
    sprintf('%s / %s', cfg.caseName, cfg.scanBase), ...
    sprintf('Reference target: %.4f cm^2, %d faces', ...
        achievedTargetAreaCm2, numel(targetFaceIDs))});

exportgraphics(previewFigure, targetPreviewFile, 'Resolution', 220);
close(previewFigure);

%% ============================================================
% 8. REPORT
% =============================================================

fid = fopen(targetReportFile, 'wt');

if fid ~= -1

    fprintf(fid, 'STAGE 1 REFERENCE TARGET REPORT\n');
    fprintf(fid, 'Generated: %s\n', target.createdTime);
    fprintf(fid, 'Case: %s\n', cfg.caseName);
    fprintf(fid, 'Scan: %s\n\n', cfg.scanBase);

    fprintf(fid, 'Seed face ID: %d\n', seedFaceID);
    fprintf(fid, 'Seed center cm: %.9f %.9f %.9f\n', seedCenter);
    fprintf(fid, 'Seed RGB: %.0f %.0f %.0f\n\n', seedRGB);

    fprintf(fid, 'Local radius cm: %.6f\n', localRadiusCm);
    fprintf(fid, 'Normal thickness cm: %.6f\n', normalThicknessCm);
    fprintf(fid, 'Local candidate faces: %d\n', numel(localFaceIDs));
    fprintf(fid, 'Local integrated area cm^2: %.12f\n\n', sum(localArea));

    fprintf(fid, 'Requested target area cm^2: %.12f\n', targetAreaCm2);
    fprintf(fid, 'Achieved target area cm^2: %.12f\n', achievedTargetAreaCm2);
    fprintf(fid, 'Target faces: %d\n', numel(targetFaceIDs));
    fprintf(fid, 'Discrete relative area error: %.12f\n', ...
        relativeAreaDiscretizationError);
    fprintf(fid, 'Target equivalent local radius cm: %.12f\n\n', ...
        targetEquivalentRadiusCm);

    fprintf(fid, 'MAT: %s\n', targetMatFile);
    fprintf(fid, 'CSV: %s\n', targetCsvFile);
    fprintf(fid, 'Preview: %s\n', targetPreviewFile);

    fclose(fid);
end

fprintf('\n============================================================\n');
fprintf('REFERENCE TARGET SAVED\n');
fprintf('MAT    : %s\n', targetMatFile);
fprintf('CSV    : %s\n', targetCsvFile);
fprintf('Report : %s\n', targetReportFile);
fprintf('Preview: %s\n', targetPreviewFile);
fprintf('============================================================\n');
fprintf('\nSTOP HERE after this step.\n');
fprintf('Inspect the local preview before building the 1.50x follow-up.\n');

end
