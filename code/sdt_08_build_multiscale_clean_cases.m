function summaryTable = sdt_08_build_multiscale_clean_cases()
%SDT_08_BUILD_MULTISCALE_CLEAN_CASES
% Build six controlled clean follow-up cases from the SAME fixed reference
% target:
%
%   0.75x, 0.90x, 1.10x, 1.25x, 1.50x, 2.00x
%
% Design principles
% -----------------
% 1) The reference skin surface and stable FaceIDs are unchanged.
% 2) Only the lesion-support area changes.
% 3) All cases are defined by true integrated 3-D triangle area.
% 4) Cases are nested around the same seed in the same local tangent plane.
% 5) 0.75x and 0.90x are contractions (subset of baseline).
% 6) >1.0x cases are expansions (superset of baseline).
% 7) No acquisition perturbation is added here: these are CLEAN cases.
%
% Outputs
% -------
% <scanWorkFolder>/stage1/multiscale_clean/
%   multiscale_clean_summary.csv
%   multiscale_clean_summary_report.txt
%   multiscale_clean_preview.png
%   case_075/
%       case_075.mat
%       case_075_faces.csv
%       case_075_report.txt
%   ...
%   case_200/
%
% This script does NOT run Blind/Prior/Temporal recovery yet.

clc;
close all;

cfg = sdt_config();
rng(cfg.randomSeed);

fprintf('\n============================================================\n');
fprintf('STAGE 1E: BUILD MULTISCALE CLEAN CASES\n');
fprintf('============================================================\n');

%% ============================================================
% 1. SETTINGS
% =============================================================

multipliers = [0.75, 0.90, 1.10, 1.25, 1.50, 2.00];

% Keep exactly the same synthetic lesion appearance used in the 1.50x pilot.
lesionPrototypeRGB = [150, 80, 80];
lesionBlendAlpha = 0.35;

assert(all(multipliers > 0), 'All multipliers must be positive.');
assert(all(abs(multipliers - 1.0) > 1e-12), ...
    'The baseline 1.00x case is not included in this multiscale set.');

%% ============================================================
% 2. PATHS
% =============================================================

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');

referenceTargetFolder = fullfile(stage1Folder, 'reference_target');
referenceTargetMat = fullfile(referenceTargetFolder, 'reference_target.mat');

assert(isfile(referenceTargetMat), ...
    'Missing reference target MAT: %s', referenceTargetMat);

outputRoot = fullfile(stage1Folder, 'multiscale_clean');

if ~isfolder(outputRoot)
    mkdir(outputRoot);
end

summaryCsvFile = fullfile(outputRoot, 'multiscale_clean_summary.csv');
summaryReportFile = fullfile(outputRoot, 'multiscale_clean_summary_report.txt');
summaryPreviewFile = fullfile(outputRoot, 'multiscale_clean_preview.png');

%% ============================================================
% 3. LOAD FIXED REFERENCE TARGET
% =============================================================

S = load(referenceTargetMat, 'target');
target = S.target;

requiredFields = { ...
    'localFaceIDs', ...
    'localCentersCm', ...
    'localAreaCm2', ...
    'localRGB', ...
    'localUcm', ...
    'localVcm', ...
    'targetFaceIDs', ...
    'targetAreaAchievedCm2', ...
    'seedFaceID', ...
    'seedCenterCm'};

for k = 1:numel(requiredFields)
    assert(isfield(target, requiredFields{k}), ...
        'Reference target missing field: %s', requiredFields{k});
end

localFaceIDs = double(target.localFaceIDs(:));
localArea = double(target.localAreaCm2(:));
localU = double(target.localUcm(:));
localV = double(target.localVcm(:));
localCenters = double(target.localCentersCm);
localRGB = double(target.localRGB);

nLocal = numel(localFaceIDs);

if size(localCenters,1) ~= nLocal && size(localCenters,2) == nLocal
    localCenters = localCenters.';
end

if size(localRGB,1) ~= nLocal && size(localRGB,2) == nLocal
    localRGB = localRGB.';
end

assert(size(localCenters,1) == nLocal && size(localCenters,2) == 3, ...
    'localCentersCm size mismatch.');

assert(size(localRGB,1) == nLocal && size(localRGB,2) == 3, ...
    'localRGB size mismatch.');

