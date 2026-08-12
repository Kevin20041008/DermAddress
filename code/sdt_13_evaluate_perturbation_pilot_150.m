function resultsTable = sdt_13_evaluate_perturbation_pilot_150()
%SDT_13_EVALUATE_PERTURBATION_PILOT_150
% Quantitatively evaluate Blind / Prior / Temporal on the 18 controlled
% perturbation cases from the fixed 1.50x follow-up.
%
% Metrics
% -------
% - Predicted 3-D surface area (cm^2)
% - Relative area error
% - Area-weighted Dice
% - Area-weighted Jaccard
% - Area-weighted recall
% - Area-weighted precision
% - Different-face count (XOR)
% - Symmetric mean boundary distance in local tangent plane (cm)
% - Runtime
%
% Summaries
% ---------
% 1) Full 54-row table = 18 cases x 3 methods
% 2) Method summary across all 18 perturbations
% 3) Family x method summary across 3 severities
% 4) Severe-only summary for fast pilot interpretation
%
% No Statistics and Machine Learning Toolbox is required.
%
% IMPORTANT INTERPRETATION
% ------------------------
% This evaluates the CURRENT raw recovery definitions exactly as run in
% sdt_12. It does not modify or normalize them after seeing the results.
% The goal is to diagnose failure modes before deciding whether a simple
% acquisition-normalization / quality-aware refinement is warranted.
%
% Outputs
% -------
% <scanWorkFolder>/stage1/perturbation_evaluation_pilot_150/
%   perturbation_pilot_metrics.csv
%   perturbation_pilot_method_summary.csv
%   perturbation_pilot_family_method_summary.csv
%   perturbation_pilot_severe_summary.csv
%   perturbation_pilot_evaluation_report.txt
%   perturbation_pilot_dice_preview.png
%   perturbation_pilot_area_error_preview.png
%
% Next step:
%   inspect the failure pattern before scaling to all multipliers/surfaces.

clc;
close all;

cfg = sdt_config();

fprintf('\n============================================================\n');
fprintf('STAGE 1J: EVALUATE PERTURBATION PILOT RECOVERY\n');
fprintf('18 perturbations x 3 methods = 54 evaluations\n');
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
methodNames = {'Blind','Prior','Temporal'};

nFamilies = numel(families);
nSeverities = numel(severityNames);
nMethods = numel(methodNames);

nCases = nFamilies * nSeverities;
nRows = nCases * nMethods;

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');

perturbationRoot = fullfile( ...
    stage1Folder, ...
    'perturbation_pilot_150');

recoveryRoot = fullfile( ...
    stage1Folder, ...
    'perturbation_recovery_pilot_150');

assert(isfolder(perturbationRoot), ...
    'Missing perturbation folder: %s', perturbationRoot);

assert(isfolder(recoveryRoot), ...
    'Missing recovery folder: %s', recoveryRoot);

outputFolder = fullfile( ...
    stage1Folder, ...
    'perturbation_evaluation_pilot_150');

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

metricsCsvFile = fullfile( ...
    outputFolder, ...
    'perturbation_pilot_metrics.csv');

methodSummaryCsvFile = fullfile( ...
    outputFolder, ...
    'perturbation_pilot_method_summary.csv');

familySummaryCsvFile = fullfile( ...
    outputFolder, ...
    'perturbation_pilot_family_method_summary.csv');

severeSummaryCsvFile = fullfile( ...
    outputFolder, ...
    'perturbation_pilot_severe_summary.csv');

reportFile = fullfile( ...
    outputFolder, ...
    'perturbation_pilot_evaluation_report.txt');

dicePreviewFile = fullfile( ...
    outputFolder, ...
    'perturbation_pilot_dice_preview.png');

areaPreviewFile = fullfile( ...
    outputFolder, ...
    'perturbation_pilot_area_error_preview.png');

%% ============================================================
% 2. PREALLOCATE FULL RESULT COLUMNS
% =============================================================

