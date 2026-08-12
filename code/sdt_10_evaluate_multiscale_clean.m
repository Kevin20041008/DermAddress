function resultsTable = sdt_10_evaluate_multiscale_clean()
%SDT_10_EVALUATE_MULTISCALE_CLEAN
% Quantitatively evaluate Blind / Prior / Temporal on the six CLEAN
% multiscale cases:
%
%   0.75x, 0.90x, 1.10x, 1.25x, 1.50x, 2.00x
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
% No Statistics and Machine Learning Toolbox is required.
%
% Outputs
% -------
% <scanWorkFolder>/stage1/multiscale_evaluation_clean/
%   multiscale_clean_metrics.csv
%   multiscale_clean_method_summary.csv
%   multiscale_clean_evaluation_report.txt
%   multiscale_clean_metrics_preview.png
%   multiscale_clean_mask_preview.png
%
% This step is intended as a CLEAN sanity/consistency evaluation, not as
% evidence of superiority under realistic acquisition perturbations.

clc;
close all;

cfg = sdt_config();

fprintf('\n============================================================\n');
fprintf('STAGE 1G: EVALUATE MULTISCALE CLEAN RECOVERY\n');
fprintf('============================================================\n');

%% ============================================================
% 1. PATHS / CASES
% =============================================================

caseCodes = {'075','090','110','125','150','200'};
nCases = numel(caseCodes);

methodNames = {'Blind','Prior','Temporal'};
nMethods = numel(methodNames);

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');
caseRoot = fullfile(stage1Folder, 'multiscale_clean');
recoveryRoot = fullfile(stage1Folder, 'multiscale_recovery_clean');

assert(isfolder(caseRoot), ...
    'Missing multiscale case folder: %s', caseRoot);

assert(isfolder(recoveryRoot), ...
    'Missing multiscale recovery folder: %s', recoveryRoot);

outputFolder = fullfile(stage1Folder, 'multiscale_evaluation_clean');

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

metricsCsvFile = fullfile(outputFolder, ...
    'multiscale_clean_metrics.csv');

methodSummaryCsvFile = fullfile(outputFolder, ...
    'multiscale_clean_method_summary.csv');

reportFile = fullfile(outputFolder, ...
    'multiscale_clean_evaluation_report.txt');

metricsPreviewFile = fullfile(outputFolder, ...
    'multiscale_clean_metrics_preview.png');

maskPreviewFile = fullfile(outputFolder, ...
    'multiscale_clean_mask_preview.png');

%% ============================================================
% 2. PREALLOCATE RESULT TABLE COLUMNS
% =============================================================

nRows = nCases * nMethods;

CaseCode = strings(nRows,1);
Direction = strings(nRows,1);
RequestedMultiplier = zeros(nRows,1);
AchievedMultiplier = zeros(nRows,1);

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

% Keep masks for overview.
previewU = cell(nCases,1);
previewV = cell(nCases,1);
previewRGB = cell(nCases,1);
previewGT = cell(nCases,1);
previewBlind = cell(nCases,1);
previewPrior = cell(nCases,1);
previewTemporal = cell(nCases,1);

%% ============================================================
% 3. LOOP THROUGH CASES
% =============================================================

rowIndex = 0;

