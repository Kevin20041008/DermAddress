function normalizationSummary = sdt_14_build_stable_address_normalization_pilot()
%SDT_14_BUILD_STABLE_ADDRESS_NORMALIZATION_PILOT
% Build a simple stable-address-based photometric normalization for the
% 18 perturbation pilot observations.
%
% Motivation
% ----------
% Raw perturbation results showed two distinct failure modes:
%   1) global photometric shifts (brightness / colour drift) can corrupt
%      fixed baseline-derived thresholds and raw temporal differences;
%   2) local occlusion is not the same thing as biological disappearance.
%
% This stage addresses ONLY (1). It does not run recovery yet.
%
% Normalization model
% -------------------
% Exact stable FaceIDs give correspondence between baseline and follow-up.
% We use a calibration region that is spatially separated from the baseline
% lesion by several graph rings, so the calibration fit does not use the
% lesion itself or its immediate expected growth neighbourhood.
%
% For each RGB channel c, fit:
%
%       baseline_c ~= a_c * current_c + b_c
%
% on the stable calibration faces.
%
% A two-pass trimmed least-squares fit removes the largest 10% residuals
% before refitting. This is simple, deterministic, interpretable, and uses
% only base MATLAB.
%
% IMPORTANT
% ---------
% - GT lesion masks are NOT used to estimate normalization parameters.
% - Perturbation family/severity parameters are NOT used by the fit.
% - The synthetic occlusion mask is carried forward for later quality-Q
%   experiments but is NOT used here.
% - No recovery method is run in this file.
%
% Outputs
% -------
% <scanWorkFolder>/stage1/stable_address_normalization_pilot_150/
%   stable_address_normalization_summary.csv
%   stable_address_normalization_report.txt
%   stable_address_normalization_preview.png
%   <caseID>/
%       normalized_observation.mat
%       normalized_observation_report.txt
%
% Next step:
%   inspect normalization residuals and preview before rerunning recovery.

clc;
close all;

cfg = sdt_config();

fprintf('\n============================================================\n');
fprintf('STAGE 1K: STABLE-ADDRESS PHOTOMETRIC NORMALIZATION PILOT\n');
fprintf('18 perturbation observations | no recovery in this step\n');
fprintf('============================================================\n');

%% ============================================================
% 1. DEFINITIONS / PATHS
% =============================================================

families = { ...
    'brightness', ...
    'gamma', ...
    'color_drift', ...
    'gaussian_noise', ...
    'blur', ...
    'occlusion'};

severityNames = {'mild','moderate','severe'};

nFamilies = numel(families);
nSeverities = numel(severityNames);
nCases = nFamilies * nSeverities;

% Exclude the baseline lesion plus this many graph rings from calibration.
% This is intentionally conservative so the calibration region is away from
% the lesion boundary and expected short-range growth.
calibrationExclusionRings = 8;

% Two-pass robust fit: discard the largest residual fraction after pass 1.
trimFraction = 0.10;

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');

inputRoot = fullfile( ...
    stage1Folder, ...
    'perturbation_pilot_150');

assert(isfolder(inputRoot), ...
    'Missing perturbation pilot folder: %s', inputRoot);

outputRoot = fullfile( ...
    stage1Folder, ...
    'stable_address_normalization_pilot_150');

if ~isfolder(outputRoot)
    mkdir(outputRoot);
end

summaryCsvFile = fullfile( ...
    outputRoot, ...
    'stable_address_normalization_summary.csv');

summaryReportFile = fullfile( ...
    outputRoot, ...
    'stable_address_normalization_report.txt');

summaryPreviewFile = fullfile( ...
    outputRoot, ...
    'stable_address_normalization_preview.png');

%% ============================================================
% 2. PREALLOCATE SUMMARY
% =============================================================

CaseID = strings(nCases,1);
Family = strings(nCases,1);
Severity = strings(nCases,1);

CalibrationFaces = zeros(nCases,1);
CalibrationKeptFaces = zeros(nCases,1);

ScaleR = zeros(nCases,1);
ScaleG = zeros(nCases,1);
ScaleB = zeros(nCases,1);