CaseID = strings(nRows,1);
Family = strings(nRows,1);
Severity = strings(nRows,1);
SeverityLevel = zeros(nRows,1);
Method = strings(nRows,1);

GTFaces = zeros(nRows,1);
PredFaces = zeros(nRows,1);
DifferentFaces = zeros(nRows,1);

GTArea_cm2 = zeros(nRows,1);
PredArea_cm2 = zeros(nRows,1);
RelativeAreaError = zeros(nRows,1);

DiceArea = zeros(nRows,1);
JaccardArea = zeros(nRows,1);
RecallArea = zeros(nRows,1);
PrecisionArea = zeros(nRows,1);

BoundaryMeanSymmetricError_cm = zeros(nRows,1);
Runtime_s = zeros(nRows,1);

rowIndex = 0;

%% ============================================================
% 3. EVALUATE 18 CASES x 3 METHODS
% =============================================================

for familyIndex = 1:nFamilies

    family = families{familyIndex};

    for severityIndex = 1:nSeverities

        severity = severityNames{severityIndex};
        caseID = sprintf('%s_%s', family, severity);

        perturbationMatFile = fullfile( ...
            perturbationRoot, ...
            caseID, ...
            'perturbation_case.mat');

        recoveryMatFile = fullfile( ...
            recoveryRoot, ...
            caseID, ...
            'recovery.mat');

        assert(isfile(perturbationMatFile), ...
            'Missing perturbation MAT: %s', perturbationMatFile);

        assert(isfile(recoveryMatFile), ...
            'Missing recovery MAT: %s', recoveryMatFile);

        Sp = load(perturbationMatFile, 'perturbationCase');
        Sr = load(recoveryMatFile, 'recovery');

        P = Sp.perturbationCase;
        R = Sr.recovery;

        localArea = double(P.localAreaCm2(:));
        localU = double(P.localUcm(:));
        localV = double(P.localVcm(:));

        gtMask = logical(P.followupGTMask(:));

        blindMask = logical(R.blindMask(:));
        priorMask = logical(R.priorMask(:));
        temporalMask = logical(R.temporalMask(:));

        predMasks = { ...
            blindMask, ...
            priorMask, ...
            temporalMask};

        runtimes = [ ...
            R.runtimeSeconds.blind, ...
            R.runtimeSeconds.prior, ...
            R.runtimeSeconds.temporal];

        nLocal = numel(localArea);

        assert(numel(gtMask) == nLocal, ...
            'GT length mismatch: %s', caseID);

        for m = 1:nMethods
            assert(numel(predMasks{m}) == nLocal, ...
                'Prediction length mismatch: %s / %s', ...
                caseID, methodNames{m});
        end

        %% ----------------------------------------------------
        % Graph for boundary extraction
        % -----------------------------------------------------

        DT = delaunayTriangulation(localU, localV);
        E = edges(DT);
        G = graph(E(:,1), E(:,2));

        gtBoundary = boundary_mask_from_graph(gtMask, G);
        gtArea = sum(localArea(gtMask));

        fprintf('\n%-26s | GT faces %d | GT area %.6f cm^2\n', ...
            caseID, nnz(gtMask), gtArea);

        %% ----------------------------------------------------
        % Three methods
        % -----------------------------------------------------

        for methodIndex = 1:nMethods

            rowIndex = rowIndex + 1;

            predMask = predMasks{methodIndex};

            predArea = sum(localArea(predMask));

            intersectionArea = ...
                sum(localArea(predMask & gtMask));

            unionArea = ...
                sum(localArea(predMask | gtMask));

            relativeAreaError = ...
                abs(predArea - gtArea) / max(gtArea, eps);

            diceA = ...
                2 * intersectionArea / ...
                max(predArea + gtArea, eps);

            jaccardA = ...
                intersectionArea / ...
                max(unionArea, eps);

            recallA = ...
                intersectionArea / ...
                max(gtArea, eps);

            precisionA = ...
                intersectionArea / ...
                max(predArea, eps);

            xorFaces = ...
                nnz(xor(predMask, gtMask));

            predBoundary = ...
                boundary_mask_from_graph(predMask, G);

            boundaryError = ...
                symmetric_boundary_distance( ...
                    localU, ...
                    localV, ...
                    predBoundary, ...
                    gtBoundary);

            CaseID(rowIndex) = string(caseID);
            Family(rowIndex) = string(family);
            Severity(rowIndex) = string(severity);
            SeverityLevel(rowIndex) = severityIndex;
            Method(rowIndex) = string(methodNames{methodIndex});

            GTFaces(rowIndex) = nnz(gtMask);
            PredFaces(rowIndex) = nnz(predMask);
            DifferentFaces(rowIndex) = xorFaces;

            GTArea_cm2(rowIndex) = gtArea;
            PredArea_cm2(rowIndex) = predArea;
            RelativeAreaError(rowIndex) = relativeAreaError;

            DiceArea(rowIndex) = diceA;
            JaccardArea(rowIndex) = jaccardA;
            RecallArea(rowIndex) = recallA;
            PrecisionArea(rowIndex) = precisionA;

            BoundaryMeanSymmetricError_cm(rowIndex) = ...
                boundaryError;

            Runtime_s(rowIndex) = runtimes(methodIndex);

            fprintf(['  %-8s | pred %5d | XOR %5d | ' ...
                'area err %8.3f%% | Dice %.4f | Jaccard %.4f | ' ...
                'boundary %.5f cm\n'], ...
                methodNames{methodIndex}, ...
                nnz(predMask), ...
                xorFaces, ...
                100 * relativeAreaError, ...
                diceA, ...
                jaccardA, ...
                boundaryError);
        end
    end
