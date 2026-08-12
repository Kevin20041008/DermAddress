function summaryTable = sdt_17_run_quality_q_occlusion_pilot()
%SDT_17_RUN_QUALITY_Q_OCCLUSION_PILOT
% Minimal quality-aware Q experiment for the three controlled occlusion cases.
%
% Purpose
% -------
% This is the LAST small synthetic method experiment for the current paper
% optimization cycle. It tests one narrow question:
%
%   Can the system distinguish "unreliable / occluded observation" from
%   "biological disappearance" when stable surface addresses are known?
%
% Q definition in this controlled pilot
% -------------------------------------
% The synthetic occlusion generator already knows exactly which stable
% FaceIDs were occluded. We use that known acquisition mask as a CONTROLLED
% ORACLE visibility-quality mask:
%
%       Q_j = 1   reliable / visible
%       Q_j = 0   synthetically occluded / unavailable
%
% IMPORTANT:
% - Q is NOT lesion GT.
% - Q is NOT learned.
% - Q is NOT claimed to be a deployable quality estimator.
% - It is only a controlled proof-of-concept showing how explicit
%   observation quality changes longitudinal interpretation.
%
% Q-aware Temporal update
% -----------------------
% Raw Temporal can interpret an occluded lesion face as a disappearance.
% Here state transitions are allowed ONLY when Q_j = 1:
%
%       add    = changed & background & lesion-like & Q
%       remove = changed & lesion     & background-like & Q
%
% On Q_j = 0 faces, the previous state is carried forward internally, but
% those faces are explicitly marked "unavailable" and are NOT counted as
% reliable observations.
%
% Primary evaluation
% ------------------
% Report BOTH:
%   1) reliable-region accuracy (Dice/Jaccard/area error), and
%   2) coverage sacrificed by excluding Q=0 observations.
%
% We also report full-surface Dice as a secondary diagnostic only.
%
% Inputs
% ------
% stage1/perturbation_pilot_150/<occlusion_case>/perturbation_case.mat
% stage1/selective_normalized_recovery_pilot_150/<occlusion_case>/recovery.mat
%
% Outputs
% -------
% stage1/quality_q_occlusion_pilot_150/
%   quality_q_occlusion_summary.csv
%   quality_q_occlusion_report.txt
%   quality_q_occlusion_preview.png
%   quality_q_error_coverage.png
%   occlusion_mild/q_aware_recovery.mat
%   occlusion_moderate/q_aware_recovery.mat
%   occlusion_severe/q_aware_recovery.mat
%
% No Statistics and Machine Learning Toolbox is required.

clc;
close all;

cfg = sdt_config();

fprintf('\n============================================================\n');
fprintf('STAGE 1N: QUALITY-AWARE Q OCCLUSION PILOT\n');
fprintf('Controlled oracle visibility mask | 3 occlusion severities\n');
fprintf('============================================================\n');

%% ============================================================
% 1. DEFINITIONS / PATHS
% =============================================================

caseIDs = { ...
    'occlusion_mild', ...
    'occlusion_moderate', ...
    'occlusion_severe'};

severityNames = {'mild','moderate','severe'};
nCases = numel(caseIDs);

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');

perturbationRoot = fullfile( ...
    stage1Folder, ...
    'perturbation_pilot_150');

recoveryRoot = fullfile( ...
    stage1Folder, ...
    'selective_normalized_recovery_pilot_150');

assert(isfolder(perturbationRoot), ...
    'Missing perturbation pilot folder: %s', perturbationRoot);

assert(isfolder(recoveryRoot), ...
    'Missing selective recovery folder: %s', recoveryRoot);

outputRoot = fullfile( ...
    stage1Folder, ...
    'quality_q_occlusion_pilot_150');

if ~isfolder(outputRoot)
    mkdir(outputRoot);
end

summaryCsvFile = fullfile( ...
    outputRoot, ...
    'quality_q_occlusion_summary.csv');

summaryReportFile = fullfile( ...
    outputRoot, ...
    'quality_q_occlusion_report.txt');

previewFile = fullfile( ...
    outputRoot, ...
    'quality_q_occlusion_preview.png');

