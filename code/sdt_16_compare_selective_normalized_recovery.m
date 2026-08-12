function comparison = sdt_16_compare_selective_normalized_recovery()
%SDT_16_COMPARE_SELECTIVE_NORMALIZED_RECOVERY
% Quantitatively compare:
%   A) raw perturbation recovery from sdt_12 / sdt_13
%   B) selective stable-address-normalized recovery from sdt_15
%
% The GT is identical in both branches. This script computes the same
% area-weighted metrics for the selective-normalized branch and then joins
% raw vs selective results case-by-case.
%
% Outputs
% -------
% <scanWorkFolder>/stage1/selective_normalized_evaluation_pilot_150/
%   selective_metrics.csv
%   raw_vs_selective_comparison.csv
%   raw_vs_selective_method_summary.csv
%   raw_vs_selective_family_summary.csv
%   raw_vs_selective_report.txt
%   raw_vs_selective_dice_preview.png
%
% Interpretation
% --------------
% This is still a single-surface synthetic perturbation pilot. Improvements
% should be treated as evidence for the mechanism, not as final generalizable
% performance.

clc;
close all;

cfg = sdt_config();

fprintf('\n============================================================\n');
fprintf('STAGE 1M: RAW VS SELECTIVE-NORMALIZED RECOVERY COMPARISON\n');
fprintf('============================================================\n');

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
    stage1Folder, 'perturbation_pilot_150');

selectiveRecoveryRoot = fullfile( ...
    stage1Folder, 'selective_normalized_recovery_pilot_150');

rawMetricsFile = fullfile( ...
    stage1Folder, ...
    'perturbation_evaluation_pilot_150', ...
    'perturbation_pilot_metrics.csv');

assert(isfolder(perturbationRoot), ...
    'Missing perturbation pilot folder: %s', perturbationRoot);

assert(isfolder(selectiveRecoveryRoot), ...
    'Missing selective recovery folder: %s', selectiveRecoveryRoot);

assert(isfile(rawMetricsFile), ...
    'Missing raw Stage 1J metrics CSV: %s', rawMetricsFile);

outputFolder = fullfile( ...
    stage1Folder, ...
    'selective_normalized_evaluation_pilot_150');

if ~isfolder(outputFolder)
    mkdir(outputFolder);
end

selectiveMetricsFile = fullfile( ...
    outputFolder, 'selective_metrics.csv');

comparisonCsvFile = fullfile( ...
    outputFolder, 'raw_vs_selective_comparison.csv');

methodSummaryCsvFile = fullfile( ...
    outputFolder, 'raw_vs_selective_method_summary.csv');

familySummaryCsvFile = fullfile( ...
    outputFolder, 'raw_vs_selective_family_summary.csv');

reportFile = fullfile( ...
    outputFolder, 'raw_vs_selective_report.txt');

dicePreviewFile = fullfile( ...
    outputFolder, 'raw_vs_selective_dice_preview.png');

%% ============================================================
% 1. PREALLOCATE SELECTIVE METRICS
% =============================================================

CaseID = strings(nRows,1);
Family = strings(nRows,1);
Severity = strings(nRows,1);
SeverityLevel = zeros(nRows,1);
Method = strings(nRows,1);
UseNormalization = false(nRows,1);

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
% 2. EVALUATE SELECTIVE RECOVERY
% =============================================================