for caseIndex = 1:nCases

    code = caseCodes{caseIndex};

    caseMatFile = fullfile( ...
        caseRoot, ...
        ['case_' code], ...
        ['case_' code '.mat']);

    recoveryMatFile = fullfile( ...
        recoveryRoot, ...
        ['case_' code], ...
        ['recovery_' code '.mat']);

    assert(isfile(caseMatFile), ...
        'Missing case MAT: %s', caseMatFile);

    assert(isfile(recoveryMatFile), ...
        'Missing recovery MAT: %s', recoveryMatFile);

    Sc = load(caseMatFile, 'caseData');
    Sr = load(recoveryMatFile, 'recovery');

    caseData = Sc.caseData;
    recovery = Sr.recovery;

    localArea = double(caseData.localAreaCm2(:));
    localU = double(caseData.localUcm(:));
    localV = double(caseData.localVcm(:));

    followupRGB = double(caseData.followupSyntheticRGB);

    gtMask = logical(caseData.followupGTMask(:));

    blindMask = logical(recovery.blindMask(:));
    priorMask = logical(recovery.priorMask(:));
    temporalMask = logical(recovery.temporalMask(:));

    predMasks = {blindMask, priorMask, temporalMask};

    runtimes = [ ...
        recovery.runtimeSeconds.blind, ...
        recovery.runtimeSeconds.prior, ...
        recovery.runtimeSeconds.temporal];

    nLocal = numel(localArea);

    assert(numel(gtMask) == nLocal, ...
        'Case %s GT mask length mismatch.', code);

    for m = 1:nMethods
        assert(numel(predMasks{m}) == nLocal, ...
            'Case %s %s mask length mismatch.', ...
            code, methodNames{m});
    end

    %% --------------------------------------------------------
    % Local graph for boundary extraction
    % ---------------------------------------------------------

    DT = delaunayTriangulation(localU, localV);
    E = edges(DT);
    G = graph(E(:,1), E(:,2));

    gtBoundary = boundary_mask_from_graph(gtMask, G);

    gtArea = sum(localArea(gtMask));

    fprintf('\nCASE %s | %s | requested %.2fx | GT faces %d\n', ...
        code, ...
        caseData.direction, ...
        double(caseData.areaMultiplierRequested), ...
        nnz(gtMask));

    %% --------------------------------------------------------
    % Evaluate three methods
    % ---------------------------------------------------------

    for methodIndex = 1:nMethods

        rowIndex = rowIndex + 1;

        predMask = predMasks{methodIndex};

        predArea = sum(localArea(predMask));
        intersectionArea = sum(localArea(predMask & gtMask));
        unionArea = sum(localArea(predMask | gtMask));

        relativeAreaError = ...
            abs(predArea - gtArea) / max(gtArea, eps);

        diceA = ...
            2 * intersectionArea / max(predArea + gtArea, eps);

        jaccardA = ...
            intersectionArea / max(unionArea, eps);

        recallA = ...
            intersectionArea / max(gtArea, eps);

        precisionA = ...
            intersectionArea / max(predArea, eps);

        differentFaces = nnz(xor(predMask, gtMask));

        predBoundary = boundary_mask_from_graph(predMask, G);

        boundaryError = symmetric_boundary_distance( ...
            localU, ...
            localV, ...
            predBoundary, ...
            gtBoundary);

        CaseCode(rowIndex) = string(code);
        Direction(rowIndex) = string(caseData.direction);

        RequestedMultiplier(rowIndex) = ...
            double(caseData.areaMultiplierRequested);

        if isfield(caseData, 'areaMultiplierAchieved')
            AchievedMultiplier(rowIndex) = ...
                double(caseData.areaMultiplierAchieved);
        else
            AchievedMultiplier(rowIndex) = gtArea / ...
                max(double(caseData.baselineAreaCm2), eps);
        end

        Method(rowIndex) = string(methodNames{methodIndex});

        GTFaces(rowIndex) = nnz(gtMask);
        PredFaces(rowIndex) = nnz(predMask);
        DifferentFaces(rowIndex) = differentFaces;

        GTArea_cm2(rowIndex) = gtArea;
        PredArea_cm2(rowIndex) = predArea;
        RelativeAreaError(rowIndex) = relativeAreaError;

        DiceArea(rowIndex) = diceA;
        JaccardArea(rowIndex) = jaccardA;
        RecallArea(rowIndex) = recallA;
        PrecisionArea(rowIndex) = precisionA;

        BoundaryMeanSymmetricError_cm(rowIndex) = boundaryError;
        Runtime_s(rowIndex) = runtimes(methodIndex);

        fprintf(['  %-8s | XOR %4d | area err %.6f%% | ' ...
            'Dice %.6f | Jaccard %.6f | boundary %.6f cm\n'], ...
            methodNames{methodIndex}, ...
            differentFaces, ...
            100 * relativeAreaError, ...
            diceA, ...
            jaccardA, ...
            boundaryError);
    end

    %% --------------------------------------------------------
    % Store preview data
    % ---------------------------------------------------------

    previewU{caseIndex} = localU;
    previewV{caseIndex} = localV;
    previewRGB{caseIndex} = followupRGB;
    previewGT{caseIndex} = gtMask;
    previewBlind{caseIndex} = blindMask;
    previewPrior{caseIndex} = priorMask;
    previewTemporal{caseIndex} = temporalMask;
end

%% ============================================================
% 4. FULL METRICS TABLE
% =============================================================