coverageFigureFile = fullfile( ...
    outputRoot, ...
    'quality_q_error_coverage.png');

%% ============================================================
% 2. PREALLOCATE SUMMARY
% =============================================================

CaseID = strings(nCases,1);
Severity = strings(nCases,1);

LocalFaces = zeros(nCases,1);
LowQFaces = zeros(nCases,1);
ReliableFaces = zeros(nCases,1);

SurfaceCoverage = zeros(nCases,1);
LesionCoverage = zeros(nCases,1);

LowQArea_cm2 = zeros(nCases,1);
ReliableArea_cm2 = zeros(nCases,1);
ReliableGTArea_cm2 = zeros(nCases,1);
ExcludedGTArea_cm2 = zeros(nCases,1);

RawTemporalFullDice = zeros(nCases,1);
QAwareFullDice = zeros(nCases,1);

RawReliableDice = zeros(nCases,1);
QAwareReliableDice = zeros(nCases,1);

RawReliableJaccard = zeros(nCases,1);
QAwareReliableJaccard = zeros(nCases,1);

RawReliableAreaError = zeros(nCases,1);
QAwareReliableAreaError = zeros(nCases,1);

RawReliableRecall = zeros(nCases,1);
QAwareReliableRecall = zeros(nCases,1);

RawReliablePrecision = zeros(nCases,1);
QAwareReliablePrecision = zeros(nCases,1);

RawDifferentFacesFull = zeros(nCases,1);
QAwareDifferentFacesFull = zeros(nCases,1);

QAwareAddedFaces = zeros(nCases,1);
QAwareRemovedFaces = zeros(nCases,1);

% For preview.
previewU = cell(nCases,1);
previewV = cell(nCases,1);
previewRGB = cell(nCases,1);
previewGT = cell(nCases,1);
previewQ = cell(nCases,1);
previewRawTemporal = cell(nCases,1);
previewQAwareTemporal = cell(nCases,1);

%% ============================================================
% 3. LOOP OVER THREE OCCLUSION SEVERITIES
% =============================================================