OffsetR = zeros(nCases,1);
OffsetG = zeros(nCases,1);
OffsetB = zeros(nCases,1);

MedianCalibrationResidualBefore = zeros(nCases,1);
MedianCalibrationResidualAfter = zeros(nCases,1);

P95CalibrationResidualBefore = zeros(nCases,1);
P95CalibrationResidualAfter = zeros(nCases,1);

MedianWholePatchChangeFromRaw = zeros(nCases,1);
P95WholePatchChangeFromRaw = zeros(nCases,1);

previewU = cell(nCases,1);
previewV = cell(nCases,1);
previewRawRGB = cell(nCases,1);
previewNormRGB = cell(nCases,1);
previewGT = cell(nCases,1);

%% ============================================================
% 3. LOOP OVER 18 CASES
% =============================================================

caseIndex = 0;

for familyIndex = 1:nFamilies

    family = families{familyIndex};

    for severityIndex = 1:nSeverities

        severity = severityNames{severityIndex};
        caseIndex = caseIndex + 1;

        caseID = sprintf('%s_%s', family, severity);

        fprintf('\n------------------------------------------------------------\n');
        fprintf('%02d/%02d  %s\n', caseIndex, nCases, caseID);
        fprintf('------------------------------------------------------------\n');

        inputMatFile = fullfile( ...
            inputRoot, ...
            caseID, ...
            'perturbation_case.mat');

        assert(isfile(inputMatFile), ...
            'Missing perturbation case MAT: %s', inputMatFile);

        S = load(inputMatFile, 'perturbationCase');
        P = S.perturbationCase;

        requiredFields = { ...
            'caseName', ...
            'scanBase', ...
            'localFaceIDs', ...
            'localAreaCm2', ...
            'localUcm', ...
            'localVcm', ...
            'baselineMask', ...
            'followupGTMask', ...
            'baselineSyntheticRGB', ...
            'perturbedFollowupRGB'};

        for k = 1:numel(requiredFields)
            assert(isfield(P, requiredFields{k}), ...
                'Case %s missing field: %s', ...
                caseID, requiredFields{k});
        end

        localFaceIDs = double(P.localFaceIDs(:));
        localArea = double(P.localAreaCm2(:));
        localU = double(P.localUcm(:));
        localV = double(P.localVcm(:));

        baselineMask = logical(P.baselineMask(:));
        followupGTMask = logical(P.followupGTMask(:));

        baselineRGB = double(P.baselineSyntheticRGB);
        rawCurrentRGB = double(P.perturbedFollowupRGB);

        nLocal = numel(localFaceIDs);

        assert(size(baselineRGB,1) == nLocal && size(baselineRGB,2) == 3, ...
            'Baseline RGB dimensions invalid for %s.', caseID);

        assert(size(rawCurrentRGB,1) == nLocal && size(rawCurrentRGB,2) == 3, ...
            'Current RGB dimensions invalid for %s.', caseID);

        %% ----------------------------------------------------
        % Local graph and calibration mask
        % -----------------------------------------------------

        DT = delaunayTriangulation(localU, localV);
        E = edges(DT);
        G = graph(E(:,1), E(:,2));

        excludedMask = graph_dilate_mask( ...
            G, ...
            baselineMask, ...
            calibrationExclusionRings);

        calibrationMask = ~excludedMask;

        assert(nnz(calibrationMask) >= 100, ...
            'Too few calibration faces in %s.', caseID);

        fprintf('Calibration faces before trimming: %d\n', ...
            nnz(calibrationMask));

        %% ----------------------------------------------------
        % Robust affine channel fit
        % baseline ~= scale * current + offset
        % -----------------------------------------------------

        scales = zeros(1,3);
        offsets = zeros(1,3);

        channelKeep = true(nLocal,3);

        for c = 1:3

            x = rawCurrentRGB(calibrationMask,c);
            y = baselineRGB(calibrationMask,c);

            [a, b, keepLocal] = robust_affine_fit( ...
                x, ...
                y, ...
                trimFraction);

            scales(c) = a;
            offsets(c) = b;

            calibrationIndices = find(calibrationMask);
            channelKeep(calibrationIndices,c) = keepLocal;
        end

        % Faces retained by all 3 channel fits.
        robustCalibrationMask = ...
            calibrationMask & ...
            all(channelKeep, 2);

        fprintf('Calibration faces after trimming : %d\n', ...
            nnz(robustCalibrationMask));

        fprintf('Scale  [R G B]: %.6f %.6f %.6f\n', ...
            scales(1), scales(2), scales(3));

        fprintf('Offset [R G B]: %.6f %.6f %.6f\n', ...
            offsets(1), offsets(2), offsets(3));

        %% ----------------------------------------------------
        % Apply normalization to whole local patch
        % -----------------------------------------------------

        normalizedRGB = zeros(size(rawCurrentRGB));

        for c = 1:3
            normalizedRGB(:,c) = ...
                scales(c) .* rawCurrentRGB(:,c) + ...
                offsets(c);
        end

        normalizedRGB = min(max(normalizedRGB, 0), 255);
        normalizedRGBuint8 = uint8(round(normalizedRGB));

        %% ----------------------------------------------------
        % Residual audit on calibration region
        % -----------------------------------------------------

        residualBefore = sqrt(sum( ...
            (rawCurrentRGB - baselineRGB).^2, ...
            2));

        residualAfter = sqrt(sum( ...
            (double(normalizedRGBuint8) - baselineRGB).^2, ...
            2));

        calibrationResidualBefore = ...
            residualBefore(robustCalibrationMask);

        calibrationResidualAfter = ...
            residualAfter(robustCalibrationMask);

        medianBefore = median(calibrationResidualBefore);
        medianAfter = median(calibrationResidualAfter);

        p95Before = percentile_base( ...
            calibrationResidualBefore, ...
            95);

        p95After = percentile_base( ...
            calibrationResidualAfter, ...
            95);

        rawToNormChange = sqrt(sum( ...
            (double(normalizedRGBuint8) - rawCurrentRGB).^2, ...
            2));

        medianRawToNorm = median(rawToNormChange);

        p95RawToNorm = percentile_base( ...
            rawToNormChange, ...
            95);

        fprintf('Calibration residual median: %.6f -> %.6f\n', ...
            medianBefore, medianAfter);

        fprintf('Calibration residual p95   : %.6f -> %.6f\n', ...
            p95Before, p95After);

        %% ----------------------------------------------------
        % Save per-case normalized observation
        % -----------------------------------------------------

        caseOutputFolder = fullfile(outputRoot, caseID);

        if ~isfolder(caseOutputFolder)
            mkdir(caseOutputFolder);
        end

        matFile = fullfile( ...
            caseOutputFolder, ...
            'normalized_observation.mat');

        reportFile = fullfile( ...
            caseOutputFolder, ...
            'normalized_observation_report.txt');

        N = struct();

        N.caseID = caseID;
        N.family = family;
        N.severity = severity;

        N.caseName = P.caseName;
        N.scanBase = P.scanBase;

        N.sourcePerturbationMat = inputMatFile;

        N.localFaceIDs = localFaceIDs;
        N.localAreaCm2 = localArea;
        N.localUcm = localU;
        N.localVcm = localV;

        N.baselineMask = baselineMask;

        % Carried for downstream evaluation only.
        N.followupGTMask = followupGTMask;

        N.baselineSyntheticRGB = uint8(round(baselineRGB));
        N.rawPerturbedFollowupRGB = uint8(round(rawCurrentRGB));
        N.normalizedFollowupRGB = normalizedRGBuint8;

        N.calibrationExclusionRings = calibrationExclusionRings;
        N.calibrationMask = calibrationMask;
        N.robustCalibrationMask = robustCalibrationMask;

        N.channelScale = scales;
        N.channelOffset = offsets;
        N.trimFraction = trimFraction;

        N.medianCalibrationResidualBefore = medianBefore;
        N.medianCalibrationResidualAfter = medianAfter;
        N.p95CalibrationResidualBefore = p95Before;
        N.p95CalibrationResidualAfter = p95After;

        % Carry the known synthetic occlusion mask for a later controlled
        % quality-Q experiment. It is not used by normalization.
        if isfield(P, 'occlusionMask')
            N.syntheticOcclusionMask = logical(P.occlusionMask(:));
        else
            N.syntheticOcclusionMask = false(nLocal,1);
        end

        N.createdTime = char(datetime( ...
            'now', ...
            'Format', 'yyyy-MM-dd HH:mm:ss'));

        save(matFile, 'N', '-v7.3');

        %% ----------------------------------------------------
        % Per-case report
        % -----------------------------------------------------

        fid = fopen(reportFile, 'wt');

        if fid == -1
            error('Could not write report: %s', reportFile);
        end

        fprintf(fid, 'STABLE-ADDRESS NORMALIZATION CASE REPORT\n');
        fprintf(fid, 'Generated: %s\n', N.createdTime);
        fprintf(fid, 'Case ID: %s\n', caseID);
        fprintf(fid, 'Family: %s\n', family);
        fprintf(fid, 'Severity: %s\n\n', severity);

        fprintf(fid, 'Calibration exclusion rings: %d\n', ...
            calibrationExclusionRings);

        fprintf(fid, 'Trim fraction: %.6f\n', trimFraction);

        fprintf(fid, 'Calibration faces before trimming: %d\n', ...
            nnz(calibrationMask));

        fprintf(fid, 'Calibration faces after trimming: %d\n\n', ...
            nnz(robustCalibrationMask));

        fprintf(fid, 'Channel scales [R G B]: %.12f %.12f %.12f\n', ...
            scales(1), scales(2), scales(3));

        fprintf(fid, 'Channel offsets [R G B]: %.12f %.12f %.12f\n\n', ...
            offsets(1), offsets(2), offsets(3));

        fprintf(fid, 'Median calibration residual before: %.12f\n', ...
            medianBefore);

        fprintf(fid, 'Median calibration residual after : %.12f\n', ...
            medianAfter);

        fprintf(fid, 'P95 calibration residual before: %.12f\n', ...
            p95Before);

        fprintf(fid, 'P95 calibration residual after : %.12f\n', ...
            p95After);

        fprintf(fid, 'Median raw-to-normalized RGB change: %.12f\n', ...
            medianRawToNorm);

        fprintf(fid, 'P95 raw-to-normalized RGB change: %.12f\n\n', ...
            p95RawToNorm);

        fprintf(fid, 'MAT: %s\n', matFile);

        fclose(fid);

        %% ----------------------------------------------------
        % Summary values
        % -----------------------------------------------------

        CaseID(caseIndex) = string(caseID);
        Family(caseIndex) = string(family);
        Severity(caseIndex) = string(severity);

        CalibrationFaces(caseIndex) = nnz(calibrationMask);
        CalibrationKeptFaces(caseIndex) = nnz(robustCalibrationMask);

        ScaleR(caseIndex) = scales(1);
        ScaleG(caseIndex) = scales(2);
        ScaleB(caseIndex) = scales(3);

        OffsetR(caseIndex) = offsets(1);
        OffsetG(caseIndex) = offsets(2);
        OffsetB(caseIndex) = offsets(3);

        MedianCalibrationResidualBefore(caseIndex) = medianBefore;
        MedianCalibrationResidualAfter(caseIndex) = medianAfter;

        P95CalibrationResidualBefore(caseIndex) = p95Before;
        P95CalibrationResidualAfter(caseIndex) = p95After;

        MedianWholePatchChangeFromRaw(caseIndex) = medianRawToNorm;
        P95WholePatchChangeFromRaw(caseIndex) = p95RawToNorm;

        previewU{caseIndex} = localU;
        previewV{caseIndex} = localV;
        previewRawRGB{caseIndex} = uint8(round(rawCurrentRGB));
        previewNormRGB{caseIndex} = normalizedRGBuint8;
        previewGT{caseIndex} = followupGTMask;
    end
