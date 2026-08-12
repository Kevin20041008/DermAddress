function summaryTable = sdt_11_build_perturbation_pilot_150()
%SDT_11_BUILD_PERTURBATION_PILOT_150
% Build a SMALL perturbation pilot on the fixed clean 1.50x case.
%
% Why this stage exists
% ---------------------
% The clean multiscale sanity test is intentionally easy and currently gives
% exact recovery for Blind / Prior / Temporal. Before expanding to all
% 6 multipliers x many perturbations, this script tests whether controlled
% acquisition perturbations create a meaningful difficulty gradient.
%
% Fixed biological state:
%   clean 1.50x follow-up GT
%
% Perturbation families (3 severities each):
%   1) brightness  : multiplicative darkening
%   2) gamma       : nonlinear intensity transform
%   3) color_drift : warm channel drift
%   4) gaussian_noise
%   5) blur        : graph-based local colour smoothing
%   6) occlusion   : deterministic local grey occluder
%
% Total perturbed cases: 18.
%
% IMPORTANT
% ---------
% - GT FaceIDs / true surface area do NOT change.
% - Only the observed follow-up RGB changes.
% - The clean baseline observation is unchanged.
% - No recovery method is run here.
% - No Statistics and Machine Learning Toolbox is required.
%
% Outputs
% -------
% <scanWorkFolder>/stage1/perturbation_pilot_150/
%   perturbation_pilot_150_summary.csv
%   perturbation_pilot_150_report.txt
%   perturbation_pilot_150_preview.png
%   brightness_mild/
%       perturbation_case.mat
%       perturbation_case_report.txt
%   ...
%
% Next step:
%   sdt_12_run_perturbation_pilot_recovery

clc;
close all;

cfg = sdt_config();
rng(cfg.randomSeed);

fprintf('\n============================================================\n');
fprintf('STAGE 1H: BUILD 1.50x CONTROLLED PERTURBATION PILOT\n');
fprintf('6 families x 3 severities = 18 cases\n');
fprintf('============================================================\n');

%% ============================================================
% 1. INPUT / OUTPUT PATHS
% =============================================================

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');

inputMatFile = fullfile( ...
    stage1Folder, ...
    'multiscale_clean', ...
    'case_150', ...
    'case_150.mat');

assert(isfile(inputMatFile), ...
    'Missing clean 1.50x case: %s', inputMatFile);

outputRoot = fullfile(stage1Folder, 'perturbation_pilot_150');

if ~isfolder(outputRoot)
    mkdir(outputRoot);
end

summaryCsvFile = fullfile( ...
    outputRoot, ...
    'perturbation_pilot_150_summary.csv');

summaryReportFile = fullfile( ...
    outputRoot, ...
    'perturbation_pilot_150_report.txt');

summaryPreviewFile = fullfile( ...
    outputRoot, ...
    'perturbation_pilot_150_preview.png');

%% ============================================================
% 2. LOAD CLEAN 1.50x CASE
% =============================================================

S = load(inputMatFile, 'caseData');
cleanCase = S.caseData;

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
    'followupSyntheticRGB', ...
    'followupAreaAchievedCm2'};

for k = 1:numel(requiredFields)
    assert(isfield(cleanCase, requiredFields{k}), ...
        'Clean 1.50x case missing field: %s', requiredFields{k});
end

localFaceIDs = double(cleanCase.localFaceIDs(:));
localArea = double(cleanCase.localAreaCm2(:));
localU = double(cleanCase.localUcm(:));
localV = double(cleanCase.localVcm(:));

baselineMask = logical(cleanCase.baselineMask(:));
followupGTMask = logical(cleanCase.followupGTMask(:));

baselineRGB = double(cleanCase.baselineSyntheticRGB);
cleanFollowupRGB = double(cleanCase.followupSyntheticRGB);

nLocal = numel(localFaceIDs);

assert(size(baselineRGB,1) == nLocal && size(baselineRGB,2) == 3, ...
    'Baseline RGB dimensions are invalid.');