for caseIndex = 1:nCases

    caseID = caseIDs{caseIndex};
    severity = severityNames{caseIndex};

    fprintf('\n------------------------------------------------------------\n');
    fprintf('%s\n', caseID);
    fprintf('------------------------------------------------------------\n');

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
        'Missing selective recovery MAT: %s', recoveryMatFile);

    Sp = load(perturbationMatFile, 'perturbationCase');
    Sr = load(recoveryMatFile, 'recovery');

    P = Sp.perturbationCase;
    R = Sr.recovery;

    requiredPerturbationFields = { ...
        'localFaceIDs', ...
        'localAreaCm2', ...
        'localUcm', ...
        'localVcm', ...
        'baselineMask', ...
        'followupGTMask', ...
        'baselineSyntheticRGB', ...
        'perturbedFollowupRGB', ...
        'occlusionMask'};

    for k = 1:numel(requiredPerturbationFields)
        assert(isfield(P, requiredPerturbationFields{k}), ...
            'Case %s missing field: %s', ...
            caseID, requiredPerturbationFields{k});
    end

    requiredRecoveryFields = { ...
        'temporalMask', ...
        'selectedFollowupRGB'};

    for k = 1:numel(requiredRecoveryFields)
        assert(isfield(R, requiredRecoveryFields{k}), ...
            'Recovery %s missing field: %s', ...
            caseID, requiredRecoveryFields{k});
    end

    localFaceIDs = double(P.localFaceIDs(:));
    localArea = double(P.localAreaCm2(:));
    localU = double(P.localUcm(:));
    localV = double(P.localVcm(:));

    baselineMask = logical(P.baselineMask(:));
    gtMask = logical(P.followupGTMask(:));

    baselineRGB = double(P.baselineSyntheticRGB);

    % Use exactly the observation selected by sdt_15.
    % For occlusion this should be raw, but we do not hard-code that fact.
    currentRGB = double(R.selectedFollowupRGB);

    rawTemporalMask = logical(R.temporalMask(:));

    lowQMask = logical(P.occlusionMask(:));
    reliableMask = ~lowQMask;

    nLocal = numel(localArea);

    assert(numel(lowQMask) == nLocal, ...
        'Q mask size mismatch for %s.', caseID);

    assert(numel(gtMask) == nLocal, ...
        'GT mask size mismatch for %s.', caseID);

    assert(numel(rawTemporalMask) == nLocal, ...
        'Raw temporal mask size mismatch for %s.', caseID);

    assert(any(lowQMask), ...
        'Controlled occlusion mask is empty for %s.', caseID);

    %% --------------------------------------------------------
    % Graph and common scores
    % ---------------------------------------------------------

    DT = delaunayTriangulation(localU, localV);
    E = edges(DT);
    G = graph(E(:,1), E(:,2));

    baselineRedness = redness_score(baselineRGB);
    currentRedness = redness_score(currentRGB);

    changeField = sqrt(sum((currentRGB - baselineRGB).^2, 2));

    lesionRef = median(baselineRedness(baselineMask));
    backgroundRef = median(baselineRedness(~baselineMask));

    priorThreshold = 0.5 * (lesionRef + backgroundRef);

    changeMedian = median(changeField);
    changeMAD = median(abs(changeField - changeMedian));

    temporalChangeThreshold = max( ...
        0.5, ...
        changeMedian + 3 * changeMAD);

    changedCandidate = ...
        changeField > temporalChangeThreshold;

    currentLesionLike = ...
        currentRedness >= priorThreshold;

    %% ========================================================
    % 4. Q-AWARE TEMPORAL UPDATE
    % =============================================================

    % State transitions are permitted only on reliable Q=1 faces.
    addCandidate = ...
        changedCandidate & ...
        ~baselineMask & ...
        currentLesionLike & ...
        reliableMask;

    removeCandidate = ...
        changedCandidate & ...
        baselineMask & ...
        ~currentLesionLike & ...
        reliableMask;

    baselineNeighbour = neighbor_mask(G, baselineMask);

    addMask = keep_components_touching_seedmask( ...
        G, ...
        addCandidate, ...
        baselineNeighbour);

    baselineBoundary = boundary_mask_from_graph( ...
        baselineMask, ...
        G);

    removalSeedRegion = neighbor_mask( ...
        G, ...
        baselineBoundary);

    removeMask = keep_components_touching_seedmask( ...
        G, ...
        removeCandidate, ...
        removalSeedRegion);

    qAwareTemporalMask = ...
        (baselineMask | addMask) & ~removeMask;

    % Explicit invariant:
    % no Q=0 face is allowed to change relative to baseline.
    assert(~any( ...
        xor(qAwareTemporalMask, baselineMask) & lowQMask), ...
        'Q-aware invariant failed for %s.', caseID);

    %% ========================================================
    % 5. COVERAGE
    % =============================================================

    totalSurfaceArea = sum(localArea);
    reliableSurfaceArea = sum(localArea(reliableMask));
    lowQSurfaceArea = sum(localArea(lowQMask));

    totalGTArea = sum(localArea(gtMask));
    reliableGTArea = sum(localArea(gtMask & reliableMask));
    excludedGTArea = sum(localArea(gtMask & lowQMask));

    surfaceCoverage = ...
        reliableSurfaceArea / max(totalSurfaceArea, eps);

    lesionCoverage = ...
        reliableGTArea / max(totalGTArea, eps);

    %% ========================================================
    % 6. FULL-SURFACE DIAGNOSTIC METRICS
    % =============================================================

    rawFull = area_metrics( ...
        rawTemporalMask, ...
        gtMask, ...
        localArea, ...
        true(nLocal,1));

    qFull = area_metrics( ...
        qAwareTemporalMask, ...
        gtMask, ...
        localArea, ...
        true(nLocal,1));

    %% ========================================================
    % 7. PRIMARY RELIABLE-REGION METRICS
    % =============================================================

    rawReliable = area_metrics( ...
        rawTemporalMask, ...
        gtMask, ...
        localArea, ...
        reliableMask);

    qReliable = area_metrics( ...
        qAwareTemporalMask, ...
        gtMask, ...
        localArea, ...
        reliableMask);

    %% --------------------------------------------------------
    % Console
    % ---------------------------------------------------------

    fprintf('Local faces             : %d\n', nLocal);
    fprintf('Low-Q faces             : %d\n', nnz(lowQMask));
    fprintf('Reliable faces          : %d\n', nnz(reliableMask));

    fprintf('Surface coverage        : %.4f %%\n', ...
        100 * surfaceCoverage);

    fprintf('GT-lesion coverage      : %.4f %%\n', ...
        100 * lesionCoverage);

    fprintf('Excluded GT area        : %.12f cm^2\n', ...
        excludedGTArea);

    fprintf('Raw full Dice           : %.6f\n', ...
        rawFull.Dice);

    fprintf('Q-aware full Dice       : %.6f\n', ...
        qFull.Dice);

    fprintf('Raw reliable Dice       : %.6f\n', ...
        rawReliable.Dice);

    fprintf('Q-aware reliable Dice   : %.6f\n', ...
        qReliable.Dice);

    fprintf('Q-aware reliable area err: %.6f %%\n', ...
        100 * qReliable.RelativeAreaError);

    fprintf('Q-aware transitions     : +%d / -%d faces\n', ...
        nnz(addMask), nnz(removeMask));

    %% ========================================================
    % 8. SAVE PER-CASE OUTPUT
    % =============================================================

    caseOutputFolder = fullfile(outputRoot, caseID);

    if ~isfolder(caseOutputFolder)
        mkdir(caseOutputFolder);
    end

    caseMatFile = fullfile( ...
        caseOutputFolder, ...
        'q_aware_recovery.mat');

    caseReportFile = fullfile( ...
        caseOutputFolder, ...
        'q_aware_recovery_report.txt');

    qResult = struct();

    qResult.caseID = caseID;
    qResult.severity = severity;

    qResult.caseName = P.caseName;
    qResult.scanBase = P.scanBase;

    qResult.sourcePerturbationMat = perturbationMatFile;
    qResult.sourceRecoveryMat = recoveryMatFile;

    qResult.qualityDefinition = ...
        'Controlled oracle visibility mask from synthetic occlusion generator';

    qResult.localFaceIDs = localFaceIDs;
    qResult.localAreaCm2 = localArea;
    qResult.localUcm = localU;
    qResult.localVcm = localV;

    qResult.baselineMask = baselineMask;
    qResult.followupGTMask = gtMask;

    qResult.lowQMask = lowQMask;
    qResult.reliableMask = reliableMask;

    qResult.rawTemporalMask = rawTemporalMask;
    qResult.qAwareTemporalMask = qAwareTemporalMask;

    qResult.qAwareAddMask = addMask;
    qResult.qAwareRemoveMask = removeMask;

    qResult.surfaceCoverage = surfaceCoverage;
    qResult.lesionCoverage = lesionCoverage;

    qResult.rawFullMetrics = rawFull;
    qResult.qAwareFullMetrics = qFull;

    qResult.rawReliableMetrics = rawReliable;
    qResult.qAwareReliableMetrics = qReliable;

    qResult.createdTime = char(datetime( ...
        'now', ...
        'Format', 'yyyy-MM-dd HH:mm:ss'));

    save(caseMatFile, 'qResult', '-v7.3');

    %% --------------------------------------------------------
    % Case report
    % ---------------------------------------------------------

    fid = fopen(caseReportFile, 'wt');

    if fid == -1
        error('Could not write case report: %s', caseReportFile);
    end

    fprintf(fid, 'QUALITY-AWARE Q OCCLUSION PILOT CASE\n');
    fprintf(fid, 'Generated: %s\n', qResult.createdTime);
    fprintf(fid, 'Case ID: %s\n', caseID);
    fprintf(fid, 'Severity: %s\n\n', severity);

    fprintf(fid, ['Q definition: controlled oracle visibility mask from ' ...
        'synthetic occlusion generator.\n']);
    fprintf(fid, ['Q=0 faces are unavailable and are excluded from primary ' ...
        'reliable-region evaluation.\n\n']);

    fprintf(fid, 'Local faces: %d\n', nLocal);
    fprintf(fid, 'Low-Q faces: %d\n', nnz(lowQMask));
    fprintf(fid, 'Reliable faces: %d\n\n', nnz(reliableMask));

    fprintf(fid, 'Surface coverage: %.12f\n', surfaceCoverage);
    fprintf(fid, 'Lesion coverage: %.12f\n', lesionCoverage);
    fprintf(fid, 'Excluded GT lesion area cm^2: %.12f\n\n', ...
        excludedGTArea);

    fprintf(fid, 'RAW TEMPORAL FULL-SURFACE\n');
    print_metric_block(fid, rawFull);

    fprintf(fid, '\nQ-AWARE TEMPORAL FULL-SURFACE DIAGNOSTIC\n');
    print_metric_block(fid, qFull);

    fprintf(fid, '\nRAW TEMPORAL ON RELIABLE REGION\n');
    print_metric_block(fid, rawReliable);

    fprintf(fid, '\nQ-AWARE TEMPORAL ON RELIABLE REGION\n');
    print_metric_block(fid, qReliable);

    fprintf(fid, '\nQ-aware transitions: +%d / -%d\n', ...
        nnz(addMask), nnz(removeMask));

    fprintf(fid, '\nMAT: %s\n', caseMatFile);

    fclose(fid);

    %% ========================================================
    % 9. SUMMARY VALUES
    % =============================================================

    CaseID(caseIndex) = string(caseID);
    Severity(caseIndex) = string(severity);

    LocalFaces(caseIndex) = nLocal;
    LowQFaces(caseIndex) = nnz(lowQMask);
    ReliableFaces(caseIndex) = nnz(reliableMask);

    SurfaceCoverage(caseIndex) = surfaceCoverage;
    LesionCoverage(caseIndex) = lesionCoverage;

    LowQArea_cm2(caseIndex) = lowQSurfaceArea;
    ReliableArea_cm2(caseIndex) = reliableSurfaceArea;
    ReliableGTArea_cm2(caseIndex) = reliableGTArea;
    ExcludedGTArea_cm2(caseIndex) = excludedGTArea;

    RawTemporalFullDice(caseIndex) = rawFull.Dice;
    QAwareFullDice(caseIndex) = qFull.Dice;

    RawReliableDice(caseIndex) = rawReliable.Dice;
    QAwareReliableDice(caseIndex) = qReliable.Dice;

    RawReliableJaccard(caseIndex) = rawReliable.Jaccard;
    QAwareReliableJaccard(caseIndex) = qReliable.Jaccard;

    RawReliableAreaError(caseIndex) = ...
        rawReliable.RelativeAreaError;

    QAwareReliableAreaError(caseIndex) = ...
        qReliable.RelativeAreaError;

    RawReliableRecall(caseIndex) = rawReliable.Recall;
    QAwareReliableRecall(caseIndex) = qReliable.Recall;

    RawReliablePrecision(caseIndex) = rawReliable.Precision;
    QAwareReliablePrecision(caseIndex) = qReliable.Precision;

    RawDifferentFacesFull(caseIndex) = rawFull.DifferentFaces;
    QAwareDifferentFacesFull(caseIndex) = qFull.DifferentFaces;

    QAwareAddedFaces(caseIndex) = nnz(addMask);
    QAwareRemovedFaces(caseIndex) = nnz(removeMask);

    previewU{caseIndex} = localU;
    previewV{caseIndex} = localV;
    previewRGB{caseIndex} = currentRGB;
    previewGT{caseIndex} = gtMask;
    previewQ{caseIndex} = reliableMask;
    previewRawTemporal{caseIndex} = rawTemporalMask;
    previewQAwareTemporal{caseIndex} = qAwareTemporalMask;