end

%% ============================================================
% 4. SAVE SUMMARY TABLE
% =============================================================

normalizationSummary = table( ...
    CaseID, ...
    Family, ...
    Severity, ...
    CalibrationFaces, ...
    CalibrationKeptFaces, ...
    ScaleR, ...
    ScaleG, ...
    ScaleB, ...
    OffsetR, ...
    OffsetG, ...
    OffsetB, ...
    MedianCalibrationResidualBefore, ...
    MedianCalibrationResidualAfter, ...
    P95CalibrationResidualBefore, ...
    P95CalibrationResidualAfter, ...
    MedianWholePatchChangeFromRaw, ...
    P95WholePatchChangeFromRaw);

writetable(normalizationSummary, summaryCsvFile);

%% ============================================================
% 5. PREVIEW: RAW VS NORMALIZED, 6 FAMILIES x 3 SEVERITIES
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Stable-address normalization pilot', ...
    'NumberTitle', 'off', ...
    'Position', [40 40 1900 1500]);

% 6 rows x 6 columns:
% for each severity: raw, normalized
tiledlayout(fig, ...
    nFamilies, ...
    nSeverities * 2, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

for familyIndex = 1:nFamilies

    for severityIndex = 1:nSeverities

        idx = ...
            (familyIndex - 1) * nSeverities + ...
            severityIndex;

        U = previewU{idx};
        V = previewV{idx};
        gtMask = previewGT{idx};

        % Raw
        ax = nexttile;

        RGB = double(previewRawRGB{idx}) / 255;

        scatter(ax, U, V, 5, RGB, 'filled');
        hold(ax, 'on');

        scatter(ax, ...
            U(gtMask), ...
            V(gtMask), ...
            6, ...
            'o', ...
            'MarkerEdgeColor', [0.85 0.10 0.10], ...
            'LineWidth', 0.35);

        axis(ax, 'equal');
        grid(ax, 'off');
        xticks(ax, []);
        yticks(ax, []);

        if familyIndex == 1
            title(ax, sprintf('%s raw', severityNames{severityIndex}));
        end

        if severityIndex == 1
            ylabel(ax, families{familyIndex}, ...
                'Interpreter', 'none');
        end

        try
            axtoolbar(ax, {});
        catch
        end

        % Normalized
        ax = nexttile;

        RGB = double(previewNormRGB{idx}) / 255;

        scatter(ax, U, V, 5, RGB, 'filled');
        hold(ax, 'on');

        scatter(ax, ...
            U(gtMask), ...
            V(gtMask), ...
            6, ...
            'o', ...
            'MarkerEdgeColor', [0.85 0.10 0.10], ...
            'LineWidth', 0.35);

        axis(ax, 'equal');
        grid(ax, 'off');
        xticks(ax, []);
        yticks(ax, []);

        if familyIndex == 1
            title(ax, sprintf('%s norm', severityNames{severityIndex}));
        end

        try
            axtoolbar(ax, {});
        catch
        end
    end
end

sgtitle(fig, ...
    'Stable-address photometric normalization: raw versus normalized');

exportgraphics(fig, ...
    summaryPreviewFile, ...
    'Resolution', 180);

close(fig);

%% ============================================================
% 6. SUMMARY REPORT
% =============================================================

fid = fopen(summaryReportFile, 'wt');

if fid == -1
    error('Could not write summary report: %s', ...
        summaryReportFile);
end

fprintf(fid, 'STABLE-ADDRESS PHOTOMETRIC NORMALIZATION PILOT\n');
fprintf(fid, 'Generated: %s\n\n', ...
    char(datetime('now', ...
    'Format', 'yyyy-MM-dd HH:mm:ss')));

fprintf(fid, 'Calibration exclusion rings: %d\n', ...
    calibrationExclusionRings);

fprintf(fid, 'Trim fraction: %.6f\n\n', trimFraction);

fprintf(fid, ['Model: baseline_channel ~= scale * current_channel + offset\n']);
fprintf(fid, ['Fit uses stable calibration FaceIDs away from the baseline ' ...
    'lesion neighbourhood.\n']);
fprintf(fid, ['GT lesion masks and synthetic occlusion masks are not used ' ...
    'to estimate the transform.\n\n']);

for i = 1:nCases

    fprintf(fid, '[%s]\n', char(CaseID(i)));
    fprintf(fid, '  family: %s\n', char(Family(i)));
    fprintf(fid, '  severity: %s\n', char(Severity(i)));

    fprintf(fid, '  calibration faces: %d -> %d kept\n', ...
        CalibrationFaces(i), ...
        CalibrationKeptFaces(i));

    fprintf(fid, '  scales RGB: %.9f %.9f %.9f\n', ...
        ScaleR(i), ScaleG(i), ScaleB(i));

    fprintf(fid, '  offsets RGB: %.9f %.9f %.9f\n', ...
        OffsetR(i), OffsetG(i), OffsetB(i));

    fprintf(fid, '  median calibration residual: %.9f -> %.9f\n', ...
        MedianCalibrationResidualBefore(i), ...
        MedianCalibrationResidualAfter(i));

    fprintf(fid, '  p95 calibration residual: %.9f -> %.9f\n\n', ...
        P95CalibrationResidualBefore(i), ...
        P95CalibrationResidualAfter(i));
end

fprintf(fid, 'Summary CSV: %s\n', summaryCsvFile);
fprintf(fid, 'Preview: %s\n', summaryPreviewFile);

fclose(fid);

%% ============================================================
% 7. FINAL OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('NORMALIZATION PILOT COMPLETE\n');
fprintf('============================================================\n');

disp(normalizationSummary);

fprintf('Summary CSV   : %s\n', summaryCsvFile);
fprintf('Summary report: %s\n', summaryReportFile);
fprintf('Preview       : %s\n', summaryPreviewFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf(['Inspect whether calibration residuals decrease for global ' ...
    'photometric perturbations without visibly erasing the lesion.\n']);

end

%% ============================================================
% LOCAL FUNCTIONS
% =============================================================

function dilatedMask = graph_dilate_mask(G, seedMask, nRings)

seedMask = logical(seedMask(:));
dilatedMask = seedMask;

frontier = seedMask;

for ring = 1:nRings

    frontierIndices = find(frontier);
    newMask = false(size(seedMask));

    for k = 1:numel(frontierIndices)

        n = neighbors(G, frontierIndices(k));
        newMask(n) = true;
    end

    newMask = newMask & ~dilatedMask;

    dilatedMask = dilatedMask | newMask;
    frontier = newMask;

    if ~any(frontier)
        break;
    end
end

end

function [a, b, keepMask] = robust_affine_fit(x, y, trimFraction)

x = double(x(:));
y = double(y(:));

finiteMask = isfinite(x) & isfinite(y);

x = x(finiteMask);
y = y(finiteMask);

n = numel(x);

if n < 10
    error('Too few valid samples for affine normalization.');
end

if std(x) < 1e-8
    a = 1;
    b = median(y) - median(x);
    keepMask = true(n,1);
    return;
end

X = [x, ones(n,1)];
theta = X \ y;

residual = abs(y - X * theta);

threshold = percentile_base( ...
    residual, ...
    100 * (1 - trimFraction));

keepMask = residual <= threshold;

if nnz(keepMask) < 10
    keepMask = true(n,1);
end

X2 = [x(keepMask), ones(nnz(keepMask),1)];
theta2 = X2 \ y(keepMask);

a = theta2(1);
b = theta2(2);

end

function value = percentile_base(x, percentile)

x = sort(double(x(:)));

if isempty(x)
    value = NaN;
    return;
end

if numel(x) == 1
    value = x(1);
    return;
end

percentile = min(max(percentile, 0), 100);

position = ...
    1 + ...
    (numel(x) - 1) * percentile / 100;

lowerIndex = floor(position);
upperIndex = ceil(position);

if lowerIndex == upperIndex

    value = x(lowerIndex);

else

    fraction = position - lowerIndex;

    value = ...
        (1 - fraction) * x(lowerIndex) + ...
        fraction * x(upperIndex);
end

end