assert(numel(localArea) == nLocal, 'localAreaCm2 size mismatch.');
assert(numel(localU) == nLocal && numel(localV) == nLocal, ...
    'Local U/V size mismatch.');

baselineFaceIDs = double(target.targetFaceIDs(:));
[found, baselineLocalIndex] = ismember(baselineFaceIDs, localFaceIDs);

assert(all(found), ...
    'Some baseline target FaceIDs are missing from the local neighbourhood.');

baselineMask = false(nLocal,1);
baselineMask(baselineLocalIndex) = true;

baselineArea = sum(localArea(baselineMask));

fprintf('Reference target loaded.\n');
fprintf('Local faces   : %d\n', nLocal);
fprintf('Baseline faces: %d\n', nnz(baselineMask));
fprintf('Baseline area : %.12f cm^2\n\n', baselineArea);

%% ============================================================
% 4. COMMON RADIAL ORDERING
% =============================================================

localRadius = sqrt(localU.^2 + localV.^2);

% Deterministic ordering:
% primary = tangent-plane radius
% secondary = stable FaceID
orderingTable = [localRadius, localFaceIDs];
[~, radialOrder] = sortrows(orderingTable, [1 2]);

sortedArea = localArea(radialOrder);
cumulativeArea = cumsum(sortedArea);

% Audit whether baseline itself agrees with the radial construction.
baselineFromRadius = false(nLocal,1);
[~, baselineStop] = min(abs(cumulativeArea - baselineArea));
baselineFromRadius(radialOrder(1:baselineStop)) = true;

baselineXor = nnz(xor(baselineMask, baselineFromRadius));

fprintf('Baseline/radial-order XOR faces: %d\n', baselineXor);

if baselineXor > 0
    warning(['The stored baseline target is not exactly identical to the ' ...
        'current radial reconstruction (%d different faces). The stored ' ...
        'baseline remains the authoritative 1.00x target.'], baselineXor);
end

%% ============================================================
% 5. COMMON BASELINE SYNTHETIC OBSERVATION
% =============================================================