assert(size(cleanFollowupRGB,1) == nLocal && ...
    size(cleanFollowupRGB,2) == 3, ...
    'Follow-up RGB dimensions are invalid.');

assert(numel(localArea) == nLocal, 'localArea size mismatch.');
assert(numel(localU) == nLocal && numel(localV) == nLocal, ...
    'local U/V size mismatch.');

fprintf('Loaded clean 1.50x case.\n');
fprintf('Local faces       : %d\n', nLocal);
fprintf('GT lesion faces   : %d\n', nnz(followupGTMask));
fprintf('GT lesion area    : %.12f cm^2\n\n', ...
    sum(localArea(followupGTMask)));

%% ============================================================
% 3. LOCAL GRAPH FOR BLUR
% =============================================================

fprintf('Building local Delaunay graph for blur perturbation...\n');

DT = delaunayTriangulation(localU, localV);
E = edges(DT);

A = sparse( ...
    [E(:,1); E(:,2)], ...
    [E(:,2); E(:,1)], ...
    1, ...
    nLocal, ...
    nLocal);

degree = full(sum(A, 2));
degree(degree < 1) = 1;

W = spdiags(1 ./ degree, 0, nLocal, nLocal) * A;

%% ============================================================
% 4. PERTURBATION DEFINITIONS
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

% Parameters are intentionally simple, deterministic, and interpretable.
brightnessFactor = [0.90, 0.75, 0.60];

gammaValue = [1.10, 1.30, 1.60];

% Warm colour cast: [R G B] channel gain.
colorGain = [ ...
    1.03 0.99 0.97; ...
    1.08 0.96 0.92; ...
    1.15 0.92 0.85];

noiseSigma = [3, 8, 15];

blurIterations = [1, 3, 6];
blurBlend = 0.50;

% Occlusion radii in local tangent-plane cm.
occlusionRadiusCm = [0.08, 0.14, 0.20];

% Neutral grey occluder. It should not itself look lesion-red.
occlusionRGB = [105, 105, 105];

% Put the occluder partly over the GT lesion edge, not exactly at centre.
gtRadius = sqrt(localU(followupGTMask).^2 + localV(followupGTMask).^2);
gtEquivalentRadius = max(gtRadius);

occlusionCenter = [0.60 * gtEquivalentRadius, 0];

fprintf('GT equivalent local radius: %.6f cm\n', gtEquivalentRadius);
fprintf('Occlusion centre (U,V): %.6f %.6f cm\n\n', ...
    occlusionCenter(1), occlusionCenter(2));

%% ============================================================
% 5. PREALLOCATE SUMMARY
% =============================================================

Family = strings(nCases,1);
Severity = strings(nCases,1);
CaseID = strings(nCases,1);

ParameterText = strings(nCases,1);

MeanAbsRGBChange = zeros(nCases,1);
MedianAbsRGBChange = zeros(nCases,1);
P95AbsRGBChange = zeros(nCases,1);

ChangedObservationFaces = zeros(nCases,1);
OccludedFaces = zeros(nCases,1);

OccludedFaces = zeros(nCases,1);

GTLesionFaces = repmat(nnz(followupGTMask), nCases, 1);
GTLesionArea_cm2 = repmat(sum(localArea(followupGTMask)), nCases, 1);

previewRGB = cell(nCases,1);

previewRGB = cell(nCases,1);

%% ============================================================
% 6. BUILD 18 PERTURBED OBSERVATIONS
% =============================================================

caseIndex = 0;