resultsTable = table( ...
    CaseCode, ...
    Direction, ...
    RequestedMultiplier, ...
    AchievedMultiplier, ...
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
% 5. METHOD-LEVEL SUMMARY
% =============================================================

MethodSummary = strings(nMethods,1);

MeanRelativeAreaError = zeros(nMethods,1);
MedianRelativeAreaError = zeros(nMethods,1);

MeanDiceArea = zeros(nMethods,1);
MinDiceArea = zeros(nMethods,1);

MeanJaccardArea = zeros(nMethods,1);
MinJaccardArea = zeros(nMethods,1);

MeanBoundaryError_cm = zeros(nMethods,1);
MaxBoundaryError_cm = zeros(nMethods,1);

TotalDifferentFaces = zeros(nMethods,1);

MeanRuntime_s = zeros(nMethods,1);
MedianRuntime_s = zeros(nMethods,1);

for methodIndex = 1:nMethods

    method = string(methodNames{methodIndex});
    idx = resultsTable.Method == method;

    MethodSummary(methodIndex) = method;

    x = resultsTable.RelativeAreaError(idx);
    MeanRelativeAreaError(methodIndex) = mean(x);
    MedianRelativeAreaError(methodIndex) = median(x);

    x = resultsTable.DiceArea(idx);
    MeanDiceArea(methodIndex) = mean(x);
    MinDiceArea(methodIndex) = min(x);

    x = resultsTable.JaccardArea(idx);
    MeanJaccardArea(methodIndex) = mean(x);
    MinJaccardArea(methodIndex) = min(x);

    x = resultsTable.BoundaryMeanSymmetricError_cm(idx);
    MeanBoundaryError_cm(methodIndex) = mean_ignore_nan(x);
    MaxBoundaryError_cm(methodIndex) = max_ignore_nan(x);

    TotalDifferentFaces(methodIndex) = ...
        sum(resultsTable.DifferentFaces(idx));

    x = resultsTable.Runtime_s(idx);
    MeanRuntime_s(methodIndex) = mean(x);
    MedianRuntime_s(methodIndex) = median(x);
end

methodSummaryTable = table( ...
    MethodSummary, ...
    MeanRelativeAreaError, ...
    MedianRelativeAreaError, ...
    MeanDiceArea, ...
    MinDiceArea, ...
    MeanJaccardArea, ...
    MinJaccardArea, ...
    MeanBoundaryError_cm, ...
    MaxBoundaryError_cm, ...
    TotalDifferentFaces, ...
    MeanRuntime_s, ...
    MedianRuntime_s);

writetable(methodSummaryTable, methodSummaryCsvFile);

%% ============================================================
% 6. METRICS PREVIEW FIGURE
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Multiscale clean metrics', ...
    'NumberTitle', 'off', ...
    'Position', [100 100 1500 900]);

tiledlayout(fig, 2, 2, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

multiplierValues = [0.75 0.90 1.10 1.25 1.50 2.00];

% Dice
ax1 = nexttile;
hold(ax1, 'on');
for m = 1:nMethods
    idx = resultsTable.Method == string(methodNames{m});
    plot(ax1, ...
        resultsTable.RequestedMultiplier(idx), ...
        resultsTable.DiceArea(idx), ...
        '-o', ...
        'LineWidth', 1.2, ...
        'DisplayName', methodNames{m});
end
grid(ax1, 'on');
xlabel(ax1, 'Requested area multiplier');
ylabel(ax1, 'Area-weighted Dice');
title(ax1, 'Dice across clean area-change magnitudes');
legend(ax1, 'Location', 'best');
xlim(ax1, [0.70 2.05]);

% Jaccard
ax2 = nexttile;
hold(ax2, 'on');
for m = 1:nMethods
    idx = resultsTable.Method == string(methodNames{m});
    plot(ax2, ...
        resultsTable.RequestedMultiplier(idx), ...
        resultsTable.JaccardArea(idx), ...
        '-o', ...
        'LineWidth', 1.2, ...
        'DisplayName', methodNames{m});
end
grid(ax2, 'on');
xlabel(ax2, 'Requested area multiplier');
ylabel(ax2, 'Area-weighted Jaccard');
title(ax2, 'Jaccard across clean area-change magnitudes');
legend(ax2, 'Location', 'best');
xlim(ax2, [0.70 2.05]);

% Area error
ax3 = nexttile;
hold(ax3, 'on');
for m = 1:nMethods
    idx = resultsTable.Method == string(methodNames{m});
    plot(ax3, ...
        resultsTable.RequestedMultiplier(idx), ...
        100 * resultsTable.RelativeAreaError(idx), ...
        '-o', ...
        'LineWidth', 1.2, ...
        'DisplayName', methodNames{m});
end
grid(ax3, 'on');
xlabel(ax3, 'Requested area multiplier');
ylabel(ax3, 'Relative area error (%)');
title(ax3, 'Area error across clean area-change magnitudes');
legend(ax3, 'Location', 'best');
xlim(ax3, [0.70 2.05]);

% Boundary error
ax4 = nexttile;
hold(ax4, 'on');
for m = 1:nMethods
    idx = resultsTable.Method == string(methodNames{m});
    plot(ax4, ...
        resultsTable.RequestedMultiplier(idx), ...
        resultsTable.BoundaryMeanSymmetricError_cm(idx), ...
        '-o', ...
        'LineWidth', 1.2, ...
        'DisplayName', methodNames{m});
end
grid(ax4, 'on');
xlabel(ax4, 'Requested area multiplier');
ylabel(ax4, 'Symmetric boundary error (cm)');
title(ax4, 'Boundary error across clean area-change magnitudes');
legend(ax4, 'Location', 'best');
xlim(ax4, [0.70 2.05]);

sgtitle(fig, ...
    'Clean multiscale recovery evaluation');

exportgraphics(fig, metricsPreviewFile, 'Resolution', 220);
close(fig);

%% ============================================================
% 7. MASK OVERVIEW FIGURE
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Multiscale clean mask evaluation', ...
    'NumberTitle', 'off', ...
    'Position', [50 50 1900 1500]);