prototype = double(lesionPrototypeRGB(:).');

baselineSyntheticRGB = localRGB;

baselineSyntheticRGB(baselineMask,:) = ...
    (1 - lesionBlendAlpha) .* localRGB(baselineMask,:) + ...
    lesionBlendAlpha .* prototype;

baselineSyntheticRGB = min(max(baselineSyntheticRGB, 0), 255);
baselineSyntheticRGBuint8 = uint8(round(baselineSyntheticRGB));

%% ============================================================
% 6. PREALLOCATE SUMMARY
% =============================================================

nCases = numel(multipliers);

caseCode = strings(nCases,1);
direction = strings(nCases,1);
requestedMultiplier = zeros(nCases,1);
achievedMultiplier = zeros(nCases,1);
desiredArea = zeros(nCases,1);
achievedArea = zeros(nCases,1);
relativeAreaError = zeros(nCases,1);
followupFaces = zeros(nCases,1);
changedFaces = zeros(nCases,1);
changedArea = zeros(nCases,1);
baselineContainedInFollowup = false(nCases,1);
followupContainedInBaseline = false(nCases,1);

% For one final overview figure.
allFollowupRGB = cell(nCases,1);
allFollowupMasks = cell(nCases,1);

%% ============================================================
% 7. BUILD EACH MULTISCALE CASE
% =============================================================

for caseIndex = 1:nCases

    multiplier = multipliers(caseIndex);
    code = multiplier_to_code(multiplier);

    fprintf('\n------------------------------------------------------------\n');
    fprintf('Building case %s (%.2fx)\n', code, multiplier);
    fprintf('------------------------------------------------------------\n');

    thisDirection = "growth";
    if multiplier < 1
        thisDirection = "shrink";
    end

    targetArea = multiplier * baselineArea;

    % Build an initial radial mask at the desired integrated area.
    [~, stopIndex] = min(abs(cumulativeArea - targetArea));

    followupMask = false(nLocal,1);
    followupMask(radialOrder(1:stopIndex)) = true;

    % --------------------------------------------------------
    % Enforce the biological/experimental nesting relation
    % --------------------------------------------------------
    if multiplier > 1
        % Growth must contain the full baseline.
        followupMask = followupMask | baselineMask;

        % If enforcing inclusion makes area too large, remove only
        % non-baseline outer faces when doing so improves the area error.
        followupMask = refine_area_mask( ...
            followupMask, ...
            baselineMask, ...
            localArea, ...
            localRadius, ...
            targetArea, ...
            "growth");

        assert(all(followupMask(baselineMask)), ...
            'Growth case %s is not a superset of baseline.', code);

    else
        % Shrink must stay entirely inside the baseline.
        followupMask = followupMask & baselineMask;

        % If the simple intersection undershoots, fill from baseline faces
        % ordered from inner to outer until closest to the requested area.
        baselineCandidates = radialOrder(baselineMask(radialOrder));

        followupMask = false(nLocal,1);

        baselineSortedArea = localArea(baselineCandidates);
        baselineCumArea = cumsum(baselineSortedArea);

        [~, shrinkStop] = min(abs(baselineCumArea - targetArea));
        followupMask(baselineCandidates(1:shrinkStop)) = true;

        followupMask = refine_area_mask( ...
            followupMask, ...
            baselineMask, ...
            localArea, ...
            localRadius, ...
            targetArea, ...
            "shrink");

        assert(all(~followupMask | baselineMask), ...
            'Shrink case %s is not a subset of baseline.', code);
    end

    thisArea = sum(localArea(followupMask));
    thisMultiplier = thisArea / baselineArea;
    thisRelError = abs(thisArea - targetArea) / targetArea;

    growthMask = followupMask & ~baselineMask;
    lossMask = baselineMask & ~followupMask;
    changedMask = xor(followupMask, baselineMask);

    thisChangedArea = sum(localArea(changedMask));

    % --------------------------------------------------------
    % Synthetic clean follow-up appearance
    % --------------------------------------------------------
    followupSyntheticRGB = localRGB;

    followupSyntheticRGB(followupMask,:) = ...
        (1 - lesionBlendAlpha) .* localRGB(followupMask,:) + ...
        lesionBlendAlpha .* prototype;

    followupSyntheticRGB = min(max(followupSyntheticRGB, 0), 255);
    followupSyntheticRGBuint8 = uint8(round(followupSyntheticRGB));

    % --------------------------------------------------------
    % Save case structure
    % --------------------------------------------------------
    caseFolder = fullfile(outputRoot, ['case_' code]);

    if ~isfolder(caseFolder)
        mkdir(caseFolder);
    end

    matFile = fullfile(caseFolder, ['case_' code '.mat']);
    csvFile = fullfile(caseFolder, ['case_' code '_faces.csv']);
    reportFile = fullfile(caseFolder, ['case_' code '_report.txt']);

    caseData = struct();

    caseData.caseCode = code;
    caseData.caseName = target.caseName;
    caseData.scanBase = target.scanBase;

    caseData.direction = char(thisDirection);

    caseData.areaMultiplierRequested = multiplier;
    caseData.areaMultiplierAchieved = thisMultiplier;

    caseData.baselineAreaCm2 = baselineArea;
    caseData.followupAreaDesiredCm2 = targetArea;
    caseData.followupAreaAchievedCm2 = thisArea;
    caseData.followupAreaRelativeError = thisRelError;

    caseData.changedAreaCm2 = thisChangedArea;

    caseData.lesionPrototypeRGB = lesionPrototypeRGB;
    caseData.lesionBlendAlpha = lesionBlendAlpha;

    caseData.localFaceIDs = localFaceIDs;
    caseData.localCentersCm = localCenters;
    caseData.localAreaCm2 = localArea;
    caseData.localUcm = localU;
    caseData.localVcm = localV;

    caseData.nativeRGB = uint8(round(localRGB));
    caseData.baselineSyntheticRGB = baselineSyntheticRGBuint8;
    caseData.followupSyntheticRGB = followupSyntheticRGBuint8;

    caseData.baselineMask = baselineMask;
    caseData.followupGTMask = followupMask;
    caseData.growthMask = growthMask;
    caseData.lossMask = lossMask;
    caseData.changedMask = changedMask;

    caseData.baselineFaceIDs = localFaceIDs(baselineMask);
    caseData.followupGTFaceIDs = localFaceIDs(followupMask);
    caseData.growthFaceIDs = localFaceIDs(growthMask);
    caseData.lossFaceIDs = localFaceIDs(lossMask);

    caseData.seedFaceID = target.seedFaceID;
    caseData.seedCenterCm = target.seedCenterCm;

    caseData.createdTime = char(datetime('now', ...
        'Format', 'yyyy-MM-dd HH:mm:ss'));

    save(matFile, 'caseData', '-v7.3');

    % --------------------------------------------------------
    % Save case CSV
    % --------------------------------------------------------
    outTable = table( ...
        uint32(localFaceIDs), ...
        localArea, ...
        localU, ...
        localV, ...
        baselineMask, ...
        followupMask, ...
        growthMask, ...
        lossMask, ...
        changedMask, ...
        uint8(round(localRGB(:,1))), ...
        uint8(round(localRGB(:,2))), ...
        uint8(round(localRGB(:,3))), ...
        baselineSyntheticRGBuint8(:,1), ...
        baselineSyntheticRGBuint8(:,2), ...
        baselineSyntheticRGBuint8(:,3), ...
        followupSyntheticRGBuint8(:,1), ...
        followupSyntheticRGBuint8(:,2), ...
        followupSyntheticRGBuint8(:,3), ...
        'VariableNames', { ...
            'FaceID', ...
            'Area_cm2', ...
            'LocalU_cm', ...
            'LocalV_cm', ...
            'BaselineGT', ...
            'FollowupGT', ...
            'GrowthGT', ...
            'LossGT', ...
            'ChangedGT', ...
            'NativeR', 'NativeG', 'NativeB', ...
            'BaselineR', 'BaselineG', 'BaselineB', ...
            'FollowupR', 'FollowupG', 'FollowupB'});

    writetable(outTable, csvFile);

    % --------------------------------------------------------
    % Save case report
    % --------------------------------------------------------
    fid = fopen(reportFile, 'wt');

    if fid == -1
        error('Could not write report: %s', reportFile);
    end

    fprintf(fid, 'MULTISCALE CLEAN CASE REPORT\n');
    fprintf(fid, 'Generated: %s\n', caseData.createdTime);
    fprintf(fid, 'Case code: %s\n', code);
    fprintf(fid, 'Case: %s\n', target.caseName);
    fprintf(fid, 'Scan: %s\n\n', target.scanBase);

    fprintf(fid, 'Direction: %s\n', thisDirection);
    fprintf(fid, 'Requested multiplier: %.12f\n', multiplier);
    fprintf(fid, 'Achieved multiplier: %.12f\n', thisMultiplier);
    fprintf(fid, 'Baseline area cm^2: %.12f\n', baselineArea);
    fprintf(fid, 'Desired follow-up area cm^2: %.12f\n', targetArea);
    fprintf(fid, 'Achieved follow-up area cm^2: %.12f\n', thisArea);
    fprintf(fid, 'Relative area discretization error: %.12f\n\n', thisRelError);

    fprintf(fid, 'Baseline faces: %d\n', nnz(baselineMask));
    fprintf(fid, 'Follow-up GT faces: %d\n', nnz(followupMask));
    fprintf(fid, 'Growth faces: %d\n', nnz(growthMask));
    fprintf(fid, 'Loss faces: %d\n', nnz(lossMask));
    fprintf(fid, 'Changed faces: %d\n', nnz(changedMask));
    fprintf(fid, 'Changed area cm^2: %.12f\n\n', thisChangedArea);

    fprintf(fid, 'Baseline contained in follow-up: %d\n', ...
        all(followupMask(baselineMask)));
    fprintf(fid, 'Follow-up contained in baseline: %d\n\n', ...
        all(~followupMask | baselineMask));

    fprintf(fid, 'Synthetic appearance:\n');
    fprintf(fid, '  prototype RGB: %.0f %.0f %.0f\n', lesionPrototypeRGB);
    fprintf(fid, '  blend alpha: %.6f\n', lesionBlendAlpha);
    fprintf(fid, '  acquisition perturbation: none (clean)\n\n');

    fprintf(fid, 'MAT: %s\n', matFile);
    fprintf(fid, 'CSV: %s\n', csvFile);

    fclose(fid);

    % --------------------------------------------------------
    % Summary values
    % --------------------------------------------------------
    caseCode(caseIndex) = string(code);
    direction(caseIndex) = thisDirection;
    requestedMultiplier(caseIndex) = multiplier;
    achievedMultiplier(caseIndex) = thisMultiplier;
    desiredArea(caseIndex) = targetArea;
    achievedArea(caseIndex) = thisArea;
    relativeAreaError(caseIndex) = thisRelError;
    followupFaces(caseIndex) = nnz(followupMask);
    changedFaces(caseIndex) = nnz(changedMask);
    changedArea(caseIndex) = thisChangedArea;

    baselineContainedInFollowup(caseIndex) = ...
        all(followupMask(baselineMask));

    followupContainedInBaseline(caseIndex) = ...
        all(~followupMask | baselineMask);

    allFollowupRGB{caseIndex} = followupSyntheticRGBuint8;
    allFollowupMasks{caseIndex} = followupMask;

    fprintf('Direction              : %s\n', thisDirection);
    fprintf('Desired area           : %.12f cm^2\n', targetArea);
    fprintf('Achieved area          : %.12f cm^2\n', thisArea);
    fprintf('Achieved multiplier    : %.9f x\n', thisMultiplier);
    fprintf('Area discretization err: %.6f %%\n', 100 * thisRelError);
    fprintf('Follow-up faces        : %d\n', nnz(followupMask));
    fprintf('Changed faces          : %d\n', nnz(changedMask));
end

%% ============================================================
% 8. SAVE SUMMARY TABLE
% =============================================================

summaryTable = table( ...
    caseCode, ...
    direction, ...
    requestedMultiplier, ...
    achievedMultiplier, ...
    desiredArea, ...
    achievedArea, ...
    relativeAreaError, ...
    followupFaces, ...
    changedFaces, ...
    changedArea, ...
    baselineContainedInFollowup, ...
    followupContainedInBaseline, ...
    'VariableNames', { ...
        'CaseCode', ...
        'Direction', ...
        'RequestedMultiplier', ...
        'AchievedMultiplier', ...
        'DesiredArea_cm2', ...
        'AchievedArea_cm2', ...
        'RelativeAreaError', ...
        'FollowupFaces', ...
        'ChangedFaces', ...
        'ChangedArea_cm2', ...
        'BaselineContainedInFollowup', ...
        'FollowupContainedInBaseline'});

writetable(summaryTable, summaryCsvFile);

%% ============================================================
% 9. OVERVIEW PREVIEW
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Position', [80 80 1800 1050], ...
    'Name', 'Multiscale clean cases', ...
    'NumberTitle', 'off');