for familyIndex = 1:nFamilies

    family = families{familyIndex};

    for severityIndex = 1:nSeverities

        severity = severityNames{severityIndex};
        caseID = sprintf('%s_%s', family, severity);

        perturbationMatFile = fullfile( ...
            perturbationRoot, caseID, 'perturbation_case.mat');

        recoveryMatFile = fullfile( ...
            selectiveRecoveryRoot, caseID, 'recovery.mat');

        assert(isfile(perturbationMatFile), ...
            'Missing perturbation MAT: %s', perturbationMatFile);

        assert(isfile(recoveryMatFile), ...
            'Missing selective recovery MAT: %s', recoveryMatFile);

        Sp = load(perturbationMatFile, 'perturbationCase');
        Sr = load(recoveryMatFile, 'recovery');

        P = Sp.perturbationCase;
        R = Sr.recovery;

        localArea = double(P.localAreaCm2(:));
        localU = double(P.localUcm(:));
        localV = double(P.localVcm(:));

        gtMask = logical(P.followupGTMask(:));

        predMasks = { ...
            logical(R.blindMask(:)), ...
            logical(R.priorMask(:)), ...
            logical(R.temporalMask(:))};

        runtimes = [ ...
            R.runtimeSeconds.blind, ...
            R.runtimeSeconds.prior, ...
            R.runtimeSeconds.temporal];

        DT = delaunayTriangulation(localU, localV);
        E = edges(DT);
        G = graph(E(:,1), E(:,2));

        gtBoundary = boundary_mask_from_graph(gtMask, G);
        gtArea = sum(localArea(gtMask));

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

            xorFaces = nnz(xor(predMask, gtMask));

            predBoundary = boundary_mask_from_graph(predMask, G);

            boundaryError = symmetric_boundary_distance( ...
                localU, localV, predBoundary, gtBoundary);

            CaseID(rowIndex) = string(caseID);
            Family(rowIndex) = string(family);
            Severity(rowIndex) = string(severity);
            SeverityLevel(rowIndex) = severityIndex;
            Method(rowIndex) = string(methodNames{methodIndex});

            UseNormalization(rowIndex) = logical(R.usedNormalization);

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

            BoundaryMeanSymmetricError_cm(rowIndex) = boundaryError;
            Runtime_s(rowIndex) = runtimes(methodIndex);
        end
    end
end

selectiveTable = table( ...
    CaseID, Family, Severity, SeverityLevel, Method, ...
    UseNormalization, ...
    GTFaces, PredFaces, DifferentFaces, ...
    GTArea_cm2, PredArea_cm2, RelativeAreaError, ...
    DiceArea, JaccardArea, RecallArea, PrecisionArea, ...
    BoundaryMeanSymmetricError_cm, Runtime_s);

writetable(selectiveTable, selectiveMetricsFile);

%% ============================================================
% 3. LOAD RAW METRICS AND ALIGN ROWS
% =============================================================

rawTable = readtable(rawMetricsFile);

requiredRaw = { ...
    'CaseID','Family','Severity','Method', ...
    'DifferentFaces','RelativeAreaError', ...
    'DiceArea','JaccardArea','RecallArea','PrecisionArea', ...
    'BoundaryMeanSymmetricError_cm'};

for k = 1:numel(requiredRaw)
    assert(ismember(requiredRaw{k}, rawTable.Properties.VariableNames), ...
        'Raw metrics missing column: %s', requiredRaw{k});
end

keyRaw = string(rawTable.CaseID) + "|" + string(rawTable.Method);
keySel = selectiveTable.CaseID + "|" + selectiveTable.Method;

[found, rawLocation] = ismember(keySel, keyRaw);

assert(all(found), ...
    'Some selective rows could not be matched to raw Stage 1J metrics.');

rawAligned = rawTable(rawLocation,:);

%% ============================================================
% 4. RAW VS SELECTIVE COMPARISON TABLE
% =============================================================

ComparisonCaseID = selectiveTable.CaseID;
ComparisonFamily = selectiveTable.Family;
ComparisonSeverity = selectiveTable.Severity;
ComparisonMethod = selectiveTable.Method;
ComparisonUseNormalization = selectiveTable.UseNormalization;

RawDiceArea = rawAligned.DiceArea;
SelectiveDiceArea = selectiveTable.DiceArea;
DeltaDice = SelectiveDiceArea - RawDiceArea;

RawJaccardArea = rawAligned.JaccardArea;
SelectiveJaccardArea = selectiveTable.JaccardArea;
DeltaJaccard = SelectiveJaccardArea - RawJaccardArea;

RawRelativeAreaError = rawAligned.RelativeAreaError;
SelectiveRelativeAreaError = selectiveTable.RelativeAreaError;
DeltaRelativeAreaError = ...
    SelectiveRelativeAreaError - RawRelativeAreaError;

RawBoundaryError_cm = rawAligned.BoundaryMeanSymmetricError_cm;
SelectiveBoundaryError_cm = ...
    selectiveTable.BoundaryMeanSymmetricError_cm;

DeltaBoundaryError_cm = ...
    SelectiveBoundaryError_cm - RawBoundaryError_cm;

RawDifferentFaces = rawAligned.DifferentFaces;
SelectiveDifferentFaces = selectiveTable.DifferentFaces;
DeltaDifferentFaces = SelectiveDifferentFaces - RawDifferentFaces;