tiledlayout(fig, nCases, 4, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

outlineColors = { ...
    [0.85 0.10 0.10], ...
    [0.90 0.55 0.10], ...
    [0.10 0.55 0.90], ...
    [0.15 0.70 0.20]};

columnNames = {'GT','Blind','Prior','Temporal'};

for caseIndex = 1:nCases

    U = previewU{caseIndex};
    V = previewV{caseIndex};
    RGB = previewRGB{caseIndex} ./ 255;

    masks = { ...
        previewGT{caseIndex}, ...
        previewBlind{caseIndex}, ...
        previewPrior{caseIndex}, ...
        previewTemporal{caseIndex}};

    for columnIndex = 1:4

        ax = nexttile;

        scatter(ax, U, V, 5, RGB, 'filled');
        hold(ax, 'on');

        thisMask = masks{columnIndex};

        scatter(ax, ...
            U(thisMask), ...
            V(thisMask), ...
            6, ...
            'o', ...
            'MarkerEdgeColor', outlineColors{columnIndex}, ...
            'LineWidth', 0.4);

        axis(ax, 'equal');
        grid(ax, 'off');

        xticks(ax, []);
        yticks(ax, []);

        if columnIndex == 1
            ylabel(ax, caseCodes{caseIndex});
        end

        if caseIndex == 1
            title(ax, columnNames{columnIndex});
        end
    end
end

sgtitle(fig, ...
    'Clean multiscale masks: GT / Blind / Prior / Temporal');

exportgraphics(fig, maskPreviewFile, 'Resolution', 180);
close(fig);

%% ============================================================
% 8. REPORT
% =============================================================

fid = fopen(reportFile, 'wt');

if fid == -1
    error('Could not write report: %s', reportFile);
end

fprintf(fid, 'MULTISCALE CLEAN EVALUATION REPORT\n');
fprintf(fid, 'Generated: %s\n\n', ...
    char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));

fprintf(fid, ['Interpretation: clean-condition sanity/consistency ' ...
    'evaluation only.\n']);
fprintf(fid, ['Do not use perfect clean performance as evidence of ' ...
    'realistic robustness or method superiority.\n\n']);

for caseIndex = 1:nCases

    code = caseCodes{caseIndex};

    fprintf(fid, '============================================================\n');
    fprintf(fid, 'CASE %s\n', code);
    fprintf(fid, '============================================================\n');

    caseRows = resultsTable.CaseCode == string(code);

    sub = resultsTable(caseRows,:);

    fprintf(fid, 'Direction: %s\n', char(sub.Direction(1)));
    fprintf(fid, 'Requested multiplier: %.6f\n', ...
        sub.RequestedMultiplier(1));
    fprintf(fid, 'Achieved multiplier: %.9f\n', ...
        sub.AchievedMultiplier(1));
    fprintf(fid, 'GT faces: %d\n', sub.GTFaces(1));
    fprintf(fid, 'GT area cm^2: %.12f\n\n', sub.GTArea_cm2(1));

    for m = 1:height(sub)

        fprintf(fid, '%s\n', char(sub.Method(m)));
        fprintf(fid, '  Pred faces: %d\n', sub.PredFaces(m));
        fprintf(fid, '  Different faces: %d\n', sub.DifferentFaces(m));
        fprintf(fid, '  Pred area cm^2: %.12f\n', sub.PredArea_cm2(m));
        fprintf(fid, '  Relative area error: %.12f\n', ...
            sub.RelativeAreaError(m));
        fprintf(fid, '  DiceArea: %.12f\n', sub.DiceArea(m));
        fprintf(fid, '  JaccardArea: %.12f\n', sub.JaccardArea(m));
        fprintf(fid, '  RecallArea: %.12f\n', sub.RecallArea(m));
        fprintf(fid, '  PrecisionArea: %.12f\n', sub.PrecisionArea(m));
        fprintf(fid, '  Boundary symmetric error cm: %.12f\n', ...
            sub.BoundaryMeanSymmetricError_cm(m));
        fprintf(fid, '  Runtime s: %.9f\n\n', sub.Runtime_s(m));
    end