tiledlayout(fig, 2, 3, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

for caseIndex = 1:nCases

    ax = nexttile;

    thisRGB = double(allFollowupRGB{caseIndex}) ./ 255;
    thisMask = allFollowupMasks{caseIndex};

    scatter(ax, localU, localV, 8, thisRGB, 'filled');
    hold(ax, 'on');

    scatter(ax, ...
        localU(thisMask), ...
        localV(thisMask), ...
        8, ...
        'o', ...
        'MarkerEdgeColor', [0.80 0.10 0.10], ...
        'LineWidth', 0.5);

    axis(ax, 'equal');
    grid(ax, 'on');

    xlabel(ax, 'Local U (cm)');
    ylabel(ax, 'Local V (cm)');

    title(ax, sprintf( ...
        '%s | req %.2fx | got %.4fx', ...
        char(caseCode(caseIndex)), ...
        requestedMultiplier(caseIndex), ...
        achievedMultiplier(caseIndex)));
end

sgtitle(fig, sprintf( ...
    '%s / %s - six clean area-change magnitudes', ...
    target.caseName, ...
    target.scanBase), ...
    'Interpreter', 'none');

exportgraphics(fig, summaryPreviewFile, 'Resolution', 220);
close(fig);

%% ============================================================
% 10. SUMMARY REPORT
% =============================================================

fid = fopen(summaryReportFile, 'wt');

if fid == -1
    error('Could not write summary report: %s', summaryReportFile);
end

fprintf(fid, 'MULTISCALE CLEAN SUMMARY REPORT\n');
fprintf(fid, 'Generated: %s\n', ...
    char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));