for familyIndex = 1:nFamilies

    family = families{familyIndex};

    for severityIndex = 1:nSeverities

        caseIndex = caseIndex + 1;

        severity = severityNames{severityIndex};

        caseID = sprintf('%s_%s', family, severity);

        fprintf('\n------------------------------------------------------------\n');
        fprintf('%02d/%02d  %s\n', caseIndex, nCases, caseID);
        fprintf('------------------------------------------------------------\n');

        perturbedRGB = cleanFollowupRGB;
        occlusionMask = false(nLocal,1);
        parameterText = "";

        switch family

            case 'brightness'

                factor = brightnessFactor(severityIndex);

                perturbedRGB = cleanFollowupRGB * factor;

                parameterText = sprintf( ...
                    'multiplicative brightness factor %.3f', ...
                    factor);

            case 'gamma'

                gammaNow = gammaValue(severityIndex);

                normalized = min(max(cleanFollowupRGB / 255, 0), 1);

                perturbedRGB = 255 * ...
                    normalized .^ gammaNow;

                parameterText = sprintf( ...
                    'gamma %.3f', ...
                    gammaNow);

            case 'color_drift'

                gains = colorGain(severityIndex,:);

                perturbedRGB = cleanFollowupRGB .* gains;

                parameterText = sprintf( ...
                    'channel gains [%.3f %.3f %.3f]', ...
                    gains(1), gains(2), gains(3));

            case 'gaussian_noise'

                sigmaNow = noiseSigma(severityIndex);

                % Deterministic per-case noise.
                rng(cfg.randomSeed + 1000 + caseIndex);

                perturbedRGB = cleanFollowupRGB + ...
                    sigmaNow * randn(size(cleanFollowupRGB));

                parameterText = sprintf( ...
                    'Gaussian sigma %.3f intensity units', ...
                    sigmaNow);

            case 'blur'

                nIter = blurIterations(severityIndex);

                perturbedRGB = cleanFollowupRGB;

                for iter = 1:nIter

                    neighbourMean = W * perturbedRGB;

                    perturbedRGB = ...
                        (1 - blurBlend) * perturbedRGB + ...
                        blurBlend * neighbourMean;
                end

                parameterText = sprintf( ...
                    '%d graph smoothing iterations, blend %.3f', ...
                    nIter, blurBlend);

            case 'occlusion'

                radiusNow = occlusionRadiusCm(severityIndex);

                du = localU - occlusionCenter(1);
                dv = localV - occlusionCenter(2);

                occlusionMask = ...
                    sqrt(du.^2 + dv.^2) <= radiusNow;

                perturbedRGB(occlusionMask,:) = ...
                    repmat(occlusionRGB, nnz(occlusionMask), 1);

                parameterText = sprintf( ...
                    'radius %.3f cm, grey RGB [%d %d %d]', ...
                    radiusNow, ...
                    occlusionRGB(1), ...
                    occlusionRGB(2), ...
                    occlusionRGB(3));

            otherwise

                error('Unknown perturbation family: %s', family);
        end

        % Clamp to valid display range.
        perturbedRGB = min(max(perturbedRGB, 0), 255);

        perturbedRGBuint8 = uint8(round(perturbedRGB));

        %% ----------------------------------------------------
        % Perturbation magnitude audit
        % -----------------------------------------------------

        deltaRGB = sqrt(sum( ...
            (double(perturbedRGBuint8) - cleanFollowupRGB).^2, ...
            2));

        meanDelta = mean(deltaRGB);
        medianDelta = median(deltaRGB);
        p95Delta = percentile_base(deltaRGB, 95);

        changedObservationMask = deltaRGB > 0;

        fprintf('Parameter        : %s\n', parameterText);
        fprintf('Mean |deltaRGB|  : %.6f\n', meanDelta);
        fprintf('Median |deltaRGB|: %.6f\n', medianDelta);
        fprintf('P95 |deltaRGB|   : %.6f\n', p95Delta);
        fprintf('Changed faces    : %d\n', nnz(changedObservationMask));

        if strcmp(family, 'occlusion')
            fprintf('Occluded faces   : %d\n', nnz(occlusionMask));
        end

        %% ----------------------------------------------------
        % Save per-case MAT
        % -----------------------------------------------------

        caseFolder = fullfile(outputRoot, caseID);

        if ~isfolder(caseFolder)
            mkdir(caseFolder);
        end

        caseMatFile = fullfile( ...
            caseFolder, ...
            'perturbation_case.mat');

        caseReportFile = fullfile( ...
            caseFolder, ...
            'perturbation_case_report.txt');

        perturbationCase = struct();

        perturbationCase.caseID = caseID;
        perturbationCase.family = family;
        perturbationCase.severity = severity;
        perturbationCase.parameterText = char(parameterText);

        perturbationCase.caseName = cleanCase.caseName;
        perturbationCase.scanBase = cleanCase.scanBase;

        perturbationCase.sourceCleanCaseMat = inputMatFile;

        perturbationCase.localFaceIDs = localFaceIDs;
        perturbationCase.localAreaCm2 = localArea;
        perturbationCase.localUcm = localU;
        perturbationCase.localVcm = localV;

        perturbationCase.baselineMask = baselineMask;
        perturbationCase.followupGTMask = followupGTMask;

        perturbationCase.baselineSyntheticRGB = ...
            uint8(round(baselineRGB));

        perturbationCase.cleanFollowupRGB = ...
            uint8(round(cleanFollowupRGB));

        perturbationCase.perturbedFollowupRGB = ...
            perturbedRGBuint8;

        perturbationCase.occlusionMask = ...
            occlusionMask;

        perturbationCase.meanAbsRGBChange = meanDelta;
        perturbationCase.medianAbsRGBChange = medianDelta;
        perturbationCase.p95AbsRGBChange = p95Delta;

        perturbationCase.createdTime = char(datetime( ...
            'now', ...
            'Format', 'yyyy-MM-dd HH:mm:ss'));

        save(caseMatFile, 'perturbationCase', '-v7.3');

        %% ----------------------------------------------------
        % Save per-case report
        % -----------------------------------------------------

        fid = fopen(caseReportFile, 'wt');

        if fid == -1
            error('Could not write report: %s', caseReportFile);
        end

        fprintf(fid, 'PERTURBATION PILOT CASE REPORT\n');
        fprintf(fid, 'Generated: %s\n', perturbationCase.createdTime);
        fprintf(fid, 'Case ID: %s\n', caseID);
        fprintf(fid, 'Family: %s\n', family);
        fprintf(fid, 'Severity: %s\n', severity);
        fprintf(fid, 'Parameter: %s\n\n', parameterText);

        fprintf(fid, 'GT lesion faces: %d\n', nnz(followupGTMask));
        fprintf(fid, 'GT lesion area cm^2: %.12f\n\n', ...
            sum(localArea(followupGTMask)));

        fprintf(fid, 'Mean |deltaRGB|: %.12f\n', meanDelta);
        fprintf(fid, 'Median |deltaRGB|: %.12f\n', medianDelta);
        fprintf(fid, 'P95 |deltaRGB|: %.12f\n', p95Delta);
        fprintf(fid, 'Changed observation faces: %d\n', ...
            nnz(changedObservationMask));
        fprintf(fid, 'Occluded faces: %d\n\n', nnz(occlusionMask));

        fprintf(fid, 'MAT: %s\n', caseMatFile);

        fclose(fid);

        %% ----------------------------------------------------
        % Summary
        % -----------------------------------------------------

        Family(caseIndex) = string(family);
        Severity(caseIndex) = string(severity);
        CaseID(caseIndex) = string(caseID);

        ParameterText(caseIndex) = string(parameterText);

        MeanAbsRGBChange(caseIndex) = meanDelta;
        MedianAbsRGBChange(caseIndex) = medianDelta;
        P95AbsRGBChange(caseIndex) = p95Delta;

        ChangedObservationFaces(caseIndex) = ...
            nnz(changedObservationMask);

        OccludedFaces(caseIndex) = ...
            nnz(occlusionMask);

        previewRGB{caseIndex} = perturbedRGBuint8;
    end