comparisonTable = table( ...
    ComparisonCaseID, ...
    ComparisonFamily, ...
    ComparisonSeverity, ...
    ComparisonMethod, ...
    ComparisonUseNormalization, ...
    RawDiceArea, ...
    SelectiveDiceArea, ...
    DeltaDice, ...
    RawJaccardArea, ...
    SelectiveJaccardArea, ...
    DeltaJaccard, ...
    RawRelativeAreaError, ...
    SelectiveRelativeAreaError, ...
    DeltaRelativeAreaError, ...
    RawBoundaryError_cm, ...
    SelectiveBoundaryError_cm, ...
    DeltaBoundaryError_cm, ...
    RawDifferentFaces, ...
    SelectiveDifferentFaces, ...
    DeltaDifferentFaces, ...
    'VariableNames', { ...
        'CaseID', ...
        'Family', ...
        'Severity', ...
        'Method', ...
        'UseNormalization', ...
        'RawDiceArea', ...
        'SelectiveDiceArea', ...
        'DeltaDice', ...
        'RawJaccardArea', ...
        'SelectiveJaccardArea', ...
        'DeltaJaccard', ...
        'RawRelativeAreaError', ...
        'SelectiveRelativeAreaError', ...
        'DeltaRelativeAreaError', ...
        'RawBoundaryError_cm', ...
        'SelectiveBoundaryError_cm', ...
        'DeltaBoundaryError_cm', ...
        'RawDifferentFaces', ...
        'SelectiveDifferentFaces', ...
        'DeltaDifferentFaces'});

writetable(comparisonTable, comparisonCsvFile);

%% ============================================================
% 5. METHOD SUMMARY
% =============================================================

MethodSummary = strings(nMethods,1);

RawMeanDice = zeros(nMethods,1);
SelectiveMeanDice = zeros(nMethods,1);
DeltaMeanDice = zeros(nMethods,1);

RawMedianDice = zeros(nMethods,1);
SelectiveMedianDice = zeros(nMethods,1);

RawMinDice = zeros(nMethods,1);
SelectiveMinDice = zeros(nMethods,1);

RawMeanAreaError = zeros(nMethods,1);
SelectiveMeanAreaError = zeros(nMethods,1);

RawMedianAreaError = zeros(nMethods,1);
SelectiveMedianAreaError = zeros(nMethods,1);

RawMeanBoundaryError_cm = zeros(nMethods,1);
SelectiveMeanBoundaryError_cm = zeros(nMethods,1);

RawTotalDifferentFaces = zeros(nMethods,1);
SelectiveTotalDifferentFaces = zeros(nMethods,1);

NumImprovedDiceCases = zeros(nMethods,1);
NumUnchangedDiceCases = zeros(nMethods,1);
NumWorsenedDiceCases = zeros(nMethods,1);

for methodIndex = 1:nMethods

    method = string(methodNames{methodIndex});
    idx = comparisonTable.Method == method;

    MethodSummary(methodIndex) = method;

    rawDice = comparisonTable.RawDiceArea(idx);
    selDice = comparisonTable.SelectiveDiceArea(idx);

    RawMeanDice(methodIndex) = mean(rawDice);
    SelectiveMeanDice(methodIndex) = mean(selDice);
    DeltaMeanDice(methodIndex) = ...
        SelectiveMeanDice(methodIndex) - RawMeanDice(methodIndex);

    RawMedianDice(methodIndex) = median(rawDice);
    SelectiveMedianDice(methodIndex) = median(selDice);

    RawMinDice(methodIndex) = min(rawDice);
    SelectiveMinDice(methodIndex) = min(selDice);

    rawArea = comparisonTable.RawRelativeAreaError(idx);
    selArea = comparisonTable.SelectiveRelativeAreaError(idx);

    RawMeanAreaError(methodIndex) = mean(rawArea);
    SelectiveMeanAreaError(methodIndex) = mean(selArea);

    RawMedianAreaError(methodIndex) = median(rawArea);
    SelectiveMedianAreaError(methodIndex) = median(selArea);

    rawBoundary = comparisonTable.RawBoundaryError_cm(idx);
    selBoundary = comparisonTable.SelectiveBoundaryError_cm(idx);

    RawMeanBoundaryError_cm(methodIndex) = ...
        mean_ignore_nan(rawBoundary);

    SelectiveMeanBoundaryError_cm(methodIndex) = ...
        mean_ignore_nan(selBoundary);

    RawTotalDifferentFaces(methodIndex) = ...
        sum(comparisonTable.RawDifferentFaces(idx));

    SelectiveTotalDifferentFaces(methodIndex) = ...
        sum(comparisonTable.SelectiveDifferentFaces(idx));

    delta = comparisonTable.DeltaDice(idx);

    tol = 1e-12;

    NumImprovedDiceCases(methodIndex) = sum(delta > tol);
    NumUnchangedDiceCases(methodIndex) = sum(abs(delta) <= tol);
    NumWorsenedDiceCases(methodIndex) = sum(delta < -tol);