end

%% ============================================================
% 4. SAVE FULL 54-ROW TABLE
% =============================================================

resultsTable = table( ...
    CaseID, ...
    Family, ...
    Severity, ...
    SeverityLevel, ...
    Method, ...
    GTFaces, ...
    PredFaces, ...
    DifferentFaces, ...
    GTArea_cm2, ...
    PredArea_cm2, ...
    RelativeAreaError, ...
    DiceArea, ...
    JaccardArea, ...
    RecallArea, ...
    PrecisionArea, ...
    BoundaryMeanSymmetricError_cm, ...
    Runtime_s);

writetable(resultsTable, metricsCsvFile);

%% ============================================================
% 5. OVERALL METHOD SUMMARY
% =============================================================

MethodSummary = strings(nMethods,1);

MeanDiceArea = zeros(nMethods,1);
MedianDiceArea = zeros(nMethods,1);
MinDiceArea = zeros(nMethods,1);

MeanJaccardArea = zeros(nMethods,1);
MedianJaccardArea = zeros(nMethods,1);
MinJaccardArea = zeros(nMethods,1);

MeanRelativeAreaError = zeros(nMethods,1);
MedianRelativeAreaError = zeros(nMethods,1);
MaxRelativeAreaError = zeros(nMethods,1);

MeanBoundaryError_cm = zeros(nMethods,1);
MedianBoundaryError_cm = zeros(nMethods,1);
MaxBoundaryError_cm = zeros(nMethods,1);

TotalDifferentFaces = zeros(nMethods,1);

MeanRuntime_s = zeros(nMethods,1);
MedianRuntime_s = zeros(nMethods,1);

% Diagnostic success thresholds for the pilot only.
% These are not positioned as universal clinical thresholds.
NumDiceGE090 = zeros(nMethods,1);
NumDiceGE095 = zeros(nMethods,1);