end

%% ============================================================
% 7. SAVE SUMMARY TABLE
% =============================================================

summaryTable = table( ...
    CaseID, ...
    Family, ...
    Severity, ...
    ParameterText, ...
    GTLesionFaces, ...
    GTLesionArea_cm2, ...
    MeanAbsRGBChange, ...
    MedianAbsRGBChange, ...
    P95AbsRGBChange, ...
    ChangedObservationFaces, ...
    OccludedFaces);

writetable(summaryTable, summaryCsvFile);

%% ============================================================
% 8. 6 x 3 PREVIEW
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Perturbation pilot 1.50x', ...
    'NumberTitle', 'off', ...
    'Position', [50 40 1900 1550]);

tiledlayout(fig, nFamilies, nSeverities, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

for familyIndex = 1:nFamilies

    for severityIndex = 1:nSeverities

        idx = (familyIndex - 1) * nSeverities + severityIndex;

        ax = nexttile;

        RGB = double(previewRGB{idx}) / 255;

        scatter(ax, ...
            localU, ...
            localV, ...
            6, ...
            RGB, ...
            'filled');

        hold(ax, 'on');

        scatter(ax, ...
            localU(followupGTMask), ...
            localV(followupGTMask), ...
            6, ...
            'o', ...
            'MarkerEdgeColor', [0.85 0.10 0.10], ...
            'LineWidth', 0.35);

        axis(ax, 'equal');
        grid(ax, 'off');

        xticks(ax, []);
        yticks(ax, []);

        if severityIndex == 1
            ylabel(ax, families{familyIndex}, ...
                'Interpreter', 'none');
        end

        if familyIndex == 1
            title(ax, severityNames{severityIndex});
        end
    end
end

sgtitle(fig, ...
    '1.50x follow-up under 18 controlled acquisition perturbations');

exportgraphics(fig, summaryPreviewFile, 'Resolution', 180);
close(fig);

%% ============================================================
% 9. SUMMARY REPORT
% =============================================================

fid = fopen(summaryReportFile, 'wt');

if fid == -1
    error('Could not write summary report: %s', summaryReportFile);
end

fprintf(fid, 'PERTURBATION PILOT 1.50x SUMMARY\n');
fprintf(fid, 'Generated: %s\n', ...
    char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));