end

fprintf(fid, '\n============================================================\n');
fprintf(fid, 'METHOD SUMMARY\n');
fprintf(fid, '============================================================\n\n');

for m = 1:height(methodSummaryTable)

    fprintf(fid, '%s\n', char(methodSummaryTable.MethodSummary(m)));
    fprintf(fid, '  Mean relative area error: %.12f\n', ...
        methodSummaryTable.MeanRelativeAreaError(m));
    fprintf(fid, '  Median relative area error: %.12f\n', ...
        methodSummaryTable.MedianRelativeAreaError(m));
    fprintf(fid, '  Mean DiceArea: %.12f\n', ...
        methodSummaryTable.MeanDiceArea(m));
    fprintf(fid, '  Minimum DiceArea: %.12f\n', ...
        methodSummaryTable.MinDiceArea(m));
    fprintf(fid, '  Mean JaccardArea: %.12f\n', ...
        methodSummaryTable.MeanJaccardArea(m));
    fprintf(fid, '  Minimum JaccardArea: %.12f\n', ...
        methodSummaryTable.MinJaccardArea(m));
    fprintf(fid, '  Mean boundary error cm: %.12f\n', ...
        methodSummaryTable.MeanBoundaryError_cm(m));
    fprintf(fid, '  Maximum boundary error cm: %.12f\n', ...
        methodSummaryTable.MaxBoundaryError_cm(m));
    fprintf(fid, '  Total different faces: %d\n', ...
        methodSummaryTable.TotalDifferentFaces(m));
    fprintf(fid, '  Mean runtime s: %.9f\n', ...
        methodSummaryTable.MeanRuntime_s(m));
    fprintf(fid, '  Median runtime s: %.9f\n\n', ...
        methodSummaryTable.MedianRuntime_s(m));
end

fprintf(fid, 'Metrics CSV: %s\n', metricsCsvFile);
fprintf(fid, 'Method summary CSV: %s\n', methodSummaryCsvFile);
fprintf(fid, 'Metrics preview: %s\n', metricsPreviewFile);
fprintf(fid, 'Mask preview: %s\n', maskPreviewFile);

fclose(fid);

%% ============================================================
% 9. FINAL CONSOLE OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('MULTISCALE CLEAN EVALUATION COMPLETE\n');
fprintf('============================================================\n\n');

disp(resultsTable);

fprintf('\nMETHOD SUMMARY\n');
disp(methodSummaryTable);

fprintf('Metrics CSV       : %s\n', metricsCsvFile);
fprintf('Method summary CSV: %s\n', methodSummaryCsvFile);
fprintf('Report            : %s\n', reportFile);
fprintf('Metrics preview   : %s\n', metricsPreviewFile);
fprintf('Mask preview      : %s\n', maskPreviewFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf(['If all clean masks are exact or near-exact, the next experiment ' ...
    'should add controlled acquisition perturbations.\n']);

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
    neighboursHere = neighbors(G, idx);

    if isempty(neighboursHere) || any(~mask(neighboursHere))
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

predPoints = [U(predBoundary), V(predBoundary)];
gtPoints = [U(gtBoundary), V(gtBoundary)];

if isempty(predPoints) || isempty(gtPoints)
    distanceValue = NaN;
    return;
end

if isequal(predBoundary, gtBoundary)
    distanceValue = 0;
    return;
end

dPredToGT = nearest_distance_base(predPoints, gtPoints);
dGTToPred = nearest_distance_base(gtPoints, predPoints);

distanceValue = 0.5 * ...
    (mean(dPredToGT) + mean(dGTToPred));

end

function dmin = nearest_distance_base(A, B)
% Toolbox-free nearest Euclidean distance from every row of A to rows of B.
%
% Uses blocks to avoid a huge pairwise matrix.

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

        dx = Ablock(:,1) - Bblock(:,1).';
        dy = Ablock(:,2) - Bblock(:,2).';

        d2 = dx.^2 + dy.^2;

        best = min(best, min(d2, [], 2));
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

function y = max_ignore_nan(x)

x = x(isfinite(x));

if isempty(x)
    y = NaN;
else
    y = max(x);
end

end