fprintf(fid, 'Case: %s\n', target.caseName);
fprintf(fid, 'Scan: %s\n\n', target.scanBase);

fprintf(fid, 'Baseline area cm^2: %.12f\n', baselineArea);
fprintf(fid, 'Baseline faces: %d\n', nnz(baselineMask));
fprintf(fid, 'Baseline/radial-order XOR faces: %d\n\n', baselineXor);

fprintf(fid, 'Synthetic appearance:\n');
fprintf(fid, '  prototype RGB: %.0f %.0f %.0f\n', lesionPrototypeRGB);
fprintf(fid, '  blend alpha: %.6f\n', lesionBlendAlpha);
fprintf(fid, '  acquisition perturbation: none (clean)\n\n');

for k = 1:nCases
    fprintf(fid, '[%s]\n', char(caseCode(k)));
    fprintf(fid, '  direction: %s\n', char(direction(k)));
    fprintf(fid, '  requested multiplier: %.12f\n', requestedMultiplier(k));
    fprintf(fid, '  achieved multiplier: %.12f\n', achievedMultiplier(k));
    fprintf(fid, '  desired area cm^2: %.12f\n', desiredArea(k));
    fprintf(fid, '  achieved area cm^2: %.12f\n', achievedArea(k));
    fprintf(fid, '  relative area error: %.12f\n', relativeAreaError(k));
    fprintf(fid, '  follow-up faces: %d\n', followupFaces(k));
    fprintf(fid, '  changed faces: %d\n', changedFaces(k));
    fprintf(fid, '  changed area cm^2: %.12f\n', changedArea(k));
    fprintf(fid, '  baseline contained in follow-up: %d\n', ...
        baselineContainedInFollowup(k));
    fprintf(fid, '  follow-up contained in baseline: %d\n\n', ...
        followupContainedInBaseline(k));