fprintf(fid, 'Case: %s\n', cleanCase.caseName);
fprintf(fid, 'Scan: %s\n\n', cleanCase.scanBase);

fprintf(fid, 'Fixed biological state: clean 1.50x GT\n');
fprintf(fid, 'GT lesion faces: %d\n', nnz(followupGTMask));
fprintf(fid, 'GT lesion area cm^2: %.12f\n\n', ...
    sum(localArea(followupGTMask)));

fprintf(fid, 'Purpose:\n');
fprintf(fid, ['  Small pilot to determine whether controlled acquisition ' ...
    'perturbations create a useful difficulty gradient before scaling ' ...
    'to all six area multipliers and multiple surfaces.\n\n']);

for i = 1:nCases

    fprintf(fid, '[%s]\n', char(CaseID(i)));
    fprintf(fid, '  family: %s\n', char(Family(i)));
    fprintf(fid, '  severity: %s\n', char(Severity(i)));
    fprintf(fid, '  parameter: %s\n', char(ParameterText(i)));
    fprintf(fid, '  mean |deltaRGB|: %.9f\n', MeanAbsRGBChange(i));
    fprintf(fid, '  median |deltaRGB|: %.9f\n', MedianAbsRGBChange(i));
    fprintf(fid, '  p95 |deltaRGB|: %.9f\n', P95AbsRGBChange(i));
    fprintf(fid, '  changed observation faces: %d\n', ...
        ChangedObservationFaces(i));
    fprintf(fid, '  occluded faces: %d\n\n', OccludedFaces(i));
end

fprintf(fid, 'Summary CSV: %s\n', summaryCsvFile);
fprintf(fid, 'Preview: %s\n', summaryPreviewFile);

fclose(fid);

%% ============================================================
% 10. FINAL OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('PERTURBATION PILOT CASES SAVED\n');
fprintf('============================================================\n');

disp(summaryTable);

fprintf('Summary CSV   : %s\n', summaryCsvFile);
fprintf('Summary report: %s\n', summaryReportFile);
fprintf('Preview       : %s\n', summaryPreviewFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf(['Inspect the 18 perturbation observations before running ' ...
    'Blind/Prior/Temporal recovery.\n']);

end

%% ============================================================
% LOCAL FUNCTION
% =============================================================

function value = percentile_base(x, percentile)
% Toolbox-free percentile with linear interpolation.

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

position = 1 + ...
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