end

methodSummaryTable = table( ...
    MethodSummary, ...
    RawMeanDice, ...
    SelectiveMeanDice, ...
    DeltaMeanDice, ...
    RawMedianDice, ...
    SelectiveMedianDice, ...
    RawMinDice, ...
    SelectiveMinDice, ...
    RawMeanAreaError, ...
    SelectiveMeanAreaError, ...
    RawMedianAreaError, ...
    SelectiveMedianAreaError, ...
    RawMeanBoundaryError_cm, ...
    SelectiveMeanBoundaryError_cm, ...
    RawTotalDifferentFaces, ...
    SelectiveTotalDifferentFaces, ...
    NumImprovedDiceCases, ...
    NumUnchangedDiceCases, ...
    NumWorsenedDiceCases);

writetable(methodSummaryTable, methodSummaryCsvFile);

%% ============================================================
% 6. FAMILY x METHOD SUMMARY
% =============================================================

nFamilyRows = nFamilies * nMethods;

FamilySummary = strings(nFamilyRows,1);
MethodFamilySummary = strings(nFamilyRows,1);

RawMeanDiceFamily = zeros(nFamilyRows,1);
SelectiveMeanDiceFamily = zeros(nFamilyRows,1);
DeltaMeanDiceFamily = zeros(nFamilyRows,1);

RawMeanAreaErrorFamily = zeros(nFamilyRows,1);
SelectiveMeanAreaErrorFamily = zeros(nFamilyRows,1);

familyRow = 0;

for familyIndex = 1:nFamilies

    family = string(families{familyIndex});

    for methodIndex = 1:nMethods

        method = string(methodNames{methodIndex});
        familyRow = familyRow + 1;

        idx = ...
            comparisonTable.Family == family & ...
            comparisonTable.Method == method;

        FamilySummary(familyRow) = family;
        MethodFamilySummary(familyRow) = method;

        RawMeanDiceFamily(familyRow) = ...
            mean(comparisonTable.RawDiceArea(idx));

        SelectiveMeanDiceFamily(familyRow) = ...
            mean(comparisonTable.SelectiveDiceArea(idx));

        DeltaMeanDiceFamily(familyRow) = ...
            SelectiveMeanDiceFamily(familyRow) - ...
            RawMeanDiceFamily(familyRow);

        RawMeanAreaErrorFamily(familyRow) = ...
            mean(comparisonTable.RawRelativeAreaError(idx));

        SelectiveMeanAreaErrorFamily(familyRow) = ...
            mean(comparisonTable.SelectiveRelativeAreaError(idx));
    end
end

familySummaryTable = table( ...
    FamilySummary, ...
    MethodFamilySummary, ...
    RawMeanDiceFamily, ...
    SelectiveMeanDiceFamily, ...
    DeltaMeanDiceFamily, ...
    RawMeanAreaErrorFamily, ...
    SelectiveMeanAreaErrorFamily);

writetable(familySummaryTable, familySummaryCsvFile);

%% ============================================================
% 7. DICE PREVIEW
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Raw vs selective normalized Dice', ...
    'NumberTitle', 'off', ...
    'Position', [80 80 1750 1000]);

tiledlayout(fig, 2, 3, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

for familyIndex = 1:nFamilies

    family = string(families{familyIndex});
    ax = nexttile;
    hold(ax, 'on');

    for methodIndex = 1:nMethods

        method = string(methodNames{methodIndex});

        idx = ...
            comparisonTable.Family == family & ...
            comparisonTable.Method == method;

        severityLevel = zeros(sum(idx),1);
        severityStrings = comparisonTable.Severity(idx);

        for j = 1:numel(severityStrings)
            severityLevel(j) = find(strcmp( ...
                severityNames, char(severityStrings(j))), 1);
        end

        [severityLevel, order] = sort(severityLevel);

        rawDice = comparisonTable.RawDiceArea(idx);
        selDice = comparisonTable.SelectiveDiceArea(idx);

        rawDice = rawDice(order);
        selDice = selDice(order);

        plot(ax, ...
            severityLevel, ...
            rawDice, ...
            '--o', ...
            'LineWidth', 1.0, ...
            'DisplayName', ...
            sprintf('%s raw', methodNames{methodIndex}));

        plot(ax, ...
            severityLevel, ...
            selDice, ...
            '-o', ...
            'LineWidth', 1.3, ...
            'DisplayName', ...
            sprintf('%s selective', methodNames{methodIndex}));
    end

    xlim(ax, [0.8 3.2]);
    ylim(ax, [0 1.05]);

    xticks(ax, [1 2 3]);
    xticklabels(ax, severityNames);

    xlabel(ax, 'Severity');
    ylabel(ax, 'Area-weighted Dice');

    title(ax, char(family), 'Interpreter', 'none');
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
    'Raw versus selective stable-address-normalized recovery');