end

fprintf(fid, 'Summary CSV: %s\n', summaryCsvFile);
fprintf(fid, 'Preview: %s\n', summaryPreviewFile);

fclose(fid);

%% ============================================================
% 11. FINAL CONSOLE OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('MULTISCALE CLEAN CASES SAVED\n');
fprintf('============================================================\n');

disp(summaryTable);

fprintf('Summary CSV   : %s\n', summaryCsvFile);
fprintf('Summary report: %s\n', summaryReportFile);
fprintf('Preview       : %s\n', summaryPreviewFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf('Inspect the six cases before running multiscale recovery.\n');

end

%% ============================================================
% LOCAL FUNCTIONS
% =============================================================

function code = multiplier_to_code(multiplier)

value = round(multiplier * 100);
code = sprintf('%03d', value);

end

function mask = refine_area_mask( ...
    mask, ...
    baselineMask, ...
    areaValues, ...
    radiusValues, ...
    targetArea, ...
    mode)

mask = logical(mask(:));
baselineMask = logical(baselineMask(:));
areaValues = double(areaValues(:));
radiusValues = double(radiusValues(:));

currentArea = sum(areaValues(mask));
currentError = abs(currentArea - targetArea);

if mode == "growth"

    % Only non-baseline included faces are removable.
    removable = find(mask & ~baselineMask);

    if isempty(removable)
        return;
    end

    [~, order] = sort(radiusValues(removable), 'descend');
    removable = removable(order);

    for k = 1:numel(removable)

        idx = removable(k);

        candidateArea = currentArea - areaValues(idx);
        candidateError = abs(candidateArea - targetArea);

        if candidateError < currentError
            mask(idx) = false;
            currentArea = candidateArea;
            currentError = candidateError;
        else
            break;
        end
    end

elseif mode == "shrink"

    % Follow-up must remain a subset of baseline. We only perform a
    % conservative outer-face removal if it improves the area match.
    removable = find(mask & baselineMask);

    if isempty(removable)
        return;
    end

    [~, order] = sort(radiusValues(removable), 'descend');
    removable = removable(order);

    for k = 1:numel(removable)

        idx = removable(k);

        candidateArea = currentArea - areaValues(idx);
        candidateError = abs(candidateArea - targetArea);

        if candidateError < currentError
            mask(idx) = false;
            currentArea = candidateArea;
            currentError = candidateError;
        else
            break;
        end
    end

else
    error('Unknown refinement mode: %s', mode);
end

end