end

%% ============================================================
% 10. SUMMARY TABLE
% =============================================================

summaryTable = table( ...
    CaseID, ...
    Severity, ...
    LocalFaces, ...
    LowQFaces, ...
    ReliableFaces, ...
    SurfaceCoverage, ...
    LesionCoverage, ...
    LowQArea_cm2, ...
    ReliableArea_cm2, ...
    ReliableGTArea_cm2, ...
    ExcludedGTArea_cm2, ...
    RawTemporalFullDice, ...
    QAwareFullDice, ...
    RawReliableDice, ...
    QAwareReliableDice, ...
    RawReliableJaccard, ...
    QAwareReliableJaccard, ...
    RawReliableAreaError, ...
    QAwareReliableAreaError, ...
    RawReliableRecall, ...
    QAwareReliableRecall, ...
    RawReliablePrecision, ...
    QAwareReliablePrecision, ...
    RawDifferentFacesFull, ...
    QAwareDifferentFacesFull, ...
    QAwareAddedFaces, ...
    QAwareRemovedFaces);

writetable(summaryTable, summaryCsvFile);

%% ============================================================
% 11. PREVIEW FIGURE
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Quality-aware Q occlusion pilot', ...
    'NumberTitle', 'off', ...
    'Position', [50 50 1800 1100]);