for methodIndex = 1:nMethods

    method = string(methodNames{methodIndex});
    idx = resultsTable.Method == method;

    MethodSummary(methodIndex) = method;

    x = resultsTable.DiceArea(idx);
    MeanDiceArea(methodIndex) = mean(x);
    MedianDiceArea(methodIndex) = median(x);
    MinDiceArea(methodIndex) = min(x);
    NumDiceGE090(methodIndex) = sum(x >= 0.90);
    NumDiceGE095(methodIndex) = sum(x >= 0.95);

    x = resultsTable.JaccardArea(idx);
    MeanJaccardArea(methodIndex) = mean(x);
    MedianJaccardArea(methodIndex) = median(x);
    MinJaccardArea(methodIndex) = min(x);

    x = resultsTable.RelativeAreaError(idx);
    MeanRelativeAreaError(methodIndex) = mean(x);
    MedianRelativeAreaError(methodIndex) = median(x);
    MaxRelativeAreaError(methodIndex) = max(x);

    x = resultsTable.BoundaryMeanSymmetricError_cm(idx);
    MeanBoundaryError_cm(methodIndex) = mean_ignore_nan(x);
    MedianBoundaryError_cm(methodIndex) = median_ignore_nan(x);
    MaxBoundaryError_cm(methodIndex) = max_ignore_nan(x);

    TotalDifferentFaces(methodIndex) = ...
        sum(resultsTable.DifferentFaces(idx));

    x = resultsTable.Runtime_s(idx);
    MeanRuntime_s(methodIndex) = mean(x);
    MedianRuntime_s(methodIndex) = median(x);
end

methodSummaryTable = table( ...
    MethodSummary, ...
    MeanDiceArea, ...
    MedianDiceArea, ...
    MinDiceArea, ...
    MeanJaccardArea, ...
    MedianJaccardArea, ...
    MinJaccardArea, ...
    MeanRelativeAreaError, ...
    MedianRelativeAreaError, ...
    MaxRelativeAreaError, ...
    MeanBoundaryError_cm, ...
    MedianBoundaryError_cm, ...
    MaxBoundaryError_cm, ...
    TotalDifferentFaces, ...
    NumDiceGE090, ...
    NumDiceGE095, ...
    MeanRuntime_s, ...
    MedianRuntime_s);

writetable(methodSummaryTable, methodSummaryCsvFile);

%% ============================================================
% 6. FAMILY x METHOD SUMMARY
% =============================================================

nFamilyRows = nFamilies * nMethods;

FamilySummary = strings(nFamilyRows,1);
MethodFamilySummary = strings(nFamilyRows,1);

MeanDiceFamily = zeros(nFamilyRows,1);
MinDiceFamily = zeros(nFamilyRows,1);

MeanJaccardFamily = zeros(nFamilyRows,1);
MinJaccardFamily = zeros(nFamilyRows,1);

MeanAreaErrorFamily = zeros(nFamilyRows,1);
MaxAreaErrorFamily = zeros(nFamilyRows,1);

MeanBoundaryErrorFamily_cm = zeros(nFamilyRows,1);
MaxBoundaryErrorFamily_cm = zeros(nFamilyRows,1);

familyRow = 0;

for familyIndex = 1:nFamilies

    family = string(families{familyIndex});

    for methodIndex = 1:nMethods

        familyRow = familyRow + 1;

        method = string(methodNames{methodIndex});

        idx = ...
            resultsTable.Family == family & ...
            resultsTable.Method == method;

        FamilySummary(familyRow) = family;
        MethodFamilySummary(familyRow) = method;

        x = resultsTable.DiceArea(idx);
        MeanDiceFamily(familyRow) = mean(x);
        MinDiceFamily(familyRow) = min(x);

        x = resultsTable.JaccardArea(idx);
        MeanJaccardFamily(familyRow) = mean(x);
        MinJaccardFamily(familyRow) = min(x);

        x = resultsTable.RelativeAreaError(idx);
        MeanAreaErrorFamily(familyRow) = mean(x);
        MaxAreaErrorFamily(familyRow) = max(x);

        x = resultsTable.BoundaryMeanSymmetricError_cm(idx);
        MeanBoundaryErrorFamily_cm(familyRow) = mean_ignore_nan(x);
        MaxBoundaryErrorFamily_cm(familyRow) = max_ignore_nan(x);
    end
end