exportgraphics(fig, dicePreviewFile, 'Resolution', 220);
close(fig);

%% ============================================================
% 8. REPORT
% =============================================================

fid = fopen(reportFile, 'wt');

if fid == -1
    error('Could not write report: %s', reportFile);
end

fprintf(fid, 'RAW VS SELECTIVE-NORMALIZED RECOVERY COMPARISON\n');
fprintf(fid, 'Generated: %s\n\n', ...
    char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));

fprintf(fid, ...
    'This is a single-surface synthetic perturbation pilot.\n\n');

fprintf(fid, '============================================================\n');
fprintf(fid, 'METHOD SUMMARY\n');
fprintf(fid, '============================================================\n\n');

for m = 1:height(methodSummaryTable)

    fprintf(fid, '%s\n', char(methodSummaryTable.MethodSummary(m)));
    fprintf(fid, '  Raw mean Dice: %.9f\n', ...
        methodSummaryTable.RawMeanDice(m));
    fprintf(fid, '  Selective mean Dice: %.9f\n', ...
        methodSummaryTable.SelectiveMeanDice(m));
    fprintf(fid, '  Delta mean Dice: %.9f\n', ...
        methodSummaryTable.DeltaMeanDice(m));
    fprintf(fid, '  Raw min Dice: %.9f\n', ...
        methodSummaryTable.RawMinDice(m));
    fprintf(fid, '  Selective min Dice: %.9f\n', ...
        methodSummaryTable.SelectiveMinDice(m));
    fprintf(fid, '  Raw mean area error: %.9f\n', ...
        methodSummaryTable.RawMeanAreaError(m));
    fprintf(fid, '  Selective mean area error: %.9f\n', ...
        methodSummaryTable.SelectiveMeanAreaError(m));
    fprintf(fid, '  Raw total different faces: %d\n', ...
        methodSummaryTable.RawTotalDifferentFaces(m));
    fprintf(fid, '  Selective total different faces: %d\n', ...
        methodSummaryTable.SelectiveTotalDifferentFaces(m));
    fprintf(fid, '  Improved / unchanged / worsened Dice cases: %d / %d / %d\n\n', ...
        methodSummaryTable.NumImprovedDiceCases(m), ...
        methodSummaryTable.NumUnchangedDiceCases(m), ...
        methodSummaryTable.NumWorsenedDiceCases(m));
end

fprintf(fid, 'Comparison CSV: %s\n', comparisonCsvFile);
fprintf(fid, 'Method summary CSV: %s\n', methodSummaryCsvFile);
fprintf(fid, 'Family summary CSV: %s\n', familySummaryCsvFile);
fprintf(fid, 'Dice preview: %s\n', dicePreviewFile);

fclose(fid);

%% ============================================================
% 9. FINAL OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('RAW VS SELECTIVE COMPARISON COMPLETE\n');
fprintf('============================================================\n\n');

fprintf('METHOD SUMMARY\n');
disp(methodSummaryTable);

fprintf('\nFAMILY x METHOD SUMMARY\n');
disp(familySummaryTable);

fprintf('Selective metrics : %s\n', selectiveMetricsFile);
fprintf('Comparison CSV    : %s\n', comparisonCsvFile);
fprintf('Method summary CSV: %s\n', methodSummaryCsvFile);
fprintf('Family summary CSV: %s\n', familySummaryCsvFile);
fprintf('Report            : %s\n', reportFile);
fprintf('Dice preview      : %s\n', dicePreviewFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf(['Only after this raw-vs-selective comparison should we decide ' ...
    'whether to add the separate visibility-quality Q experiment.\n']);

comparison = struct();
comparison.selectiveMetrics = selectiveTable;
comparison.rawVsSelective = comparisonTable;
comparison.methodSummary = methodSummaryTable;
comparison.familySummary = familySummaryTable;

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
    U, V, predBoundary, gtBoundary)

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