tiledlayout(fig, ...
    nCases, ...
    4, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

columnNames = { ...
    'Observation + low-Q', ...
    'GT', ...
    'Raw Temporal', ...
    'Q-aware Temporal'};

for caseIndex = 1:nCases

    U = previewU{caseIndex};
    V = previewV{caseIndex};
    RGB = double(previewRGB{caseIndex}) / 255;

    gtMask = previewGT{caseIndex};
    reliableMask = previewQ{caseIndex};
    lowQMask = ~reliableMask;

    rawMask = previewRawTemporal{caseIndex};
    qMask = previewQAwareTemporal{caseIndex};

    masks = { ...
        false(size(gtMask)), ...
        gtMask, ...
        rawMask, ...
        qMask};

    for columnIndex = 1:4

        ax = nexttile;

        scatter(ax, U, V, 6, RGB, 'filled');
        hold(ax, 'on');

        if columnIndex == 1

            scatter(ax, ...
                U(lowQMask), ...
                V(lowQMask), ...
                13, ...
                's', ...
                'MarkerEdgeColor', [0.1 0.1 0.1], ...
                'LineWidth', 0.7);

        else

            thisMask = masks{columnIndex};

            scatter(ax, ...
                U(thisMask), ...
                V(thisMask), ...
                7, ...
                'o', ...
                'MarkerEdgeColor', [0.85 0.10 0.10], ...
                'LineWidth', 0.4);

            % Also show unavailable area so Q-aware plots are not mistaken
            % for fully observed predictions.
            scatter(ax, ...
                U(lowQMask), ...
                V(lowQMask), ...
                11, ...
                's', ...
                'MarkerEdgeColor', [0.15 0.15 0.15], ...
                'LineWidth', 0.5);
        end

        axis(ax, 'equal');
        grid(ax, 'off');

        xticks(ax, []);
        yticks(ax, []);

        if caseIndex == 1
            title(ax, columnNames{columnIndex});
        end

        if columnIndex == 1
            ylabel(ax, severityNames{caseIndex});
        end

        try
            axtoolbar(ax, {});
        catch
        end
    end
end

sgtitle(fig, ...
    'Controlled quality-aware Q: occluded stable addresses are unavailable, not disappeared');

exportgraphics(fig, ...
    previewFile, ...
    'Resolution', 200);

close(fig);

%% ============================================================
% 12. ERROR-COVERAGE FIGURE
% =============================================================

fig = figure( ...
    'Color', 'w', ...
    'Name', 'Q error-coverage tradeoff', ...
    'NumberTitle', 'off', ...
    'Position', [100 100 1300 520]);

tiledlayout(fig, 1, 2, ...
    'TileSpacing', 'compact', ...
    'Padding', 'compact');

ax1 = nexttile;
plot(ax1, ...
    100 * LesionCoverage, ...
    QAwareReliableDice, ...
    '-o', ...
    'LineWidth', 1.4);

grid(ax1, 'on');
xlabel(ax1, 'Reliable GT-lesion coverage (%)');
ylabel(ax1, 'Q-aware reliable-region Dice');
title(ax1, 'Accuracy versus reliable lesion coverage');

for i = 1:nCases
    text(ax1, ...
        100 * LesionCoverage(i), ...
        QAwareReliableDice(i), ...
        ['  ' char(Severity(i))]);
end

ax2 = nexttile;
plot(ax2, ...
    100 * LesionCoverage, ...
    100 * QAwareReliableAreaError, ...
    '-o', ...
    'LineWidth', 1.4);

grid(ax2, 'on');
xlabel(ax2, 'Reliable GT-lesion coverage (%)');
ylabel(ax2, 'Reliable-region area error (%)');
title(ax2, 'Measurement error versus reliable lesion coverage');

for i = 1:nCases
    text(ax2, ...
        100 * LesionCoverage(i), ...
        100 * QAwareReliableAreaError(i), ...
        ['  ' char(Severity(i))]);
end

sgtitle(fig, ...
    'Quality-aware reliability: report accuracy together with coverage');

exportgraphics(fig, ...
    coverageFigureFile, ...
    'Resolution', 220);

close(fig);

%% ============================================================
% 13. SUMMARY REPORT
% =============================================================

fid = fopen(summaryReportFile, 'wt');

if fid == -1
    error('Could not write summary report: %s', ...
        summaryReportFile);
end

fprintf(fid, 'QUALITY-AWARE Q OCCLUSION PILOT\n');
fprintf(fid, 'Generated: %s\n\n', ...
    char(datetime('now', ...
    'Format', 'yyyy-MM-dd HH:mm:ss')));

fprintf(fid, ['Q is a controlled oracle visibility mask derived from the ' ...
    'synthetic occlusion generator.\n']);
fprintf(fid, ['It is NOT lesion GT and is NOT presented as a deployable ' ...
    'quality estimator.\n']);
fprintf(fid, ['Primary interpretation uses reliable-region accuracy together ' ...
    'with coverage.\n\n']);

for i = 1:nCases

    fprintf(fid, '============================================================\n');
    fprintf(fid, '%s\n', char(CaseID(i)));
    fprintf(fid, '============================================================\n');

    fprintf(fid, 'Low-Q faces: %d\n', LowQFaces(i));
    fprintf(fid, 'Surface coverage: %.9f\n', SurfaceCoverage(i));
    fprintf(fid, 'Lesion coverage: %.9f\n', LesionCoverage(i));
    fprintf(fid, 'Excluded GT area cm^2: %.12f\n\n', ...
        ExcludedGTArea_cm2(i));

    fprintf(fid, 'Raw Temporal full Dice: %.9f\n', ...
        RawTemporalFullDice(i));
    fprintf(fid, 'Q-aware full Dice: %.9f\n\n', ...
        QAwareFullDice(i));

    fprintf(fid, 'Raw reliable-region Dice: %.9f\n', ...
        RawReliableDice(i));
    fprintf(fid, 'Q-aware reliable-region Dice: %.9f\n', ...
        QAwareReliableDice(i));

    fprintf(fid, 'Q-aware reliable-region Jaccard: %.9f\n', ...
        QAwareReliableJaccard(i));

    fprintf(fid, 'Q-aware reliable-region area error: %.9f\n', ...
        QAwareReliableAreaError(i));

    fprintf(fid, 'Q-aware reliable-region recall: %.9f\n', ...
        QAwareReliableRecall(i));

    fprintf(fid, 'Q-aware reliable-region precision: %.9f\n\n', ...
        QAwareReliablePrecision(i));

    fprintf(fid, 'Q-aware transitions: +%d / -%d\n\n', ...
        QAwareAddedFaces(i), ...
        QAwareRemovedFaces(i));
end

fprintf(fid, 'Summary CSV: %s\n', summaryCsvFile);
fprintf(fid, 'Preview: %s\n', previewFile);
fprintf(fid, 'Error-coverage figure: %s\n', coverageFigureFile);

fclose(fid);

%% ============================================================
% 14. FINAL OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('QUALITY-AWARE Q PILOT COMPLETE\n');
fprintf('============================================================\n');

disp(summaryTable);

fprintf('Summary CSV   : %s\n', summaryCsvFile);
fprintf('Summary report: %s\n', summaryReportFile);
fprintf('Preview       : %s\n', previewFile);
fprintf('Coverage plot : %s\n', coverageFigureFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf(['This controlled Q pilot completes the small synthetic ' ...
    'reliability-extension experiments for the current paper revision.\n']);

end

%% ============================================================
% LOCAL FUNCTIONS
% =============================================================

function score = redness_score(rgb)

rgb = double(rgb);

score = ...
    rgb(:,1) - ...
    0.5 * (rgb(:,2) + rgb(:,3));

end

function outputMask = keep_components_touching_seedmask( ...
    G, ...
    candidateMask, ...
    seedMask)

candidateMask = logical(candidateMask(:));
seedMask = logical(seedMask(:));

outputMask = false(size(candidateMask));

candidateIndices = find(candidateMask);

if isempty(candidateIndices)
    return;
end

subG = subgraph(G, candidateIndices);
componentLabel = conncomp(subG);

if isempty(componentLabel)
    return;
end

touchComponent = false(max(componentLabel),1);

seedCandidate = candidateMask & seedMask;

if any(seedCandidate)

    seedCandidateIndices = find(seedCandidate);

    [isPresent, location] = ...
        ismember(seedCandidateIndices, candidateIndices);

    location = location(isPresent);

    if ~isempty(location)
        touchComponent(componentLabel(location)) = true;
    end
end

keepSub = touchComponent(componentLabel);

outputMask(candidateIndices(keepSub)) = true;

end

function neighbourMask = neighbor_mask(G, seedMask)

seedMask = logical(seedMask(:));
neighbourMask = seedMask;

seedIndices = find(seedMask);

for k = 1:numel(seedIndices)

    n = neighbors(G, seedIndices(k));
    neighbourMask(n) = true;
end

end

function boundaryMask = boundary_mask_from_graph(mask, G)

mask = logical(mask(:));
boundaryMask = false(size(mask));

insideIndices = find(mask);

for k = 1:numel(insideIndices)

    idx = insideIndices(k);
    n = neighbors(G, idx);

    if isempty(n) || any(~mask(n))
        boundaryMask(idx) = true;
    end
end

end

function M = area_metrics(predMask, gtMask, area, evalMask)

predMask = logical(predMask(:));
gtMask = logical(gtMask(:));
evalMask = logical(evalMask(:));
area = double(area(:));

predEval = predMask & evalMask;
gtEval = gtMask & evalMask;

predArea = sum(area(predEval));
gtArea = sum(area(gtEval));

intersectionArea = sum(area(predEval & gtEval));
unionArea = sum(area(predEval | gtEval));

M = struct();

M.PredArea_cm2 = predArea;
M.GTArea_cm2 = gtArea;

M.RelativeAreaError = ...
    abs(predArea - gtArea) / max(gtArea, eps);

M.Dice = ...
    2 * intersectionArea / max(predArea + gtArea, eps);

M.Jaccard = ...
    intersectionArea / max(unionArea, eps);

M.Recall = ...
    intersectionArea / max(gtArea, eps);

M.Precision = ...
    intersectionArea / max(predArea, eps);

M.DifferentFaces = ...
    nnz(xor(predMask, gtMask) & evalMask);

end

function print_metric_block(fid, M)

fprintf(fid, '  GT area cm^2: %.12f\n', M.GTArea_cm2);
fprintf(fid, '  Pred area cm^2: %.12f\n', M.PredArea_cm2);
fprintf(fid, '  Relative area error: %.12f\n', M.RelativeAreaError);
fprintf(fid, '  Dice: %.12f\n', M.Dice);
fprintf(fid, '  Jaccard: %.12f\n', M.Jaccard);
fprintf(fid, '  Recall: %.12f\n', M.Recall);
fprintf(fid, '  Precision: %.12f\n', M.Precision);
fprintf(fid, '  Different faces: %d\n', M.DifferentFaces);

end