familyMethodSummaryTable = table( ...
    FamilySummary, ...
    MethodFamilySummary, ...
    MeanDiceFamily, ...
    MinDiceFamily, ...
    MeanJaccardFamily, ...
    MinJaccardFamily, ...
    MeanAreaErrorFamily, ...
    MaxAreaErrorFamily, ...
    MeanBoundaryErrorFamily_cm, ...
    MaxBoundaryErrorFamily_cm);

writetable(familyMethodSummaryTable, familySummaryCsvFile);

%% ============================================================
% 7. SEVERE-ONLY SUMMARY
% =============================================================

severeIdx = resultsTable.Severity == "severe";

severeSummaryTable = resultsTable( ...
    severeIdx, ...
    { ...
        'Family', ...
        'Method', ...
        'PredFaces', ...
        'DifferentFaces', ...
        'RelativeAreaError', ...
        'DiceArea', ...
        'JaccardArea', ...
        'RecallArea', ...
        'PrecisionArea', ...
        'BoundaryMeanSymmetricError_cm'});

writetable(severeSummaryTable, severeSummaryCsvFile);

%% ============================================================
% 8. DICE PREVIEW: ONE PANEL PER FAMILY
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Perturbation pilot Dice', ...
    'NumberTitle', 'off', ...
    'Position', [70 70 1750 1000]);

tiledlayout(fig, 2, 3, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

for familyIndex = 1:nFamilies

    ax = nexttile;
    hold(ax, 'on');

    family = string(families{familyIndex});

    for methodIndex = 1:nMethods

        method = string(methodNames{methodIndex});

        idx = ...
            resultsTable.Family == family & ...
            resultsTable.Method == method;

        [severityOrder, sortIdx] = ...
            sort(resultsTable.SeverityLevel(idx));

        y = resultsTable.DiceArea(idx);
        y = y(sortIdx);

        plot(ax, ...
            severityOrder, ...
            y, ...
            '-o', ...
            'LineWidth', 1.3, ...
            'DisplayName', char(method));
    end

    xlim(ax, [0.8 3.2]);
    ylim(ax, [0 1.05]);

    xticks(ax, [1 2 3]);
    xticklabels(ax, severityNames);

    xlabel(ax, 'Severity');
    ylabel(ax, 'Area-weighted Dice');

    title(ax, char(family), ...
        'Interpreter', 'none');

    grid(ax, 'on');

    if familyIndex == 1
        legend(ax, 'Location', 'best');
    end

    try
        axtoolbar(ax, {});
    catch
    end
end

sgtitle(fig, ...
    'Perturbation pilot: Dice versus perturbation severity');

exportgraphics(fig, ...
    dicePreviewFile, ...
    'Resolution', 220);

close(fig);

%% ============================================================
% 9. AREA ERROR PREVIEW
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Perturbation pilot area error', ...
    'NumberTitle', 'off', ...
    'Position', [70 70 1750 1000]);

tiledlayout(fig, 2, 3, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

for familyIndex = 1:nFamilies

    ax = nexttile;
    hold(ax, 'on');

    family = string(families{familyIndex});

    for methodIndex = 1:nMethods

        method = string(methodNames{methodIndex});

        idx = ...
            resultsTable.Family == family & ...
            resultsTable.Method == method;

        [severityOrder, sortIdx] = ...
            sort(resultsTable.SeverityLevel(idx));

        y = ...
            100 * resultsTable.RelativeAreaError(idx);

        y = y(sortIdx);

        plot(ax, ...
            severityOrder, ...
            y, ...
            '-o', ...
            'LineWidth', 1.3, ...
            'DisplayName', char(method));
    end

    xlim(ax, [0.8 3.2]);

    xticks(ax, [1 2 3]);
    xticklabels(ax, severityNames);

    xlabel(ax, 'Severity');
    ylabel(ax, 'Relative area error (%)');

    title(ax, char(family), ...
        'Interpreter', 'none');

    grid(ax, 'on');

    if familyIndex == 1
        legend(ax, 'Location', 'best');
    end

    try
        axtoolbar(ax, {});
    catch
    end
end

sgtitle(fig, ...
    'Perturbation pilot: relative area error versus severity');

exportgraphics(fig, ...
    areaPreviewFile, ...
    'Resolution', 220);

close(fig);

%% ============================================================
% 10. REPORT
% =============================================================

fid = fopen(reportFile, 'wt');

if fid == -1
    error('Could not write report: %s', reportFile);
end

fprintf(fid, 'PERTURBATION PILOT 1.50x EVALUATION REPORT\n');
fprintf(fid, 'Generated: %s\n\n', ...
    char(datetime('now', ...
    'Format', 'yyyy-MM-dd HH:mm:ss')));

fprintf(fid, ['This report evaluates the raw recovery definitions exactly ' ...
    'as generated in sdt_12.\n']);
fprintf(fid, ['No post-hoc photometric normalization or parameter adjustment ' ...
    'has been applied.\n\n']);

fprintf(fid, '============================================================\n');
fprintf(fid, 'OVERALL METHOD SUMMARY\n');
fprintf(fid, '============================================================\n\n');

for m = 1:height(methodSummaryTable)

    fprintf(fid, '%s\n', ...
        char(methodSummaryTable.MethodSummary(m)));

    fprintf(fid, '  Mean Dice: %.9f\n', ...
        methodSummaryTable.MeanDiceArea(m));

    fprintf(fid, '  Median Dice: %.9f\n', ...
        methodSummaryTable.MedianDiceArea(m));

    fprintf(fid, '  Minimum Dice: %.9f\n', ...
        methodSummaryTable.MinDiceArea(m));

    fprintf(fid, '  Mean Jaccard: %.9f\n', ...
        methodSummaryTable.MeanJaccardArea(m));

    fprintf(fid, '  Mean relative area error: %.9f\n', ...
        methodSummaryTable.MeanRelativeAreaError(m));

    fprintf(fid, '  Median relative area error: %.9f\n', ...
        methodSummaryTable.MedianRelativeAreaError(m));

    fprintf(fid, '  Maximum relative area error: %.9f\n', ...
        methodSummaryTable.MaxRelativeAreaError(m));

    fprintf(fid, '  Mean boundary error cm: %.9f\n', ...
        methodSummaryTable.MeanBoundaryError_cm(m));

    fprintf(fid, '  Total different faces: %d\n', ...
        methodSummaryTable.TotalDifferentFaces(m));

    fprintf(fid, '  Dice >= 0.90 cases: %d / %d\n', ...
        methodSummaryTable.NumDiceGE090(m), ...
        nCases);

    fprintf(fid, '  Dice >= 0.95 cases: %d / %d\n\n', ...
        methodSummaryTable.NumDiceGE095(m), ...
        nCases);
end

fprintf(fid, '============================================================\n');
fprintf(fid, 'FAMILY x METHOD SUMMARY\n');
fprintf(fid, '============================================================\n\n');

for r = 1:height(familyMethodSummaryTable)

    fprintf(fid, '%s / %s\n', ...
        char(familyMethodSummaryTable.FamilySummary(r)), ...
        char(familyMethodSummaryTable.MethodFamilySummary(r)));

    fprintf(fid, '  Mean Dice: %.9f\n', ...
        familyMethodSummaryTable.MeanDiceFamily(r));

    fprintf(fid, '  Minimum Dice: %.9f\n', ...
        familyMethodSummaryTable.MinDiceFamily(r));

    fprintf(fid, '  Mean relative area error: %.9f\n', ...
        familyMethodSummaryTable.MeanAreaErrorFamily(r));

    fprintf(fid, '  Maximum relative area error: %.9f\n\n', ...
        familyMethodSummaryTable.MaxAreaErrorFamily(r));
end

fprintf(fid, 'Metrics CSV: %s\n', metricsCsvFile);
fprintf(fid, 'Method summary CSV: %s\n', methodSummaryCsvFile);
fprintf(fid, 'Family-method summary CSV: %s\n', familySummaryCsvFile);
fprintf(fid, 'Severe summary CSV: %s\n', severeSummaryCsvFile);
fprintf(fid, 'Dice preview: %s\n', dicePreviewFile);
fprintf(fid, 'Area-error preview: %s\n', areaPreviewFile);

fclose(fid);

%% ============================================================
% 11. FINAL CONSOLE OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('PERTURBATION PILOT EVALUATION COMPLETE\n');
fprintf('============================================================\n\n');

fprintf('OVERALL METHOD SUMMARY\n');
disp(methodSummaryTable);

fprintf('\nFAMILY x METHOD SUMMARY\n');
disp(familyMethodSummaryTable);

fprintf('\nSEVERE-ONLY CASES\n');
disp(severeSummaryTable);

fprintf('Metrics CSV          : %s\n', metricsCsvFile);
fprintf('Method summary CSV   : %s\n', methodSummaryCsvFile);
fprintf('Family summary CSV   : %s\n', familySummaryCsvFile);
fprintf('Severe summary CSV   : %s\n', severeSummaryCsvFile);
fprintf('Report               : %s\n', reportFile);
fprintf('Dice preview         : %s\n', dicePreviewFile);
fprintf('Area-error preview   : %s\n', areaPreviewFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf(['Use these results to decide whether the raw methods are adequate ' ...
    'or whether a simple stable-address-based acquisition normalization ' ...
    'should be tested before scaling the experiment.\n']);

end

%% ============================================================
% LOCAL FUNCTIONS
% =============================================================

function boundaryMask = boundary_mask_from_graph(mask, G)

mask = logical(mask(:));
boundaryMask = false(size(mask));

inside = find(mask);

for k = 1:numel(inside)

    idx = inside(k);
    n = neighbors(G, idx);

    if isempty(n) || any(~mask(n))
        boundaryMask(idx) = true;
    end
end

end

function distanceValue = symmetric_boundary_distance( ...
    U, ...
    V, ...
    predBoundary, ...
    gtBoundary)

predBoundary = logical(predBoundary(:));
gtBoundary = logical(gtBoundary(:));

predPoints = [ ...
    U(predBoundary), ...
    V(predBoundary)];

gtPoints = [ ...
    U(gtBoundary), ...
    V(gtBoundary)];

if isempty(predPoints) || isempty(gtPoints)
    distanceValue = NaN;
    return;
end

if isequal(predBoundary, gtBoundary)
    distanceValue = 0;
    return;
end

dPredToGT = nearest_distance_base( ...
    predPoints, ...
    gtPoints);

dGTToPred = nearest_distance_base( ...
    gtPoints, ...
    predPoints);

distanceValue = ...
    0.5 * ...
    (mean(dPredToGT) + mean(dGTToPred));

end

function dmin = nearest_distance_base(A, B)
% Toolbox-free nearest Euclidean distance from every row of A to rows of B.

nA = size(A,1);
nB = size(B,1);

dmin = inf(nA,1);

blockA = 500;
blockB = 1000;

for a0 = 1:blockA:nA

    a1 = min(a0 + blockA - 1, nA);
    Ablock = A(a0:a1,:);

    best = inf(size(Ablock,1),1);

    for b0 = 1:blockB:nB

        b1 = min(b0 + blockB - 1, nB);
        Bblock = B(b0:b1,:);

        dx = ...
            Ablock(:,1) - ...
            Bblock(:,1).';

        dy = ...
            Ablock(:,2) - ...
            Bblock(:,2).';

        d2 = dx.^2 + dy.^2;

        best = ...
            min(best, min(d2, [], 2));
    end

    dmin(a0:a1) = sqrt(best);
end

end

function y = mean_ignore_nan(x)

x = x(isfinite(x));

if isempty(x)
    y = NaN;
else
    y = mean(x);
end

end

function y = median_ignore_nan(x)

x = x(isfinite(x));

if isempty(x)
    y = NaN;
else
    y = median(x);
end

end

function y = max_ignore_nan(x)

x = x(isfinite(x));

if isempty(x)
    y = NaN;
else
    y = max(x);
end

end
